package main

import (
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"github.com/Below-Z3R0/b3l0w-cli/internal/channel"
	"github.com/Below-Z3R0/b3l0w-cli/internal/config"
	"github.com/Below-Z3R0/b3l0w-cli/internal/doctor"
	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins"
	"github.com/Below-Z3R0/b3l0w-cli/internal/programs"
	"github.com/Below-Z3R0/b3l0w-cli/internal/releases"
	"github.com/Below-Z3R0/b3l0w-cli/internal/services"
	"github.com/Below-Z3R0/b3l0w-cli/internal/system"
	"github.com/Below-Z3R0/b3l0w-cli/internal/systemdef"
	"github.com/Below-Z3R0/b3l0w-cli/internal/update"
	"github.com/Below-Z3R0/b3l0w-cli/internal/version"
	"github.com/Below-Z3R0/b3l0w-cli/internal/versioncheck"
	"github.com/Below-Z3R0/b3l0w-cli/kit/output"
	kitsystem "github.com/Below-Z3R0/b3l0w-cli/kit/system"
)

// Las salidas --json de los comandos de lectura del CLI. Cada shape espeja la
// salida humana que corresponde y agrega ok:false/error cuando falla.

// emitJSON escribe un valor JSON por stdout sin escapar HTML.
func emitJSON(value any) int {
	encoder := json.NewEncoder(os.Stdout)
	encoder.SetEscapeHTML(false)
	if err := encoder.Encode(value); err != nil {
		fmt.Fprintln(os.Stderr, "error de salida:", err)
		return 1
	}
	return 0
}

// jsonFail emite {"ok":false,"error":...} por stdout y el diagnóstico por
// stderr, con exit 1.
func jsonFail(err error) int {
	if err == nil {
		err = errors.New("error desconocido")
	}
	_ = emitJSON(map[string]any{"ok": false, "error": err.Error()})
	output.Fail(err.Error())
	return 1
}

type programEntry struct {
	Name      string `json:"name"`
	Version   string `json:"version"`
	Path      string `json:"path"`
	Installed bool   `json:"installed"`
	Error     string `json:"error,omitempty"`
}

func collectPrograms(m *config.Manifest) []programEntry {
	entries := make([]programEntry, 0, len(m.Programs))
	for _, st := range programs.Statuses(m) {
		entries = append(entries, programEntry{
			Name:      st.Name,
			Version:   st.Version,
			Path:      st.Bin,
			Installed: st.Installed,
			Error:     st.Err,
		})
	}
	return entries
}

// listCommand despacha `b3l0w list [--json]`.
func listCommand(args []string) int {
	if !hasFlag(args, "--json") {
		return list()
	}
	return withManifest(func(m *config.Manifest) int {
		return emitJSON(map[string]any{"ok": true, "programs": collectPrograms(m)})
	})
}

type pluginEntry struct {
	ID               string `json:"id"`
	Name             string `json:"name"`
	Version          string `json:"version"`
	PluginAPI        int    `json:"plugin_api"`
	Repo             string `json:"repo,omitempty"`
	Installed        bool   `json:"installed"`
	InstalledVersion string `json:"installed_version,omitempty"`
	Origin           string `json:"origin,omitempty"`
	Enabled          bool   `json:"enabled"`
	UpdateAvailable  bool   `json:"update_available"`
	CatalogBehind    bool   `json:"catalog_behind,omitempty"`
}

func defaultPluginsDir() string {
	home, err := os.UserHomeDir()
	if err != nil {
		return ""
	}
	return filepath.Join(home, ".local", "share", "noctalia", "plugins")
}

func collectPluginsFrom(m *plugins.Manifest, noctalia string) []pluginEntry {
	entries := make([]pluginEntry, 0, len(m.Plugins))
	for _, entry := range m.Plugins {
		local := plugins.InstalledVersion(noctalia, entry)
		entries = append(entries, pluginEntry{
			ID:               entry.ID,
			Name:             entry.Name,
			Version:          entry.Version,
			PluginAPI:        entry.PluginAPI,
			Repo:             entry.Repo,
			Installed:        local != "",
			InstalledVersion: local,
			Origin:           plugins.Origin(noctalia, entry),
			Enabled:          plugins.Enabled(entry.ID),
			UpdateAvailable:  plugins.VersionIsNewer(entry.Version, local),
			CatalogBehind:    plugins.VersionIsOlder(entry.Version, local),
		})
	}
	return entries
}

func collectPlugins() ([]pluginEntry, error) {
	m, err := plugins.LoadDefault()
	if err != nil {
		return nil, err
	}
	return collectPluginsFrom(m, defaultPluginsDir()), nil
}

func pluginsListJSON(args []string) int {
	_, _, manifest, noctalia, _, _ := pluginPaths(args)
	m, err := plugins.LoadManifest(manifest)
	if err != nil {
		return jsonFail(err)
	}
	return emitJSON(map[string]any{"ok": true, "plugins": collectPluginsFrom(m, noctalia)})
}

type serviceEntry struct {
	ID          string   `json:"id"`
	Name        string   `json:"name"`
	Repo        string   `json:"repo"`
	Image       string   `json:"image,omitempty"`
	Description string   `json:"description,omitempty"`
	State       string   `json:"state"`
	Status      string   `json:"status"`
	Installed   bool     `json:"installed"`
	Variant     string   `json:"installed_variant,omitempty"`
	Health      string   `json:"health,omitempty"`
	Provider    string   `json:"provider,omitempty"`
	Variants    []string `json:"variants,omitempty"`
	Available   []string `json:"available,omitempty"`
	GPU         bool     `json:"gpu,omitempty"`
	Ports       []int    `json:"ports,omitempty"`
}

func servicesListJSON(args []string) int {
	manifest, stateDir, _, _ := servicePaths(args)
	m, err := services.LoadManifest(manifest)
	if err != nil {
		return jsonFail(err)
	}
	states, _ := services.ListStates(stateDir)
	byID := make(map[string]*services.State, len(states))
	for _, s := range states {
		byID[s.ID] = s
	}
	entries := make([]serviceEntry, 0, len(m.Services))
	for i := range m.Services {
		svc := &m.Services[i]
		entry := serviceEntry{
			ID:          svc.ID,
			Name:        svc.Name,
			Repo:        svc.Repo,
			Image:       svc.Image,
			Description: svc.Description,
			State:       svc.State,
			Status:      "disponible",
			Variants:    svc.Variants,
			Available:   svc.Available,
			GPU:         svc.GPU,
			Ports:       svc.Ports,
		}
		switch {
		case byID[svc.ID] != nil:
			state := byID[svc.ID]
			entry.Status = "instalado"
			entry.Installed = true
			entry.Variant = state.Variant
			if entry.Variant == "" {
				entry.Variant = "default"
			}
			entry.Health = state.Health
			entry.Provider = state.Provider
		case svc.State == "planned":
			entry.Status = "planned"
		case svc.State == "wip":
			entry.Status = "wip"
		}
		entries = append(entries, entry)
	}
	return emitJSON(map[string]any{"ok": true, "services": entries})
}

type profileEntry struct {
	Name     string `json:"name"`
	Packages int    `json:"packages"`
	AUR      int    `json:"aur"`
	Flatpak  int    `json:"flatpak"`
	Own      int    `json:"own"`
	Services int    `json:"services"`
	Groups   int    `json:"groups"`
	Files    int    `json:"files"`
}

func systemListJSON() int {
	def, err := systemdef.Builtin()
	if err != nil {
		return jsonFail(err)
	}
	names := def.Names()
	sort.Strings(names)
	profiles := make([]profileEntry, 0, len(names))
	for _, name := range names {
		p := def.Profiles[name]
		profiles = append(profiles, profileEntry{
			Name:     name,
			Packages: len(p.Repo),
			AUR:      len(p.AUR),
			Flatpak:  len(p.Flatpak),
			Own:      len(p.Own),
			Services: len(p.Services),
			Groups:   len(p.Groups),
			Files:    len(p.Files),
		})
	}
	return emitJSON(map[string]any{"ok": true, "profiles": profiles})
}

func systemDiffJSON() int {
	remote, err := systemdef.RemoteBytes()
	if err != nil {
		return jsonFail(err)
	}
	local := systemdef.BuiltinBytes()
	equal := sha256.Sum256(remote) == sha256.Sum256(local)
	payload := map[string]any{
		"ok":            true,
		"equal":         equal,
		"builtin_bytes": len(local),
		"remote_bytes":  len(remote),
	}
	if code := emitJSON(payload); code != 0 {
		return code
	}
	if !equal {
		return 1
	}
	return 0
}

type baseInfo struct {
	Updater   string `json:"updater,omitempty"`
	Available bool   `json:"available"`
	Repo      int    `json:"repo"`
	AUR       int    `json:"aur"`
	Error     string `json:"error,omitempty"`
}

func collectBase() baseInfo {
	bin := system.Binary()
	if bin == "" {
		return baseInfo{Available: false, Error: "no hay cachy-update ni arch-update"}
	}
	info := baseInfo{Updater: bin, Available: true}
	list, err := system.List()
	if err != nil && list == "" {
		info.Error = err.Error()
		return info
	}
	info.Repo, info.AUR = system.Pending(list)
	if err != nil {
		info.Error = err.Error()
	}
	return info
}

func statusCommand(args []string) int {
	if !hasFlag(args, "--json") {
		return withManifest(func(m *config.Manifest) int {
			return update.Run(m, update.Options{Check: true})
		})
	}
	return withManifest(func(m *config.Manifest) int {
		pluginList, err := collectPlugins()
		if err != nil {
			return jsonFail(err)
		}
		payload := map[string]any{
			"ok":       true,
			"version":  version.Version,
			"base":     collectBase(),
			"programs": collectPrograms(m),
			"plugins":  pluginList,
		}
		return emitJSON(payload)
	})
}

func doctorCommand(args []string) int {
	if !hasFlag(args, "--json") {
		return withManifest(doctor.Run)
	}
	return withManifest(func(m *config.Manifest) int {
		checks, errores := doctor.Collect(m)
		if code := emitJSON(map[string]any{"ok": errores == 0, "checks": checks}); code != 0 {
			return code
		}
		if errores > 0 {
			return 1
		}
		return 0
	})
}

type desktopPackage struct {
	Name            string `json:"name"`
	Installed       string `json:"installed,omitempty"`
	Remote          string `json:"remote,omitempty"`
	UpdateAvailable bool   `json:"update_available"`
	CatalogBehind   bool   `json:"catalog_behind,omitempty"`
}

type desktopInfo struct {
	Channel  string           `json:"channel"`
	OK       bool             `json:"ok"`
	Packages []desktopPackage `json:"packages"`
	Error    string           `json:"error,omitempty"`
}

func checkDesktopJSON() desktopInfo {
	ch := channel.Current()
	pkgs := []string{"umbriel", "noctalia"}
	if ch != channel.Stable {
		pkgs = []string{"umbriel-git", "noctalia-git"}
	}
	info := desktopInfo{Channel: ch, OK: true, Packages: []desktopPackage{}}
	remote, err := versioncheck.AUR(pkgs)
	if err != nil {
		info.OK = false
		info.Error = err.Error()
		return info
	}
	for _, p := range remote {
		dp := desktopPackage{Name: p.Name, Remote: p.Version}
		if out, err := kitsystem.Run("pacman", "-Q", p.Name); err == nil {
			fields := strings.Fields(out)
			if len(fields) >= 2 {
				dp.Installed = fields[1]
			}
		}
		dp.UpdateAvailable = dp.Installed == "" || plugins.VersionIsNewer(p.Version, dp.Installed)
		dp.CatalogBehind = plugins.VersionIsOlder(p.Version, dp.Installed)
		info.Packages = append(info.Packages, dp)
	}
	return info
}

type releaseEntry struct {
	Name   string `json:"name"`
	Repo   string `json:"repo,omitempty"`
	Tag    string `json:"tag,omitempty"`
	Signed bool   `json:"signed"`
	Error  string `json:"error,omitempty"`
}

type availableEntry struct {
	Kind             string `json:"kind"`
	Name             string `json:"name"`
	Count            int    `json:"count,omitempty"`
	InstalledVersion string `json:"installed_version,omitempty"`
	Latest           string `json:"latest,omitempty"`
}

// buildAvailable arma la lista de actualizaciones ofrecibles. Un
// plugin o paquete con versión latest menor o igual a la instalada no
// entra: eso es catálogo atrasado, no un update.
func buildAvailable(base baseInfo, pluginList []pluginEntry, desktop desktopInfo) []availableEntry {
	available := make([]availableEntry, 0)
	if base.Available && base.Error == "" {
		if base.Repo > 0 {
			available = append(available, availableEntry{Kind: "system", Name: "repo", Count: base.Repo})
		}
		if base.AUR > 0 {
			available = append(available, availableEntry{Kind: "system", Name: "aur", Count: base.AUR})
		}
	}
	for _, p := range pluginList {
		if p.UpdateAvailable {
			available = append(available, availableEntry{
				Kind:             "plugin",
				Name:             p.ID,
				InstalledVersion: p.InstalledVersion,
				Latest:           p.Version,
			})
		}
	}
	for _, d := range desktop.Packages {
		if d.UpdateAvailable {
			available = append(available, availableEntry{
				Kind:             "desktop",
				Name:             d.Name,
				InstalledVersion: d.Installed,
				Latest:           d.Remote,
			})
		}
	}
	return available
}

func updateCheckJSON(m *config.Manifest) int {
	base := collectBase()
	pluginList, pluginErr := collectPlugins()
	if pluginErr != nil {
		pluginList = []pluginEntry{}
	}
	desktop := checkDesktopJSON()
	available := buildAvailable(base, pluginList, desktop)
	rel := make([]releaseEntry, 0)
	for _, st := range releases.Check(m) {
		rel = append(rel, releaseEntry{
			Name:   st.Name,
			Repo:   st.Repo,
			Tag:    st.Tag,
			Signed: st.Signed,
			Error:  st.Err,
		})
	}
	ok := base.Error == "" && desktop.OK && pluginErr == nil
	payload := map[string]any{
		"ok":        ok,
		"version":   version.Version,
		"available": available,
		"system":    base,
		"programs":  collectPrograms(m),
		"plugins":   pluginList,
		"desktop":   desktop,
		"releases":  rel,
	}
	if pluginErr != nil {
		payload["error"] = pluginErr.Error()
	}
	if code := emitJSON(payload); code != 0 {
		return code
	}
	if !ok {
		return 1
	}
	return 0
}

func channelCommand(args []string) int {
	jsonOut := hasFlag(args, "--json")
	rest := stripFlag(args, "--json")
	if len(rest) == 0 {
		ch := channel.Current()
		if jsonOut {
			if code := emitJSON(map[string]any{"ok": true, "channel": ch}); code != 0 {
				return code
			}
			return 0
		}
		fmt.Printf("canal: %s\n", ch)
		return 0
	}
	if len(rest) > 1 {
		if jsonOut {
			return jsonFail(errors.New("uso: b3l0w channel [stable|edge] [--json]"))
		}
		output.Fail("uso: b3l0w channel [stable|edge]")
		return 1
	}
	if err := channel.Set(rest[0]); err != nil {
		if jsonOut {
			return jsonFail(err)
		}
		output.Fail(err.Error())
		return 1
	}
	if jsonOut {
		if code := emitJSON(map[string]any{"ok": true, "channel": rest[0]}); code != 0 {
			return code
		}
		return 0
	}
	output.Ok("canal: " + rest[0])
	return 0
}

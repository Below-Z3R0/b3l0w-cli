package main

import (
	"encoding/json"
	"io"
	"os"
	"path/filepath"
	"testing"

	"github.com/Below-Z3R0/b3l0w-cli/internal/channel"
	"github.com/Below-Z3R0/b3l0w-cli/kit/paths"
)

func captureStdout(t *testing.T, fn func() int) (int, map[string]any) {
	t.Helper()
	old := os.Stdout
	r, w, err := os.Pipe()
	if err != nil {
		t.Fatal(err)
	}
	os.Stdout = w
	code := fn()
	if err := w.Close(); err != nil {
		t.Fatal(err)
	}
	os.Stdout = old
	raw, err := io.ReadAll(r)
	if err != nil {
		t.Fatal(err)
	}
	var payload map[string]any
	if err := json.Unmarshal(raw, &payload); err != nil {
		t.Fatalf("stdout no es JSON (%v):\n%s", err, raw)
	}
	return code, payload
}

func TestHasFlagYStripFlag(t *testing.T) {
	if !hasFlag([]string{"--json", "argos"}, "--json") {
		t.Fatal("no vio --json")
	}
	if hasFlag([]string{"argos"}, "--json") {
		t.Fatal("vio --json donde no está")
	}
	got := stripFlag([]string{"--json", "argos", "--json"}, "--json")
	if len(got) != 1 || got[0] != "argos" {
		t.Fatalf("stripFlag = %v", got)
	}
}

func TestListJSONConManifiesto(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", dir)
	if err := os.MkdirAll(paths.ConfigDir(), 0o755); err != nil {
		t.Fatal(err)
	}
	manifest := `{"version":1,"programs":[{"name":"programa-inexistente-xyz","source":"github:a/b","asset":"x"}]}`
	if err := os.WriteFile(paths.ManifestPath(), []byte(manifest), 0o644); err != nil {
		t.Fatal(err)
	}
	code, payload := captureStdout(t, func() int { return listCommand([]string{"--json"}) })
	if code != 0 {
		t.Fatalf("código = %d", code)
	}
	if ok, _ := payload["ok"].(bool); !ok {
		t.Fatalf("ok = false: %v", payload)
	}
	programs, _ := payload["programs"].([]any)
	if len(programs) != 1 {
		t.Fatalf("programs = %v", payload["programs"])
	}
	entry := programs[0].(map[string]any)
	if entry["name"] != "programa-inexistente-xyz" {
		t.Fatalf("name = %v", entry["name"])
	}
	for _, key := range []string{"version", "path", "installed"} {
		if _, ok := entry[key]; !ok {
			t.Fatalf("falta %q en %v", key, entry)
		}
	}
}

func TestPluginsListJSONConManifiesto(t *testing.T) {
	dir := t.TempDir()
	manifestPath := filepath.Join(dir, "plugins.json")
	manifest := `{"version":1,"plugins":[{"id":"b3l0w/demo","name":"Demo","repo":"a/b","path":"demo","version":"1.0.0","plugin_api":56}]}`
	if err := os.WriteFile(manifestPath, []byte(manifest), 0o644); err != nil {
		t.Fatal(err)
	}
	pluginsDir := filepath.Join(dir, "noctalia-plugins")
	t.Setenv("PATH", filepath.Join(dir, "empty-bin"))

	code, payload := captureStdout(t, func() int {
		return pluginsList([]string{"--manifest", manifestPath, "--plugins-dir", pluginsDir, "--json"})
	})
	if code != 0 {
		t.Fatalf("código = %d", code)
	}
	pluginsList, _ := payload["plugins"].([]any)
	if len(pluginsList) != 1 {
		t.Fatalf("plugins = %v", payload["plugins"])
	}
	entry := pluginsList[0].(map[string]any)
	if entry["id"] != "b3l0w/demo" || entry["installed"] != false || entry["enabled"] != false {
		t.Fatalf("entry = %v", entry)
	}
	if entry["version"] != "1.0.0" {
		t.Fatalf("version = %v", entry["version"])
	}
}

func TestServicesListJSONConManifiesto(t *testing.T) {
	dir := t.TempDir()
	manifestPath := filepath.Join(dir, "services.json")
	manifest := `{"version":1,"services":[{"id":"argos","name":"Argos","repo":"a/argos","image":"img/argos","state":"available","variants":["cpu"]}]}`
	if err := os.WriteFile(manifestPath, []byte(manifest), 0o644); err != nil {
		t.Fatal(err)
	}
	stateDir := filepath.Join(dir, "state")

	code, payload := captureStdout(t, func() int {
		return servicesList([]string{"--manifest", manifestPath, "--state-dir", stateDir, "--json"})
	})
	if code != 0 {
		t.Fatalf("código = %d", code)
	}
	servicesList, _ := payload["services"].([]any)
	if len(servicesList) != 1 {
		t.Fatalf("services = %v", payload["services"])
	}
	entry := servicesList[0].(map[string]any)
	if entry["id"] != "argos" || entry["status"] != "disponible" || entry["installed"] != false {
		t.Fatalf("entry = %v", entry)
	}
}

func TestSystemListJSON(t *testing.T) {
	code, payload := captureStdout(t, systemListJSON)
	if code != 0 {
		t.Fatalf("código = %d", code)
	}
	profiles, _ := payload["profiles"].([]any)
	if len(profiles) == 0 {
		t.Fatal("profiles vacío")
	}
	found := false
	for _, raw := range profiles {
		entry := raw.(map[string]any)
		if entry["name"] == "desktop" {
			found = true
			if entry["packages"].(float64) < 1 {
				t.Fatalf("desktop.packages = %v", entry["packages"])
			}
		}
	}
	if !found {
		t.Fatal("no apareció el perfil desktop")
	}
}

func TestChannelJSON(t *testing.T) {
	t.Setenv("XDG_CONFIG_HOME", t.TempDir())
	if err := channel.Set("edge"); err != nil {
		t.Fatal(err)
	}
	code, payload := captureStdout(t, func() int { return channelCommand([]string{"--json"}) })
	if code != 0 || payload["channel"] != "edge" {
		t.Fatalf("lectura: code=%d payload=%v", code, payload)
	}
	code, payload = captureStdout(t, func() int { return channelCommand([]string{"stable", "--json"}) })
	if code != 0 || payload["channel"] != "stable" {
		t.Fatalf("set: code=%d payload=%v", code, payload)
	}
	code, payload = captureStdout(t, func() int { return channelCommand([]string{"nightly", "--json"}) })
	if code != 1 {
		t.Fatalf("inválido: code=%d", code)
	}
	if ok, _ := payload["ok"].(bool); ok {
		t.Fatalf("inválido ok=true: %v", payload)
	}
}

func TestUpdateJSONRequiereCheck(t *testing.T) {
	code, payload := captureStdout(t, func() int { return updateCommand([]string{"--json"}) })
	if code != 1 {
		t.Fatalf("código = %d, quería 1", code)
	}
	if ok, _ := payload["ok"].(bool); ok {
		t.Fatalf("ok = true: %v", payload)
	}
}

func TestEmitJSONNoEscapaHTML(t *testing.T) {
	code, payload := captureStdout(t, func() int {
		return emitJSON(map[string]any{"detail": "a < b & c"})
	})
	if code != 0 {
		t.Fatalf("código = %d", code)
	}
	if payload["detail"] != "a < b & c" {
		t.Fatalf("detail = %v", payload["detail"])
	}
}

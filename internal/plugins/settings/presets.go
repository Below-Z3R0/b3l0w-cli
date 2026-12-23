package settings

import (
	"encoding/json"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	toml "github.com/pelletier/go-toml/v2"
)

// PresetEntry es una fila de `preset list`.
type PresetEntry struct {
	ID        string `json:"id"`
	Kind      string `json:"kind"`
	UpdatedAt int64  `json:"updated_at"`
}

// PresetShow es la salida de `preset show`.
type PresetShow struct {
	ID   string `json:"id"`
	Kind string `json:"kind"`
	TOML string `json:"toml"`
	Keys int    `json:"keys"`
}

// PresetApplyResult es la salida de `preset apply`.
type PresetApplyResult struct {
	OK            bool   `json:"ok"`
	ID            string `json:"id"`
	Backup        string `json:"backup,omitempty"`
	OverridesKept bool   `json:"overrides_kept"`
}

// PresetSaveResult es la salida de `preset save`.
type PresetSaveResult struct {
	OK   bool   `json:"ok"`
	ID   string `json:"id"`
	Path string `json:"path"`
}

// PresetDeleteResult es la salida de `preset delete`.
type PresetDeleteResult struct {
	OK bool   `json:"ok"`
	ID string `json:"id"`
}

const (
	presetKindShipped = "shipped"
	presetKindUser    = "user"
)

// presetState es el snapshot del último preset aplicado: sin él no se pueden
// distinguir los overrides del usuario al aplicar con --keep-overrides.
type presetState struct {
	ID     string         `json:"id"`
	Values map[string]any `json:"values"`
}

// PresetList lista shipped y user; una copia del usuario gana sobre el shipped
// con el mismo id (es el resultado del copy-on-write).
func (b *Backend) PresetList() ([]PresetEntry, error) {
	byID := map[string]PresetEntry{}
	for _, source := range []struct{ dir, kind string }{
		{b.Paths.ShippedPresets, presetKindShipped},
		{b.Paths.UserPresetsDir(), presetKindUser},
	} {
		entries, err := os.ReadDir(source.dir)
		if err != nil {
			if os.IsNotExist(err) {
				continue
			}
			return nil, Usagef("leyendo presets en %s: %v", source.dir, err)
		}
		for _, entry := range entries {
			name := entry.Name()
			if entry.IsDir() || !strings.HasSuffix(name, ".toml") {
				continue
			}
			info, err := entry.Info()
			if err != nil {
				continue
			}
			id := strings.TrimSuffix(name, ".toml")
			byID[id] = PresetEntry{ID: id, Kind: source.kind, UpdatedAt: info.ModTime().Unix()}
		}
	}
	presets := make([]PresetEntry, 0, len(byID))
	for _, entry := range byID {
		presets = append(presets, entry)
	}
	sort.Slice(presets, func(i, j int) bool { return presets[i].ID < presets[j].ID })
	return presets, nil
}

// locatePreset devuelve el archivo y el kind de un preset. El id es un nombre
// de archivo: cualquier separador de path es un id inválido.
func (b *Backend) locatePreset(id string) (string, string, error) {
	if id == "" || strings.ContainsAny(id, `/\`) || id == "." || id == ".." {
		return "", "", Usagef("id de preset inválido: %q", id)
	}
	userPath := filepath.Join(b.Paths.UserPresetsDir(), id+".toml")
	if fileExists(userPath) {
		return userPath, presetKindUser, nil
	}
	shippedPath := filepath.Join(b.Paths.ShippedPresets, id+".toml")
	if fileExists(shippedPath) {
		return shippedPath, presetKindShipped, nil
	}
	return "", "", Usagef("no existe el preset %s", id)
}

// PresetShow devuelve el TOML completo y cuántas hojas tiene.
func (b *Backend) PresetShow(id string) (PresetShow, error) {
	path, kind, err := b.locatePreset(id)
	if err != nil {
		return PresetShow{}, err
	}
	raw, err := os.ReadFile(path)
	if err != nil {
		return PresetShow{}, Usagef("leyendo preset %s: %v", id, err)
	}
	doc, err := parseTOML(string(raw))
	if err != nil {
		return PresetShow{}, Conflictf("el preset %s no es TOML válido: %v", id, err)
	}
	return PresetShow{ID: id, Kind: kind, TOML: string(raw), Keys: countLeaves(doc)}, nil
}

// PresetApply escribe el preset de forma atómica sobre settings.toml. Con
// keepOverrides conserva las claves que el usuario cambió respecto del último
// preset aplicado.
func (b *Backend) PresetApply(id string, keepOverrides bool) (PresetApplyResult, error) {
	path, _, err := b.locatePreset(id)
	if err != nil {
		return PresetApplyResult{}, err
	}
	presetRaw, err := os.ReadFile(path)
	if err != nil {
		return PresetApplyResult{}, Usagef("leyendo preset %s: %v", id, err)
	}
	presetDoc, err := parseTOML(string(presetRaw))
	if err != nil {
		return PresetApplyResult{}, Conflictf("el preset %s no es TOML válido: %v", id, err)
	}
	// Validacion propia ANTES de tocar nada: `noctalia config validate` no
	// ve un widget inexistente ni un `position` fuera de enum (medido en la
	// investigacion de P9 §5.5), y un preset con una barra rota deja el
	// escritorio sin barra. Si el preset es invalido no se escribe el state
	// ni se crea un backup: el error sale antes de ambos.
	if err := validatePresetDoc(presetDoc); err != nil {
		return PresetApplyResult{}, describePresetError(id, err)
	}
	currentRaw, existed, err := readFileOrEmpty(b.Paths.NoctaliaState)
	if err != nil {
		return PresetApplyResult{}, Usagef("leyendo settings.toml: %v", err)
	}
	if !existed {
		return PresetApplyResult{}, Usagef("no existe el settings.toml de Noctalia: %s", b.Paths.NoctaliaState)
	}
	backupID, err := b.BackupFiles(b.Paths.NoctaliaState)
	if err != nil {
		return PresetApplyResult{}, err
	}

	data := []byte(string(presetRaw))
	overridesKept := false
	if keepOverrides {
		previous, _ := b.loadPresetState()
		if previous != nil {
			currentDoc, err := parseTOML(currentRaw)
			if err != nil {
				return PresetApplyResult{}, Conflictf("settings.toml actual no es TOML válido: %v", err)
			}
			currentFlat := map[string]any{}
			flatten("", currentDoc, currentFlat)
			changed := 0
			for key, value := range currentFlat {
				previousValue, ok := previous.Values[key]
				if ok && canonicalJSON(previousValue) == canonicalJSON(value) {
					continue
				}
				setPath(presetDoc, key, value)
				changed++
			}
			if changed > 0 {
				raw, err := toml.Marshal(presetDoc)
				if err != nil {
					return PresetApplyResult{}, Conflictf("serializando el preset con overrides: %v", err)
				}
				data = raw
				overridesKept = true
			}
		}
	}
	if err := writeAtomic(b.Paths.NoctaliaState, data); err != nil {
		return PresetApplyResult{}, Usagef("escribiendo settings.toml: %v", err)
	}
	if _, stderr, err := runBinary(b.NoctaliaBin, 30*time.Second, "msg", "config-reload"); err != nil {
		if restoreErr := b.restoreBackup(b.Paths.NoctaliaState, backupID, true); restoreErr != nil {
			return PresetApplyResult{}, Usagef("config-reload falló y no se pudo restaurar: %v", restoreErr)
		}
		message := strings.TrimSpace(stderr)
		if message == "" {
			message = err.Error()
		}
		return PresetApplyResult{}, Usagef("noctalia config-reload: %s", firstLine(message))
	}
	b.savePresetState(id, presetDoc)
	return PresetApplyResult{OK: true, ID: id, Backup: backupID, OverridesKept: overridesKept}, nil
}

// PresetSave guarda una copia saneada del state actual como preset de usuario.
func (b *Backend) PresetSave(name string) (PresetSaveResult, error) {
	currentRaw, existed, err := readFileOrEmpty(b.Paths.NoctaliaState)
	if err != nil {
		return PresetSaveResult{}, Usagef("leyendo settings.toml: %v", err)
	}
	if !existed {
		return PresetSaveResult{}, Usagef("no existe el settings.toml de Noctalia: %s", b.Paths.NoctaliaState)
	}
	doc, err := parseTOML(currentRaw)
	if err != nil {
		return PresetSaveResult{}, Conflictf("settings.toml no es TOML válido: %v", err)
	}
	raw, err := toml.Marshal(sanitizeDoc(doc))
	if err != nil {
		return PresetSaveResult{}, Usagef("serializando preset: %v", err)
	}
	id := slugify(name)
	if id == "" {
		return PresetSaveResult{}, Usagef("nombre de preset inválido: %q", name)
	}
	id = uniquePresetID(b.Paths.UserPresetsDir(), id)
	path := filepath.Join(b.Paths.UserPresetsDir(), id+".toml")
	if err := writeAtomic(path, raw); err != nil {
		return PresetSaveResult{}, Usagef("escribiendo preset: %v", err)
	}
	return PresetSaveResult{OK: true, ID: id, Path: path}, nil
}

// PresetDelete sólo borra presets de usuario. Un shipped es inmutable.
func (b *Backend) PresetDelete(id string) (PresetDeleteResult, error) {
	if id == "" || strings.ContainsAny(id, `/\`) || id == "." || id == ".." {
		return PresetDeleteResult{}, Usagef("id de preset inválido: %q", id)
	}
	userPath := filepath.Join(b.Paths.UserPresetsDir(), id+".toml")
	if fileExists(userPath) {
		if err := os.Remove(userPath); err != nil {
			return PresetDeleteResult{}, Usagef("borrando preset %s: %v", id, err)
		}
		return PresetDeleteResult{OK: true, ID: id}, nil
	}
	if fileExists(filepath.Join(b.Paths.ShippedPresets, id+".toml")) {
		return PresetDeleteResult{}, Conflictf("el preset %s es shipped: no se puede borrar", id)
	}
	return PresetDeleteResult{}, Usagef("no existe el preset %s", id)
}

func (b *Backend) presetStatePath() string {
	return filepath.Join(b.Paths.StateDir, "preset-state.json")
}

func (b *Backend) loadPresetState() (*presetState, error) {
	raw, err := os.ReadFile(b.presetStatePath())
	if err != nil {
		return nil, err
	}
	state := presetState{}
	if err := json.Unmarshal(raw, &state); err != nil {
		return nil, err
	}
	if state.Values == nil {
		state.Values = map[string]any{}
	}
	return &state, nil
}

// savePresetState guarda el snapshot del preset aplicado (sin overrides): es la
// base para detectar cambios propios en la próxima aplicación.
func (b *Backend) savePresetState(id string, doc map[string]any) {
	values := map[string]any{}
	flatten("", doc, values)
	raw, err := json.MarshalIndent(presetState{ID: id, Values: values}, "", "  ")
	if err != nil {
		return
	}
	if err := os.MkdirAll(b.Paths.StateDir, 0o755); err != nil {
		return
	}
	_ = os.WriteFile(b.presetStatePath(), raw, 0o644)
}

var nonSlug = regexp.MustCompile(`[^a-z0-9]+`)

// slugify deja [a-z0-9-]. Un nombre sin caracteres válidos no produce id.
func slugify(name string) string {
	slug := nonSlug.ReplaceAllString(strings.ToLower(strings.TrimSpace(name)), "-")
	return strings.Trim(slug, "-")
}

// uniquePresetID evita pisar una copia existente: dos "mi rice" terminan en
// mi-rice y mi-rice-2.
func uniquePresetID(dir, id string) string {
	candidate := id
	for suffix := 2; fileExists(filepath.Join(dir, candidate+".toml")); suffix++ {
		candidate = id + "-" + strconv.Itoa(suffix)
	}
	return candidate
}

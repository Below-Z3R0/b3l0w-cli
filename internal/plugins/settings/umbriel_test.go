package settings

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// newSnapshotBackend arma un backend con paths temporales y un schema cacheado
// que mezcla escalares, tablas/arrays y patterns: snapshot no toca binarios ni
// la config real.
func newSnapshotBackend(t *testing.T) (*Backend, string) {
	t.Helper()
	root := t.TempDir()
	umbrielDir := filepath.Join(root, "umbriel")
	state := filepath.Join(root, "state")
	if err := os.MkdirAll(filepath.Join(state, "schema-cache"), 0o755); err != nil {
		t.Fatal(err)
	}
	schema := `{"version":"1.0.0","revision":"rev-snap","options":[` +
		`{"path":"appearance.blur.enabled","type":"bool","default":true},` +
		`{"path":"appearance.blur.radius","type":"int","default":8},` +
		`{"path":"appearance.opacity","type":"float","default":0.8},` +
		`{"path":"appearance.theme","type":"enum","default":"dark"},` +
		`{"path":"colors.accent","type":"color","default":"#ffffff"},` +
		`{"path":"input.keyboard.layout","type":"string","default":"us"},` +
		`{"path":"input.repeat.rate","type":"int_or_string","default":25},` +
		`{"path":"general.note","type":"string"},` +
		`{"path":"window_rule","type":"array_of_tables"},` +
		`{"path":"output.<name>","type":"table"},` +
		`{"path":"output.<name>.position","type":"int_array"},` +
		`{"path":"keybinds.<name>","type":"string_or_table"},` +
		`{"path":"keybinds.<name>.action","type":"string"},` +
		`{"path":"global_shortcuts.<name>.<name>","type":"string"}]}`
	if err := os.WriteFile(filepath.Join(state, "schema-cache", "umbriel-rev-snap.json"), []byte(schema), 0o644); err != nil {
		t.Fatal(err)
	}
	backend := &Backend{
		Paths: Paths{
			StateDir:       state,
			UmbrielDir:     umbrielDir,
			NoctaliaState:  filepath.Join(root, "noctalia", "settings.toml"),
			ShippedPresets: filepath.Join(state, "presets"),
		},
		NoctaliaBin: filepath.Join(root, "bin", "noctalia"),
		UmbrielBin:  filepath.Join(root, "bin", "umbriel"),
	}
	return backend, umbrielDir
}

const snapshotRoot = `[appearance]
opacity = 0.9

[appearance.blur]
enabled = false

[include]
files = ["inc.toml"]

[include.optional]
files = ["opt.toml"]
`

const snapshotInclude = `[appearance.blur]
radius = 16

[appearance]
opacity = 0.5

[keybinds]
"Mod+Return" = "kitty"

[general]
vieja = 7
`

const snapshotOptional = `[input.keyboard]
layout = "es"

[appearance]
opacity = 1.0
`

func writeSnapshotFixture(t *testing.T, dir string) {
	t.Helper()
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	for name, content := range map[string]string{
		"config.toml": snapshotRoot,
		"inc.toml":    snapshotInclude,
		"opt.toml":    snapshotOptional,
	} {
		path := filepath.Join(dir, name)
		if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
			t.Fatal(err)
		}
	}
}

// TestSnapshotPrecedenciaDefaultYOrphan: el snapshot resuelve la precedencia
// real (último archivo gana), cae al default del schema, marca la clave
// huérfana y saltea tablas, arrays y patterns.
func TestSnapshotPrecedenciaDefaultYOrphan(t *testing.T) {
	backend, dir := newSnapshotBackend(t)
	writeSnapshotFixture(t, dir)

	before := map[string]string{}
	for _, name := range []string{"config.toml", "inc.toml", "opt.toml"} {
		raw, err := os.ReadFile(filepath.Join(dir, name))
		if err != nil {
			t.Fatal(err)
		}
		before[name] = string(raw)
	}

	result, err := backend.UmbrielSnapshot()
	if err != nil {
		t.Fatalf("UmbrielSnapshot: %v", err)
	}
	if result.Revision != "rev-snap" {
		t.Fatalf("revision = %q, quería rev-snap", result.Revision)
	}
	if result.Count != len(result.Values) {
		t.Fatalf("count = %d, len(values) = %d", result.Count, len(result.Values))
	}
	// 8 escalares del schema + 1 huérfana.
	if result.Count != 9 {
		t.Fatalf("count = %d, quería 9 (values: %v)", result.Count, result.Values)
	}

	cases := []struct {
		key    string
		value  any
		source string
	}{
		{"appearance.opacity", 1.0, "opt.toml"},           // optional gana
		{"appearance.blur.radius", int64(16), "inc.toml"}, // include pisa la raíz
		{"appearance.blur.enabled", false, "config.toml"}, // sólo en la raíz
		{"appearance.theme", "dark", "default"},           // no está en ningún TOML
		{"general.note", nil, "default"},                  // sin default: value null
	}
	for _, want := range cases {
		entry, ok := result.Values[want.key]
		if !ok {
			t.Fatalf("falta %s: %v", want.key, result.Values)
		}
		if entry.Value != want.value || entry.Source != want.source {
			t.Errorf("%s = %+v, quería value=%v source=%s", want.key, entry, want.value, want.source)
		}
		if entry.Orphan {
			t.Errorf("%s marcada huérfana y está en el schema", want.key)
		}
	}

	orphan, ok := result.Values["general.vieja"]
	if !ok {
		t.Fatalf("no reportó la clave huérfana: %v", result.Values)
	}
	if !orphan.Orphan || orphan.Type != "int" || orphan.Value != int64(7) || orphan.Source != "inc.toml" {
		t.Fatalf("huérfana = %+v, quería orphan int 7 desde inc.toml", orphan)
	}

	for _, skipped := range []string{
		"window_rule", "output.<name>", "output.<name>.position",
		"keybinds.<name>", "keybinds.<name>.action", "keybinds.Mod+Return",
		"global_shortcuts.<name>.<name>",
	} {
		if _, exists := result.Values[skipped]; exists {
			t.Errorf("%s no debería estar en el snapshot", skipped)
		}
	}

	raw, err := json.Marshal(result)
	if err != nil {
		t.Fatalf("el resultado no serializa: %v", err)
	}
	var decoded SnapshotResult
	if err := json.Unmarshal(raw, &decoded); err != nil {
		t.Fatalf("el resultado no decodifica como JSON: %v", err)
	}
	if decoded.Count != result.Count {
		t.Fatalf("round-trip count = %d, quería %d", decoded.Count, result.Count)
	}
	if !strings.Contains(string(raw), `"orphan":true`) {
		t.Fatalf("el JSON no marca la huérfana: %s", raw)
	}

	for name, content := range before {
		after, err := os.ReadFile(filepath.Join(dir, name))
		if err != nil {
			t.Fatal(err)
		}
		if string(after) != content {
			t.Fatalf("snapshot escribió %s:\n%s", name, after)
		}
	}
	sidecars, err := filepath.Glob(filepath.Join(dir, "*.bak-*"))
	if err != nil || len(sidecars) != 0 {
		t.Fatalf("snapshot dejó backups: %v (err=%v)", sidecars, err)
	}
}

// TestDomainFileForGlobalShortcuts cubre la raíz y las claves hijas: el panel
// guarda el mapa completo con `set global_shortcuts`, así que la raíz tiene
// que caer en keybinds.toml igual que `keybinds`.
func TestDomainFileForGlobalShortcuts(t *testing.T) {
	cases := []struct{ key, want string }{
		{"global_shortcuts", "keybinds.toml"},
		{"global_shortcuts.kitty", "keybinds.toml"},
		{"global_shortcuts.kitty.terminal", "keybinds.toml"},
		{"keybinds", "keybinds.toml"},
		{"keybinds.main.a", "keybinds.toml"},
		{"appearance.blur.enabled", "appearance.toml"},
	}
	for _, tc := range cases {
		if got := domainFileFor(tc.key); got != tc.want {
			t.Fatalf("domainFileFor(%q) = %q, quería %q", tc.key, got, tc.want)
		}
	}
}

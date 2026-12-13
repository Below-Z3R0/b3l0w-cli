package settings

import (
	"os"
	"path/filepath"
	"testing"
)

// newGetBackend arma un backend con paths temporales y un schema cacheado con
// una sola opción conocida: get no toca binarios ni la config real.
func newGetBackend(t *testing.T) (*Backend, string) {
	t.Helper()
	root := t.TempDir()
	umbrielDir := filepath.Join(root, "umbriel")
	state := filepath.Join(root, "state")
	if err := os.MkdirAll(filepath.Join(state, "schema-cache"), 0o755); err != nil {
		t.Fatal(err)
	}
	schema := `{"version":"1.0.0","revision":"rev-test","options":[` +
		`{"path":"general.foo","type":"string","default":"defecto"},` +
		`{"path":"keybinds.<name>","type":"string_or_table"},` +
		`{"path":"keybinds.<name>.action","type":"string"},` +
		`{"path":"output.<name>.position","type":"int_array"}]}`
	if err := os.WriteFile(filepath.Join(state, "schema-cache", "umbriel-rev-test.json"), []byte(schema), 0o644); err != nil {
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

func writeConfig(t *testing.T, dir, name, content string) {
	t.Helper()
	path := filepath.Join(dir, name)
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
}

// TestGetRaizSola: una clave de config.toml se lee con source=config.toml.
func TestGetRaizSola(t *testing.T) {
	backend, dir := newGetBackend(t)
	writeConfig(t, dir, "config.toml", "[general]\nfoo = \"hola\"\n")
	result, err := backend.UmbrielGet("general.foo")
	if err != nil {
		t.Fatalf("UmbrielGet: %v", err)
	}
	if result.Value != "hola" || result.Source != "config.toml" {
		t.Fatalf("resultado = %+v, quería hola desde config.toml", result)
	}
}

// TestGetIncludeSolo: la clave puede vivir sólo en un include de
// [include].files.
func TestGetIncludeSolo(t *testing.T) {
	backend, dir := newGetBackend(t)
	writeConfig(t, dir, "config.toml", "[include]\nfiles = [\"inc.toml\"]\n")
	writeConfig(t, dir, "inc.toml", "[general]\nfoo = \"incluido\"\n")
	result, err := backend.UmbrielGet("general.foo")
	if err != nil {
		t.Fatalf("UmbrielGet: %v", err)
	}
	if result.Value != "incluido" || result.Source != "inc.toml" {
		t.Fatalf("resultado = %+v, quería incluido desde inc.toml", result)
	}
}

// TestGetIncludePisaRaiz: el include se lee después del root y gana.
func TestGetIncludePisaRaiz(t *testing.T) {
	backend, dir := newGetBackend(t)
	writeConfig(t, dir, "config.toml", "[general]\nfoo = \"raiz\"\n\n[include]\nfiles = [\"inc.toml\"]\n")
	writeConfig(t, dir, "inc.toml", "[general]\nfoo = \"include\"\n")
	result, err := backend.UmbrielGet("general.foo")
	if err != nil {
		t.Fatalf("UmbrielGet: %v", err)
	}
	if result.Value != "include" || result.Source != "inc.toml" {
		t.Fatalf("resultado = %+v, quería include desde inc.toml", result)
	}
}

// TestGetOptionalPisaInclude: [include.optional] va último, así que gana.
func TestGetOptionalPisaInclude(t *testing.T) {
	backend, dir := newGetBackend(t)
	writeConfig(t, dir, "config.toml",
		"[include]\nfiles = [\"inc.toml\"]\n\n[include.optional]\nfiles = [\"opt.toml\"]\n")
	writeConfig(t, dir, "inc.toml", "[general]\nfoo = \"include\"\n")
	writeConfig(t, dir, "opt.toml", "[general]\nfoo = \"optional\"\n")
	result, err := backend.UmbrielGet("general.foo")
	if err != nil {
		t.Fatalf("UmbrielGet: %v", err)
	}
	if result.Value != "optional" || result.Source != "opt.toml" {
		t.Fatalf("resultado = %+v, quería optional desde opt.toml", result)
	}
}

// TestGetOptionalAusenteNoFalla: un include optional que no existe se saltea.
func TestGetOptionalAusenteNoFalla(t *testing.T) {
	backend, dir := newGetBackend(t)
	writeConfig(t, dir, "config.toml",
		"[general]\nfoo = \"raiz\"\n\n[include.optional]\nfiles = [\"no-existe.toml\"]\n")
	result, err := backend.UmbrielGet("general.foo")
	if err != nil {
		t.Fatalf("UmbrielGet: %v", err)
	}
	if result.Value != "raiz" || result.Source != "config.toml" {
		t.Fatalf("resultado = %+v", result)
	}
}

// TestGetClaveFueraDelSchema: una clave escrita que el schema no conoce
// devuelve su valor, no un error (las claves huérfanas se preservan).
func TestGetClaveFueraDelSchema(t *testing.T) {
	backend, dir := newGetBackend(t)
	writeConfig(t, dir, "config.toml", "[general]\nvieja = 7\n")
	result, err := backend.UmbrielGet("general.vieja")
	if err != nil {
		t.Fatalf("UmbrielGet: %v", err)
	}
	if result.Value != int64(7) || result.Source != "config.toml" {
		t.Fatalf("resultado = %+v, quería 7 desde config.toml", result)
	}
}

// TestGetExpandeEnvEnIncludes: un include con $VAR se resuelve.
func TestGetExpandeEnvEnIncludes(t *testing.T) {
	backend, dir := newGetBackend(t)
	writeConfig(t, dir, "config.toml", "[include]\nfiles = [\"$B3L0W_TEST_INCLUDE\"]\n")
	writeConfig(t, dir, "inc.toml", "[general]\nfoo = \"por env\"\n")
	t.Setenv("B3L0W_TEST_INCLUDE", "inc.toml")
	result, err := backend.UmbrielGet("general.foo")
	if err != nil {
		t.Fatalf("UmbrielGet: %v", err)
	}
	if result.Value != "por env" || result.Source != "inc.toml" {
		t.Fatalf("resultado = %+v", result)
	}
}

// TestSchemaOptionEligeLaMasEspecifica: con más de un pattern que matchea,
// gana el que tiene más segmentos literales.
func TestSchemaOptionEligeLaMasEspecifica(t *testing.T) {
	backend, _ := newGetBackend(t)
	cases := map[string]string{
		"keybinds.Mod+Return":        "keybinds.<name>",
		"keybinds.Mod+Return.action": "keybinds.<name>.action",
		"output.eDP-1.position":      "output.<name>.position",
	}
	for key, want := range cases {
		option, loaded, err := backend.schemaOption(key)
		if err != nil || !loaded || option == nil {
			t.Fatalf("schemaOption(%s) = %v, loaded=%v, err=%v", key, option, loaded, err)
		}
		if option.Path != want {
			t.Errorf("schemaOption(%s) = %s, quería %s", key, option.Path, want)
		}
	}
}

// TestGetClaveCitadaDeKeybind: la clave con `+` escrita entre comillas se
// encuentra igual.
func TestGetClaveCitadaDeKeybind(t *testing.T) {
	backend, dir := newGetBackend(t)
	writeConfig(t, dir, "config.toml", "[include]\nfiles = [\"keybinds.toml\"]\n")
	writeConfig(t, dir, "keybinds.toml", "[keybinds]\n\"Mod+Return\" = \"kitty\"\n")
	result, err := backend.UmbrielGet("keybinds.Mod+Return")
	if err != nil {
		t.Fatalf("UmbrielGet: %v", err)
	}
	if result.Value != "kitty" || result.Source != "keybinds.toml" {
		t.Fatalf("resultado = %+v", result)
	}
}

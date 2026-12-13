package settings

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// TestSanitizeDocQuitaMaquinaYSecretos cubre la lista obligatoria: wallpaper,
// calendar.account, plugin_settings, claves secret|token|key|password y valores
// con rutas /home.
func TestSanitizeDocQuitaMaquinaYSecretos(t *testing.T) {
	doc := map[string]any{
		"wallpaper":       map[string]any{"path": "/home/u/fondo.png"},
		"plugin_settings": map[string]any{"weather": map[string]any{"key": "abc"}},
		"calendar": map[string]any{
			"account":    map[string]any{"email": "u@example.com"},
			"week_start": int64(1),
		},
		"theme": map[string]any{
			"api_token": "s3cr3t",
			"accent":    "#ff00ff",
		},
		"server": map[string]any{"host": "localhost", "password": "p"},
		"path":   "/home/u/.config/noctalia",
		"nested": []any{
			map[string]any{"password": "p", "name": "ok"},
		},
		"bar": map[string]any{"position": "top"},
	}
	clean := sanitizeDoc(doc)

	for _, forbidden := range []string{"wallpaper", "plugin_settings"} {
		if _, ok := clean[forbidden]; ok {
			t.Fatalf("%s sobrevivió a la sanitización", forbidden)
		}
	}
	calendar, _ := clean["calendar"].(map[string]any)
	if _, ok := calendar["account"]; ok {
		t.Fatal("calendar.account sobrevivió")
	}
	if calendar["week_start"] != int64(1) {
		t.Fatalf("calendar.week_start = %v, quería 1", calendar["week_start"])
	}
	theme, _ := clean["theme"].(map[string]any)
	if _, ok := theme["api_token"]; ok {
		t.Fatal("theme.api_token sobrevivió")
	}
	if theme["accent"] != "#ff00ff" {
		t.Fatalf("theme.accent = %v", theme["accent"])
	}
	server, _ := clean["server"].(map[string]any)
	if _, ok := server["password"]; ok {
		t.Fatal("server.password sobrevivió")
	}
	if _, ok := clean["path"]; ok {
		t.Fatal("un valor con /home/... sobrevivió")
	}
	nested, _ := clean["nested"].([]any)
	if len(nested) != 1 {
		t.Fatalf("nested = %v", nested)
	}
	only, _ := nested[0].(map[string]any)
	if _, ok := only["password"]; ok {
		t.Fatal("password anidada sobrevivió")
	}
	if only["name"] != "ok" {
		t.Fatalf("nested[0] = %v", nested[0])
	}
	if bar, _ := clean["bar"].(map[string]any); bar["position"] != "top" {
		t.Fatalf("se comió una clave inocente: %v", clean["bar"])
	}
}

// TestSanitizeDocNoDejaRutasDelHome: ningún valor serializable contiene la ruta
// de la máquina.
func TestSanitizeDocNoDejaRutasDelHome(t *testing.T) {
	doc := map[string]any{
		"theme": map[string]any{"wallpaper_path": "/home/alguien/x.png"},
		"files": []string{"/home/alguien/a", "/usr/share/b"},
	}
	clean := sanitizeDoc(doc)
	if _, ok := clean["theme"]; ok {
		t.Fatal("una tabla que sólo tenía rutas del home sobrevivió")
	}
	files, _ := clean["files"].([]any)
	if len(files) != 1 || files[0] != "/usr/share/b" {
		t.Fatalf("files = %v", files)
	}
}

// TestSanitizeDocNoConfundeKeybindsConSecretos: los segmentos de secreto son
// explícitos; `keybinds` y `keyboard_layout` no se tocan.
func TestSanitizeDocNoConfundeKeybindsConSecretos(t *testing.T) {
	doc := map[string]any{
		"keybinds": map[string]any{"Mod+Return": "kitty"},
		"widget":   map[string]any{"keyboard_layout": "latam"},
		"auth":     map[string]any{"client_secret": "x", "api_key": "y"},
	}
	clean := sanitizeDoc(doc)
	keybinds, _ := clean["keybinds"].(map[string]any)
	if keybinds["Mod+Return"] != "kitty" {
		t.Fatalf("borró keybinds: %v", clean)
	}
	widget, _ := clean["widget"].(map[string]any)
	if widget["keyboard_layout"] != "latam" {
		t.Fatalf("borró keyboard_layout: %v", clean)
	}
	if _, ok := clean["auth"]; ok {
		t.Fatalf("dejó una tabla que sólo tenía secretos: %v", clean["auth"])
	}
}

func TestSlugify(t *testing.T) {
	cases := map[string]string{
		"Mi Rice":       "mi-rice",
		"  B3L0W  ":     "b3l0w",
		"macOS/Windows": "macos-windows",
		"___":           "",
	}
	for input, want := range cases {
		if got := slugify(input); got != want {
			t.Errorf("slugify(%q) = %q, quería %q", input, got, want)
		}
	}
}

// TestUniquePresetIDNoPisaUnaCopia: guardar dos veces "mi rice" crea mi-rice-2.
func TestUniquePresetIDNoPisaUnaCopia(t *testing.T) {
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "mi-rice.toml"), []byte(""), 0o644); err != nil {
		t.Fatal(err)
	}
	if got := uniquePresetID(dir, "mi-rice"); got != "mi-rice-2" {
		t.Fatalf("uniquePresetID = %q, quería mi-rice-2", got)
	}
	if got := uniquePresetID(dir, "otro"); got != "otro" {
		t.Fatalf("uniquePresetID = %q, quería otro", got)
	}
}

// TestPresetSaveNoEscribeSecretos corre el flujo real de save sobre un state
// temporal con todas las claves prohibidas.
func TestPresetSaveNoEscribeSecretos(t *testing.T) {
	home := t.TempDir()
	backend := &Backend{
		Paths: Paths{
			StateDir:       filepath.Join(home, "state"),
			UmbrielDir:     filepath.Join(home, "umbriel"),
			NoctaliaState:  filepath.Join(home, "noctalia", "settings.toml"),
			ShippedPresets: filepath.Join(home, "state", "presets"),
		},
		NoctaliaBin: "noctalia",
		UmbrielBin:  "umbriel",
		Now:         nil,
	}
	state := `[bar]
position = "top"

[wallpaper]
path = "/home/u/fondo.png"

[plugin_settings.weather]
key = "abc"

[calendar.account]
email = "u@example.com"

[theme]
api_token = "s3cr3t"
accent = "#ff00ff"
`
	if err := os.MkdirAll(filepath.Dir(backend.Paths.NoctaliaState), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(backend.Paths.NoctaliaState, []byte(state), 0o644); err != nil {
		t.Fatal(err)
	}
	saved, err := backend.PresetSave("Mi Rice")
	if err != nil {
		t.Fatalf("PresetSave: %v", err)
	}
	if saved.ID != "mi-rice" {
		t.Fatalf("id = %q, quería mi-rice", saved.ID)
	}
	raw, err := os.ReadFile(saved.Path)
	if err != nil {
		t.Fatalf("leyendo preset: %v", err)
	}
	content := string(raw)
	for _, forbidden := range []string{"plugin_settings", "calendar.account", "api_token", "s3cr3t", "/home", "wallpaper"} {
		if strings.Contains(content, forbidden) {
			t.Fatalf("el preset contiene %q:\n%s", forbidden, content)
		}
	}
	doc, err := parseTOML(content)
	if err != nil {
		t.Fatalf("el preset no parsea: %v", err)
	}
	bar, _ := doc["bar"].(map[string]any)
	if bar["position"] != "top" {
		t.Fatalf("perdió una clave inocente:\n%s", content)
	}
}

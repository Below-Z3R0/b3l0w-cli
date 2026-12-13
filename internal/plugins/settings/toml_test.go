package settings

import (
	"strings"
	"testing"
)

const fixture = `# cabecera
# segunda línea

[general]
focus_follows_mouse = true # inline
unknown_option = "a#b" # con #
docked = false

[appearance.blur]
enabled = false
strength = 0.5

[[window_rule]]
app_id = "kitty"
open_on_workspace = 1

[[window_rule]]
app_id = "firefox"
open_on_workspace = 2
`

// TestPatchScalarCambiaSoloLaLinea es la regla dura: un cambio escalar deja el
// archivo byte-idéntico salvo la línea editada (comentarios, orden y claves
// desconocidas intactos).
func TestPatchScalarCambiaSoloLaLinea(t *testing.T) {
	updated, err := patchScalar(fixture, "appearance.blur.enabled", true)
	if err != nil {
		t.Fatalf("patchScalar: %v", err)
	}
	want := strings.Replace(fixture, "enabled = false", "enabled = true", 1)
	if updated != want {
		t.Fatalf("el archivo cambió más que la línea editada:\n--- got ---\n%s\n--- want ---\n%s", updated, want)
	}
}

// TestPatchScalarConservaComentarioInline: el `# inline` de la línea editada
// sobrevive.
func TestPatchScalarConservaComentarioInline(t *testing.T) {
	updated, err := patchScalar(fixture, "general.focus_follows_mouse", false)
	if err != nil {
		t.Fatalf("patchScalar: %v", err)
	}
	if !strings.Contains(updated, "focus_follows_mouse = false # inline") {
		t.Fatalf("perdió el comentario inline:\n%s", updated)
	}
}

// TestPatchScalarEscapaStringConHash: un valor con `#` se escribe entre comillas
// y el comentario de la línea sigue siendo comentario.
func TestPatchScalarEscapaStringConHash(t *testing.T) {
	updated, err := patchScalar(fixture, "general.unknown_option", "x#y")
	if err != nil {
		t.Fatalf("patchScalar: %v", err)
	}
	if !strings.Contains(updated, `unknown_option = "x#y" # con #`) {
		t.Fatalf("no escapó el valor o rompió el comentario:\n%s", updated)
	}
}

// TestPatchScalarInsertaEnTablaExistente: una clave nueva va dentro de su tabla,
// sin duplicar el encabezado.
func TestPatchScalarInsertaEnTablaExistente(t *testing.T) {
	updated, err := patchScalar(fixture, "appearance.blur.radius", int64(10))
	if err != nil {
		t.Fatalf("patchScalar: %v", err)
	}
	if !strings.Contains(updated, "radius = 10") {
		t.Fatalf("no insertó la clave nueva:\n%s", updated)
	}
	if strings.Count(updated, "[appearance.blur]") != 1 {
		t.Fatalf("duplicó la tabla:\n%s", updated)
	}
	if !strings.Contains(updated, "# cabecera") {
		t.Fatal("perdió el comentario de cabecera")
	}
}

// TestPatchScalarCreaTabla: si el archivo sólo tiene comentarios (como los que
// crea init), la tabla se agrega al final.
func TestPatchScalarCreaTabla(t *testing.T) {
	updated, err := patchScalar("# b3l0w settings — appearance.toml\n", "colors.accent", "#ff00ff")
	if err != nil {
		t.Fatalf("patchScalar: %v", err)
	}
	if !strings.Contains(updated, "[colors]\n") || !strings.Contains(updated, `accent = "#ff00ff"`) {
		t.Fatalf("no creó la tabla:\n%s", updated)
	}
}

// TestPatchScalarClaveDeRaiz: una clave sin punto no se mete dentro de la
// primera tabla.
func TestPatchScalarClaveDeRaiz(t *testing.T) {
	updated, err := patchScalar(fixture, "cursor_theme", "Adwaita")
	if err != nil {
		t.Fatalf("patchScalar: %v", err)
	}
	themeAt := strings.Index(updated, "cursor_theme = \"Adwaita\"")
	generalAt := strings.Index(updated, "[general]")
	if themeAt < 0 || generalAt < 0 || themeAt > generalAt {
		t.Fatalf("la clave de raíz quedó después de [general]:\n%s", updated)
	}
}

// TestPatchBlockReemplazaArrayDeTablas: las reglas se serializan al bloque y no
// tocan el resto del archivo.
func TestPatchBlockReemplazaArrayDeTablas(t *testing.T) {
	rules := []any{map[string]any{"app_id": "alacritty", "open_on_workspace": int64(3)}}
	updated, err := patchBlock(fixture, "window_rule", rules)
	if err != nil {
		t.Fatalf("patchBlock: %v", err)
	}
	if !strings.Contains(updated, "alacritty") || !strings.Contains(updated, "open_on_workspace = 3") {
		t.Fatalf("no escribió la regla nueva:\n%s", updated)
	}
	if strings.Contains(updated, "kitty") || strings.Contains(updated, "firefox") {
		t.Fatalf("dejó las reglas viejas:\n%s", updated)
	}
	if strings.Count(updated, "[[window_rule]]") != 1 {
		t.Fatalf("bloque mal reemplazado:\n%s", updated)
	}
	if !strings.Contains(updated, "# cabecera") || !strings.Contains(updated, "unknown_option") {
		t.Fatalf("perdió contenido fuera del bloque:\n%s", updated)
	}
	if _, err := parseTOML(updated); err != nil {
		t.Fatalf("el resultado no parsea: %v\n%s", err, updated)
	}
}

// TestPatchBlockAnexaSiNoExiste.
func TestPatchBlockAnexaSiNoExiste(t *testing.T) {
	updated, err := patchBlock("[general]\ndocked = false\n", "scratchpad", []any{map[string]any{"command": "kitty"}})
	if err != nil {
		t.Fatalf("patchBlock: %v", err)
	}
	doc, err := parseTOML(updated)
	if err != nil {
		t.Fatalf("el resultado no parsea: %v\n%s", err, updated)
	}
	if _, ok := doc["scratchpad"]; !ok {
		t.Fatalf("no anexó el bloque:\n%s", updated)
	}
}

// TestAddIncludeFilesNoDuplicaNiReordena: init corre dos veces y el array queda
// igual, con lo que ya estaba primero.
func TestAddIncludeFilesNoDuplicaNiReordena(t *testing.T) {
	root := "[include]\nfiles = []\n\n[include.optional]\nfiles = [\"noctalia.toml\"]\n"
	want := []string{"noctalia.toml", "b3l0w/appearance.toml", "b3l0w/general.toml"}
	updated, added, skipped := addIncludeFiles(root, want)
	if len(skipped) != 1 || skipped[0] != "noctalia.toml" {
		t.Fatalf("skipped = %v, quería [noctalia.toml]", skipped)
	}
	if len(added) != 2 {
		t.Fatalf("added = %v, quería dos archivos nuevos", added)
	}
	if !strings.Contains(updated, `files = ["noctalia.toml", "b3l0w/appearance.toml", "b3l0w/general.toml"]`) {
		t.Fatalf("no preservó el orden:\n%s", updated)
	}
	again, addedAgain, _ := addIncludeFiles(updated, want)
	if len(addedAgain) != 0 || again != updated {
		t.Fatalf("la segunda corrida duplicó o cambió:\n%s", again)
	}
}

// TestAddIncludeFilesCreaLaSeccion: sin [include.optional] se agrega al final.
func TestAddIncludeFilesCreaLaSeccion(t *testing.T) {
	updated, added, _ := addIncludeFiles("[include]\nfiles = []\n", []string{"b3l0w/appearance.toml"})
	if len(added) != 1 {
		t.Fatalf("added = %v", added)
	}
	doc, err := parseTOML(updated)
	if err != nil {
		t.Fatalf("no parsea: %v\n%s", err, updated)
	}
	if _, ok := doc["include"]; !ok {
		t.Fatalf("rompió [include]:\n%s", updated)
	}
}

const quotedFixture = `[keybinds]
"Mod+Return" = "kitty"
"Mod+Q" = "close"

[output."eDP-1"]
scale = 1.0
`

// TestPatchScalarPreservaTokenCitado: editar un keybind existente conserva las
// comillas del token; sin esto el TOML quedaba inválido.
func TestPatchScalarPreservaTokenCitado(t *testing.T) {
	updated, err := patchScalar(quotedFixture, "keybinds.Mod+Return", "foot")
	if err != nil {
		t.Fatalf("patchScalar: %v", err)
	}
	if !strings.Contains(updated, `"Mod+Return" = "foot"`) {
		t.Fatalf("no preservó el token citado:\n%s", updated)
	}
	want := strings.Replace(quotedFixture, `"Mod+Return" = "kitty"`, `"Mod+Return" = "foot"`, 1)
	if updated != want {
		t.Fatalf("cambió más que la línea:\n--- got ---\n%s\n--- want ---\n%s", updated, want)
	}
	if _, err := parseTOML(updated); err != nil {
		t.Fatalf("resultado inválido: %v\n%s", err, updated)
	}
}

// TestPatchScalarCreaKeybindCitado: un keybind nuevo se inserta citado.
func TestPatchScalarCreaKeybindCitado(t *testing.T) {
	updated, err := patchScalar(quotedFixture, "keybinds.Super+Q", "alacritty")
	if err != nil {
		t.Fatalf("patchScalar: %v", err)
	}
	if !strings.Contains(updated, `"Super+Q" = "alacritty"`) {
		t.Fatalf("no citó la clave nueva:\n%s", updated)
	}
	if strings.Count(updated, "[keybinds]") != 1 {
		t.Fatalf("duplicó la tabla keybinds:\n%s", updated)
	}
	if _, err := parseTOML(updated); err != nil {
		t.Fatalf("resultado inválido: %v\n%s", err, updated)
	}
}

// TestPatchScalarEditaOutputCitado: el encabezado `[output."eDP-1"]` se
// reconoce por segmentos y no se reescribe.
func TestPatchScalarEditaOutputCitado(t *testing.T) {
	updated, err := patchScalar(quotedFixture, "output.eDP-1.scale", 1.5)
	if err != nil {
		t.Fatalf("patchScalar: %v", err)
	}
	if !strings.Contains(updated, `[output."eDP-1"]`) {
		t.Fatalf("reescribió el encabezado citado:\n%s", updated)
	}
	if !strings.Contains(updated, "scale = 1.5") {
		t.Fatalf("no cambió el valor:\n%s", updated)
	}
	if _, err := parseTOML(updated); err != nil {
		t.Fatalf("resultado inválido: %v\n%s", err, updated)
	}
}

// TestPatchBlockRutaAnidada: reemplazar el bloque de un output arma
// `[output."eDP-1"]`, no una tabla llamada `output.eDP-1`.
func TestPatchBlockRutaAnidada(t *testing.T) {
	value := map[string]any{"position": []any{int64(0), int64(0)}}
	updated, err := patchBlock(quotedFixture, "output.eDP-1", value)
	if err != nil {
		t.Fatalf("patchBlock: %v", err)
	}
	doc, err := parseTOML(updated)
	if err != nil {
		t.Fatalf("resultado inválido: %v\n%s", err, updated)
	}
	if _, ok := lookupPath(doc, "output.eDP-1.position"); !ok {
		t.Fatalf("no escribió la ruta anidada:\n%s", updated)
	}
	if !strings.Contains(updated, `"Mod+Return" = "kitty"`) {
		t.Fatalf("perdió el bloque de keybinds:\n%s", updated)
	}
}

// TestPatchTOMLValueArrayDeEnterosEsInline: un array de enteros es un valor de
// una línea, no una tabla `[output.eDP-1.position]`.
func TestPatchTOMLValueArrayDeEnterosEsInline(t *testing.T) {
	updated, err := patchTOMLValue(quotedFixture, "output.eDP-1.position", []any{int64(0), int64(0)})
	if err != nil {
		t.Fatalf("patchTOMLValue: %v", err)
	}
	if strings.Contains(updated, "[output.eDP-1.position]") {
		t.Fatalf("escribió el array como tabla:\n%s", updated)
	}
	if !strings.Contains(updated, "position = [0, 0]") {
		t.Fatalf("no escribió el array inline:\n%s", updated)
	}
	if _, err := parseTOML(updated); err != nil {
		t.Fatalf("resultado inválido: %v\n%s", err, updated)
	}
}

// TestPatchBlockConvierteStringEnTabla: un keybind inline que pasa a tabla no
// deja la línea vieja ni duplica `[keybinds]`.
func TestPatchBlockConvierteStringEnTabla(t *testing.T) {
	content := "[keybinds]\n\"Mod+T\" = \"spawn kitty\"\n\"Mod+Q\" = \"close\"\n"
	value := map[string]any{"action": "spawn yazi", "repeat": true}
	updated, err := patchBlock(content, "keybinds.Mod+T", value)
	if err != nil {
		t.Fatalf("patchBlock: %v", err)
	}
	doc, err := parseTOML(updated)
	if err != nil {
		t.Fatalf("resultado inválido: %v\n%s", err, updated)
	}
	if action, ok := lookupPath(doc, "keybinds.Mod+T.action"); !ok || action != "spawn yazi" {
		t.Fatalf("keybinds.Mod+T.action = %v (ok=%v)\n%s", action, ok, updated)
	}
	if strings.Contains(updated, `"Mod+T" = "spawn kitty"`) {
		t.Fatalf("dejó el valor inline viejo:\n%s", updated)
	}
	if strings.Count(updated, "[keybinds]") != 1 {
		t.Fatalf("duplicó [keybinds]:\n%s", updated)
	}
	if close, ok := lookupPath(doc, "keybinds.Mod+Q"); !ok || close != "close" {
		t.Fatalf("perdió el hermano Mod+Q:\n%s", updated)
	}
}

// TestPatchScalarConvierteTablaEnString: una tabla de keybind que pasa a valor
// inline borra su bloque; si no, TOML la redefine.
func TestPatchScalarConvierteTablaEnString(t *testing.T) {
	content := "[keybinds]\n\"Mod+Q\" = \"close\"\n\n[keybinds.\"Mod+T\"]\naction = \"spawn kitty\"\nrepeat = true\n"
	updated, err := patchScalar(content, "keybinds.Mod+T", "spawn yazi")
	if err != nil {
		t.Fatalf("patchScalar: %v", err)
	}
	doc, err := parseTOML(updated)
	if err != nil {
		t.Fatalf("resultado inválido: %v\n%s", err, updated)
	}
	if value, ok := lookupPath(doc, "keybinds.Mod+T"); !ok || value != "spawn yazi" {
		t.Fatalf("keybinds.Mod+T = %v (ok=%v)\n%s", value, ok, updated)
	}
	if _, ok := lookupPath(doc, "keybinds.Mod+T.action"); ok {
		t.Fatalf("quedó la subtabla vieja:\n%s", updated)
	}
	if strings.Count(updated, "[keybinds]") != 1 {
		t.Fatalf("duplicó [keybinds]:\n%s", updated)
	}
	if close, ok := lookupPath(doc, "keybinds.Mod+Q"); !ok || close != "close" {
		t.Fatalf("perdió el hermano Mod+Q:\n%s", updated)
	}
}

// TestPatchScalarTablaSinPadre: si el archivo sólo tenía la subtabla, se crea
// el padre con el valor inline.
func TestPatchScalarTablaSinPadre(t *testing.T) {
	content := "[keybinds.\"Mod+T\"]\naction = \"spawn kitty\"\n"
	updated, err := patchScalar(content, "keybinds.Mod+T", "spawn yazi")
	if err != nil {
		t.Fatalf("patchScalar: %v", err)
	}
	doc, err := parseTOML(updated)
	if err != nil {
		t.Fatalf("resultado inválido: %v\n%s", err, updated)
	}
	if value, ok := lookupPath(doc, "keybinds.Mod+T"); !ok || value != "spawn yazi" {
		t.Fatalf("keybinds.Mod+T = %v (ok=%v)\n%s", value, ok, updated)
	}
	if strings.Count(updated, "[keybinds]") != 1 {
		t.Fatalf("no creó un único [keybinds]:\n%s", updated)
	}
}

// TestPatchBlockKeybindNuevoSinPadre: el caso normal (archivo vacío) sigue
// escribiendo el bloque completo con su padre.
func TestPatchBlockKeybindNuevoSinPadre(t *testing.T) {
	updated, err := patchBlock("# vacío\n", "keybinds.Super+Q", map[string]any{"action": "spawn kitty"})
	if err != nil {
		t.Fatalf("patchBlock: %v", err)
	}
	doc, err := parseTOML(updated)
	if err != nil {
		t.Fatalf("resultado inválido: %v\n%s", err, updated)
	}
	if action, ok := lookupPath(doc, "keybinds.Super+Q.action"); !ok || action != "spawn kitty" {
		t.Fatalf("no escribió el keybind nuevo:\n%s", updated)
	}
	if strings.Count(updated, "[keybinds]") != 1 {
		t.Fatalf("no escribió un único [keybinds]:\n%s", updated)
	}
}

// TestPatchBlockOutputReemplazaSinDuplicar: reemplazar la tabla de un output
// deja intacto al hermano y el resultado parsea.
func TestPatchBlockOutputReemplazaSinDuplicar(t *testing.T) {
	content := "[output.\"eDP-1\"]\nscale = 1.0\n\n[output.\"HDMI-A-1\"]\nscale = 2.0\n"
	value := map[string]any{"scale": 1.5, "position": []any{int64(0), int64(0)}}
	updated, err := patchBlock(content, "output.eDP-1", value)
	if err != nil {
		t.Fatalf("patchBlock: %v", err)
	}
	doc, err := parseTOML(updated)
	if err != nil {
		t.Fatalf("resultado inválido: %v\n%s", err, updated)
	}
	if scale, ok := lookupPath(doc, "output.eDP-1.scale"); !ok || scale != 1.5 {
		t.Fatalf("output.eDP-1.scale = %v (ok=%v)\n%s", scale, ok, updated)
	}
	if scale, ok := lookupPath(doc, "output.HDMI-A-1.scale"); !ok || scale != 2.0 {
		t.Fatalf("perdió HDMI-A-1:\n%s", updated)
	}
}

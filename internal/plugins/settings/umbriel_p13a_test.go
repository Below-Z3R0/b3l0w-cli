package settings

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// p13Schema es el schema de mentira que usa el arnés: alcanza con las claves
// que se escriben en los tests (enum con valores, color y los dominios
// propios de H-09).
const p13Schema = `{"version":"1.0.0","revision":"rev-p13","options":[
{"path":"appearance.blur.enabled","type":"bool","default":true},
{"path":"appearance.tab_bar.overflow","type":"enum","values":["scroll","shrink"],"default":"scroll"},
{"path":"animation.border.effect","type":"string"},
{"path":"colors.accent_primary","type":"color","default":"#7aa3ffff"},
{"path":"input.cursor.size","type":"int","min":1,"max":64},
{"path":"hot_corners.top_left.enabled","type":"bool","default":false},
{"path":"workspaces.back_and_forth","type":"bool","default":false},
{"path":"events.lid_close","type":"string","default":""},
{"path":"screencast.disable_dynamic_confirmation","type":"bool","default":false}
]}`

// p13UmbrielScript es el binario falso: schema, validate y reload. Con
// P13_VALIDATE_FAIL la validación falla con diagnostics reales y exit 1; con
// P13_VALIDATE_INVALID responde `valid: false` pero sale con 0.
const p13UmbrielScript = `#!/bin/sh
case "$1 $2" in
  "config schema")
    cat "$P13_SCHEMA" ;;
  "config validate")
    if [ -n "$P13_VALIDATE_FAIL" ]; then
      printf '%s\n' '{"valid":false,"diagnostics":[{"severity":"error","message":"ignoring animation.border.duration_ms (expected integer)","file":"/tmp/x.toml","line":2,"column":15}]}'
      exit 1
    fi
    if [ -n "$P13_VALIDATE_INVALID" ]; then
      printf '%s\n' '{"valid":false,"diagnostics":[{"severity":"warning","message":"ignoring animation.windows_in.style \"inventado\" (expected \"popin\")","file":"/tmp/x.toml","line":2,"column":9}]}'
      exit 0
    fi
    printf '%s\n' '{"valid":true,"diagnostics":[]}' ;;
  "msg config-reload") exit 0 ;;
esac
exit 0
`

// newP13Backend arma un backend con la config de Umbriel y el binario falso
// en un directorio temporal. Devuelve el backend y la raíz de Umbriel.
func newP13Backend(t *testing.T) (*Backend, string) {
	t.Helper()
	root := t.TempDir()
	umbrielDir := filepath.Join(root, "umbriel")
	state := filepath.Join(root, "state")
	binDir := filepath.Join(root, "bin")
	for _, dir := range []string{umbrielDir, state, binDir} {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatal(err)
		}
	}
	schemaPath := filepath.Join(root, "schema.json")
	if err := os.WriteFile(schemaPath, []byte(p13Schema), 0o644); err != nil {
		t.Fatal(err)
	}
	t.Setenv("P13_SCHEMA", schemaPath)
	umbrielBin := filepath.Join(binDir, "umbriel")
	if err := os.WriteFile(umbrielBin, []byte(p13UmbrielScript), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("P13_VALIDATE_FAIL", "")
	backend := &Backend{
		Paths: Paths{
			StateDir:       state,
			UmbrielDir:     umbrielDir,
			NoctaliaState:  filepath.Join(root, "noctalia", "settings.toml"),
			ShippedPresets: filepath.Join(state, "presets"),
		},
		NoctaliaBin: filepath.Join(binDir, "noctalia"),
		UmbrielBin:  umbrielBin,
	}
	return backend, umbrielDir
}

// writeP13File escribe un archivo dentro de la raíz de Umbriel.
func writeP13File(t *testing.T, dir, name, content string) string {
	t.Helper()
	path := filepath.Join(dir, name)
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
	return path
}

// readP13File lee un archivo y falla si no está.
func readP13File(t *testing.T, path string) string {
	t.Helper()
	raw, err := os.ReadFile(path)
	if err != nil {
		t.Fatalf("leyendo %s: %v", path, err)
	}
	return string(raw)
}

// includeFiles devuelve la lista de [include.optional].files del config.
func includeFiles(t *testing.T, dir string) []string {
	t.Helper()
	raw, err := os.ReadFile(filepath.Join(dir, "config.toml"))
	if err != nil {
		t.Fatalf("leyendo config.toml: %v", err)
	}
	doc, err := parseTOML(string(raw))
	if err != nil {
		t.Fatalf("config.toml no parsea: %v\n%s", err, raw)
	}
	return includeList(doc, "include.optional.files")
}

// TestEnsureIncludeMueveElPluginAlFinal (H-01): el include del plugin tiene
// que quedar al final de la lista: en Umbriel el último include gana, y con
// noctalia.toml después de b3l0w/appearance.toml lo que escribe el panel
// queda shadowed.
func TestEnsureIncludeMueveElPluginAlFinal(t *testing.T) {
	backend, dir := newP13Backend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = [\"noctalia-shaders.toml\", \"b3l0w/appearance.toml\", \"b3l0w/input.toml\", \"noctalia.toml\"]\n")

	if _, err := backend.ensureInclude("b3l0w/appearance.toml"); err != nil {
		t.Fatalf("ensureInclude: %v", err)
	}
	files := includeFiles(t, dir)
	want := []string{"noctalia-shaders.toml", "noctalia.toml", "b3l0w/input.toml", "b3l0w/appearance.toml"}
	if len(files) != len(want) {
		t.Fatalf("files = %v, quería %v", files, want)
	}
	for index := range want {
		if files[index] != want[index] {
			t.Fatalf("files = %v, quería %v", files, want)
		}
	}
	if files[len(files)-1] != "b3l0w/appearance.toml" {
		t.Fatalf("el include del plugin no quedó al final: %v", files)
	}

	// Idempotente: la segunda llamada no cambia nada.
	before := readP13File(t, filepath.Join(dir, "config.toml"))
	if _, err := backend.ensureInclude("b3l0w/appearance.toml"); err != nil {
		t.Fatalf("segundo ensureInclude: %v", err)
	}
	if after := readP13File(t, filepath.Join(dir, "config.toml")); after != before {
		t.Fatalf("el segundo ensureInclude modificó config.toml:\n%s", after)
	}
}

// TestSetDeColorGanaAlIncludeDelPlugin (H-01, end-to-end): con el orden de
// includes real del usuario, el color escrito por el plugin gana: el archivo
// queda, el include queda al final y get/snapshot lo devuelven.
func TestSetDeColorGanaAlIncludeDelPlugin(t *testing.T) {
	backend, dir := newP13Backend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = [\"noctalia-shaders.toml\", \"b3l0w/appearance.toml\", \"b3l0w/input.toml\", \"noctalia.toml\"]\n")
	writeP13File(t, dir, "noctalia.toml", "[colors]\naccent_primary = \"#ebbcbaff\"\n")

	result, err := backend.UmbrielSet("colors.accent_primary", `"#00ff00ff"`, "")
	if err != nil {
		t.Fatalf("UmbrielSet: %v", err)
	}
	if !result.OK {
		t.Fatalf("resultado = %+v", result)
	}
	written := readP13File(t, filepath.Join(dir, "b3l0w", "appearance.toml"))
	if !strings.Contains(written, `accent_primary = "#00ff00ff"`) {
		t.Fatalf("no escribió el color:\n%s", written)
	}
	files := includeFiles(t, dir)
	if files[len(files)-1] != "b3l0w/appearance.toml" {
		t.Fatalf("el include del plugin no quedó al final: %v", files)
	}
	index := -1
	for position, name := range files {
		if name == "noctalia.toml" {
			index = position
		}
	}
	if index < 0 || index >= len(files)-1 {
		t.Fatalf("noctalia.toml sigue después del include del plugin: %v", files)
	}

	get, err := backend.UmbrielGet("colors.accent_primary")
	if err != nil {
		t.Fatalf("UmbrielGet: %v", err)
	}
	if get.Value != "#00ff00ff" {
		t.Fatalf("value = %v, quería #00ff00ff", get.Value)
	}
	if get.Source != "b3l0w/appearance.toml" {
		t.Fatalf("source = %v, quería b3l0w/appearance.toml", get.Source)
	}

	snapshot, err := backend.UmbrielSnapshot()
	if err != nil {
		t.Fatalf("UmbrielSnapshot: %v", err)
	}
	entry, ok := snapshot.Values["colors.accent_primary"]
	if !ok {
		t.Fatalf("el snapshot no tiene colors.accent_primary: %v", snapshot.Values)
	}
	if entry.Value != "#00ff00ff" || entry.Source != "b3l0w/appearance.toml" {
		t.Fatalf("snapshot = %+v", entry)
	}
}

// TestSetInvalidoNoDejaIncludeColgando (H-02): si la validación falla, el
// config.toml vuelve byte a byte como estaba, no queda el include apuntando a
// un archivo inexistente y el dominio no se borra.
func TestSetInvalidoNoDejaIncludeColgando(t *testing.T) {
	backend, dir := newP13Backend(t)
	rootConfig := "[include]\nfiles = []\n\n[include.optional]\nfiles = [\"noctalia.toml\"]\n"
	writeP13File(t, dir, "config.toml", rootConfig)
	writeP13File(t, dir, "noctalia.toml", "[colors]\naccent_primary = \"#ebbcbaff\"\n")
	t.Setenv("P13_VALIDATE_FAIL", "1")

	_, err := backend.UmbrielSet("colors.accent_primary", `"#00ff00ff"`, "")
	if err == nil {
		t.Fatal("el set inválido salió sin error")
	}
	if CodeOf(err) != ExitConflict {
		t.Fatalf("código = %d, quería %d (err=%v)", CodeOf(err), ExitConflict, err)
	}
	if got := readP13File(t, filepath.Join(dir, "config.toml")); got != rootConfig {
		t.Fatalf("config.toml cambió:\n%s", got)
	}
	if files := includeFiles(t, dir); len(files) != 1 || files[0] != "noctalia.toml" {
		t.Fatalf("quedó un include colgando: %v", files)
	}
	if _, err := os.Stat(filepath.Join(dir, "b3l0w", "appearance.toml")); !os.IsNotExist(err) {
		t.Fatalf("dejó el archivo de dominio: %v", err)
	}
	if _, err := os.Stat(filepath.Join(dir, "b3l0w")); !os.IsNotExist(err) {
		t.Fatalf("dejó el directorio b3l0w/: %v", err)
	}
}

// TestSetInvalidoConservaElArchivoDeDominio (H-02): con el archivo de dominio
// ya existente, un set inválido no pierde los ajustes que había.
func TestSetInvalidoConservaElArchivoDeDominio(t *testing.T) {
	backend, dir := newP13Backend(t)
	rootConfig := "[include]\nfiles = []\n\n[include.optional]\nfiles = [\"b3l0w/appearance.toml\", \"noctalia.toml\"]\n"
	writeP13File(t, dir, "config.toml", rootConfig)
	domain := "[colors]\naccent_primary = \"#111111ff\"\n"
	writeP13File(t, dir, "b3l0w/appearance.toml", domain)
	t.Setenv("P13_VALIDATE_FAIL", "1")

	_, err := backend.UmbrielSet("colors.accent_primary", `"#00ff00ff"`, "")
	if err == nil {
		t.Fatal("el set inválido salió sin error")
	}
	if got := readP13File(t, filepath.Join(dir, "b3l0w", "appearance.toml")); got != domain {
		t.Fatalf("el archivo de dominio cambió:\n%s", got)
	}
	if got := readP13File(t, filepath.Join(dir, "config.toml")); got != rootConfig {
		t.Fatalf("config.toml cambió:\n%s", got)
	}
}

// TestSetInvalidoRestauraElOrdenDeIncludes (H-02): el rollback deja el
// config.toml byte a byte como estaba, con el include del plugin en su
// posición original (no sólo sin la entrada nueva).
func TestSetInvalidoRestauraElOrdenDeIncludes(t *testing.T) {
	backend, dir := newP13Backend(t)
	rootConfig := "[include]\nfiles = []\n\n[include.optional]\nfiles = [\"noctalia-shaders.toml\", \"b3l0w/appearance.toml\", \"noctalia.toml\"]\n"
	writeP13File(t, dir, "config.toml", rootConfig)
	t.Setenv("P13_VALIDATE_FAIL", "1")

	if _, err := backend.UmbrielSet("colors.accent_primary", `"#00ff00ff"`, ""); err == nil {
		t.Fatal("el set inválido salió sin error")
	}
	if got := readP13File(t, filepath.Join(dir, "config.toml")); got != rootConfig {
		t.Fatalf("config.toml no volvió byte a byte:\n%q\nquedó:\n%q", rootConfig, got)
	}
}

// TestSetInvalidoPorValidFalseConExitCero (H-02/H-03): si el compositor
// responde `valid: false` pero sale con 0, el backend igual hace rollback y
// el error dice qué está mal.
func TestSetInvalidoPorValidFalseConExitCero(t *testing.T) {
	backend, dir := newP13Backend(t)
	rootConfig := "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n"
	writeP13File(t, dir, "config.toml", rootConfig)
	t.Setenv("P13_VALIDATE_INVALID", "1")

	_, err := backend.UmbrielSet("appearance.blur.enabled", "true", "")
	if err == nil {
		t.Fatal("el set con valid:false salió sin error")
	}
	if CodeOf(err) != ExitConflict {
		t.Fatalf("código = %d, quería %d", CodeOf(err), ExitConflict)
	}
	if !strings.Contains(err.Error(), "ignoring animation.windows_in.style") {
		t.Fatalf("el error no propagó el diagnóstico: %q", err.Error())
	}
	if got := readP13File(t, filepath.Join(dir, "config.toml")); got != rootConfig {
		t.Fatalf("config.toml cambió:\n%s", got)
	}
	if _, err := os.Stat(filepath.Join(dir, "b3l0w", "appearance.toml")); !os.IsNotExist(err) {
		t.Fatalf("dejó el archivo de dominio: %v", err)
	}
}

// TestElErrorDelSetDiceLaSeveridadYElArchivo (H-03): el mensaje trae la
// severidad y la ubicación del diagnóstico, no un "config inválida" genérico.
func TestElErrorDelSetDiceLaSeveridadYElArchivo(t *testing.T) {
	backend, dir := newP13Backend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n")
	t.Setenv("P13_VALIDATE_FAIL", "1")

	_, err := backend.UmbrielSet("appearance.blur.enabled", "true", "")
	if err == nil {
		t.Fatal("el set inválido salió sin error")
	}
	message := err.Error()
	if !strings.Contains(message, "error: ignoring animation.border.duration_ms (expected integer)") {
		t.Fatalf("el error no dice la severidad: %q", message)
	}
	if !strings.Contains(message, "/tmp/x.toml:2") {
		t.Fatalf("el error no dice dónde está el problema: %q", message)
	}
}

// TestSetDeDominioPropioDespuésDeOtroNoPierdeElOrden (H-01/H-09): cuando se
// escribe un dominio nuevo, el include del plugin queda al final y el que ya
// estaba no se pierde.
func TestSetDeDominioPropioDespuésDeOtroNoPierdeElOrden(t *testing.T) {
	backend, dir := newP13Backend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = [\"noctalia.toml\"]\n")
	writeP13File(t, dir, "noctalia.toml", "[colors]\naccent_primary = \"#ebbcbaff\"\n")

	if _, err := backend.UmbrielSet("colors.accent_primary", `"#00ff00ff"`, ""); err != nil {
		t.Fatalf("UmbrielSet: %v", err)
	}
	if _, err := backend.UmbrielSet("hot_corners.top_left.enabled", "true", ""); err != nil {
		t.Fatalf("UmbrielSet: %v", err)
	}
	files := includeFiles(t, dir)
	want := []string{"noctalia.toml", "b3l0w/appearance.toml", "b3l0w/hot_corners.toml"}
	if len(files) != len(want) {
		t.Fatalf("files = %v, quería %v", files, want)
	}
	for index := range want {
		if files[index] != want[index] {
			t.Fatalf("files = %v, quería %v", files, want)
		}
	}
	// El color sigue ganando: el include del plugin quedó después de noctalia.
	get, err := backend.UmbrielGet("colors.accent_primary")
	if err != nil {
		t.Fatalf("UmbrielGet: %v", err)
	}
	if get.Value != "#00ff00ff" || get.Source != "b3l0w/appearance.toml" {
		t.Fatalf("get = %+v", get)
	}
}

// TestEnumInvalidoSeRechazaSinEscribir (H-03): un enum fuera de la lista de
// valores del schema se rechaza con el detalle de las opciones, sin escribir
// el archivo ni tocar el include.
func TestEnumInvalidoSeRechazaSinEscribir(t *testing.T) {
	backend, dir := newP13Backend(t)
	rootConfig := "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n"
	writeP13File(t, dir, "config.toml", rootConfig)

	_, err := backend.UmbrielSet("appearance.tab_bar.overflow", `"inventado"`, "")
	if err == nil {
		t.Fatal("aceptó un enum inválido")
	}
	if CodeOf(err) != ExitConflict {
		t.Fatalf("código = %d, quería %d", CodeOf(err), ExitConflict)
	}
	message := err.Error()
	if !strings.Contains(message, "no es un valor de appearance.tab_bar.overflow") {
		t.Fatalf("el error no dice qué clave falló: %q", message)
	}
	if !strings.Contains(message, "scroll, shrink") {
		t.Fatalf("el error no lista las opciones: %q", message)
	}
	if got := readP13File(t, filepath.Join(dir, "config.toml")); got != rootConfig {
		t.Fatalf("tocó config.toml:\n%s", got)
	}
	if _, err := os.Stat(filepath.Join(dir, "b3l0w", "appearance.toml")); !os.IsNotExist(err) {
		t.Fatalf("escribió el archivo de dominio: %v", err)
	}

	// Un valor de la lista sí se acepta.
	result, err := backend.UmbrielSet("appearance.tab_bar.overflow", `"shrink"`, "")
	if err != nil {
		t.Fatalf("enum válido rechazado: %v", err)
	}
	if !result.OK {
		t.Fatalf("resultado = %+v", result)
	}
}

// TestEnumValidoSeAceptaYEnumOrArraySeValida (H-03): `enum_or_array` valida
// cada elemento contra la lista de valores del schema.
func TestEnumValidoSeAceptaYEnumOrArraySeValida(t *testing.T) {
	option := Option{Path: "layout.new_exits_fullscreen", Type: "enum_or_array", Values: []string{"tiled", "floating"}}
	if err := checkValue(option, []any{"tiled"}); err != nil {
		t.Fatalf("enum_or_array válido rechazado: %v", err)
	}
	err := checkValue(option, []any{"tiled", "inventado"})
	if err == nil {
		t.Fatal("aceptó un valor fuera de la lista")
	}
	if !strings.Contains(err.Error(), "opciones: tiled, floating") {
		t.Fatalf("el error no lista las opciones: %q", err.Error())
	}
}

// TestValidateFallaPropagaElDiagnostico (H-03): el error del set dice qué
// está mal, no "config inválida" genérico.
func TestValidateFallaPropagaElDiagnostico(t *testing.T) {
	backend, dir := newP13Backend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n")
	t.Setenv("P13_VALIDATE_FAIL", "1")

	_, err := backend.UmbrielSet("appearance.blur.enabled", "true", "")
	if err == nil {
		t.Fatal("el set con validate roto salió sin error")
	}
	message := err.Error()
	if !strings.Contains(message, "ignoring animation.border.duration_ms (expected integer)") {
		t.Fatalf("el error no propagó el diagnóstico: %q", message)
	}
}

// TestDominiosPropios (H-09): hot_corners, workspaces, events y screencast
// tienen su propio archivo en vez de caer en general.toml.
func TestDominiosPropios(t *testing.T) {
	cases := []struct{ key, want string }{
		{"hot_corners.top_left.enabled", "hot_corners.toml"},
		{"workspaces.back_and_forth", "workspaces.toml"},
		{"events.lid_close", "events.toml"},
		{"screencast.disable_dynamic_confirmation", "screencast.toml"},
	}
	for _, tc := range cases {
		if got := domainFileFor(tc.key); got != tc.want {
			t.Fatalf("domainFileFor(%q) = %q, quería %q", tc.key, got, tc.want)
		}
	}
	// Los dominios que ya existían no cambian.
	for _, tc := range []struct{ key, want string }{
		{"colors.accent_primary", "appearance.toml"},
		{"appearance.blur.enabled", "appearance.toml"},
		{"input.cursor.size", "input.toml"},
		{"layout.gap", "windows.toml"},
		{"general.xwayland", "general.toml"},
	} {
		if got := domainFileFor(tc.key); got != tc.want {
			t.Fatalf("domainFileFor(%q) = %q, quería %q", tc.key, got, tc.want)
		}
	}
}

// TestSetDeDominioPropioEscribeSuArchivo (H-09): el set de una clave de
// hot_corners escribe en b3l0w/hot_corners.toml y suma ese include.
func TestSetDeDominioPropioEscribeSuArchivo(t *testing.T) {
	backend, dir := newP13Backend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n")

	if _, err := backend.UmbrielSet("hot_corners.top_left.enabled", "true", ""); err != nil {
		t.Fatalf("UmbrielSet: %v", err)
	}
	written := readP13File(t, filepath.Join(dir, "b3l0w", "hot_corners.toml"))
	if !strings.Contains(written, "enabled = true") {
		t.Fatalf("no escribió en su propio archivo:\n%s", written)
	}
	if _, err := os.Stat(filepath.Join(dir, "b3l0w", "general.toml")); !os.IsNotExist(err) {
		t.Fatalf("escribió también en general.toml: %v", err)
	}
	files := includeFiles(t, dir)
	if len(files) != 1 || files[0] != "b3l0w/hot_corners.toml" {
		t.Fatalf("includes = %v, quería [b3l0w/hot_corners.toml]", files)
	}
}

// TestSnapshotTraeElArchivoPropio: el snapshot resuelve el valor desde el
// archivo de dominio propio.
func TestSnapshotTraeElArchivoPropio(t *testing.T) {
	backend, dir := newP13Backend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n")
	if _, err := backend.UmbrielSet("workspaces.back_and_forth", "true", ""); err != nil {
		t.Fatalf("UmbrielSet: %v", err)
	}
	snapshot, err := backend.UmbrielSnapshot()
	if err != nil {
		t.Fatalf("UmbrielSnapshot: %v", err)
	}
	entry, ok := snapshot.Values["workspaces.back_and_forth"]
	if !ok {
		t.Fatalf("el snapshot no tiene workspaces.back_and_forth: %v", snapshot.Values)
	}
	if entry.Value != true || entry.Source != "b3l0w/workspaces.toml" {
		t.Fatalf("snapshot = %+v", entry)
	}
}

// TestSetResultJSONNoCambia: el contrato de salida del set sigue siendo el
// mismo (ok, key, file, backup, reloaded).
func TestSetResultJSONNoCambia(t *testing.T) {
	backend, dir := newP13Backend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n")
	result, err := backend.UmbrielSet("appearance.blur.enabled", "true", "")
	if err != nil {
		t.Fatalf("UmbrielSet: %v", err)
	}
	raw, err := json.Marshal(result)
	if err != nil {
		t.Fatal(err)
	}
	decoded := map[string]any{}
	if err := json.Unmarshal(raw, &decoded); err != nil {
		t.Fatal(err)
	}
	for _, key := range []string{"ok", "key", "file", "reloaded"} {
		if _, ok := decoded[key]; !ok {
			t.Fatalf("falta %q en el JSON: %s", key, raw)
		}
	}
	if decoded["key"] != "appearance.blur.enabled" {
		t.Fatalf("key = %v", decoded["key"])
	}
}

package settings

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// p13bSchema es el schema de mentira de P13b: tiene los arrays simples que
// faltaban en el snapshot (H-04), una plantilla escalar, una plantilla de
// array, un pattern (`<name>`), los includes y una tabla, para comprobar qué
// entra y qué no.
const p13bSchema = `{"version":"1.0.0","revision":"rev-p13b","options":[
{"path":"appearance.blur.enabled","type":"bool","default":true},
{"path":"appearance.title_bar.buttons","type":"string_array","values":["minimize","maximize","close"],"default":["minimize","maximize","close"]},
{"path":"general.autostart","type":"string_array","default":[]},
{"path":"layout.extent_presets","type":"float_array","min":0.1,"max":4.0,"default":[0.3333333333333333,0.5,0.6666666666666666]},
{"path":"scratchpad[].layout.extent_presets","type":"float_array","min":0.1,"max":4.0},
{"path":"security_context_rule[].allow_globals","type":"string_array","default":[]},
{"path":"window_rule[].blur","type":"bool","default":true},
{"path":"input.device[].layout","type":"enum","values":["es","us"],"default":"es"},
{"path":"animation.beziers.<name>","type":"float_array","format":"bezier"},
{"path":"input.cursor.size","type":"int","min":1,"max":64},
{"path":"output.<name>.position","type":"int_array"},
{"path":"include.files","type":"string_array","default":[]},
{"path":"include.optional.files","type":"string_array","default":[]}
]}`

// newP13bBackend arma el backend de P13b sobre el arnés de P13a: mismo binario
// falso, schema con arrays.
func newP13bBackend(t *testing.T) (*Backend, string) {
	t.Helper()
	backend, dir := newP13Backend(t)
	schemaPath := filepath.Join(filepath.Dir(dir), "schema.json")
	if err := os.WriteFile(schemaPath, []byte(p13bSchema), 0o644); err != nil {
		t.Fatal(err)
	}
	return backend, dir
}

// TestSnapshotPublicaLosArraysSimples (H-04): `string_array` y `float_array`
// simples llegan al snapshot con su tipo y su valor como array.
func TestSnapshotPublicaLosArraysSimples(t *testing.T) {
	backend, dir := newP13bBackend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n")

	snapshot, err := backend.UmbrielSnapshot()
	if err != nil {
		t.Fatalf("UmbrielSnapshot: %v", err)
	}

	buttons, ok := snapshot.Values["appearance.title_bar.buttons"]
	if !ok {
		t.Fatalf("el snapshot no tiene appearance.title_bar.buttons: %v", snapshot.Values)
	}
	if buttons.Type != "string_array" {
		t.Fatalf("type = %q, quería string_array", buttons.Type)
	}
	items, ok := buttons.Value.([]any)
	if !ok || len(items) != 3 || items[0] != "minimize" {
		t.Fatalf("value = %#v, quería el array de defaults", buttons.Value)
	}
	if buttons.Source != "default" {
		t.Fatalf("source = %q, quería default", buttons.Source)
	}

	autostart, ok := snapshot.Values["general.autostart"]
	if !ok {
		t.Fatalf("el snapshot no tiene general.autostart: %v", snapshot.Values)
	}
	if autostart.Type != "string_array" {
		t.Fatalf("type = %q, quería string_array", autostart.Type)
	}
	if items, ok := autostart.Value.([]any); !ok || len(items) != 0 {
		t.Fatalf("value = %#v, quería el array vacío", autostart.Value)
	}

	presets, ok := snapshot.Values["layout.extent_presets"]
	if !ok {
		t.Fatalf("el snapshot no tiene layout.extent_presets: %v", snapshot.Values)
	}
	if presets.Type != "float_array" {
		t.Fatalf("type = %q, quería float_array", presets.Type)
	}
	if items, ok := presets.Value.([]any); !ok || len(items) != 3 {
		t.Fatalf("value = %#v, quería el array de floats", presets.Value)
	}
}

// TestSnapshotPublicaLasPlantillasEscalares (H-04): las plantillas de tipo
// escalar (`window_rule[].blur`, `input.device[].layout`) sí se publican: el
// panel las muestra en solo lectura bajo «Reglas y plantillas» (P11). Las
// plantillas de array no (no son una lista editable), los patterns (`<name>`)
// tampoco y `include.files` menos: son la mecánica del include.
func TestSnapshotPublicaLasPlantillasEscalares(t *testing.T) {
	backend, dir := newP13bBackend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n")

	snapshot, err := backend.UmbrielSnapshot()
	if err != nil {
		t.Fatalf("UmbrielSnapshot: %v", err)
	}

	blur, ok := snapshot.Values["window_rule[].blur"]
	if !ok {
		t.Fatalf("el snapshot no tiene window_rule[].blur: %v", snapshot.Values)
	}
	if blur.Type != "bool" {
		t.Fatalf("type = %q, quería bool", blur.Type)
	}
	if blur.Value != true {
		t.Fatalf("value = %#v, quería el default true", blur.Value)
	}
	if blur.Source != "default" {
		t.Fatalf("source = %q, quería default", blur.Source)
	}

	layout, ok := snapshot.Values["input.device[].layout"]
	if !ok {
		t.Fatalf("el snapshot no tiene input.device[].layout: %v", snapshot.Values)
	}
	if layout.Type != "enum" {
		t.Fatalf("type = %q, quería enum", layout.Type)
	}
	if layout.Value != "es" {
		t.Fatalf("value = %#v, quería el default es", layout.Value)
	}

	for _, skipped := range []string{
		"scratchpad[].layout.extent_presets",
		"security_context_rule[].allow_globals",
		"animation.beziers.<name>",
		"output.<name>.position",
		"include.files",
		"include.optional.files",
	} {
		if _, exists := snapshot.Values[skipped]; exists {
			t.Fatalf("%s no debería estar en el snapshot: %v", skipped, snapshot.Values)
		}
	}
}

// TestSnapshotCuentaLasClavesPublicadas (H-04): el snapshot publica el
// total esperable con el schema de mentira: 7 claves (2 escalares simples,
// 3 arrays simples y 2 plantillas escalares) y ninguna más.
func TestSnapshotCuentaLasClavesPublicadas(t *testing.T) {
	backend, dir := newP13bBackend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n")

	snapshot, err := backend.UmbrielSnapshot()
	if err != nil {
		t.Fatalf("UmbrielSnapshot: %v", err)
	}
	want := []string{
		"appearance.blur.enabled",
		"appearance.title_bar.buttons",
		"general.autostart",
		"input.cursor.size",
		"input.device[].layout",
		"layout.extent_presets",
		"window_rule[].blur",
	}
	if snapshot.Count != len(want) {
		t.Fatalf("count = %d, quería %d (values: %v)", snapshot.Count, len(want), snapshot.Values)
	}
	if len(snapshot.Values) != len(want) {
		t.Fatalf("len(values) = %d, quería %d: %v", len(snapshot.Values), len(want), snapshot.Values)
	}
	for _, key := range want {
		if _, exists := snapshot.Values[key]; !exists {
			t.Fatalf("el snapshot no tiene %s: %v", key, snapshot.Values)
		}
	}
}

// TestSnapshotElArrayVieneDelArchivo (H-04): si el array está escrito en un
// TOML, el snapshot trae el valor del archivo y su origen.
func TestSnapshotElArrayVieneDelArchivo(t *testing.T) {
	backend, dir := newP13bBackend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = [\"b3l0w/appearance.toml\"]\n")
	writeP13File(t, dir, "b3l0w/appearance.toml", "[appearance.title_bar]\nbuttons = [\"close\"]\n")

	snapshot, err := backend.UmbrielSnapshot()
	if err != nil {
		t.Fatalf("UmbrielSnapshot: %v", err)
	}
	entry, ok := snapshot.Values["appearance.title_bar.buttons"]
	if !ok {
		t.Fatalf("el snapshot no tiene appearance.title_bar.buttons: %v", snapshot.Values)
	}
	items, ok := entry.Value.([]any)
	if !ok || len(items) != 1 || items[0] != "close" {
		t.Fatalf("value = %#v, quería [close]", entry.Value)
	}
	if entry.Source != "b3l0w/appearance.toml" {
		t.Fatalf("source = %q, quería b3l0w/appearance.toml", entry.Source)
	}
}

// TestUnsetBorraLaClaveYVuelveAlDefault (H-05): tras el unset la clave no
// está más en el archivo del plugin y `get` vuelve a|source: default".
func TestUnsetBorraLaClaveYVuelveAlDefault(t *testing.T) {
	backend, dir := newP13bBackend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n")
	if _, err := backend.UmbrielSet("appearance.blur.enabled", "false", ""); err != nil {
		t.Fatalf("UmbrielSet: %v", err)
	}
	domain := filepath.Join(dir, "b3l0w", "appearance.toml")
	if !strings.Contains(readP13File(t, domain), "enabled = false") {
		t.Fatalf("el set no escribió la clave:\n%s", readP13File(t, domain))
	}
	// Otra clave en el mismo archivo: así el archivo no queda vacío y se
	// puede comprobar que el unset borra sólo la clave pedida.
	writeP13File(t, dir, "b3l0w/appearance.toml", "[appearance.blur]\nenabled = false\nradius = 3\n")

	result, err := backend.UmbrielUnset("appearance.blur.enabled")
	if err != nil {
		t.Fatalf("UmbrielUnset: %v", err)
	}
	if !result.OK || !result.Removed {
		t.Fatalf("resultado = %+v", result)
	}
	content := readP13File(t, domain)
	if !strings.Contains(content, "radius = 3") {
		t.Fatalf("el unset se llevó otras claves:\n%s", content)
	}
	if strings.Contains(content, "enabled = false") {
		t.Fatalf("la clave sigue escrita:\n%s", content)
	}

	get, err := backend.UmbrielGet("appearance.blur.enabled")
	if err != nil {
		t.Fatalf("UmbrielGet: %v", err)
	}
	if get.Source != "default" {
		t.Fatalf("source = %q, quería default", get.Source)
	}
	if get.Value != true {
		t.Fatalf("value = %v, quería el default true", get.Value)
	}
}

// TestUnsetEsIdempotenteSiLaClaveNoEsta (H-05): si la clave no está en ningún
// archivo del plugin no hace nada y sale con 0.
func TestUnsetEsIdempotenteSiLaClaveNoEsta(t *testing.T) {
	backend, dir := newP13bBackend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n")

	result, err := backend.UmbrielUnset("appearance.blur.enabled")
	if err != nil {
		t.Fatalf("UmbrielUnset: %v", err)
	}
	if !result.OK {
		t.Fatalf("ok = false: %+v", result)
	}
	if result.Removed {
		t.Fatalf("removed = true para una clave que no estaba: %+v", result)
	}
}

// TestUnsetDeUnaPlantillaFallaConDos (H-05): una plantilla del schema no es
// una clave: no se puede borrar.
func TestUnsetDeUnaPlantillaFallaConDos(t *testing.T) {
	backend, dir := newP13bBackend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n")

	_, err := backend.UmbrielUnset("scratchpad[].layout.extent_presets")
	if err == nil {
		t.Fatal("el unset de una plantilla salió sin error")
	}
	if CodeOf(err) != ExitConflict {
		t.Fatalf("código = %d, quería %d", CodeOf(err), ExitConflict)
	}
	if !strings.Contains(err.Error(), "plantilla") {
		t.Fatalf("el error no dice que es una plantilla: %q", err.Error())
	}
}

// TestUnsetBorraElArchivoYElIncludeCuandoQuedaVacio (H-05): si el archivo se
// queda sin claves, se borra y su include sale de config.toml.
func TestUnsetBorraElArchivoYElIncludeCuandoQuedaVacio(t *testing.T) {
	backend, dir := newP13bBackend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = [\"b3l0w/appearance.toml\", \"noctalia.toml\"]\n")
	if _, err := backend.UmbrielSet("appearance.blur.enabled", "false", ""); err != nil {
		t.Fatalf("UmbrielSet: %v", err)
	}
	domain := filepath.Join(dir, "b3l0w", "appearance.toml")

	result, err := backend.UmbrielUnset("appearance.blur.enabled")
	if err != nil {
		t.Fatalf("UmbrielUnset: %v", err)
	}
	if !result.Removed {
		t.Fatalf("removed = false: %+v", result)
	}
	if _, err := os.Stat(domain); !os.IsNotExist(err) {
		t.Fatalf("el archivo de dominio sigue ahí: %v", err)
	}
	files := includeFiles(t, dir)
	for _, name := range files {
		if name == "b3l0w/appearance.toml" {
			t.Fatalf("quedó el include del archivo borrado: %v", files)
		}
	}
	if len(files) != 1 || files[0] != "noctalia.toml" {
		t.Fatalf("files = %v, quería [noctalia.toml]", files)
	}
}

// TestUnsetConservaComentariosYClavesDesconocidas (H-05): el unset borra la
// clave y nada más.
func TestUnsetConservaComentariosYClavesDesconocidas(t *testing.T) {
	backend, dir := newP13bBackend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = [\"b3l0w/appearance.toml\"]\n")
	writeP13File(t, dir, "b3l0w/appearance.toml",
		"# comentario del usuario\n[appearance.blur]\nenabled = false\nradio = 3\n\n[desconocida]\nllave = \"v\"\n")

	if _, err := backend.UmbrielUnset("appearance.blur.enabled"); err != nil {
		t.Fatalf("UmbrielUnset: %v", err)
	}
	content := readP13File(t, filepath.Join(dir, "b3l0w", "appearance.toml"))
	for _, want := range []string{"# comentario del usuario", "radio = 3", "[desconocida]", "llave = \"v\""} {
		if !strings.Contains(content, want) {
			t.Fatalf("el unset se llevó %q:\n%s", want, content)
		}
	}
	if strings.Contains(content, "enabled = false") {
		t.Fatalf("la clave sigue escrita:\n%s", content)
	}
}

// TestUnsetConOtroIncludeDevuelveElSourceDeEseInclude (H-05): si la clave
// también está en noctalia.toml, el get vuelve a ese archivo.
func TestUnsetConOtroIncludeDevuelveElSourceDeEseInclude(t *testing.T) {
	backend, dir := newP13bBackend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = [\"b3l0w/appearance.toml\", \"noctalia.toml\"]\n")
	writeP13File(t, dir, "noctalia.toml", "[appearance.blur]\nenabled = false\n")
	writeP13File(t, dir, "b3l0w/appearance.toml", "[appearance.blur]\nenabled = false\n")

	if _, err := backend.UmbrielUnset("appearance.blur.enabled"); err != nil {
		t.Fatalf("UmbrielUnset: %v", err)
	}
	get, err := backend.UmbrielGet("appearance.blur.enabled")
	if err != nil {
		t.Fatalf("UmbrielGet: %v", err)
	}
	if get.Source != "noctalia.toml" {
		t.Fatalf("source = %q, quería noctalia.toml", get.Source)
	}
}

// TestUnsetInvalidoRestauraElArchivoYElInclude (H-05): si la validación falla
// después de borrar, el archivo y el include vuelven a como estaban.
func TestUnsetInvalidoRestauraElArchivoYElInclude(t *testing.T) {
	backend, dir := newP13bBackend(t)
	rootConfig := "[include]\nfiles = []\n\n[include.optional]\nfiles = [\"b3l0w/appearance.toml\"]\n"
	writeP13File(t, dir, "config.toml", rootConfig)
	domain := "[appearance.blur]\nenabled = false\n"
	writeP13File(t, dir, "b3l0w/appearance.toml", domain)
	t.Setenv("P13_VALIDATE_FAIL", "1")

	_, err := backend.UmbrielUnset("appearance.blur.enabled")
	if err == nil {
		t.Fatal("el unset inválido salió sin error")
	}
	if CodeOf(err) != ExitConflict {
		t.Fatalf("código = %d, quería %d", CodeOf(err), ExitConflict)
	}
	if got := readP13File(t, filepath.Join(dir, "b3l0w", "appearance.toml")); got != domain {
		t.Fatalf("el archivo de dominio no volvió:\n%s", got)
	}
	if got := readP13File(t, filepath.Join(dir, "config.toml")); got != rootConfig {
		t.Fatalf("config.toml no volvió:\n%s", got)
	}
}

// TestSetDeStringArrayValidaLosValoresPermitidos (H-04): un string_array con
// `values` en el schema sólo acepta esos valores: el backend no deja pasar un
// botón inventado.
func TestSetDeStringArrayValidaLosValoresPermitidos(t *testing.T) {
	backend, dir := newP13bBackend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n")

	if _, err := backend.UmbrielSet("appearance.title_bar.buttons", `["close","minimize"]`, ""); err != nil {
		t.Fatalf("array válido rechazado: %v", err)
	}
	_, err := backend.UmbrielSet("appearance.title_bar.buttons", `["inventado"]`, "")
	if err == nil {
		t.Fatal("aceptó un botón fuera de la lista")
	}
	if CodeOf(err) != ExitConflict {
		t.Fatalf("código = %d, quería %d", CodeOf(err), ExitConflict)
	}
	if !strings.Contains(err.Error(), "minimize, maximize, close") {
		t.Fatalf("el error no lista las opciones: %q", err.Error())
	}
}

// TestSetDeFloatArrayRespetaElRango (H-04): un float_array valida el rango del
// schema como cualquier número.
func TestSetDeFloatArrayRespetaElRango(t *testing.T) {
	backend, dir := newP13bBackend(t)
	writeP13File(t, dir, "config.toml", "[include]\nfiles = []\n\n[include.optional]\nfiles = []\n")

	if _, err := backend.UmbrielSet("layout.extent_presets", "[0.4,0.5]", ""); err != nil {
		t.Fatalf("array válido rechazado: %v", err)
	}
	if _, err := backend.UmbrielSet("layout.extent_presets", "[0.01]", ""); err == nil {
		t.Fatal("aceptó un valor fuera del rango")
	}
}

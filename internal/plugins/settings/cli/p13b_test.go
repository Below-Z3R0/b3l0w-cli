package settingscli

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// p13bUmbrielScript es el binario falso de P13b: el schema trae los arrays
// simples (H-04) y el validate falla cuando P13B_VALIDATE_FAIL está seteado.
const p13bUmbrielScript = `#!/bin/sh
echo "umbriel $*" >> "$FAKE_LOG"
case "$1 $2" in
  "config schema")
    printf '%s\n' '{"version":"1.0.0","revision":"rev-p13b","options":[{"path":"appearance.blur.enabled","type":"bool","default":true},{"path":"appearance.title_bar.buttons","type":"string_array","values":["minimize","maximize","close"],"default":["minimize","maximize","close"]},{"path":"layout.extent_presets","type":"float_array","min":0.1,"max":4.0,"default":[0.3333333333333333,0.5,0.6666666666666666]},{"path":"scratchpad[].layout.extent_presets","type":"float_array"},{"path":"window_rule[].blur","type":"bool","default":true}]}' ;;
  "config validate")
    if [ -n "$P13B_VALIDATE_FAIL" ]; then
      printf '%s\n' '{"valid":false,"diagnostics":[{"severity":"error","message":"algo roto","file":"/tmp/x.toml","line":2}]}'
      exit 1
    fi
    printf '%s\n' '{"valid":true,"diagnostics":[]}' ;;
  "msg config-reload") exit 0 ;;
esac
exit 0
`

// newP13bSandbox arma el sandbox del CLI con el umbriel de P13b.
func newP13bSandbox(t *testing.T) *sandbox {
	t.Helper()
	sandbox := newSandbox(t)
	sandbox.writeExecutable(filepath.Join(sandbox.Root, "bin", "umbriel"), p13bUmbrielScript)
	return sandbox
}

// TestUmbrielUnsetPorCLI: set → unset → el archivo queda sin la clave y el
// `get` vuelve a|source: default" (H-05).
func TestUmbrielUnsetPorCLI(t *testing.T) {
	sandbox := newP13bSandbox(t)
	if code, _, stderr := sandbox.run("umbriel", "init"); code != 0 {
		t.Fatalf("init: código = %d (stderr: %s)", code, stderr)
	}
	if code, _, stderr := sandbox.run("umbriel", "set", "appearance.blur.enabled", "false"); code != 0 {
		t.Fatalf("set: código = %d (stderr: %s)", code, stderr)
	}
	// Otra clave en el mismo archivo: así el archivo no queda vacío y se ve
	// que el unset borra sólo lo pedido.
	if code, _, stderr := sandbox.run("umbriel", "set", "appearance.title_bar.buttons", `["close"]`); code != 0 {
		t.Fatalf("set de la segunda clave: código = %d (stderr: %s)", code, stderr)
	}
	appearance := filepath.Join(sandbox.Umbriel, "b3l0w", "appearance.toml")
	if !strings.Contains(sandbox.readFile(appearance), "enabled = false") {
		t.Fatalf("el set no escribió:\n%s", sandbox.readFile(appearance))
	}

	code, payload, stderr := sandbox.run("umbriel", "unset", "appearance.blur.enabled")
	if code != 0 {
		t.Fatalf("unset: código = %d (stderr: %s)", code, stderr)
	}
	if payload["ok"] != true || payload["removed"] != true {
		t.Fatalf("payload = %v", payload)
	}
	if payload["key"] != "appearance.blur.enabled" {
		t.Fatalf("key = %v", payload["key"])
	}
	if strings.Contains(sandbox.readFile(appearance), "enabled = false") {
		t.Fatalf("la clave sigue escrita:\n%s", sandbox.readFile(appearance))
	}
	if !strings.Contains(sandbox.readFile(appearance), "buttons") {
		t.Fatalf("el unset se llevó otras claves:\n%s", sandbox.readFile(appearance))
	}

	code, payload, stderr = sandbox.run("umbriel", "get", "appearance.blur.enabled")
	if code != 0 {
		t.Fatalf("get: código = %d (stderr: %s)", code, stderr)
	}
	if payload["source"] != "default" {
		t.Fatalf("source = %v, quería default", payload["source"])
	}
}

// TestUmbrielUnsetIdempotentePorCLI: si la clave no está, sale con 0 y
// removed:false (H-05).
func TestUmbrielUnsetIdempotentePorCLI(t *testing.T) {
	sandbox := newP13bSandbox(t)
	code, payload, stderr := sandbox.run("umbriel", "unset", "appearance.blur.enabled")
	if code != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", code, stderr)
	}
	if payload["ok"] != true || payload["removed"] != false {
		t.Fatalf("payload = %v", payload)
	}
}

// TestUmbrielUnsetDePlantillaSaleConDos: una plantilla del schema no se puede
// borrar: exit 2 (H-05).
func TestUmbrielUnsetDePlantillaSaleConDos(t *testing.T) {
	sandbox := newP13bSandbox(t)
	code, payload, stderr := sandbox.run("umbriel", "unset", "scratchpad[].layout.extent_presets")
	if code != 2 {
		t.Fatalf("código = %d, quería 2 (stderr: %s)", code, stderr)
	}
	if payload["ok"] != false {
		t.Fatalf("payload = %v", payload)
	}
	if !strings.Contains(stderr, "plantilla") {
		t.Fatalf("stderr = %q, quería mencionar la plantilla", stderr)
	}
}

// TestUmbrielUnsetSinArgumentoSaleConUno: el uso incorrecto es exit 1.
func TestUmbrielUnsetSinArgumentoSaleConUno(t *testing.T) {
	sandbox := newP13bSandbox(t)
	if code, _, _ := sandbox.run("umbriel", "unset"); code != 1 {
		t.Fatalf("código = %d, quería 1", code)
	}
	if code, _, _ := sandbox.run("umbriel", "unset", "a", "b"); code != 1 {
		t.Fatalf("código = %d, quería 1", code)
	}
}

// TestUmbrielUnsetInvalidoRestauraElArchivo: si la validación falla, el
// archivo vuelve a como estaba y el comando sale con 2 (H-05).
func TestUmbrielUnsetInvalidoRestauraElArchivo(t *testing.T) {
	sandbox := newP13bSandbox(t)
	if code, _, stderr := sandbox.run("umbriel", "init"); code != 0 {
		t.Fatalf("init: código = %d (stderr: %s)", code, stderr)
	}
	if code, _, stderr := sandbox.run("umbriel", "set", "appearance.blur.enabled", "false"); code != 0 {
		t.Fatalf("set: código = %d (stderr: %s)", code, stderr)
	}
	appearance := filepath.Join(sandbox.Umbriel, "b3l0w", "appearance.toml")
	before := sandbox.readFile(appearance)
	t.Setenv("P13B_VALIDATE_FAIL", "1")

	code, _, stderr := sandbox.run("umbriel", "unset", "appearance.blur.enabled")
	if code != 2 {
		t.Fatalf("código = %d, quería 2 (stderr: %s)", code, stderr)
	}
	if sandbox.readFile(appearance) != before {
		t.Fatalf("el archivo no volvió:\n%s", sandbox.readFile(appearance))
	}
}

// TestUmbrielSnapshotConArraysPorCLI: el snapshot trae los arrays simples con
// su tipo y su valor (H-04), y las plantillas escalares en solo lectura: el
// panel las muestra bajo «Reglas y plantillas» (P11). Las plantillas de array
// no entran.
func TestUmbrielSnapshotConArraysPorCLI(t *testing.T) {
	sandbox := newP13bSandbox(t)
	code, payload, stderr := sandbox.run("umbriel", "snapshot")
	if code != 0 {
		t.Fatalf("código = %d (stderr: %s)", code, stderr)
	}
	values, _ := payload["values"].(map[string]any)
	buttons, ok := values["appearance.title_bar.buttons"].(map[string]any)
	if !ok {
		t.Fatalf("el snapshot no tiene appearance.title_bar.buttons: %v", values)
	}
	if buttons["type"] != "string_array" {
		t.Fatalf("type = %v, quería string_array", buttons["type"])
	}
	items, _ := buttons["value"].([]any)
	if len(items) != 3 || items[0] != "minimize" {
		t.Fatalf("value = %v, quería los tres botones", buttons["value"])
	}
	presets, ok := values["layout.extent_presets"].(map[string]any)
	if !ok {
		t.Fatalf("el snapshot no tiene layout.extent_presets: %v", values)
	}
	if presets["type"] != "float_array" {
		t.Fatalf("type = %v, quería float_array", presets["type"])
	}
	if _, exists := values["scratchpad[].layout.extent_presets"]; exists {
		t.Fatalf("la plantilla de array no debería estar en el snapshot: %v", values)
	}
	template, ok := values["window_rule[].blur"].(map[string]any)
	if !ok {
		t.Fatalf("el snapshot no tiene window_rule[].blur: %v", values)
	}
	if template["type"] != "bool" || template["value"] != true || template["source"] != "default" {
		t.Fatalf("la plantilla escalar salió mal: %v", template)
	}
}

// TestNoctaliaSetPersisteEnElStatePorCLI: con un noctalia que acepta y no
// escribe, el backend deja el valor en el settings.toml (H-06).
func TestNoctaliaSetPersisteEnElStatePorCLI(t *testing.T) {
	sandbox := newSandbox(t)
	sandbox.writeFile(sandbox.NoctaliaState, noctaliaState)

	code, payload, stderr := sandbox.run("noctalia", "set", "bar.position", `"bottom"`)
	if code != 0 {
		t.Fatalf("código = %d (stderr: %s)", code, stderr)
	}
	if payload["ok"] != true || payload["persisted"] != true {
		t.Fatalf("payload = %v", payload)
	}
	if payload["reloaded"] != true {
		t.Fatalf("reloaded = %v, quería true", payload["reloaded"])
	}
	if backup, _ := payload["backup"].(string); backup == "" {
		t.Fatalf("no creó backup: %v", payload)
	}
	content := sandbox.readFile(sandbox.NoctaliaState)
	if !strings.Contains(content, `position = "bottom"`) {
		t.Fatalf("el settings.toml no tiene el valor:\n%s", content)
	}
	if !strings.Contains(content, "api_token") {
		t.Fatalf("el set se llevó otras claves:\n%s", content)
	}
	// El IPC también se llama: el runtime se actualiza.
	log := sandbox.readFile(sandbox.Log)
	if !strings.Contains(log, "noctalia msg config-set bar.position bottom") {
		t.Fatalf("no llamó al IPC:\n%s", log)
	}
	// El backup está en disco.
	backups, err := os.ReadDir(filepath.Join(sandbox.State, "backups"))
	if err != nil || len(backups) == 0 {
		t.Fatalf("no creó el directorio de backups (err=%v)", err)
	}
}

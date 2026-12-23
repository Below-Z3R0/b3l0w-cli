package settingscli

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins/settings"
	toml "github.com/pelletier/go-toml/v2"
)

const umbrielScript = `#!/bin/sh
echo "umbriel $*" >> "$FAKE_LOG"
case "$1" in
  config)
    case "$2" in
      schema) printf '%s\n' '{"version":"1.0.0","revision":"rev-test","options":[{"path":"appearance.blur.enabled","type":"bool","default":true},{"path":"animation.border.duration_ms","type":"int","min":1,"max":10000},{"path":"input.keyboard.layout","type":"string"},{"path":"window_rule","type":"array"},{"path":"keybinds.<name>","type":"string_or_table"},{"path":"keybinds.<name>.action","type":"string"},{"path":"output.<name>","type":"table"},{"path":"output.<name>.position","type":"int_array"},{"path":"global_shortcuts.<name>.<name>","type":"string"}]}' ;;
      validate)
        if [ -n "$FAKE_VALIDATE_FAIL" ]; then
          printf '%s\n' '{"ok":false,"diagnostics":["line 3: bad"]}'
          exit 1
        fi
        printf '%s\n' '{"ok":true,"diagnostics":[]}' ;;
    esac ;;
  msg)
    case "$2" in config-reload) exit 0 ;; esac ;;
  config-reload)
    echo "config-reload no existe sin msg" >&2
    exit 1 ;;
  --version) echo "umbriel 1.0.0 (v1.0.0-45-gtest)" ;;
esac
exit 0
`

const noctaliaScript = `#!/bin/sh
echo "noctalia $*" >> "$FAKE_LOG"
case "$1" in
  msg)
    case "$2" in
      config-get)
        case "$3" in
          theme.mode) echo "'light'" ;;
          *) echo "top" ;;
        esac ;;
      config-set) exit 0 ;;
      config-reload) exit 0 ;;
    esac ;;
  config)
    case "$2" in export) cat "${FAKE_EXPORT:-/dev/null}" ;; esac ;;
  --version) echo "noctalia v5.7.0 (v5.7.0)" ;;
esac
exit 0
`

const b3l0wScript = `#!/bin/sh
echo "b3l0w $*" >> "$FAKE_LOG"
if [ -n "$FAKE_B3L0W_FAIL" ]; then
  echo "fallo simulado" >&2
  exit 1
fi
if [ -n "$FAKE_B3L0W_GARBAGE" ] && [ "$1" = "list" ]; then
  echo "tabla humana, no json"
  exit 0
fi
case "$*" in
  "list --json") printf '%s\n' '{"ok":true,"programs":[{"name":"demo","version":"v1.0.0","path":"/usr/bin/demo","installed":true}]}' ;;
  "plugins list --json") printf '%s\n' '{"ok":true,"plugins":[{"id":"b3l0w/audio","name":"Audio","version":"2.0.0","plugin_api":56,"installed":true,"installed_version":"2.0.0","enabled":true,"update_available":false}]}' ;;
  "services list --json") printf '%s\n' '{"ok":true,"services":[{"id":"argos","name":"Argos","repo":"x/argos","status":"disponible","installed":false}]}' ;;
  "system --json") printf '%s\n' '{"ok":true,"profiles":[{"name":"desktop","packages":10,"aur":1,"flatpak":0,"own":0,"services":0,"groups":2,"files":1}]}' ;;
  "update --check --json") printf '%s\n' '{"ok":true,"available":[{"kind":"system","name":"repo","count":3}]}' ;;
  "status --json") printf '%s\n' '{"ok":true,"base":{"available":true,"repo":3,"aur":0},"programs":[],"plugins":[]}' ;;
  "doctor --json") printf '%s\n' '{"ok":true,"checks":[{"name":"pacman","ok":true,"level":"ok","detail":"pacman: /usr/bin/pacman"}]}' ;;
  "channel --json") printf '%s\n' '{"ok":true,"channel":"stable"}' ;;
  "channel edge --json") printf '%s\n' '{"ok":true,"channel":"edge"}' ;;
  "install demo") echo "demo v1.0.0 en /tmp/demo" ;;
  "uninstall demo") echo "demo desinstalado" ;;
  "plugins install b3l0w/anilist") echo "plugin b3l0w/anilist instalado" ;;
  "plugins remove b3l0w/anilist") echo "plugin b3l0w/anilist desinstalado" ;;
  "services install argos") echo "servicio argos instalado" ;;
  "services remove argos") echo "servicio argos desinstalado" ;;
  *) echo "no soportado: $*" >&2; exit 1 ;;
esac
`

const noctaliaState = `[bar]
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

type sandbox struct {
	t             *testing.T
	Root          string
	State         string
	Umbriel       string
	NoctaliaState string
	Presets       string
	Log           string
	Backend       *settings.Backend
}

func newSandbox(t *testing.T) *sandbox {
	t.Helper()
	root := t.TempDir()
	sandbox := &sandbox{
		t:             t,
		Root:          root,
		State:         filepath.Join(root, "state"),
		Umbriel:       filepath.Join(root, "umbriel"),
		NoctaliaState: filepath.Join(root, "noctalia", "settings.toml"),
		Presets:       filepath.Join(root, "presets"),
		Log:           filepath.Join(root, "calls.log"),
	}
	if err := os.MkdirAll(sandbox.Presets, 0o755); err != nil {
		t.Fatal(err)
	}
	binDir := filepath.Join(root, "bin")
	if err := os.MkdirAll(binDir, 0o755); err != nil {
		t.Fatal(err)
	}
	sandbox.writeExecutable(filepath.Join(binDir, "umbriel"), umbrielScript)
	sandbox.writeExecutable(filepath.Join(binDir, "noctalia"), noctaliaScript)
	sandbox.writeExecutable(filepath.Join(binDir, "b3l0w"), b3l0wScript)

	t.Setenv("B3L0W_SETTINGS_HOME", sandbox.State)
	t.Setenv("B3L0W_SETTINGS_UMBRIEL_DIR", sandbox.Umbriel)
	t.Setenv("B3L0W_SETTINGS_NOCTALIA_STATE", sandbox.NoctaliaState)
	t.Setenv("B3L0W_SETTINGS_PRESETS_DIR", sandbox.Presets)
	t.Setenv("B3L0W_SETTINGS_UMBRIEL_BIN", filepath.Join(binDir, "umbriel"))
	t.Setenv("B3L0W_SETTINGS_NOCTALIA_BIN", filepath.Join(binDir, "noctalia"))
	t.Setenv("B3L0W_SETTINGS_B3L0W_BIN", filepath.Join(binDir, "b3l0w"))
	t.Setenv("FAKE_LOG", sandbox.Log)
	t.Setenv("FAKE_VALIDATE_FAIL", "")
	t.Setenv("FAKE_B3L0W_FAIL", "")
	t.Setenv("FAKE_B3L0W_GARBAGE", "")
	sandbox.Backend = settings.New()
	return sandbox
}

func (s *sandbox) writeExecutable(path, content string) {
	s.t.Helper()
	if err := os.WriteFile(path, []byte(content), 0o755); err != nil {
		s.t.Fatalf("escribiendo binario falso %s: %v", path, err)
	}
}

func (s *sandbox) writeFile(path, content string) {
	s.t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		s.t.Fatalf("creando %s: %v", filepath.Dir(path), err)
	}
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		s.t.Fatalf("escribiendo %s: %v", path, err)
	}
}

func (s *sandbox) readFile(path string) string {
	s.t.Helper()
	raw, err := os.ReadFile(path)
	if err != nil {
		s.t.Fatalf("leyendo %s: %v", path, err)
	}
	return string(raw)
}

// run ejecuta el comando y devuelve código, JSON de stdout y stderr.
func (s *sandbox) run(args ...string) (int, map[string]any, string) {
	s.t.Helper()
	return runBackend(s.t, s.Backend, args...)
}

func runBackend(t *testing.T, backend *settings.Backend, args ...string) (int, map[string]any, string) {
	t.Helper()
	var stdout, stderr bytes.Buffer
	code := newApp(&stdout, &stderr, backend).run(args)
	payload := map[string]any{}
	trimmed := bytes.TrimSpace(stdout.Bytes())
	if len(trimmed) > 0 {
		if err := json.Unmarshal(trimmed, &payload); err != nil {
			t.Fatalf("stdout no es JSON (%v):\n%s", err, stdout.String())
		}
	}
	return code, payload, stderr.String()
}

// TestDoctorSinBinarios: sin noctalia ni umbriel el doctor igual responde JSON
// con available:false y exit 0: el panel decide qué páginas ofrecer.
func TestDoctorSinBinarios(t *testing.T) {
	sandbox := newSandbox(t)
	t.Setenv("B3L0W_SETTINGS_UMBRIEL_BIN", filepath.Join(sandbox.Root, "nope", "umbriel"))
	t.Setenv("B3L0W_SETTINGS_NOCTALIA_BIN", filepath.Join(sandbox.Root, "nope", "noctalia"))
	backend := settings.New()

	code, payload, stderr := runBackend(t, backend, "doctor")
	if code != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", code, stderr)
	}
	noctalia, _ := payload["noctalia"].(map[string]any)
	if available, _ := noctalia["available"].(bool); available {
		t.Fatalf("noctalia.available = true con binario ausente: %v", payload)
	}
	umbriel, _ := payload["umbriel"].(map[string]any)
	if available, _ := umbriel["available"].(bool); available {
		t.Fatalf("umbriel.available = true con binario ausente: %v", payload)
	}
	if payload["state_dir"] != sandbox.State {
		t.Fatalf("state_dir = %v, quería %s", payload["state_dir"], sandbox.State)
	}
}

// TestDoctorConBinarios: con fakes el doctor reporta versiones y schema.
func TestDoctorConBinarios(t *testing.T) {
	sandbox := newSandbox(t)
	code, payload, stderr := sandbox.run("doctor")
	if code != 0 {
		t.Fatalf("código = %d (stderr: %s)", code, stderr)
	}
	noctalia, _ := payload["noctalia"].(map[string]any)
	if noctalia["version"] != "5.7.0" {
		t.Fatalf("noctalia.version = %v", noctalia["version"])
	}
	umbriel, _ := payload["umbriel"].(map[string]any)
	if umbriel["version"] != "1.0.0" || umbriel["schema"] != true {
		t.Fatalf("umbriel = %v", umbriel)
	}
}

// TestInitCreaArchivosYNoDuplicaIncludes: primera corrida crea los seis y los
// suma a [include.optional]; la segunda no cambia nada.
func TestInitCreaArchivosYNoDuplicaIncludes(t *testing.T) {
	sandbox := newSandbox(t)
	code, payload, stderr := sandbox.run("umbriel", "init")
	if code != 0 {
		t.Fatalf("código = %d (stderr: %s)", code, stderr)
	}
	created, _ := payload["created"].([]any)
	if len(created) != 6 {
		t.Fatalf("created = %v, quería 6 archivos", payload["created"])
	}
	rootConfig := sandbox.readFile(filepath.Join(sandbox.Umbriel, "config.toml"))
	for _, name := range []string{"appearance", "rules", "keybinds", "input", "windows", "general"} {
		relative := "b3l0w/" + name + ".toml"
		if !strings.Contains(rootConfig, relative) {
			t.Fatalf("falta %s en los includes:\n%s", relative, rootConfig)
		}
		if strings.Count(rootConfig, relative) != 1 {
			t.Fatalf("%s duplicado:\n%s", relative, rootConfig)
		}
	}

	code, payload, stderr = sandbox.run("umbriel", "init")
	if code != 0 {
		t.Fatalf("segunda corrida: código = %d (stderr: %s)", code, stderr)
	}
	if created, _ := payload["created"].([]any); len(created) != 0 {
		t.Fatalf("la segunda corrida creó archivos: %v", created)
	}
	if added, _ := payload["include_added"].([]any); len(added) != 0 {
		t.Fatalf("la segunda corrida agregó includes: %v", added)
	}
	skipped, _ := payload["include_skipped"].([]any)
	if len(skipped) != 6 {
		t.Fatalf("include_skipped = %v, quería los seis", payload["include_skipped"])
	}
	if sandbox.readFile(filepath.Join(sandbox.Umbriel, "config.toml")) != rootConfig {
		t.Fatal("la segunda corrida modificó config.toml")
	}
}

// TestUmbrielSetTipoIncorrectoNoEscribe: un valor de otro tipo sale con exit 2
// y el archivo queda intacto. El válido escribe con backup.
func TestUmbrielSetTipoIncorrectoNoEscribe(t *testing.T) {
	sandbox := newSandbox(t)
	if code, _, stderr := sandbox.run("umbriel", "init"); code != 0 {
		t.Fatalf("init: código = %d (stderr: %s)", code, stderr)
	}
	appearance := filepath.Join(sandbox.Umbriel, "b3l0w", "appearance.toml")
	before := sandbox.readFile(appearance)

	code, _, _ := sandbox.run("umbriel", "set", "appearance.blur.enabled", `"yes"`)
	if code != 2 {
		t.Fatalf("tipo incorrecto: código = %d, quería 2", code)
	}
	if sandbox.readFile(appearance) != before {
		t.Fatal("el set inválido escribió el archivo")
	}

	code, payload, stderr := sandbox.run("umbriel", "set", "appearance.blur.enabled", "true")
	if code != 0 {
		t.Fatalf("set válido: código = %d (stderr: %s)", code, stderr)
	}
	if payload["ok"] != true {
		t.Fatalf("payload = %v", payload)
	}
	backup, _ := payload["backup"].(string)
	if backup == "" {
		t.Fatalf("no devolvió backup: %v", payload)
	}
	content := sandbox.readFile(appearance)
	if !strings.Contains(content, "enabled = true") {
		t.Fatalf("no escribió el valor:\n%s", content)
	}
	sidecars, err := filepath.Glob(appearance + ".bak-*")
	if err != nil || len(sidecars) == 0 {
		t.Fatalf("no dejó sidecar de backup (err=%v)", err)
	}

	code, payload, stderr = sandbox.run("umbriel", "get", "appearance.blur.enabled")
	if code != 0 {
		t.Fatalf("get: código = %d (stderr: %s)", code, stderr)
	}
	if payload["value"] != true {
		t.Fatalf("value = %v, quería true", payload["value"])
	}
	if payload["source"] != "b3l0w/appearance.toml" {
		t.Fatalf("source = %v", payload["source"])
	}
}

// TestValidateFallaRestauraElBackup: si la config queda inválida, el archivo
// vuelve a como estaba y el comando sale con exit 2.
func TestValidateFallaRestauraElBackup(t *testing.T) {
	sandbox := newSandbox(t)
	if code, _, stderr := sandbox.run("umbriel", "init"); code != 0 {
		t.Fatalf("init: código = %d (stderr: %s)", code, stderr)
	}
	if code, _, stderr := sandbox.run("umbriel", "set", "appearance.blur.enabled", "true"); code != 0 {
		t.Fatalf("set inicial: código = %d (stderr: %s)", code, stderr)
	}
	t.Setenv("FAKE_VALIDATE_FAIL", "1")
	code, _, stderr := sandbox.run("umbriel", "set", "appearance.blur.enabled", "false")
	if code != 2 {
		t.Fatalf("código = %d, quería 2 (stderr: %s)", code, stderr)
	}
	appearance := filepath.Join(sandbox.Umbriel, "b3l0w", "appearance.toml")
	content := sandbox.readFile(appearance)
	if !strings.Contains(content, "enabled = true") || strings.Contains(content, "enabled = false") {
		t.Fatalf("no restauró el backup:\n%s", content)
	}
	if !strings.Contains(stderr, "inválida") {
		t.Fatalf("stderr = %q, quería mencionar config inválida", stderr)
	}
}

// TestNoctaliaSetArgumentosExactos: el service pasa el valor por argumentos
// separados, sin shell; el binario recibe exactamente esos cuatro argumentos.
func TestNoctaliaSetArgumentosExactos(t *testing.T) {
	sandbox := newSandbox(t)
	code, payload, stderr := sandbox.run("noctalia", "set", "bar.position", `"top"`)
	if code != 0 {
		t.Fatalf("código = %d (stderr: %s)", code, stderr)
	}
	if payload["ok"] != true || payload["value"] != "top" {
		t.Fatalf("payload = %v", payload)
	}
	log := sandbox.readFile(sandbox.Log)
	if !strings.Contains(log, "noctalia msg config-set bar.position top") {
		t.Fatalf("argumentos inesperados:\n%s", log)
	}

	code, payload, stderr = sandbox.run("noctalia", "get", "bar.position")
	if code != 0 {
		t.Fatalf("get: código = %d (stderr: %s)", code, stderr)
	}
	if payload["value"] != "top" {
		t.Fatalf("value = %v", payload["value"])
	}
}

// TestPresetSaveSaneaYApplyHaceBackup: el flujo COW completo sobre settings.toml
// temporal, sin tocar la config real del usuario.
func TestPresetSaveSaneaYApplyHaceBackup(t *testing.T) {
	sandbox := newSandbox(t)
	sandbox.writeFile(sandbox.NoctaliaState, noctaliaState)
	sandbox.writeFile(filepath.Join(sandbox.Presets, "b3l0w.toml"), "[bar]\nposition = \"bottom\"\n")

	code, payload, stderr := sandbox.run("preset", "save", "Mi Rice")
	if code != 0 {
		t.Fatalf("save: código = %d (stderr: %s)", code, stderr)
	}
	if payload["id"] != "mi-rice" {
		t.Fatalf("id = %v", payload["id"])
	}
	savedPath, _ := payload["path"].(string)
	content := sandbox.readFile(savedPath)
	for _, forbidden := range []string{"plugin_settings", "calendar.account", "api_token", "s3cr3t", "/home", "wallpaper"} {
		if strings.Contains(content, forbidden) {
			t.Fatalf("el preset contiene %q:\n%s", forbidden, content)
		}
	}
	if !strings.Contains(content, "position =") || !strings.Contains(content, "top") {
		t.Fatalf("perdió una clave inocente:\n%s", content)
	}

	code, payload, stderr = sandbox.run("preset", "apply", "mi-rice")
	if code != 0 {
		t.Fatalf("apply: código = %d (stderr: %s)", code, stderr)
	}
	if payload["ok"] != true || payload["overrides_kept"] != false {
		t.Fatalf("payload = %v", payload)
	}
	if backup, _ := payload["backup"].(string); backup == "" {
		t.Fatalf("apply no devolvió backup: %v", payload)
	}
	if !strings.Contains(sandbox.readFile(sandbox.Log), "noctalia msg config-reload") {
		t.Fatal("apply no recargó Noctalia")
	}

	code, payload, stderr = sandbox.run("preset", "list")
	if code != 0 {
		t.Fatalf("list: código = %d (stderr: %s)", code, stderr)
	}
	presets, _ := payload["presets"].([]any)
	if len(presets) != 2 {
		t.Fatalf("presets = %v, quería shipped + user", payload["presets"])
	}
}

// TestPresetApplyRechazaUnPresetInvalido: la validacion propia corta la
// aplicacion con exit 2 ANTES de tocar settings.toml y sin crear backup.
func TestPresetApplyRechazaUnPresetInvalido(t *testing.T) {
	sandbox := newSandbox(t)
	sandbox.writeFile(sandbox.NoctaliaState, noctaliaState)
	sandbox.writeFile(filepath.Join(sandbox.Presets, "roto.toml"),
		"[bar]\norder = [ \"bar\" ]\n\n[bar.bar]\nposition = \"arriba\"\nstart = [ \"no_existe_widget\" ]\n")

	code, _, stderr := sandbox.run("preset", "apply", "roto")
	if code != 2 {
		t.Fatalf("apply: código = %d, quería 2 (stderr: %s)", code, stderr)
	}
	if !strings.Contains(stderr, "no_existe_widget") && !strings.Contains(stderr, "position") {
		t.Fatalf("el error no explica el problema: %s", stderr)
	}
	if sandbox.readFile(sandbox.NoctaliaState) != noctaliaState {
		t.Fatal("el settings.toml cambió con un preset inválido")
	}
	backups, err := os.ReadDir(filepath.Join(sandbox.State, "backups"))
	if err == nil && len(backups) > 0 {
		t.Fatalf("se creó un backup sin aplicar nada: %v", backups)
	}
}

// TestPresetDeleteShippedEsConflicto: shipped devuelve 2; user se borra.
func TestPresetDeleteShippedEsConflicto(t *testing.T) {
	sandbox := newSandbox(t)
	sandbox.writeFile(filepath.Join(sandbox.Presets, "b3l0w.toml"), "[bar]\nposition = \"top\"\n")
	code, _, _ := sandbox.run("preset", "delete", "b3l0w")
	if code != 2 {
		t.Fatalf("shipped: código = %d, quería 2", code)
	}
	if _, err := os.Stat(filepath.Join(sandbox.Presets, "b3l0w.toml")); err != nil {
		t.Fatal("borró un preset shipped")
	}

	sandbox.writeFile(sandbox.NoctaliaState, "[bar]\nposition = \"top\"\n")
	if code, payload, stderr := sandbox.run("preset", "save", "propio"); code != 0 {
		t.Fatalf("save: código = %d (stderr: %s)", code, stderr)
	} else if payload["id"] != "propio" {
		t.Fatalf("id = %v", payload["id"])
	}
	code, payload, stderr := sandbox.run("preset", "delete", "propio")
	if code != 0 {
		t.Fatalf("user: código = %d (stderr: %s)", code, stderr)
	}
	if payload["ok"] != true {
		t.Fatalf("payload = %v", payload)
	}
	if _, err := os.Stat(filepath.Join(sandbox.State, "user", "propio.toml")); !os.IsNotExist(err) {
		t.Fatal("no borró el preset de usuario")
	}
}

// TestBackupListYRestore: lo que escribió el set se puede volver atrás.
func TestBackupListYRestore(t *testing.T) {
	sandbox := newSandbox(t)
	if code, _, stderr := sandbox.run("umbriel", "init"); code != 0 {
		t.Fatalf("init: código = %d (stderr: %s)", code, stderr)
	}
	if code, _, stderr := sandbox.run("umbriel", "set", "appearance.blur.enabled", "true"); code != 0 {
		t.Fatalf("set: código = %d (stderr: %s)", code, stderr)
	}
	if code, _, stderr := sandbox.run("umbriel", "set", "appearance.blur.enabled", "false"); code != 0 {
		t.Fatalf("segundo set: código = %d (stderr: %s)", code, stderr)
	}
	code, payload, stderr := sandbox.run("backup", "list")
	if code != 0 {
		t.Fatalf("list: código = %d (stderr: %s)", code, stderr)
	}
	backups, _ := payload["backups"].([]any)
	if len(backups) < 2 {
		t.Fatalf("backups = %v, quería al menos dos", payload["backups"])
	}
	last, _ := backups[0].(map[string]any)
	id, _ := last["id"].(string)
	code, payload, stderr = sandbox.run("backup", "restore", id)
	if code != 0 {
		t.Fatalf("restore: código = %d (stderr: %s)", code, stderr)
	}
	restored, _ := payload["restored"].([]any)
	if len(restored) != 1 {
		t.Fatalf("restored = %v", payload["restored"])
	}
	content := sandbox.readFile(filepath.Join(sandbox.Umbriel, "b3l0w", "appearance.toml"))
	if !strings.Contains(content, "enabled = true") {
		t.Fatalf("no restauró el estado anterior:\n%s", content)
	}
}

// TestComandoDesconocidoSaleConUno: los errores de uso no se confunden con
// conflictos de validación.
func TestComandoDesconocidoSaleConUno(t *testing.T) {
	sandbox := newSandbox(t)
	code, payload, stderr := sandbox.run("inventado")
	if code != 1 {
		t.Fatalf("código = %d, quería 1", code)
	}
	if payload["ok"] != false || payload["error"] == "" {
		t.Fatalf("payload = %v", payload)
	}
	if !strings.Contains(stderr, "uso:") {
		t.Fatalf("stderr = %q, quería el uso", stderr)
	}
}

// TestSetKeybindYOutputCitados: las claves con `+` o nombres de output se
// citan al insertar y se parsean; el schema con <name> elige la opción correcta
// y no rechaza string_or_table ni int_array.
func TestSetKeybindYOutputCitados(t *testing.T) {
	sandbox := newSandbox(t)
	if code, _, stderr := sandbox.run("umbriel", "init"); code != 0 {
		t.Fatalf("init: código = %d (stderr: %s)", code, stderr)
	}
	code, _, stderr := sandbox.run("umbriel", "set", "keybinds.Mod+Return", `"kitty"`)
	if code != 0 {
		t.Fatalf("keybind: código = %d, quería 0 (stderr: %s)", code, stderr)
	}
	keybindsPath := filepath.Join(sandbox.Umbriel, "b3l0w", "keybinds.toml")
	keybinds := sandbox.readFile(keybindsPath)
	if !strings.Contains(keybinds, `"Mod+Return" = "kitty"`) {
		t.Fatalf("no citó la clave del keybind:\n%s", keybinds)
	}
	var keybindsDoc map[string]any
	if err := toml.Unmarshal([]byte(keybinds), &keybindsDoc); err != nil {
		t.Fatalf("keybinds.toml no parsea: %v\n%s", err, keybinds)
	}

	code, _, stderr = sandbox.run("umbriel", "set", "output.eDP-1.position", "[0,0]")
	if code != 0 {
		t.Fatalf("output: código = %d, quería 0 (stderr: %s)", code, stderr)
	}
	generalPath := filepath.Join(sandbox.Umbriel, "b3l0w", "general.toml")
	general := sandbox.readFile(generalPath)
	if !strings.Contains(general, "[output.") {
		t.Fatalf("no creó la tabla de output:\n%s", general)
	}
	var generalDoc map[string]any
	if err := toml.Unmarshal([]byte(general), &generalDoc); err != nil {
		t.Fatalf("general.toml no parsea: %v\n%s", err, general)
	}
	output, _ := generalDoc["output"].(map[string]any)
	edp, _ := output["eDP-1"].(map[string]any)
	if position, _ := edp["position"].([]any); len(position) != 2 {
		t.Fatalf("position = %v, quería dos enteros", edp["position"])
	}

	code, payload, stderr := sandbox.run("umbriel", "get", "keybinds.Mod+Return")
	if code != 0 || payload["value"] != "kitty" {
		t.Fatalf("get keybind: código = %d, payload = %v (stderr: %s)", code, payload, stderr)
	}
	code, payload, stderr = sandbox.run("umbriel", "get", "output.eDP-1.position")
	if code != 0 {
		t.Fatalf("get output: código = %d (stderr: %s)", code, stderr)
	}
	if values, _ := payload["value"].([]any); len(values) != 2 {
		t.Fatalf("value = %v, quería [0,0]", payload["value"])
	}
}

// TestSetAseguraIncludeConBackup: sin el archivo en [include.optional] el valor
// no tendría efecto; el set lo agrega, hace backup del root y no duplica.
func TestSetAseguraIncludeConBackup(t *testing.T) {
	sandbox := newSandbox(t)
	root := filepath.Join(sandbox.Umbriel, "config.toml")
	sandbox.writeFile(root, "[include]\nfiles = []\n")
	if code, _, stderr := sandbox.run("umbriel", "set", "appearance.blur.enabled", "true"); code != 0 {
		t.Fatalf("set: código = %d (stderr: %s)", code, stderr)
	}
	content := sandbox.readFile(root)
	if strings.Count(content, "b3l0w/appearance.toml") != 1 {
		t.Fatalf("no agregó el include una sola vez:\n%s", content)
	}
	if !strings.Contains(content, "[include.optional]") {
		t.Fatalf("no creó [include.optional]:\n%s", content)
	}
	backups, _ := filepath.Glob(root + ".bak-*")
	if len(backups) == 0 {
		t.Fatal("no hizo backup de config.toml antes de modificarlo")
	}
	if code, _, stderr := sandbox.run("umbriel", "set", "appearance.blur.enabled", "false"); code != 0 {
		t.Fatalf("segundo set: código = %d (stderr: %s)", code, stderr)
	}
	if strings.Count(sandbox.readFile(root), "b3l0w/appearance.toml") != 1 {
		t.Fatal("el segundo set duplicó el include")
	}
}

// TestInitHaceBackupDeConfigToml: init no modifica el root sin backup.
func TestInitHaceBackupDeConfigToml(t *testing.T) {
	sandbox := newSandbox(t)
	root := filepath.Join(sandbox.Umbriel, "config.toml")
	sandbox.writeFile(root, "[include]\nfiles = []\n")
	if code, _, stderr := sandbox.run("umbriel", "init"); code != 0 {
		t.Fatalf("init: código = %d (stderr: %s)", code, stderr)
	}
	backups, _ := filepath.Glob(root + ".bak-*")
	if len(backups) == 0 {
		t.Fatal("init modificó config.toml sin backup")
	}
}

// TestNoctaliaGetQuitaComillasSimples: Noctalia imprime 'light' (TOML) y el
// valor tiene que llegar sin comillas.
func TestNoctaliaGetQuitaComillasSimples(t *testing.T) {
	sandbox := newSandbox(t)
	code, payload, stderr := sandbox.run("noctalia", "get", "theme.mode")
	if code != 0 {
		t.Fatalf("código = %d (stderr: %s)", code, stderr)
	}
	if payload["value"] != "light" {
		t.Fatalf("value = %v, quería light", payload["value"])
	}
}

// TestUmbrielSnapshot: el comando devuelve todos los escalares en un JSON, con
// default/source/orphan, saltea tablas, arrays y patterns, y no escribe config.
func TestUmbrielSnapshot(t *testing.T) {
	sandbox := newSandbox(t)
	root := filepath.Join(sandbox.Umbriel, "config.toml")
	sandbox.writeFile(root, "[appearance.blur]\nenabled = false\n\n[general]\nvieja = 7\n\n[include]\nfiles = [\"b3l0w/general.toml\"]\n")
	sandbox.writeFile(filepath.Join(sandbox.Umbriel, "b3l0w", "general.toml"), "[input.keyboard]\nlayout = \"es\"\n")
	before := sandbox.readFile(root)

	code, payload, stderr := sandbox.run("umbriel", "snapshot")
	if code != 0 {
		t.Fatalf("código = %d (stderr: %s)", code, stderr)
	}
	if payload["revision"] != "rev-test" {
		t.Fatalf("revision = %v", payload["revision"])
	}
	values, _ := payload["values"].(map[string]any)
	if count, _ := payload["count"].(float64); int(count) != len(values) || len(values) != 4 {
		t.Fatalf("count = %v, values = %v, quería 4 escalares", payload["count"], values)
	}

	blur, _ := values["appearance.blur.enabled"].(map[string]any)
	if blur["value"] != false || blur["source"] != "config.toml" || blur["default"] != true {
		t.Fatalf("appearance.blur.enabled = %v", blur)
	}
	duration, _ := values["animation.border.duration_ms"].(map[string]any)
	if duration["value"] != nil || duration["source"] != "default" {
		t.Fatalf("animation.border.duration_ms = %v", duration)
	}
	layout, _ := values["input.keyboard.layout"].(map[string]any)
	if layout["value"] != "es" || layout["source"] != "b3l0w/general.toml" {
		t.Fatalf("input.keyboard.layout = %v", layout)
	}
	orphan, _ := values["general.vieja"].(map[string]any)
	if orphan["orphan"] != true || orphan["type"] != "int" || orphan["source"] != "config.toml" {
		t.Fatalf("general.vieja = %v, quería huérfana int desde config.toml", orphan)
	}
	for _, skipped := range []string{"window_rule", "keybinds.<name>", "output.<name>", "output.<name>.position"} {
		if _, exists := values[skipped]; exists {
			t.Fatalf("%s no debería estar en el snapshot: %v", skipped, values)
		}
	}

	if sandbox.readFile(root) != before {
		t.Fatal("snapshot escribió config.toml")
	}
	if sidecars, _ := filepath.Glob(root + ".bak-*"); len(sidecars) != 0 {
		t.Fatalf("snapshot dejó backups: %v", sidecars)
	}

	if code, _, _ := sandbox.run("umbriel", "snapshot", "extra"); code != 1 {
		t.Fatalf("snapshot con argumentos: código = %d, quería 1", code)
	}
	if code, _, _ := sandbox.run("umbriel", "snapshot", "--refresh"); code != 1 {
		t.Fatalf("snapshot con flag: código = %d, quería 1", code)
	}
}

// TestNoctaliaSetRecarga: después de config-set se llama config-reload, con los
// argumentos exactos y separados.
func TestNoctaliaSetRecarga(t *testing.T) {
	sandbox := newSandbox(t)
	if code, _, stderr := sandbox.run("noctalia", "set", "bar.position", `"top"`); code != 0 {
		t.Fatalf("código = %d (stderr: %s)", code, stderr)
	}
	log := sandbox.readFile(sandbox.Log)
	for _, want := range []string{
		"noctalia msg config-set bar.position top",
		"noctalia msg config-reload",
	} {
		if !strings.Contains(log, want) {
			t.Fatalf("falta %q en las llamadas:\n%s", want, log)
		}
	}
}

// TestUmbrielSetRecargaConMsg: `umbriel config-reload` no existe; el reload va
// por `umbriel msg config-reload`. El fake falla si recibe el comando suelto.
func TestUmbrielSetRecargaConMsg(t *testing.T) {
	sandbox := newSandbox(t)
	if code, _, stderr := sandbox.run("umbriel", "init"); code != 0 {
		t.Fatalf("init: código = %d (stderr: %s)", code, stderr)
	}
	code, payload, stderr := sandbox.run("umbriel", "set", "appearance.blur.enabled", "true")
	if code != 0 {
		t.Fatalf("set: código = %d (stderr: %s)", code, stderr)
	}
	if payload["reloaded"] != true {
		t.Fatalf("reloaded = %v, quería true", payload["reloaded"])
	}
	log := sandbox.readFile(sandbox.Log)
	if !strings.Contains(log, "umbriel msg config-reload") {
		t.Fatalf("no recargó con msg:\n%s", log)
	}
	for _, line := range strings.Split(log, "\n") {
		if line == "umbriel config-reload" {
			t.Fatalf("llamó config-reload sin msg:\n%s", log)
		}
	}
}

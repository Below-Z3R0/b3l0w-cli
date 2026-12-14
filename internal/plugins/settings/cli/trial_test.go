package settingscli

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// trialJSONValido es el trial del contrato: id, kind, target, previous,
// created_at y expires_at.
const trialJSONValido = `{"id":"trial-1760000000000-output","kind":"structure","target":"output","previous":{"eDP-1":{"scale":2.0}},"created_at":1760000000,"expires_at":1760000015000}`

// TestTrialGetSinArchivoDevuelveNull: sin trial.json el get sale con 0 y
// {"trial":null}. El panel lo lee como "no hay trial" y sigue normal.
func TestTrialGetSinArchivoDevuelveNull(t *testing.T) {
	sandbox := newSandbox(t)
	code, payload, stderr := sandbox.run("trial", "get")
	if code != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", code, stderr)
	}
	trial, existe := payload["trial"]
	if !existe {
		t.Fatalf("payload = %v, quería la clave trial", payload)
	}
	if trial != nil {
		t.Fatalf("trial = %v, quería null", trial)
	}
}

// TestTrialSetYGet: el set persiste y el get devuelve el trial completo.
func TestTrialSetYGet(t *testing.T) {
	sandbox := newSandbox(t)
	code, payload, stderr := sandbox.run("trial", "set", trialJSONValido)
	if code != 0 {
		t.Fatalf("set: código = %d (stderr: %s)", code, stderr)
	}
	if payload["ok"] != true {
		t.Fatalf("payload = %v", payload)
	}

	code, payload, stderr = sandbox.run("trial", "get")
	if code != 0 {
		t.Fatalf("get: código = %d (stderr: %s)", code, stderr)
	}
	trial, _ := payload["trial"].(map[string]any)
	if trial == nil {
		t.Fatalf("payload = %v", payload)
	}
	if trial["id"] != "trial-1760000000000-output" {
		t.Fatalf("id = %v", trial["id"])
	}
	if trial["kind"] != "structure" || trial["target"] != "output" {
		t.Fatalf("kind/target = %v / %v", trial["kind"], trial["target"])
	}
	if trial["created_at"] != float64(1760000000) {
		t.Fatalf("created_at = %v", trial["created_at"])
	}
	if trial["expires_at"] != float64(1760000015000) {
		t.Fatalf("expires_at = %v", trial["expires_at"])
	}
	previous, _ := trial["previous"].(map[string]any)
	edp, _ := previous["eDP-1"].(map[string]any)
	if edp == nil || edp["scale"] != 2.0 {
		t.Fatalf("previous = %v", trial["previous"])
	}
}

// TestTrialSetEscribeEnElEstado: el archivo vive en el state dir, no en la
// config: el trial es estado del panel, no un ajuste del usuario.
func TestTrialSetEscribeEnElEstado(t *testing.T) {
	sandbox := newSandbox(t)
	if code, _, stderr := sandbox.run("trial", "set", trialJSONValido); code != 0 {
		t.Fatalf("set: código = %d (stderr: %s)", code, stderr)
	}
	path := filepath.Join(sandbox.State, "trial.json")
	raw := sandbox.readFile(path)
	var doc map[string]any
	if err := json.Unmarshal([]byte(raw), &doc); err != nil {
		t.Fatalf("trial.json no parsea: %v\n%s", err, raw)
	}
	if doc["id"] != "trial-1760000000000-output" {
		t.Fatalf("trial.json = %s", raw)
	}
	// Y no aparece nada en la config de Umbriel.
	if _, err := os.Stat(filepath.Join(sandbox.Umbriel, "trial.json")); !os.IsNotExist(err) {
		t.Fatal("el trial se escribió en la config")
	}
}

// TestTrialSetJSONInvalidoSaleConDos: un JSON inválido es conflicto (exit 2)
// y no deja archivo escrito.
func TestTrialSetJSONInvalidoSaleConDos(t *testing.T) {
	sandbox := newSandbox(t)
	for _, raw := range []string{"{esto no es json", "[]", `{"id":"x"}`, `{"id":"x","kind":"raro","target":"output","previous":{},"expires_at":1}`} {
		code, payload, stderr := sandbox.run("trial", "set", raw)
		if code != 2 {
			t.Fatalf("%q: código = %d, quería 2 (stderr: %s)", raw, code, stderr)
		}
		if payload["ok"] != false {
			t.Fatalf("%q: payload = %v", raw, payload)
		}
		message, _ := payload["error"].(string)
		if message == "" {
			t.Fatalf("%q: sin mensaje de error", raw)
		}
		if _, err := os.Stat(filepath.Join(sandbox.State, "trial.json")); !os.IsNotExist(err) {
			t.Fatalf("%q dejó el archivo escrito", raw)
		}
	}
}

// TestTrialGetCorruptoSaleConDos: un trial.json ilegible sale con 2 y el
// mensaje dice que es ilegible.
func TestTrialGetCorruptoSaleConDos(t *testing.T) {
	sandbox := newSandbox(t)
	sandbox.writeFile(filepath.Join(sandbox.State, "trial.json"), "{no es json")
	code, payload, stderr := sandbox.run("trial", "get")
	if code != 2 {
		t.Fatalf("código = %d, quería 2 (stderr: %s)", code, stderr)
	}
	if payload["ok"] != false {
		t.Fatalf("payload = %v", payload)
	}
	message, _ := payload["error"].(string)
	if !strings.Contains(message, "trial.json ilegible") {
		t.Fatalf("error = %q", message)
	}
}

// TestTrialClearBorraYNoFallaSiNoHay: clear borra el archivo y clear sin
// archivo sale con 0.
func TestTrialClearBorraYNoFallaSiNoHay(t *testing.T) {
	sandbox := newSandbox(t)
	if code, _, stderr := sandbox.run("trial", "set", trialJSONValido); code != 0 {
		t.Fatalf("set: código = %d (stderr: %s)", code, stderr)
	}
	code, payload, stderr := sandbox.run("trial", "clear")
	if code != 0 {
		t.Fatalf("clear: código = %d (stderr: %s)", code, stderr)
	}
	if payload["ok"] != true {
		t.Fatalf("payload = %v", payload)
	}
	if _, err := os.Stat(filepath.Join(sandbox.State, "trial.json")); !os.IsNotExist(err) {
		t.Fatal("clear no borró trial.json")
	}
	code, payload, stderr = sandbox.run("trial", "clear")
	if code != 0 {
		t.Fatalf("clear sin archivo: código = %d (stderr: %s)", code, stderr)
	}
	if payload["ok"] != true {
		t.Fatalf("payload = %v", payload)
	}
}

// TestTrialUsoIncorrecto: los subcomandos faltantes o de más son error de uso
// (exit 1), no conflicto.
func TestTrialUsoIncorrecto(t *testing.T) {
	sandbox := newSandbox(t)
	for _, args := range [][]string{
		{"trial"},
		{"trial", "inventado"},
		{"trial", "get", "extra"},
		{"trial", "clear", "extra"},
		{"trial", "set"},
		{"trial", "set", "a", "b"},
	} {
		code, _, stderr := sandbox.run(args...)
		if code != 1 {
			t.Fatalf("%v: código = %d, quería 1 (stderr: %s)", args, code, stderr)
		}
	}
}

// TestTrialSetConPreviousComplejo: el previous viaja como un único argumento
// con comillas y saltos de línea; el backend lo guarda tal cual.
func TestTrialSetConPreviousComplejo(t *testing.T) {
	sandbox := newSandbox(t)
	previous := map[string]any{
		"Mod+T":  map[string]any{"action": "kitty", "flags": []any{"Mod", "Shift"}},
		"output": map[string]any{"eDP-1": map[string]any{"scale": 1.5}},
	}
	encoded, err := json.Marshal(previous)
	if err != nil {
		t.Fatal(err)
	}
	raw := `{"id":"trial-1-keybinds","kind":"keybinds","target":"keybinds","previous":` + string(encoded) + `,"expires_at":1760000015000}`
	if code, _, stderr := sandbox.run("trial", "set", raw); code != 0 {
		t.Fatalf("set: código = %d (stderr: %s)", code, stderr)
	}
	code, payload, stderr := sandbox.run("trial", "get")
	if code != 0 {
		t.Fatalf("get: código = %d (stderr: %s)", code, stderr)
	}
	trial, _ := payload["trial"].(map[string]any)
	got, _ := trial["previous"].(map[string]any)
	mod, _ := got["Mod+T"].(map[string]any)
	if mod == nil || mod["action"] != "kitty" {
		t.Fatalf("previous = %v", got)
	}
	flags, _ := mod["flags"].([]any)
	if len(flags) != 2 || flags[0] != "Mod" {
		t.Fatalf("flags = %v", flags)
	}
}

// TestBackupRestoreDevuelvePreBackup: el restore responde con el id del
// backup previo y con los destinos restaurados.
func TestBackupRestoreDevuelvePreBackup(t *testing.T) {
	sandbox := newSandbox(t)
	if code, _, stderr := sandbox.run("umbriel", "init"); code != 0 {
		t.Fatalf("init: código = %d (stderr: %s)", code, stderr)
	}
	appearance := filepath.Join(sandbox.Umbriel, "b3l0w", "appearance.toml")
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
		t.Fatalf("backups = %v", payload["backups"])
	}
	last, _ := backups[0].(map[string]any)
	id, _ := last["id"].(string)
	targets, _ := last["targets"].([]any)
	if len(targets) != 1 || targets[0] != appearance {
		t.Fatalf("targets = %v, quería [%s]", targets, appearance)
	}

	code, payload, stderr = sandbox.run("backup", "restore", id)
	if code != 0 {
		t.Fatalf("restore: código = %d (stderr: %s)", code, stderr)
	}
	if payload["ok"] != true || payload["id"] != id {
		t.Fatalf("payload = %v", payload)
	}
	preBackup, _ := payload["pre_backup"].(string)
	if preBackup == "" {
		t.Fatalf("no devolvió pre_backup: %v", payload)
	}
	restored, _ := payload["restored"].([]any)
	if len(restored) != 1 {
		t.Fatalf("restored = %v", payload["restored"])
	}
	content := sandbox.readFile(appearance)
	if !strings.Contains(content, "enabled = true") {
		t.Fatalf("no restauró el estado anterior:\n%s", content)
	}
}

// TestBackupRestorePreBackupDeshaceElRestore: con el id del pre-backup el
// restore se vuelve atrás. La red de seguridad sirve de algo.
func TestBackupRestorePreBackupDeshaceElRestore(t *testing.T) {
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
	appearance := filepath.Join(sandbox.Umbriel, "b3l0w", "appearance.toml")
	code, payload, stderr := sandbox.run("backup", "list")
	if code != 0 {
		t.Fatalf("list: código = %d (stderr: %s)", code, stderr)
	}
	backups, _ := payload["backups"].([]any)
	last, _ := backups[0].(map[string]any)
	id, _ := last["id"].(string)

	code, payload, stderr = sandbox.run("backup", "restore", id)
	if code != 0 {
		t.Fatalf("restore: código = %d (stderr: %s)", code, stderr)
	}
	preBackup, _ := payload["pre_backup"].(string)
	if preBackup == "" {
		t.Fatalf("no devolvió pre_backup: %v", payload)
	}
	code, payload, stderr = sandbox.run("backup", "restore", preBackup)
	if code != 0 {
		t.Fatalf("restore del pre-backup: código = %d (stderr: %s)", code, stderr)
	}
	content := sandbox.readFile(appearance)
	if !strings.Contains(content, "enabled = false") {
		t.Fatalf("el pre-backup no deshizo el restore:\n%s", content)
	}
}

// TestBackupListSinBackups: la lista vacía sale con 0 y una lista vacía.
func TestBackupListSinBackups(t *testing.T) {
	sandbox := newSandbox(t)
	code, payload, stderr := sandbox.run("backup", "list")
	if code != 0 {
		t.Fatalf("código = %d (stderr: %s)", code, stderr)
	}
	backups, ok := payload["backups"].([]any)
	if !ok {
		t.Fatalf("payload = %v", payload)
	}
	if len(backups) != 0 {
		t.Fatalf("backups = %v, quería una lista vacía", backups)
	}
}

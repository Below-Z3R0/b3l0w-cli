package settings

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// noctaliaFake es un `noctalia` que acepta el IPC pero NO escribe el
// settings.toml: sirve para probar que la persistencia la garantiza el
// backend y no el compositor (H-06).
const noctaliaFake = `#!/bin/sh
echo "noctalia $*" >> "$P13_LOG"
case "$1 $2" in
  "msg config-set") exit 0 ;;
  "msg config-reload") exit 0 ;;
esac
exit 0
`

// noctaliaFakeRoto falla en el IPC: el archivo queda escrito pero el runtime
// no toma el cambio.
const noctaliaFakeRoto = `#!/bin/sh
echo "noctalia $*" >> "$P13_LOG"
case "$1 $2" in
  "msg config-set") echo "ipc roto" >&2 ; exit 1 ;;
  "msg config-reload") exit 0 ;;
esac
exit 0
`

// newNoctaliaBackend arma un backend con un settings.toml de mentira y un
// `noctalia` falso.
func newNoctaliaBackend(t *testing.T, script string) (*Backend, string) {
	t.Helper()
	backend, dir := newP13Backend(t)
	state := filepath.Join(dir, "noctalia", "settings.toml")
	if err := os.MkdirAll(filepath.Dir(state), 0o755); err != nil {
		t.Fatal(err)
	}
	initial := "[bar]\nposition = \"top\"\n\n[theme]\nmode = \"light\"\n"
	if err := os.WriteFile(state, []byte(initial), 0o644); err != nil {
		t.Fatal(err)
	}
	log := filepath.Join(dir, "calls.log")
	t.Setenv("P13_LOG", log)
	bin := filepath.Join(filepath.Dir(dir), "bin", "noctalia")
	if err := os.WriteFile(bin, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	backend.NoctaliaBin = bin
	backend.Paths.NoctaliaState = state
	return backend, state
}

// TestNoctaliaSetPersisteEnElState (H-06): con un `noctalia` que acepta y no
// escribe, el backend deja el valor en el settings.toml, con backup.
func TestNoctaliaSetPersisteEnElState(t *testing.T) {
	backend, state := newNoctaliaBackend(t, noctaliaFake)

	result, err := backend.NoctaliaSet("bar.position", `"bottom"`)
	if err != nil {
		t.Fatalf("NoctaliaSet: %v", err)
	}
	if !result.OK || !result.Persisted {
		t.Fatalf("resultado = %+v", result)
	}
	if !result.Reloaded {
		t.Fatalf("reloaded = false: %+v", result)
	}
	if result.Backup == "" {
		t.Fatalf("no creó backup: %+v", result)
	}
	content, err := os.ReadFile(state)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(content), `position = "bottom"`) {
		t.Fatalf("el settings.toml no tiene el valor:\n%s", content)
	}
	// El resto del archivo queda intacto.
	if !strings.Contains(string(content), `mode = "light"`) {
		t.Fatalf("el set se llevó otras claves:\n%s", content)
	}
	// El IPC se sigue usando para el runtime.
	log, err := os.ReadFile(filepath.Join(filepath.Dir(state), "..", "calls.log"))
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{"noctalia msg config-set bar.position bottom", "noctalia msg config-reload"} {
		if !strings.Contains(string(log), want) {
			t.Fatalf("falta %q en las llamadas:\n%s", want, log)
		}
	}
	// El backup existe en disco.
	backup := filepath.Join(backend.Paths.BackupsDir(), result.Backup, "settings.toml")
	if _, err := os.Stat(backup); err != nil {
		t.Fatalf("el backup no está: %v", err)
	}
}

// TestNoctaliaSetNoTocaElArchivoSiElIPCFalla (H-06): si el IPC falla, el
// valor queda escrito (persiste) pero el comando avisa que el runtime no lo
// tomó: ok:true con `reloaded:false` y un warning.
func TestNoctaliaSetNoTocaElArchivoSiElIPCFalla(t *testing.T) {
	backend, state := newNoctaliaBackend(t, noctaliaFakeRoto)

	result, err := backend.NoctaliaSet("bar.position", `"bottom"`)
	if err != nil {
		t.Fatalf("NoctaliaSet: %v", err)
	}
	if !result.OK || !result.Persisted {
		t.Fatalf("resultado = %+v", result)
	}
	if result.Reloaded {
		t.Fatalf("reloaded = true con el IPC roto: %+v", result)
	}
	if result.Warning == "" {
		t.Fatalf("no avisó que el IPC falló: %+v", result)
	}
	content, err := os.ReadFile(state)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(content), `position = "bottom"`) {
		t.Fatalf("el settings.toml no tiene el valor:\n%s", content)
	}
}

// TestNoctaliaSetCreaElStateSiNoExiste (H-06): si el state no está, el
// backend lo crea con la clave.
func TestNoctaliaSetCreaElStateSiNoExiste(t *testing.T) {
	backend, state := newNoctaliaBackend(t, noctaliaFake)
	if err := os.Remove(state); err != nil {
		t.Fatal(err)
	}

	result, err := backend.NoctaliaSet("bar.position", `"bottom"`)
	if err != nil {
		t.Fatalf("NoctaliaSet: %v", err)
	}
	if !result.Persisted {
		t.Fatalf("resultado = %+v", result)
	}
	content, err := os.ReadFile(state)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(content), `position = "bottom"`) {
		t.Fatalf("no creó el state con el valor:\n%s", content)
	}
	if result.Backup != "" {
		t.Fatalf("hizo backup de un archivo que no existía: %+v", result)
	}
}

// TestNoctaliaSetEscribeTiposNoEscalares (H-06): un valor que no es string
// va al state como JSON compacto.
func TestNoctaliaSetEscribeTiposNoEscalares(t *testing.T) {
	backend, state := newNoctaliaBackend(t, noctaliaFake)

	if _, err := backend.NoctaliaSet("bar.order", `["top","bottom"]`); err != nil {
		t.Fatalf("NoctaliaSet: %v", err)
	}
	content, err := os.ReadFile(state)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(string(content), `order = ["top", "bottom"]`) {
		t.Fatalf("no escribió el array:\n%s", content)
	}
}

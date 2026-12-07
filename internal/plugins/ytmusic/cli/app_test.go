package ytmusiccli

import (
	"bytes"
	"encoding/json"
	"strings"
	"testing"
)

// Tests de la app: los dos streams son buffers, así que el test mira lo que
// el usuario ve y no sólo el código de salida.
//
// La app se arma con `newApp` y se despacha por `run`: `Run` (la función que
// llama el binario) arma la app leyendo `os.Stdout`/`os.Stderr` en cada
// llamada, y ese camino ya lo fijan los tests de `root_test.go`.

// appDePrueba arma una app con un buffer por stream.
func appDePrueba() (*app, *bytes.Buffer, *bytes.Buffer) {
	out := &bytes.Buffer{}
	err := &bytes.Buffer{}
	return newApp(out, err), out, err
}

// TestAppSinArgsMuestraElUsoEnOut: sin comando se imprime el uso y se sale
// con 2. El uso va a stdout: es la ayuda, no un error.
func TestAppSinArgsMuestraElUsoEnOut(t *testing.T) {
	app, out, err := appDePrueba()
	if code := app.run(nil); code != 2 {
		t.Errorf("código = %d, quería 2", code)
	}
	if !strings.Contains(out.String(), "uso:") {
		t.Errorf("stdout = %q, quería el texto de uso", out.String())
	}
	if err.Len() != 0 {
		t.Errorf("stderr = %q, sin comando no hay error que informar", err.String())
	}
}

// TestAppComandoDesconocidoEscribeEnStderr: un comando inválido se anuncia en
// stderr y deja el código 2, y el uso va a stdout.
func TestAppComandoDesconocidoEscribeEnStderr(t *testing.T) {
	app, out, err := appDePrueba()
	if code := app.run([]string{"inventado"}); code != 2 {
		t.Errorf("código = %d, quería 2", code)
	}
	if !strings.Contains(err.String(), "comando desconocido: inventado") {
		t.Errorf("stderr = %q, quería que anuncie el comando desconocido", err.String())
	}
	if !strings.Contains(out.String(), "uso:") {
		t.Errorf("stdout = %q, quería el texto de uso", out.String())
	}
}

// TestAppStatusJSONEscribeEnOut: el JSON sale por stdout y stderr queda
// vacío. Sin `player.json` el estado es "parado", no un error.
func TestAppStatusJSONEscribeEnOut(t *testing.T) {
	app, out, err := appDePrueba()
	if code := app.run([]string{"status", "--json", "--data-dir", t.TempDir()}); code != 0 {
		t.Errorf("código = %d, quería 0", code)
	}
	if err.Len() != 0 {
		t.Errorf("stderr = %q, quería vacío", err.String())
	}
	var estado map[string]any
	if err := json.Unmarshal(out.Bytes(), &estado); err != nil {
		t.Fatalf("stdout = %q, no es JSON: %v", out.String(), err)
	}
	if estado["playing"] != false {
		t.Errorf("playing = %v, quería false", estado["playing"])
	}
	if _, ok := estado["socket"]; !ok {
		t.Errorf("el JSON no trae la clave socket: %v", estado)
	}
}

// TestAppErrorJSONVaAOutYElTextoAErr: con `--json` el error sale como JSON en
// stdout (lo que lee el panel) y como texto en stderr (lo que lee el humano).
func TestAppErrorJSONVaAOutYElTextoAErr(t *testing.T) {
	app, out, err := appDePrueba()
	if code := app.run([]string{"queue", "--json", "--data-dir", t.TempDir()}); code != 1 {
		t.Errorf("código = %d, quería 1", code)
	}
	var payload map[string]string
	if err := json.Unmarshal(out.Bytes(), &payload); err != nil {
		t.Fatalf("stdout = %q, no es JSON: %v", out.String(), err)
	}
	if payload["error"] == "" {
		t.Errorf("el JSON de error va vacío: %v", payload)
	}
	if !strings.HasPrefix(err.String(), "error: ") {
		t.Errorf("stderr = %q, quería que empiece con \"error: \"", err.String())
	}
	if !strings.Contains(err.String(), payload["error"]) {
		t.Errorf("stderr = %q y el JSON dice %q: el texto tiene que repetir el error", err.String(), payload["error"])
	}
}

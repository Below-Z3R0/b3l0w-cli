package wecli

// Tests de borde de los comandos `we apply/stop/status`: JSON inválido en
// --opts/--props, valores hostiles en el argv, flags que se comen un valor y
// pidfiles corruptos.
//
// Todo corre con WE_STATE_DIR temporal, un /proc aislado y stubs en el PATH:
// ningún `apply` real ni barrido del /proc del usuario.

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestEdgeApplyOptsJSONInvalido(t *testing.T) {
	casos := []struct{ nombre, opts string }{
		{"null", "null"},
		{"array", "[1]"},
		{"numero", "30"},
		{"string", `"x"`},
		{"objeto roto", `{"fps":`},
		{"float desbordado", `{"fps":1e309}`},
		{"vacío", ""},
	}
	for _, c := range casos {
		t.Run(c.nombre, func(t *testing.T) {
			estadoTemporal(t)
			code, out, errOut := correr(t, "apply", "--id", "1", "--output", "eDP-1", "--opts", c.opts)
			if code != 1 {
				t.Fatalf("opts=%q: exit = %d (stdout %q), quería 1", c.opts, code, out)
			}
			if !strings.Contains(errOut, "--opts") {
				t.Fatalf("opts=%q: stderr = %q, quería el error de --opts", c.opts, errOut)
			}
		})
	}
}

func TestEdgeApplyOptsInvalidasNoLleganAlArgv(t *testing.T) {
	casos := []struct {
		nombre  string
		opts    string
		flag    string
		warning string // "" si el valor se ignora sin avisar (null)
	}{
		{"fps negativo", `{"fps":-1}`, "--fps", "fps"},
		{"fps 241", `{"fps":241}`, "--fps", "fps"},
		{"fps texto", `{"fps":"30"}`, "--fps", "fps"},
		{"fps null", `{"fps":null}`, "--fps", ""},
		{"volume 150", `{"volume":150}`, "--volume", "volume"},
		{"scaling inválido", `{"scaling":"zoom"}`, "--scaling", "scaling"},
		{"bool texto", `{"silent":"yes"}`, "--silent", "silent"},
		{"clave con basura", `{"fps;rm -rf /":1}`, "", "fps;rm -rf /"},
	}
	for _, c := range casos {
		t.Run(c.nombre, func(t *testing.T) {
			_, dump := stubMotor(t)
			estadoTemporal(t)
			code, out, errOut := correr(t, "apply", "--id", "1", "--output", "eDP-1", "--opts", c.opts, "--json")
			if code != 0 {
				t.Fatalf("exit = %d, stderr = %s", code, errOut)
			}
			b, err := os.ReadFile(dump)
			if err != nil {
				t.Fatalf("argv del stub: %v", err)
			}
			if c.flag != "" && strings.Contains(string(b), c.flag) {
				t.Fatalf("opts=%q: el argv se llevó %s:\n%s", c.opts, c.flag, b)
			}
			if strings.Contains(string(b), "rm -rf") {
				t.Fatalf("opts=%q: una clave hostil llegó al argv:\n%s", c.opts, b)
			}
			var res struct {
				Warnings []string `json:"warnings"`
			}
			if err := json.Unmarshal([]byte(out), &res); err != nil {
				t.Fatalf("json %q: %v", out, err)
			}
			if c.warning == "" {
				if len(res.Warnings) != 0 {
					t.Fatalf("opts=%q: warnings = %v, quería vacío", c.opts, res.Warnings)
				}
				return
			}
			if strings.Join(res.Warnings, ",") != c.warning {
				t.Fatalf("opts=%q: warnings = %v, quería [%s]", c.opts, res.Warnings, c.warning)
			}
		})
	}
}

func TestEdgeApplyPropsJSONInvalido(t *testing.T) {
	estadoTemporal(t)
	for _, props := range []string{"null", "[]", "12", `{"a":1e309}`, `{"a":`} {
		code, out, errOut := correr(t, "apply", "--id", "1", "--output", "eDP-1", "--props", props)
		if code != 1 {
			t.Fatalf("props=%q: exit = %d (stdout %q), quería 1", props, code, out)
		}
		if !strings.Contains(errOut, "--props") {
			t.Fatalf("props=%q: stderr = %q", props, errOut)
		}
	}

	_, dump := stubMotor(t)
	code, _, errOut := correr(t, "apply", "--id", "1", "--output", "eDP-1",
		"--props", `{"escalar":"v","lista":[1],"nulo":null}`, "--json")
	if code != 0 {
		t.Fatalf("props no escalares: exit = %d, stderr = %s", code, errOut)
	}
	b, err := os.ReadFile(dump)
	if err != nil {
		t.Fatalf("argv del stub: %v", err)
	}
	quiero := "--set-property\nescalar=v"
	if strings.Count(string(b), "--set-property") != 1 || !strings.Contains(string(b), quiero) {
		t.Fatalf("argv = %q, quería sólo la propiedad escalar", b)
	}
}

func TestEdgeApplyOutputVacioFalla(t *testing.T) {
	estadoTemporal(t)
	for _, args := range [][]string{
		{"apply", "--id", "1", "--output="},
		{"apply", "--id", "1", "--output", ""},
		{"apply", "--id", "1", "--output", "   "},
	} {
		code, out, errOut := correr(t, args...)
		if code != 1 {
			t.Fatalf("%v: exit = %d (stdout %q), quería 1", args, code, out)
		}
		if !strings.Contains(errOut, "salida") {
			t.Fatalf("%v: stderr = %q, quería el error de --output", args, errOut)
		}
	}
}

// TestEdgeStopNoTragaUnFlagComoValor: `--output --json` toma el flag como
// nombre de salida: exit 0, JSON apagado y nada hecho. Un valor que empieza con
// `--` no puede ser una salida.
// BUG: cli/stop.go:31-40 y cli/status.go:27-37.
func TestEdgeStopNoTragaUnFlagComoValor(t *testing.T) {
	estadoTemporal(t)
	for _, args := range [][]string{
		{"stop", "--output", "--json"},
		{"status", "--output", "--json"},
		{"stop", "--output", "--output"},
	} {
		code, out, errOut := correr(t, args...)
		if code != 1 {
			t.Fatalf("%v: exit = %d (stdout %q, stderr %q); --json se tragó como salida (cli/stop.go:31-40)", args, code, out, errOut)
		}
	}
}

func TestEdgeStatusPidfileCorruptoNoFalla(t *testing.T) {
	dir := estadoTemporal(t)
	roto := filepath.Join(dir, "eDP-1-12345678.json")
	escribirArchivo(t, roto, `{"pid": "no", "output": `)

	code, out, errOut := correr(t, "status", "--json")
	if code != 0 || strings.TrimSpace(out) != `{"ok":true,"items":[]}` {
		t.Fatalf("status: exit = %d, out = %q, stderr = %q", code, out, errOut)
	}
	code, out, errOut = correr(t, "stop", "--json")
	if code != 0 || strings.TrimSpace(out) != `{"ok":true,"stopped":[],"swept":0}` {
		t.Fatalf("stop: exit = %d, out = %q, stderr = %q", code, out, errOut)
	}
	if _, err := os.Stat(roto); err != nil {
		t.Fatalf("un pidfile corrupto no es una baja: %v", err)
	}
}

func TestEdgeStopSalidaConEspacios(t *testing.T) {
	stubMotor(t)
	estadoTemporal(t)

	code, out, errOut := correr(t, "apply", "--id", "1", "--output", "eDP 1", "--json")
	if code != 0 {
		t.Fatalf("apply: exit = %d, stderr = %s", code, errOut)
	}
	if !strings.Contains(out, `"output":"eDP 1"`) {
		t.Fatalf("apply = %q", out)
	}
	code, out, errOut = correr(t, "stop", "--output", "eDP 1", "--json")
	if code != 0 {
		t.Fatalf("stop: exit = %d, stderr = %s", code, errOut)
	}
	if !strings.Contains(out, `"stopped":[{"output":"eDP 1"`) {
		t.Fatalf("stop = %q: la salida con espacio no se dio de baja", out)
	}
	if code, out, _ := correr(t, "status", "--json"); code != 0 || strings.TrimSpace(out) != `{"ok":true,"items":[]}` {
		t.Fatalf("status final = %q (exit %d)", out, code)
	}
}

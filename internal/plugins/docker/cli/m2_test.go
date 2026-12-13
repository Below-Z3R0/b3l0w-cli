package dockercli

import (
	"errors"
	"strings"
	"testing"

	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins/docker"
)

// M2: en modo --json el error también va a stderr.
//
// El front descarta stdout cuando el código de salida no es 0 y muestra
// "exit N: " + stderr: sin esto, toda acción fallida llegaba al front como
// un error sin texto.
func TestSalidaJSONMandaElErrorAStderr(t *testing.T) {
	res := docker.Action{OK: false, Command: "docker stop web", Output: "no such container"}
	err := errors.New("Error response from daemon: No such container: web")
	var salida string
	codigo := 0
	stderr := capturaStderr(t, func() {
		salida = capturaStdout(t, func() {
			codigo = salidaJSON(res, err, true)
		})
	})
	if codigo != 1 {
		t.Errorf("código = %d, quería 1 (el código no cambia)", codigo)
	}
	if !strings.Contains(stderr, "No such container") {
		t.Errorf("stderr = %q, quería el mensaje del error", stderr)
	}
	if !strings.Contains(salida, `"ok":false`) {
		t.Errorf("stdout = %q, quería el JSON con ok:false", salida)
	}
}

// M2: mismo motivo en exec: el error del comando va también a stderr.
func TestImprimirExecMandaElErrorAStderr(t *testing.T) {
	res := docker.ExecResult{Exit: 3, Output: "OUT"}
	err := errors.New("OUT")
	var salida string
	codigo := 0
	stderr := capturaStderr(t, func() {
		salida = capturaStdout(t, func() {
			codigo = imprimirExec(res, err, true)
		})
	})
	if codigo != 1 {
		t.Errorf("código = %d, quería 1", codigo)
	}
	if !strings.Contains(stderr, "OUT") {
		t.Errorf("stderr = %q, quería la salida del comando", stderr)
	}
	if !strings.Contains(salida, `"exit":3`) {
		t.Errorf("stdout = %q", salida)
	}
}

// B2: el archivo de log se recorta cuando pasa del tope.

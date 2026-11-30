package dockercli

import (
	"context"
	"encoding/json"
	"strings"
	"testing"

	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins/docker"
)

// conMotorLimpio restaura el motor activo y el prefijo de los comandos: Run
// los deja con el último --engine y un test posterior vería "podman".
func conMotorLimpio(t *testing.T) {
	t.Helper()
	anteriorMotor := motorActivo
	anteriorPrefijo := docker.CommandPrefix
	t.Cleanup(func() {
		motorActivo = anteriorMotor
		docker.CommandPrefix = anteriorPrefijo
	})
}

func TestSacarMotorEnCualquierPosicion(t *testing.T) {
	casos := []struct {
		nombre    string
		args      []string
		quiere    string
		encontro  bool
		restantes []string
	}{
		{"con igual", []string{"snapshot", "--engine=podman", "--json"}, "podman", true, []string{"snapshot", "--json"}},
		{"con espacio", []string{"--engine", "docker", "snapshot"}, "docker", true, []string{"snapshot"}},
		{"sin flag", []string{"snapshot", "--json"}, "", false, []string{"snapshot", "--json"}},
		{"sin valor", []string{"snapshot", "--engine"}, "", true, []string{"snapshot"}},
	}
	for _, caso := range casos {
		resto, valor, hay := sacarMotor(caso.args)
		if hay != caso.encontro || valor != caso.quiere {
			t.Errorf("%s: hay=%v valor=%q, quería hay=%v valor=%q", caso.nombre, hay, valor, caso.encontro, caso.quiere)
		}
		if strings.Join(resto, " ") != strings.Join(caso.restantes, " ") {
			t.Errorf("%s: resto = %v, quería %v", caso.nombre, resto, caso.restantes)
		}
	}
}

func TestResolverMotor(t *testing.T) {
	casos := []struct {
		valor  string
		hay    bool
		nombre string
		todos  bool
		error  bool
	}{
		{"docker", true, "docker", false, false},
		{"podman", true, "podman", false, false},
		{"all", true, "docker", true, false},
		{"auto", true, "docker", false, false},
		{"", true, "", false, true},
		{"lxc", true, "", false, true},
		// Sin flag: auto, sin error.
		{"", false, "docker", false, false},
	}
	for _, caso := range casos {
		motor, todos, err := resolverMotor(caso.valor, caso.hay)
		if (err != nil) != caso.error {
			t.Errorf("%q: err = %v, quería error=%v", caso.valor, err, caso.error)
			continue
		}
		if caso.error {
			continue
		}
		if motor.Name != caso.nombre || todos != caso.todos {
			t.Errorf("%q: motor=%q todos=%v, quería %q %v", caso.valor, motor.Name, todos, caso.nombre, caso.todos)
		}
	}
}

func TestSnapshotPorMotorUsaSuRunner(t *testing.T) {
	conMotorLimpio(t)
	anteriorRunner := runner
	anteriorPodman := runnerPodman
	anteriorPorMotor := runnerPorMotor
	runner = func(ctx context.Context, args ...string) (string, error) { return "", nil }
	runnerPodman = func(ctx context.Context, args ...string) (string, error) { return "", nil }
	runnerPorMotor = func(ctx context.Context, args ...string) (string, error) { return "", nil }
	t.Cleanup(func() {
		runner = anteriorRunner
		runnerPodman = anteriorPodman
		runnerPorMotor = anteriorPorMotor
	})

	salida := capturaStdout(t, func() {
		if codigo := Run([]string{"snapshot", "--engine=podman", "--json"}); codigo != 0 {
			t.Errorf("código = %d, quería 0", codigo)
		}
	})
	var snap map[string]any
	if err := json.Unmarshal([]byte(strings.TrimSpace(salida)), &snap); err != nil {
		t.Fatalf("la salida no es JSON: %v (%q)", err, salida)
	}
	if snap["engine"] != "podman" {
		t.Errorf("engine = %v, quería podman", snap["engine"])
	}
	if snap["containers"] == nil {
		t.Error("containers no puede ser null")
	}
}

func TestEngineTodosSoloEnSnapshot(t *testing.T) {
	conMotorLimpio(t)
	anteriorRunner := runner
	anteriorPodman := runnerPodman
	anteriorPorMotor := runnerPorMotor
	runner = func(ctx context.Context, args ...string) (string, error) { return "", nil }
	runnerPodman = func(ctx context.Context, args ...string) (string, error) { return "", nil }
	runnerPorMotor = func(ctx context.Context, args ...string) (string, error) { return "", nil }
	t.Cleanup(func() {
		runner = anteriorRunner
		runnerPodman = anteriorPodman
		runnerPorMotor = anteriorPorMotor
	})

	if codigo := Run([]string{"start", "web", "--engine=all"}); codigo != 2 {
		t.Errorf("start con --engine=all: código = %d, quería 2", codigo)
	}
}

func TestEngineInvalidoDevuelveDos(t *testing.T) {
	salida := capturaStderr(t, func() {
		if codigo := Run([]string{"snapshot", "--engine=lxc"}); codigo != 2 {
			t.Errorf("código = %d, quería 2", codigo)
		}
	})
	if !strings.Contains(salida, "motor inválido") {
		t.Errorf("stderr = %q, quería el error de motor inválido", salida)
	}
}

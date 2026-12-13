package dockercli

import (
	"context"
	"os"
	"path/filepath"
	"sync"
	"testing"
	"time"
)

// runnerConPlazos anota cuánto le quedaba al contexto en cada llamada al
// runner: eso dice qué timeout usó el comando de verdad.
type runnerConPlazos struct {
	mu     sync.Mutex
	plazos []time.Duration
	ls     string
}

func (r *runnerConPlazos) run(ctx context.Context, args ...string) (string, error) {
	restante := time.Duration(0)
	if limite, ok := ctx.Deadline(); ok {
		restante = time.Until(limite)
	}
	r.mu.Lock()
	r.plazos = append(r.plazos, restante)
	r.mu.Unlock()
	if len(args) >= 2 && args[0] == "compose" && args[1] == "ls" {
		return r.ls, nil
	}
	return "", nil
}

func (r *runnerConPlazos) installing(t *testing.T) func() {
	t.Helper()
	anterior := runner
	anteriorPorMotor := runnerPorMotor
	runner = r.run
	runnerPorMotor = r.run
	return func() {
		runner = anterior
		runnerPorMotor = anteriorPorMotor
	}
}

// TestTimeoutPorComando es el A2: cada comando usa el timeout que le
// corresponde. Las lecturas cortan a los 60 s; las que mueven cosas (build,
// pull, push, exec, compose up/pull) tienen media hora. Con el plazo global
// de 60 s un build largo moría con "signal: killed" y el daemon seguía
// compilando.
func TestTimeoutPorComando(t *testing.T) {
	casos := []struct {
		nombre   string
		ejecutar func() int
		largo    bool
	}{
		{"build", func() int { return buildCmd([]string{"--tag", "x:1", "--context", "/tmp"}) }, true},
		{"pull", func() int { return pullCmd([]string{"alpine"}) }, true},
		{"push", func() int { return pushCmd([]string{"alpine"}) }, true},
		{"exec", func() int { return execCmd([]string{"--id", "abc123", "ls"}) }, true},
		{"compose up", func() int { return composeCmd([]string{"shop", "--action", "up"}) }, true},
		{"compose pull", func() int { return composeCmd([]string{"shop", "--action", "pull"}) }, true},
		{"snapshot", func() int { return snapshot([]string{}) }, false},
		{"stats", func() int { return statsCmd([]string{}) }, false},
		{"df", func() int { return dfCmd([]string{}) }, false},
		{"info", func() int { return infoCmd([]string{}) }, false},
		{"events", func() int { return eventsCmd([]string{}) }, false},
		{"inspect", func() int { return inspectCmd([]string{"abc123"}) }, false},
		{"logs", func() int { return logs([]string{"abc123"}) }, false},
		{"port", func() int { return portCmd([]string{"abc123"}) }, false},
		{"search", func() int { return searchCmd([]string{"nginx"}) }, false},
		{"compose-file", func() int { return composeFileCmd([]string{"shop"}) }, false},
	}
	for _, caso := range casos {
		t.Run(caso.nombre, func(t *testing.T) {
			archivo := filepath.Join(t.TempDir(), "compose.yaml")
			if err := os.WriteFile(archivo, []byte("services: {}\n"), 0o600); err != nil {
				t.Fatal(err)
			}
			g := &runnerConPlazos{ls: `[{"Name":"shop","Status":"running(1)","ConfigFiles":"` + archivo + `"}]`}
			restaurar := g.installing(t)
			defer restaurar()
			capturaStdout(t, func() { caso.ejecutar() })
			if len(g.plazos) == 0 {
				t.Fatal("el comando no llegó al runner: no hay timeout que verificar")
			}
			for _, plazo := range g.plazos {
				if caso.largo {
					if plazo < 25*time.Minute {
						t.Errorf("plazo = %v, quería el largo (30 min)", plazo)
					}
					continue
				}
				if plazo > 61*time.Second {
					t.Errorf("plazo = %v, quería el corto (60 s)", plazo)
				}
			}
		})
	}
}

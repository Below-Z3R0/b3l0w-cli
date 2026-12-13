package dockercli

import (
	"testing"
)

// TestComposeAceptaElVerboAntesDelProyecto: `compose up shop` es lo mismo
// que `compose shop --action up`. El panel usa la segunda forma, pero la
// primera es la de la línea de comandos de docker.
func TestComposeAceptaElVerboAntesDelProyecto(t *testing.T) {
	archivo := composeDePrueba(t)
	g := &runnerCompose{archivo: archivo}
	restaurar := conRunnerCompose(t, g)
	defer restaurar()
	capturaStdout(t, func() {
		if codigo := Run([]string{"compose", "up", "shop"}); codigo != 0 {
			t.Errorf("código = %d, quería 0", codigo)
		}
	})
	querido := "compose -p shop -f " + archivo + " up -d"
	if g.ultimo() != querido {
		t.Errorf("comando = %q, quería %q", g.ultimo(), querido)
	}
}

// TestComposeVerboSinProyectoFalla: `compose up` sin proyecto es un error
// de uso, no un stack llamado "up".
func TestComposeVerboSinProyectoFalla(t *testing.T) {
	if codigo := Run([]string{"compose", "up"}); codigo != 2 {
		t.Errorf("código = %d, quería 2", codigo)
	}
}

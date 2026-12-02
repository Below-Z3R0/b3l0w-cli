package we

// Guarda de los procesos hijos del pipeline de compatibilidad: Pdeathsig y
// baja por grupo. El punto 5 del contrato: si el padre muere, los hijos no
// pueden quedar huérfanos.

import (
	"os/exec"
	"runtime"
	"syscall"
	"time"
)

// guardedProc es un proceso hijo con Pdeathsig=SIGKILL. El hilo que lo lanza
// queda bloqueado (runtime.LockOSThread) hasta que el proceso termina: el
// kernel manda la señal cuando muere el hilo creador y no el proceso
// (go.dev/issue/27505), así que sin el bloqueo el hijo se lleva por delante
// un hilo libre del runtime.
type guardedProc struct {
	cmd  *exec.Cmd
	done chan struct{}
	err  error
}

// startGuarded lanza el comando con Pdeathsig y espera su salida en un hilo
// bloqueado. El SysProcAttr previo se conserva: setsid deja al hijo en su
// propio grupo, que es lo que baja el reaper.
func startGuarded(cmd *exec.Cmd) (*guardedProc, error) {
	if cmd.SysProcAttr == nil {
		cmd.SysProcAttr = &syscall.SysProcAttr{}
	}
	cmd.SysProcAttr.Pdeathsig = syscall.SIGKILL
	g := &guardedProc{cmd: cmd, done: make(chan struct{})}
	ready := make(chan error, 1)
	go func() {
		runtime.LockOSThread()
		defer runtime.UnlockOSThread()
		if err := cmd.Start(); err != nil {
			ready <- err
			close(g.done)
			return
		}
		ready <- nil
		// El Wait vive en el mismo hilo bloqueado: el hijo queda atado a
		// este proceso hasta que termina.
		g.err = cmd.Wait()
		close(g.done)
	}()
	if err := <-ready; err != nil {
		return nil, err
	}
	return g, nil
}

// wait espera a que el proceso termine y devuelve su error de salida.
func (g *guardedProc) wait() error {
	if g == nil {
		return nil
	}
	<-g.done
	return g.err
}

// pid devuelve el pid del proceso hijo.
func (g *guardedProc) pid() int {
	if g == nil || g.cmd == nil || g.cmd.Process == nil {
		return 0
	}
	return g.cmd.Process.Pid
}

// stop baja el proceso y todo su grupo: TERM, espera y KILL. Sólo toca el
// grupo del pid que este proceso lanzó; nunca se buscan procesos por patrón.
func (g *guardedProc) stop() {
	if g == nil || g.cmd == nil || g.cmd.Process == nil {
		return
	}
	pid := g.cmd.Process.Pid
	stopGroup(pid)
	select {
	case <-g.done:
	case <-time.After(2 * time.Second):
		_ = syscall.Kill(-pid, syscall.SIGKILL)
		_ = syscall.Kill(pid, syscall.SIGKILL)
		<-g.done
	}
}

// stopGroup baja un grupo entero: TERM al grupo y al pid, y KILL si no baja.
// El grupo es el del hijo (setsid): nunca se busca por patrón.
func stopGroup(pid int) {
	if pid <= 1 {
		return
	}
	_ = syscall.Kill(-pid, syscall.SIGTERM)
	_ = syscall.Kill(pid, syscall.SIGTERM)
}

// runGuarded ejecuta el comando con Pdeathsig: el hilo que lo lanza queda
// bloqueado mientras corre, así el hijo muere con el padre.
func runGuarded(cmd *exec.Cmd) error {
	if cmd.SysProcAttr == nil {
		cmd.SysProcAttr = &syscall.SysProcAttr{}
	}
	cmd.SysProcAttr.Pdeathsig = syscall.SIGKILL
	runtime.LockOSThread()
	defer runtime.UnlockOSThread()
	return cmd.Run()
}

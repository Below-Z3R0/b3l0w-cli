package we

// Specs del cierre de la revisión: el entorno headless no muta el global, el
// log de compat vive en el estado, la pausa se publica, el id del motor es
// numérico y el lock no cubre la espera de gracia.

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
	"time"
)

// TestWaylandEnvInForzaRuntime: el XDG_RUNTIME_DIR de la sesión privada va en
// el env del comando; el global del proceso no se toca.
func TestWaylandEnvInForzaRuntime(t *testing.T) {
	rt := t.TempDir()
	previo, tenia := os.LookupEnv("XDG_RUNTIME_DIR")
	env := waylandEnvIn("wayland-1", rt)
	var xdg, wl, display int
	for _, kv := range env {
		switch {
		case kv == "XDG_RUNTIME_DIR="+rt:
			xdg++
		case kv == "WAYLAND_DISPLAY=wayland-1":
			wl++
		case strings.HasPrefix(kv, "DISPLAY="):
			display++
		}
	}
	if xdg != 1 || wl != 1 || display != 0 {
		t.Fatalf("env = %v (xdg=%d wl=%d display=%d)", env, xdg, wl, display)
	}
	ahora, ok := os.LookupEnv("XDG_RUNTIME_DIR")
	if ok != tenia || ahora != previo {
		t.Fatalf("el global cambió: %q -> %q", previo, ahora)
	}
}

// TestCompatLogEnStateDir: el log de la conversión escribe en el estado real.
func TestCompatLogEnStateDir(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("WE_STATE_DIR", dir)
	f, err := compatLog("42", "engine")
	if err != nil {
		t.Fatalf("compatLog: %v", err)
	}
	f.Close()
	if _, err := os.Stat(filepath.Join(dir, "compat-42.engine.log")); err != nil {
		t.Fatalf("el log no quedó en el estado: %v", err)
	}
}

// TestProcPausedLeeState: SIGSTOP deja el proceso en T y SIGCONT lo limpia.
func TestProcPausedLeeState(t *testing.T) {
	cmd := exec.Command("sleep", "30")
	if err := cmd.Start(); err != nil {
		t.Skipf("sleep: %v", err)
	}
	pid := cmd.Process.Pid
	t.Cleanup(func() {
		_ = syscall.Kill(pid, syscall.SIGCONT)
		_ = syscall.Kill(pid, syscall.SIGKILL)
		_, _ = cmd.Process.Wait()
	})
	if procPaused(pid) {
		t.Fatal("arrancó en pausa")
	}
	if err := syscall.Kill(pid, syscall.SIGSTOP); err != nil {
		t.Fatalf("SIGSTOP: %v", err)
	}
	var pausado bool
	for i := 0; i < 50; i++ {
		if procPaused(pid) {
			pausado = true
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if !pausado {
		t.Fatal("SIGSTOP no se refleja en /proc/<pid>/status")
	}
	if err := syscall.Kill(pid, syscall.SIGCONT); err != nil {
		t.Fatalf("SIGCONT: %v", err)
	}
	for i := 0; i < 50 && procPaused(pid); i++ {
		time.Sleep(10 * time.Millisecond)
	}
	if procPaused(pid) {
		t.Fatal("SIGCONT dejó el proceso en pausa")
	}
}

// TestStatusExponePaused: el contrato publica `paused` en la fila de status.
func TestStatusExponePaused(t *testing.T) {
	estadoAislado(t)
	stubMotorVivo(t)
	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: "123", Output: "eDP-1", Wait: 10 * time.Millisecond})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })
	if err := syscall.Kill(res.PID, syscall.SIGSTOP); err != nil {
		t.Fatalf("SIGSTOP: %v", err)
	}
	var item ProcStatus
	for i := 0; i < 50; i++ {
		items, err := Status([]string{"eDP-1"})
		if err == nil && len(items) == 1 && items[0].Paused {
			item = items[0]
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if !item.Paused || !item.Alive {
		t.Fatalf("status = %+v, quería alive+paused", item)
	}
	_ = syscall.Kill(res.PID, syscall.SIGCONT)
}

// TestApplyIdEngineNoNumerico: el taller identifica la escena por número.
func TestApplyIdEngineNoNumerico(t *testing.T) {
	estadoAislado(t)
	if _, err := Apply(ApplyRequest{Kind: KindEngine, ID: "abc", Output: "eDP-1"}); err == nil || !strings.Contains(err.Error(), "numérico") {
		t.Fatalf("error = %v, quería el aviso de id numérico", err)
	}
}

// TestApplySueltaLockAntesDeLaEspera: un segundo apply no queda esperando la
// gracia del primero: el lock se suelta apenas el pidfile está escrito.
func TestApplySueltaLockAntesDeLaEspera(t *testing.T) {
	stubMotorVivo(t)
	dir := estadoAislado(t)
	hecho := make(chan error, 1)
	go func() {
		_, err := Apply(ApplyRequest{Kind: KindEngine, ID: "123", Output: "eDP-1", Wait: 700 * time.Millisecond})
		hecho <- err
	}()
	var st ProcState
	for i := 0; i < 100; i++ {
		got, err := decodeState(pidPath(dir, "eDP-1"))
		if err == nil && got.PID > 0 {
			st = got
			break
		}
		time.Sleep(10 * time.Millisecond)
	}
	if st.PID <= 0 {
		t.Fatal("Apply no escribió el pidfile")
	}
	t.Cleanup(func() { matarGrupo(t, st.PID) })
	f, err := os.OpenFile(filepath.Join(dir, "lock"), os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		t.Fatalf("abrir el lock: %v", err)
	}
	defer f.Close()
	if err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		t.Fatalf("el lock seguía tomado durante la espera: %v", err)
	}
	_ = syscall.Flock(int(f.Fd()), syscall.LOCK_UN)
	if err := <-hecho; err != nil {
		t.Fatalf("Apply: %v", err)
	}
}

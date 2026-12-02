package we

import (
	"os/exec"
	"syscall"
	"testing"
	"time"
)

func TestStartGuardedStop(t *testing.T) {
	cmd := exec.Command("sleep", "30")
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	g, err := startGuarded(cmd)
	if err != nil {
		t.Fatalf("startGuarded: %v", err)
	}
	pid := g.pid()
	if pid <= 1 {
		t.Fatalf("pid inválido: %d", pid)
	}
	g.stop()
	done := make(chan error, 1)
	go func() { done <- g.wait() }()
	select {
	case <-done:
	case <-time.After(3 * time.Second):
		t.Fatal("el hijo no terminó tras stop")
	}
	if groupAlive(pid) {
		t.Fatalf("el grupo %d sigue vivo", pid)
	}
}

func TestRunGuarded(t *testing.T) {
	cmd := exec.Command("true")
	if err := runGuarded(cmd); err != nil {
		t.Fatalf("runGuarded(true): %v", err)
	}
}

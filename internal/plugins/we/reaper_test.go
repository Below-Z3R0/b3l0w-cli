package we

import (
	"os"
	"os/exec"
	"path/filepath"
	"syscall"
	"testing"
	"time"
)

func TestCompatActiveRoundTrip(t *testing.T) {
	t.Setenv("WE_STATE_DIR", t.TempDir())
	a := CompatActive{PGID: 4242, ID: "3619810336", Started: 99}
	if err := SaveCompatActive(a); err != nil {
		t.Fatalf("save: %v", err)
	}
	got, ok := LoadCompatActive()
	if !ok || got.PGID != 4242 || got.ID != "3619810336" || got.Started != 99 {
		t.Fatalf("load = %+v ok=%v", got, ok)
	}
	if err := ClearCompatActive(); err != nil {
		t.Fatalf("clear: %v", err)
	}
	if _, ok := LoadCompatActive(); ok {
		t.Fatal("el pidfile sigue después de clear")
	}
}

func TestReapCompatOrphansBajaGrupo(t *testing.T) {
	t.Setenv("WE_STATE_DIR", t.TempDir())
	cmd := exec.Command("sleep", "30")
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if err := cmd.Start(); err != nil {
		t.Skipf("sleep: %v", err)
	}
	pgid := cmd.Process.Pid
	recogido := false
	t.Cleanup(func() {
		if recogido {
			return
		}
		_ = syscall.Kill(-pgid, syscall.SIGKILL)
		_, _ = cmd.Process.Wait()
	})
	if err := SaveCompatActive(CompatActive{PGID: pgid, ID: "test", Started: time.Now().Unix()}); err != nil {
		t.Fatalf("save: %v", err)
	}
	n, err := ReapCompatOrphans()
	if err != nil {
		t.Fatalf("reap: %v", err)
	}
	if n != 1 {
		t.Fatalf("reap bajó %d grupos, quería 1", n)
	}
	_ = cmd.Wait()
	recogido = true
	if groupAlive(pgid) {
		t.Fatalf("el grupo %d sigue vivo", pgid)
	}
	if _, ok := LoadCompatActive(); ok {
		t.Fatal("el pidfile quedó tras el reap")
	}
}

func TestReapCompatLimpiaTemporales(t *testing.T) {
	t.Setenv("WE_STATE_DIR", t.TempDir())
	t.Setenv("TMPDIR", t.TempDir())
	frames := filepath.Join(os.TempDir(), "we-compat-frames-prueba")
	rt := filepath.Join(os.TempDir(), "we-compat-rt-prueba")
	for _, dir := range []string{frames, rt} {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			t.Fatalf("mkdir %s: %v", dir, err)
		}
	}
	if _, err := ReapCompatOrphans(); err != nil {
		t.Fatalf("reap: %v", err)
	}
	for _, dir := range []string{frames, rt} {
		if _, err := os.Stat(dir); !os.IsNotExist(err) {
			t.Fatalf("%s sobrevivió al reaper", dir)
		}
	}
}

func TestReapCompatNoMataSuPropioGrupo(t *testing.T) {
	t.Setenv("WE_STATE_DIR", t.TempDir())
	if err := SaveCompatActive(CompatActive{PGID: os.Getpid(), ID: "test"}); err != nil {
		t.Fatalf("save: %v", err)
	}
	n, err := ReapCompatOrphans()
	if err != nil {
		t.Fatalf("reap: %v", err)
	}
	if n != 0 {
		t.Fatalf("reap bajó %d grupos, quería 0", n)
	}
}

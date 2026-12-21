package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// TestInstallProgramaPaqueteVaPorPacman: `b3l0w install kitty-shapes` no
// tiene que bajar el release de GitHub a ~/.local/bin si kitty-shapes es
// un paquete del repo: Install() deriva a pacman (InstallPackage). Antes
// se llamaba a InstallVerified de frente y dejaba kitty-shapes v1.0.2 en
// ~/.local/bin al lado de la 1.0.3 del paquete.
func TestInstallProgramaPaqueteVaPorPacman(t *testing.T) {
	dir := t.TempDir()
	logFile := filepath.Join(dir, "cmds.log")

	write := func(name, body string) {
		p := filepath.Join(dir, name)
		if err := os.WriteFile(p, []byte(body), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	write("pacman", "#!/bin/sh\n"+
		"printf '%s\\n' \"pacman $*\" >> \""+logFile+"\"\n"+
		"if [ \"$1\" = -Si ]; then echo 'Nombre : kitty-shapes'; exit 0; fi\n"+
		"if [ \"$1\" = -Qoq ]; then echo kitty-shapes; exit 0; fi\n"+
		"exit 0\n")
	write("sudo", "#!/bin/sh\nprintf '%s\\n' \"sudo $*\" >> \""+logFile+"\"\nexit 0\n")
	write("kitty-shapes", "#!/bin/sh\nif [ \"$1\" = version ]; then echo 'kitty-shapes v1.0.3'; exit 0; fi\nexit 0\n")

	t.Setenv("PATH", dir)
	t.Setenv("HOME", dir)
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(dir, "config"))

	if code := installCommand([]string{"kitty-shapes"}); code != 0 {
		t.Fatalf("install kitty-shapes: rc=%d, quería 0", code)
	}
	log, _ := os.ReadFile(logFile)
	texto := string(log)
	if !strings.Contains(texto, "sudo pacman -S --needed kitty-shapes") {
		t.Errorf("no fue por pacman: %q", texto)
	}
	if _, err := os.Stat(filepath.Join(dir, ".local", "bin", "kitty-shapes")); err == nil {
		t.Error("dejó un binario en ~/.local/bin aunque kitty-shapes es un paquete")
	}
}

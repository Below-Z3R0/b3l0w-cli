package main

import (
	"os"
	"path/filepath"
	"testing"
)

// TestExtensionPropagaCodigoDeSalida: si la extensión sale con código != 0
// (p. ej. la ayuda con exit 2), b3l0w tiene que devolver ESE código, no
// convertirlo en 1 con un "✗ exit status 2" de más. La extensión ya
// imprimió lo suyo por stdout/stderr.
func TestExtensionPropagaCodigoDeSalida(t *testing.T) {
	base := t.TempDir()
	dir := filepath.Join(base, "b3l0w", "plugins")
	if err := os.MkdirAll(dir, 0o700); err != nil {
		t.Fatal(err)
	}
	ext := filepath.Join(dir, "b3l0w-falla")
	if err := os.WriteFile(ext, []byte("#!/bin/sh\nexit 2\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("XDG_DATA_HOME", base)

	if got := run([]string{"falla"}); got != 2 {
		t.Errorf("run(extension que sale 2) = %d, quería 2", got)
	}

	ok := filepath.Join(dir, "b3l0w-bien")
	if err := os.WriteFile(ok, []byte("#!/bin/sh\nexit 0\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	if got := run([]string{"bien"}); got != 0 {
		t.Errorf("run(extension que sale 0) = %d, quería 0", got)
	}
}

package plugins

import (
	"os"
	"path/filepath"
	"testing"
)

// TestMaterializedDir usa el state de Noctalia bajo HOME.
func TestMaterializedDir(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	quiere := filepath.Join(home, ".local", "state", "noctalia", "plugins", "materialized", "b3l0w")
	if got := MaterializedDir("b3l0w"); got != quiere {
		t.Fatalf("MaterializedDir = %q, quería %q", got, quiere)
	}
}

// TestLintSinMaterializarNoFalla: si el source no dejó plugins en disco no
// hay nada que validar; no es un error de la actualización.
func TestLintSinMaterializarNoFalla(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	out, err := Lint("b3l0w")
	if err != nil {
		t.Fatalf("Lint sin directorio devolvió error: %v", err)
	}
	if out != "" {
		t.Errorf("Lint sin directorio devolvió salida %q", out)
	}
}

// TestLintApuntAlState: el lint corre sobre materialized/, no sobre el repo
// clonado. Se comprueba creando el directorio y verificando que Lint lo usa
// (falla por ausencia de noctalia, no por path inexistente).
func TestLintUsaElDirectorioMaterializado(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	dir := filepath.Join(home, ".local", "state", "noctalia", "plugins", "materialized", "b3l0w")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	// Sin `noctalia` en PATH, RunCombined devuelve error: eso prueba que
	// llegó a ejecutar el comando (y no que salió por el Stat).
	if _, err := Lint("b3l0w"); err == nil {
		t.Skip("noctalia está en PATH: este test sólo verifica el camino sin binario")
	}
}

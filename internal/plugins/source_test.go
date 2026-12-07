package plugins

import (
	"os"
	"path/filepath"
	"testing"
)

// escribirConfig deja un TOML en el state de Noctalia bajo un HOME temporal
// y devuelve ese HOME. AutoUpdate lee de os.UserHomeDir(), así que el test
// tiene que mover HOME, no pasarle una ruta.
func escribirConfig(t *testing.T, ruta, contenido string) {
	t.Helper()
	home := t.TempDir()
	t.Setenv("HOME", home)
	dir := filepath.Join(home, filepath.Dir(ruta))
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatalf("mkdir %s: %v", dir, err)
	}
	if err := os.WriteFile(filepath.Join(home, ruta), []byte(contenido), 0o644); err != nil {
		t.Fatalf("write %s: %v", ruta, err)
	}
}

// TestAutoUpdateAceptaElValorConComillas fija el formato que escribe
// Noctalia: auto_update = "none". El regex viejo sólo aceptaba true|false y
// devolvía "" — el doctor avisaba "no pude leer auto_update" con una config
// correcta.
func TestAutoUpdateAceptaElValorConComillas(t *testing.T) {
	const settings = ".local/state/noctalia/settings.toml"
	casos := []struct {
		nombre    string
		contenido string
		quiere    string
	}{
		{"string none", "[plugins]\nauto_update = \"none\"\n", "none"},
		{"string all", "auto_update = \"all\"\n", "all"},
		{"bool true", "auto_update = true\n", "true"},
		{"bool false", "auto_update = false\n", "false"},
		{"comentario al final", "auto_update = \"none\" # lo controla b3l0w\n", "none"},
		{"valor desconocido", "auto_update = \"daily\"\n", "daily"},
	}
	for _, c := range casos {
		t.Run(c.nombre, func(t *testing.T) {
			escribirConfig(t, settings, c.contenido)
			if got := AutoUpdate(); got != c.quiere {
				t.Errorf("AutoUpdate() = %q, quería %q", got, c.quiere)
			}
		})
	}
}

// TestAutoUpdateNoConfundePrefijos fija la razón del match exacto:
// auto_update_mode y auto_update_interval no son auto_update.
func TestAutoUpdateNoConfundePrefijos(t *testing.T) {
	escribirConfig(t, ".config/noctalia/config.toml",
		"auto_update_mode = \"all\"\nauto_update_interval = 30\n")
	if got := AutoUpdate(); got != "" {
		t.Errorf("AutoUpdate() = %q, quería \"\" (los prefijos no son la clave)", got)
	}
}

// TestAutoUpdateCaeAlConfigSiNoEstaEnElState fija la precedencia: el state
// manda, y el config es el fallback.
func TestAutoUpdateCaeAlConfigSiNoEstaEnElState(t *testing.T) {
	escribirConfig(t, ".config/noctalia/config.toml", "auto_update = \"all\"\n")
	if got := AutoUpdate(); got != "all" {
		t.Errorf("AutoUpdate() = %q, quería \"all\" del config", got)
	}
}

// TestAutoUpdateSinArchivos devuelve "" (el doctor lo trata como aviso, no
// como error).
func TestAutoUpdateSinArchivos(t *testing.T) {
	t.Setenv("HOME", t.TempDir())
	if got := AutoUpdate(); got != "" {
		t.Errorf("AutoUpdate() = %q, quería \"\"", got)
	}
}

package plugins

import (
	"os"
	"path/filepath"
	"strings"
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

// TestSourceLineOK fija qué línea de `noctalia msg plugins source list`
// describe el source que queremos: nombre b3l0w, tipo git y la URL del
// registry. La URL se acepta con "/" final o con ".git" (el source se
// puede haber escrito a mano con cualquiera de las dos formas).
func TestSourceLineOK(t *testing.T) {
	casos := []struct {
		nombre string
		linea  string
		quiere bool
	}{
		{"el registry", "b3l0w git https://github.com/Below-Z3R0/b3l0w-plugins", true},
		{"con .git", "b3l0w git https://github.com/Below-Z3R0/b3l0w-plugins.git", true},
		{"con barra final", "b3l0w git https://github.com/Below-Z3R0/b3l0w-plugins/", true},
		{"path local viejo", "b3l0w path /home/x/sources/b3l0w", false},
		{"otra URL", "b3l0w git https://github.com/otro/repo", false},
		{"otro source con la URL del registry", "official git https://github.com/Below-Z3R0/b3l0w-plugins", false},
		{"línea vacía", "", false},
	}
	for _, c := range casos {
		t.Run(c.nombre, func(t *testing.T) {
			if got := sourceLineOK(c.linea); got != c.quiere {
				t.Errorf("sourceLineOK(%q) = %v, quería %v", c.linea, got, c.quiere)
			}
		})
	}
}

// stubNoctalia mete un "noctalia" falso en el PATH: responde a
// `msg plugins source list` con las líneas dadas y registra todas las
// invocaciones en un log. Devuelve la ruta del log.
//
// Sólo usa builtins del shell: el PATH queda reducido al directorio temporal,
// así que el stub no puede depender de cat ni de ningún otro binario.
func stubNoctalia(t *testing.T, lineas []string) string {
	t.Helper()
	dir := t.TempDir()
	log := filepath.Join(dir, "cmds.log")
	list := filepath.Join(dir, "list.txt")
	contenido := strings.Join(lineas, "\n")
	if contenido != "" {
		contenido += "\n"
	}
	if err := os.WriteFile(list, []byte(contenido), 0o644); err != nil {
		t.Fatal(err)
	}
	script := "#!/bin/sh\n" +
		"printf '%s\\n' \"$*\" >> \"" + log + "\"\n" +
		"case \"$1 $2 $3 $4\" in\n" +
		"\"msg plugins source list\")\n" +
		"  while IFS= read -r l; do printf '%s\\n' \"$l\"; done < \"" + list + "\"\n" +
		"  ;;\n" +
		"esac\n" +
		"exit 0\n"
	if err := os.WriteFile(filepath.Join(dir, "noctalia"), []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", dir)
	return log
}

// TestEnsureSourceReparaUnSourcePath es el bug de H18: había un source
// "b3l0w" de tipo path (copia local vieja) y EnsureSource lo daba por
// bueno porque sólo miraba el nombre. Ahora tiene que sacarlo y
// registrar el de git contra el registry.
func TestEnsureSourceReparaUnSourcePath(t *testing.T) {
	log := stubNoctalia(t, []string{
		"official path ~/.config/noctalia/plugins/sources/official",
		"community path ~/.config/noctalia/plugins/sources/community",
		"b3l0w path ~/.config/noctalia/plugins/sources/b3l0w",
	})
	if err := EnsureSource(); err != nil {
		t.Fatalf("EnsureSource(): %v", err)
	}
	texto := leerLog(t, log)
	remove := "msg plugins source remove b3l0w"
	add := "msg plugins source add b3l0w git " + RegistryURL
	iRemove := strings.Index(texto, remove)
	iAdd := strings.Index(texto, add)
	if iRemove < 0 {
		t.Errorf("no sacó el source viejo; log:\n%s", texto)
	}
	if iAdd < 0 {
		t.Fatalf("no agregó el source de git; log:\n%s", texto)
	}
	if iRemove > iAdd {
		t.Errorf("agregó antes de sacar; log:\n%s", texto)
	}
}

// TestEnsureSourceReparaUnaURLVieja: el source es git pero apunta a otro
// repo (o a una URL con ".git"). También hay que repararlo.
func TestEnsureSourceReparaUnaURLVieja(t *testing.T) {
	log := stubNoctalia(t, []string{
		"b3l0w git https://github.com/otro/repo",
	})
	if err := EnsureSource(); err != nil {
		t.Fatalf("EnsureSource(): %v", err)
	}
	texto := leerLog(t, log)
	if !strings.Contains(texto, "msg plugins source remove b3l0w") {
		t.Errorf("no sacó el source viejo; log:\n%s", texto)
	}
	if !strings.Contains(texto, "msg plugins source add b3l0w git "+RegistryURL) {
		t.Errorf("no agregó el source de git; log:\n%s", texto)
	}
}

// TestEnsureSourceNoTocaElSourceBueno: si el source ya es el del
// registry, EnsureSource no tiene que hacer nada (ni remove ni add).
func TestEnsureSourceNoTocaElSourceBueno(t *testing.T) {
	log := stubNoctalia(t, []string{
		"official path ~/.config/noctalia/plugins/sources/official",
		"community path ~/.config/noctalia/plugins/sources/community",
		"b3l0w git " + RegistryURL,
	})
	if err := EnsureSource(); err != nil {
		t.Fatalf("EnsureSource(): %v", err)
	}
	texto := leerLog(t, log)
	if strings.Contains(texto, "source remove") || strings.Contains(texto, "source add") {
		t.Errorf("tocó un source que ya estaba bien; log:\n%s", texto)
	}
}

// leerLog devuelve el contenido del log de invocaciones del stub.
func leerLog(t *testing.T, ruta string) string {
	t.Helper()
	data, err := os.ReadFile(ruta)
	if err != nil {
		t.Fatalf("leer log %s: %v", ruta, err)
	}
	return string(data)
}

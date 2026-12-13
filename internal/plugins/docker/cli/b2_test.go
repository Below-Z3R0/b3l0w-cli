package dockercli

import (
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"
)

func TestRecortarSiSupera(t *testing.T) {
	dir := t.TempDir()
	archivo := filepath.Join(dir, "web.log")
	if err := os.WriteFile(archivo, []byte(strings.Repeat("x", 100)), 0o644); err != nil {
		t.Fatal(err)
	}
	recortado, err := recortarSiSupera(archivo, 1000)
	if err != nil {
		t.Fatal(err)
	}
	if recortado {
		t.Error("un archivo chico no debería recortarse")
	}
	if err := os.WriteFile(archivo, []byte(strings.Repeat("x", 5000)), 0o644); err != nil {
		t.Fatal(err)
	}
	recortado, err = recortarSiSupera(archivo, 1000)
	if err != nil {
		t.Fatal(err)
	}
	if !recortado {
		t.Error("un archivo que pasó del tope tiene que recortarse")
	}
	info, err := os.Stat(archivo)
	if err != nil {
		t.Fatal(err)
	}
	if info.Size() != 0 {
		t.Errorf("el archivo quedó en %d bytes, quería 0", info.Size())
	}
}

// B2: al arrancar se borran los logs huérfanos (sin seguimiento vivo) y se
// respetan los que están activos.
func TestLimpiarLogsHuerfanos(t *testing.T) {
	dir := t.TempDir()
	// Log con seguimiento vivo: no se toca.
	vivo := filepath.Join(dir, "vivo.log")
	if err := os.WriteFile(vivo, []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
	pidFile := filepath.Join(dir, "vivo.pid")
	contenido := strconv.Itoa(os.Getpid())
	if start, ok := leerStartTime(os.Getpid()); ok {
		contenido = contenido + " " + strconv.Itoa(start)
	}
	if err := os.WriteFile(pidFile, []byte(contenido), 0o644); err != nil {
		t.Fatal(err)
	}
	// Log huérfano: sin pidfile.
	huerfano := filepath.Join(dir, "huerfano.log")
	if err := os.WriteFile(huerfano, []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
	// Log huérfano: con pidfile de un proceso que ya no está.
	muerto := filepath.Join(dir, "muerto.log")
	if err := os.WriteFile(muerto, []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "muerto.pid"), []byte("999999 1"), 0o644); err != nil {
		t.Fatal(err)
	}
	// Los tres se envejecen: el podador sólo borra lo que tiene más de un
	// minuto, así que hay que hacerlos viejos para la prueba.
	viejo := time.Now().Add(-2 * tiempoLogHuerfano)
	for _, f := range []string{vivo, huerfano, muerto} {
		if err := os.Chtimes(f, viejo, viejo); err != nil {
			t.Fatal(err)
		}
	}
	borrados := limpiarLogsHuerfanos(dir)
	if borrados != 2 {
		t.Errorf("borrados = %d, quería 2", borrados)
	}
	if _, err := os.Stat(huerfano); !os.IsNotExist(err) {
		t.Error("el log sin pidfile tiene que borrarse")
	}
	if _, err := os.Stat(muerto); !os.IsNotExist(err) {
		t.Error("el log de un proceso muerto tiene que borrarse")
	}
	if _, err := os.Stat(vivo); err != nil {
		t.Errorf("el log con seguimiento vivo tiene que quedar: %v", err)
	}
}

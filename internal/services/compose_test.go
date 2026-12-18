package services

import (
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// TestEnsureComposeBajaDelRepoCuandoNoHayClon: en una instalación
// limpia el repo del servicio no está clonado en el home; el CLI baja
// el compose de GitHub al caché en vez de fallar con "no such file".
func TestEnsureComposeBajaDelRepoCuandoNoHayClon(t *testing.T) {
	t.Setenv("HOME", t.TempDir())

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/Below-Z3R0/b3l0w-seanime/main/compose.yaml" {
			w.Write([]byte("services:\n  seanime:\n    image: ghcr.io/below-z3r0/seanime:${IMAGE:-3.10.4}\n"))
			return
		}
		http.NotFound(w, r)
	}))
	defer srv.Close()
	old := rawBase
	rawBase = srv.URL
	defer func() { rawBase = old }()

	svc := Service{ID: "seanime", Repo: "Below-Z3R0/b3l0w-seanime"}
	dir, err := EnsureCompose(svc, "default")
	if err != nil {
		t.Fatalf("EnsureCompose: %v", err)
	}
	if dir != ComposeCacheDir(svc) {
		t.Errorf("dir = %q, quería el caché %q", dir, ComposeCacheDir(svc))
	}
	data, err := os.ReadFile(filepath.Join(dir, "compose.yaml"))
	if err != nil || !strings.Contains(string(data), "seanime") {
		t.Errorf("compose bajado = %q, %v", data, err)
	}
}

// TestEnsureComposeUsaElClonLocal: si el repo del servicio ya está
// clonado en el home, el compose sale de ahí y no se baja nada.
func TestEnsureComposeUsaElClonLocal(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	local := filepath.Join(home, "Documents", "Github", "b3l0w-seanime")
	if err := os.MkdirAll(local, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(local, "compose.yaml"), []byte("services: {}\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	svc := Service{ID: "seanime", Repo: "Below-Z3R0/b3l0w-seanime"}
	dir, err := EnsureCompose(svc, "default")
	if err != nil {
		t.Fatal(err)
	}
	if dir != local {
		t.Errorf("dir = %q, quería el clon local %q", dir, local)
	}
}

// TestDirsDeVolumenes: los bind-mounts del compose se expanden como
// compose (${VAR:-default} anidado) y solo quedan las rutas absolutas
// del host; los puertos y los volúmenes con nombre no son directorios.
func TestDirsDeVolumenes(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)

	dir := t.TempDir()
	compose := `services:
  app:
    image: x
    volumes:
      - ${SEANIME_HOME:-${HOME}/Services/seanime}/data:/data
      - ${VAULT_PATH:-${HOME}/Documents/Knowledge}:${VAULT_PATH:-${HOME}/Documents/Knowledge}:ro
      - named_vol:/var/lib/x
    ports:
      - "127.0.0.1:8080:8080"
volumes:
  named_vol: {}
`
	if err := os.WriteFile(filepath.Join(dir, "compose.yaml"), []byte(compose), 0o644); err != nil {
		t.Fatal(err)
	}

	got := dirsDeVolumenes(dir, []string{"compose.yaml"})
	quiero := []string{
		filepath.Join(home, "Services", "seanime", "data"),
		filepath.Join(home, "Documents", "Knowledge"),
	}
	if len(got) != len(quiero) {
		t.Fatalf("dirsDeVolumenes = %v, quería %v", got, quiero)
	}
	for i := range quiero {
		if got[i] != quiero[i] {
			t.Errorf("[%d] = %q, quería %q", i, got[i], quiero[i])
		}
	}
}

// TestPrepararDirectoriosCreaLosDelHost: en una instalación limpia el
// dir del bind-mount no existe; docker lo crearía como root y el
// contenedor (uid 1000) no podría escribir. prepararDirectorios lo crea
// antes del up, con el usuario actual.
func TestPrepararDirectoriosCreaLosDelHost(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	dir := t.TempDir()
	compose := "services:\n  app:\n    image: x\n    volumes:\n      - ${HOME}/Services/seanime/data:/data\n"
	if err := os.WriteFile(filepath.Join(dir, "compose.yaml"), []byte(compose), 0o644); err != nil {
		t.Fatal(err)
	}

	prepararDirectorios(dir, []string{"compose.yaml"})

	st, err := os.Stat(filepath.Join(home, "Services", "seanime", "data"))
	if err != nil || !st.IsDir() {
		t.Errorf("no se creó el dir del volumen: %v", err)
	}
}

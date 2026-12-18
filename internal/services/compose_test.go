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

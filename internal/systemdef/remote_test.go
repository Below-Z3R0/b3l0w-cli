package systemdef

import (
	"encoding/base64"
	"io"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestLoadRemote(t *testing.T) {
	t.Setenv("XDG_CACHE_HOME", t.TempDir())

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		io.WriteString(w, `{"version":1,"profiles":{"desktop":{"repo":["htop"]}}}`)
	}))
	defer srv.Close()

	old := apiURL
	apiURL = srv.URL
	defer func() { apiURL = old }()

	d, err := LoadRemote()
	if err != nil {
		t.Fatalf("LoadRemote: %v", err)
	}
	if got := len(d.Profiles["desktop"].Repo); got != 1 {
		t.Fatalf("esperaba 1 paquete, obtuve %d", got)
	}
}

func TestLoadRemoteFallback(t *testing.T) {
	t.Setenv("XDG_CACHE_HOME", t.TempDir())

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Error(w, "boom", http.StatusInternalServerError)
	}))
	defer srv.Close()

	old := apiURL
	apiURL = srv.URL
	defer func() { apiURL = old }()

	d, err := LoadRemote()
	if err != nil {
		t.Fatalf("LoadRemote debía caer al embed: %v", err)
	}
	if len(d.Profiles) == 0 {
		t.Fatal("esperaba la definición embebida")
	}
}

// TestLoadRemoteWrapper: la API a veces devuelve el envoltorio de
// contents con el contenido en base64 en vez del raw. Tiene que andar.
func TestLoadRemoteWrapper(t *testing.T) {
	t.Setenv("XDG_CACHE_HOME", t.TempDir())

	inner := `{"version":1,"profiles":{"desktop":{"repo":["zoxide"]}}}`
	env := `{"content":"` + base64.StdEncoding.EncodeToString([]byte(inner)) + `","encoding":"base64"}`
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		io.WriteString(w, env)
	}))
	defer srv.Close()

	old := apiURL
	apiURL = srv.URL
	defer func() { apiURL = old }()

	d, err := LoadRemote()
	if err != nil {
		t.Fatalf("LoadRemote: %v", err)
	}
	if got := d.Profiles["desktop"].Repo; len(got) != 1 || got[0] != "zoxide" {
		t.Fatalf("esperaba el repo con zoxide, obtuve %v", got)
	}
}

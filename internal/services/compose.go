package services

import (
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"time"

	"github.com/Below-Z3R0/b3l0w-cli/kit/paths"
)

// rawBase es la base de donde se bajan los compose cuando el repo del
// servicio no está clonado en el home. Variable para los tests.
var rawBase = "https://raw.githubusercontent.com"

// composeClient es el cliente HTTP para bajar los compose.
var composeClient = &http.Client{Timeout: 20 * time.Second}

// ComposeCacheDir es el caché de los compose bajados de GitHub: una
// instalación limpia no tiene el repo del servicio clonado en el home.
func ComposeCacheDir(svc Service) string {
	home := paths.Home()
	if home == "" {
		return ""
	}
	return filepath.Join(home, ".local", "state", "b3l0w", "services", "compose", svc.ID)
}

// EnsureCompose devuelve el directorio con los compose del servicio y
// se asegura de que estén. Si el clon local tiene el compose, ese es el
// directorio; si no (instalación limpia), baja de GitHub los archivos
// que el stack necesita al caché de compose.
func EnsureCompose(svc Service, variant string) (string, error) {
	dir := ServiceDir(svc)
	if dir == "" {
		return "", fmt.Errorf("%s: no pude resolver el directorio del compose", svc.ID)
	}
	for _, f := range ComposeFiles(svc, variant) {
		if _, err := os.Stat(filepath.Join(dir, f)); err == nil {
			continue
		}
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return "", err
		}
		data, err := fetchCompose(svc.Repo, f)
		if err != nil {
			return "", fmt.Errorf("%s: no pude obtener %s: %w", svc.ID, f, err)
		}
		if err := os.WriteFile(filepath.Join(dir, f), data, 0o644); err != nil {
			return "", err
		}
	}
	return dir, nil
}

// fetchCompose baja un archivo del repo del servicio. El manifiesto no
// dice la rama: se prueba main y después master.
func fetchCompose(repo, file string) ([]byte, error) {
	var lastErr error
	for _, branch := range []string{"main", "master"} {
		url := fmt.Sprintf("%s/%s/%s/%s", rawBase, repo, branch, file)
		resp, err := composeClient.Get(url)
		if err != nil {
			lastErr = err
			continue
		}
		body, rerr := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
		resp.Body.Close()
		if resp.StatusCode == http.StatusOK && rerr == nil {
			return body, nil
		}
		if rerr != nil {
			lastErr = rerr
		} else {
			lastErr = fmt.Errorf("%s: HTTP %d", url, resp.StatusCode)
		}
	}
	if lastErr == nil {
		lastErr = fmt.Errorf("%s: no encontrado", file)
	}
	return nil, lastErr
}

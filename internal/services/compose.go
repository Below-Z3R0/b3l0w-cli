package services

import (
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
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

// prepararDirectorios crea los directorios del host que el stack
// bind-montea (volumes con ruta absoluta). Docker los crea como root
// cuando faltan y el contenedor corre como uid 1000: en una instalación
// limpia el servicio arrancaba en restart-loop con "Permission denied"
// al escribir en /data. Los errores no cortan: lo peor que pasa es que
// docker cree el directorio como root, como antes.
func prepararDirectorios(dir string, files []string) {
	for _, d := range dirsDeVolumenes(dir, files) {
		_ = os.MkdirAll(d, 0o755)
	}
}

// dirsDeVolumenes lee los compose y devuelve las rutas del host
// (absolutas) de los bind-mounts de sus secciones volumes.
func dirsDeVolumenes(dir string, files []string) []string {
	var out []string
	for _, f := range files {
		data, err := os.ReadFile(filepath.Join(dir, f))
		if err != nil {
			continue
		}
		volIndent := -1
		for _, line := range strings.Split(string(data), "\n") {
			trim := strings.TrimSpace(line)
			if trim == "" || strings.HasPrefix(trim, "#") {
				continue
			}
			indent := len(line) - len(strings.TrimLeft(line, " \t"))
			if volIndent >= 0 && indent <= volIndent {
				volIndent = -1
			}
			if strings.HasPrefix(trim, "volumes:") {
				volIndent = indent
				continue
			}
			if volIndent < 0 || !strings.HasPrefix(trim, "- ") {
				continue
			}
			item := strings.Trim(strings.TrimSpace(strings.TrimPrefix(trim, "- ")), `"'`)
			host := strings.TrimSpace(expandirCompose(primerCampo(item)))
			if strings.HasPrefix(host, "/") {
				out = append(out, host)
			}
		}
	}
	return out
}

// primerCampo corta un item de volume en el primer ':' que no está
// dentro de ${...}: "${VAR:-${HOME}/x}/data:/data" → "${VAR:-${HOME}/x}/data".
func primerCampo(item string) string {
	depth := 0
	for i := 0; i < len(item); i++ {
		switch item[i] {
		case '{':
			depth++
		case '}':
			if depth > 0 {
				depth--
			}
		case ':':
			if depth == 0 {
				return item[:i]
			}
		}
	}
	return item
}

// expandirCompose expande ${VAR:-default} (anidado) y $VAR con el
// entorno actual, como hace compose con el .env del proyecto.
func expandirCompose(s string) string {
	var b strings.Builder
	for i := 0; i < len(s); {
		if s[i] != '$' {
			b.WriteByte(s[i])
			i++
			continue
		}
		if i+1 < len(s) && s[i+1] == '{' {
			depth, j := 0, i+1
			for ; j < len(s); j++ {
				if s[j] == '{' {
					depth++
				} else if s[j] == '}' {
					depth--
					if depth == 0 {
						break
					}
				}
			}
			if j >= len(s) {
				b.WriteString(s[i:])
				return b.String()
			}
			expr := s[i+2 : j]
			if k := strings.Index(expr, ":-"); k >= 0 {
				if v := os.Getenv(expr[:k]); v != "" {
					b.WriteString(v)
				} else {
					b.WriteString(expandirCompose(expr[k+2:]))
				}
			} else {
				b.WriteString(os.Getenv(expr))
			}
			i = j + 1
			continue
		}
		j := i + 1
		for j < len(s) && (s[j] == '_' || s[j] >= 'a' && s[j] <= 'z' || s[j] >= 'A' && s[j] <= 'Z' || s[j] >= '0' && s[j] <= '9') {
			j++
		}
		if j > i+1 {
			b.WriteString(os.Getenv(s[i+1 : j]))
			i = j
			continue
		}
		b.WriteByte(s[i])
		i++
	}
	return b.String()
}

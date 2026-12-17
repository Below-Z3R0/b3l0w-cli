package systemdef

import (
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// apiURL es la API de contenidos: raw cachea y no acepta query strings.
// Es variable para poder apuntar a un httptest en los tests.
var apiURL = "https://api.github.com/repos/Below-Z3R0/b3l0w/contents/system.json"

const (
	remoteTimeout = 5 * time.Second
	cacheTTL      = time.Hour
	maxRemoteSize = 1 << 20 // 1 MiB
)

// LoadRemote lee la definición del repo de distribución.
//
// Orden: cache fresco -> red -> cache viejo -> Builtin(). Así el CLI
// sigue funcionando sin red y no depende de un release para cambiar
// un perfil.
func LoadRemote() (*Definition, error) {
	cache := cachePath()

	if data, fresh := readCache(cache); fresh {
		if d, err := parse(data); err == nil {
			return d, nil
		}
	}

	client := &http.Client{Timeout: remoteTimeout}
	if data, err := remoteGet(client); err == nil {
		if d, perr := parse(data); perr == nil {
			_ = writeCache(cache, data) // el caché es una comodidad, no la fuente
			return d, nil
		}
	}

	// Sin red o respuesta inválida: cache viejo, después el embed.
	if data, err := os.ReadFile(cache); err == nil {
		if d, perr := parse(data); perr == nil {
			return d, nil
		}
	}
	return Builtin()
}

// RemoteBytes baja el system.json sin cache.
func RemoteBytes() ([]byte, error) {
	client := &http.Client{Timeout: remoteTimeout}
	return remoteGet(client)
}

// remoteGet pide el archivo a la API con Accept raw.
func remoteGet(client *http.Client) ([]byte, error) {
	req, err := http.NewRequest(http.MethodGet, apiURL, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Accept", "application/vnd.github.raw+json")
	req.Header.Set("User-Agent", "b3l0w")
	req.Header.Set("X-GitHub-Api-Version", "2022-11-28")

	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("system.json remoto: HTTP %d", resp.StatusCode)
	}
	body, err := io.ReadAll(io.LimitReader(resp.Body, maxRemoteSize))
	if err != nil {
		return nil, err
	}
	// La API de contents a veces ignora el Accept raw y devuelve el
	// envoltorio JSON con el contenido en base64 ({"content": "...",
	// "encoding": "base64"}). Es el mismo archivo: se decodifica.
	if raw := decodeContentsWrapper(body); raw != nil {
		return raw, nil
	}
	return body, nil
}

// decodeContentsWrapper desempaqueta la respuesta de
// /repos/.../contents/<archivo> si vino así. nil si no es ese formato.
func decodeContentsWrapper(body []byte) []byte {
	var w struct {
		Content  string `json:"content"`
		Encoding string `json:"encoding"`
	}
	if json.Unmarshal(body, &w) != nil || w.Encoding != "base64" || w.Content == "" {
		return nil
	}
	compact := strings.Map(func(r rune) rune {
		if r == '\n' || r == '\r' || r == ' ' || r == '\t' {
			return -1
		}
		return r
	}, w.Content)
	out, err := base64.StdEncoding.DecodeString(compact)
	if err != nil {
		return nil
	}
	return out
}

// BuiltinBytes devuelve el system.json embebido.
func BuiltinBytes() []byte { return builtin }

func cachePath() string {
	dir, err := os.UserCacheDir()
	if err != nil {
		dir = os.TempDir()
	}
	return filepath.Join(dir, "b3l0w", "system.json")
}

func readCache(path string) ([]byte, bool) {
	fi, err := os.Stat(path)
	if err != nil || time.Since(fi.ModTime()) > cacheTTL {
		return nil, false
	}
	data, err := os.ReadFile(path)
	return data, err == nil
}

// writeCache deja una copia local. Devuelve el error: un disco lleno no
// se arregla solo, y el llamador decide si el caché es crítico o no.
func writeCache(path string, data []byte) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	return os.WriteFile(path, data, 0o644)
}

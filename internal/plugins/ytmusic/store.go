package ytmusic

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// DataDir resuelve el directorio de datos del plugin. Mismo criterio que el
// resto de b3l0w: flag explícito, si no el state dir de Noctalia.
func DataDir(explicit string) string {
	if explicit != "" {
		return explicit
	}
	// El state dir explícito de Noctalia manda sobre el HOME: es lo que
	// corresponde cuando el plugin corre con su propio HOME.
	stateHome := os.Getenv("NOCTALIA_STATE_HOME")
	if stateHome == "" {
		home, err := os.UserHomeDir()
		if err != nil || home == "" {
			// Sin HOME no hay state dir. Devolver "" hacía que TODAS las
			// rutas quedaran relativas al directorio de trabajo del
			// proceso: el player.json y las sesiones se leían del CWD
			// (T4). El temporal del sistema es un fallback que no está
			// vacío.
			stateHome = os.TempDir()
		} else {
			stateHome = filepath.Join(home, ".local", "state")
		}
	}
	return filepath.Join(stateHome, "noctalia", "plugins", "data", "b3l0w", "ytmusic")
}

// EnsureDir crea el directorio con permisos de dueño. MPV y el socket IPC viven
// acá, así que no puede quedar legible por otros.
//
// MkdirAll no cambia los permisos de un directorio que YA existía: un dataDir
// de una corrida anterior puede quedar en 0755 y dejar el socket de mpv
// legible por otros (Y8). Por eso, después de crear, se ajustan los permisos.
func EnsureDir(dir string) error {
	if dir == "" {
		return fmt.Errorf("directorio de datos vacío")
	}
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return err
	}
	if err := os.Chmod(dir, 0o700); err != nil {
		return fmt.Errorf("ajustando permisos de %s: %w", dir, err)
	}
	return nil
}

func nowUnix() int64 { return time.Now().Unix() }

// songDedup quita repetidos preservando el orden: las radios devuelven el seed
// al principio y otra vez más abajo.
func songDedup(in []Song) []Song {
	seen := make(map[string]bool, len(in))
	out := make([]Song, 0, len(in))
	for _, song := range in {
		if song.VideoID == "" || seen[song.VideoID] {
			continue
		}
		seen[song.VideoID] = true
		out = append(out, song)
	}
	return out
}

// writeJSON escribe un archivo de estado de forma atómica: un `next` puede leer
// la sesión mientras otra llamada la reescribe.
//
// El temporal se crea con os.CreateTemp para que cada escritor tenga el suyo.
// Con un `.tmp` de nombre fijo dos escritores concurrentes se pisaban: uno
// renombraba primero y al otro el rename le daba ENOENT, perdiendo su
// actualización (Y5).
func writeJSON(path string, value any) error {
	raw, err := json.Marshal(value)
	if err != nil {
		return err
	}
	tmp, err := os.CreateTemp(filepath.Dir(path), filepath.Base(path)+".*.tmp")
	if err != nil {
		return err
	}
	name := tmp.Name()
	cleanup := func() { _ = os.Remove(name) }
	if _, err := tmp.Write(raw); err != nil {
		_ = tmp.Close()
		cleanup()
		return err
	}
	if err := tmp.Close(); err != nil {
		cleanup()
		return err
	}
	if err := os.Rename(name, path); err != nil {
		cleanup()
		return err
	}
	return nil
}

// readJSON lee un archivo de estado. Un archivo VACÍO o con `null` no es un
// estado: `json.Unmarshal` los acepta sin error y deja la struct en cero, así
// que un `player.json` con "null" se leía como "parado" con exit 0 (T6).
func readJSON(path string, out any) error {
	raw, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	content := strings.TrimSpace(string(raw))
	if content == "" || content == "null" {
		return fmt.Errorf("%s está vacío o es nulo", filepath.Base(path))
	}
	return json.Unmarshal([]byte(content), out)
}

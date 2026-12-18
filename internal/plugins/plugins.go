// Package plugins descubre y ejecuta extensiones.
//
// Una extensión es un binario `b3l0w-<nombre>` en el directorio privado
// del CLI o en el del sistema (/usr/lib/b3l0w/plugins, las que instala
// el paquete), nunca en el PATH: cualquier cosa que pueda escribir en un
// directorio del PATH podría poner un b3l0w-update y correrlo con este
// usuario. git lo permite y es un riesgo aceptado; acá no.
package plugins

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"

	"github.com/Below-Z3R0/b3l0w-cli/kit/paths"
	"github.com/Below-Z3R0/b3l0w-cli/kit/system"
)

// Prefix es el prefijo de los binarios de extensión.
const Prefix = "b3l0w-"

// SystemDir es donde el paquete b3l0w-cli instala las extensiones del
// sistema (b3l0w-anilist, b3l0w-docker, ...). Es de root y 0755: nadie
// sin root puede plantar un binario ahí. El directorio del usuario
// (~/.local/lib/b3l0w/plugins) tiene prioridad y pisa al del sistema.
const SystemDir = "/usr/lib/b3l0w/plugins"

// systemDir indirecciona SystemDir para los tests.
var systemDir = func() string { return SystemDir }

// extensionDirs son los directorios que se buscan, en orden de prioridad:
// primero el del usuario, después el del sistema.
func extensionDirs() []string {
	return []string{paths.PluginsDir(), systemDir()}
}

// Discover devuelve los nombres de las extensiones instaladas: suma el
// directorio del usuario y el del sistema, sin repetir nombres.
func Discover() []string {
	seen := map[string]bool{}
	var names []string
	for _, dir := range extensionDirs() {
		entries, err := os.ReadDir(dir)
		if err != nil {
			continue
		}
		for _, entry := range entries {
			if entry.IsDir() {
				continue
			}
			name := entry.Name()
			if !strings.HasPrefix(name, Prefix) {
				continue
			}
			// os.Stat sigue el symlink, igual que Find: entry.Info describe
			// el link (0777) y lo reportaba ejecutable aunque el target no lo
			// fuera, así que Discover y Find daban respuestas distintas.
			info, err := os.Stat(filepath.Join(dir, name))
			if err != nil || info.IsDir() || info.Mode().Perm()&0o111 == 0 {
				continue
			}
			short := strings.TrimPrefix(name, Prefix)
			if !seen[short] {
				seen[short] = true
				names = append(names, short)
			}
		}
	}
	return names
}

// Find devuelve la ruta de una extensión, o "" si no existe. Busca
// primero en el directorio del usuario y después en el del sistema: una
// extensión propia pisa a la del paquete.
func Find(name string) string {
	// El nombre viene de la línea de comandos: sin esto, un "../" sale
	// del directorio privado y el CLI ejecuta un binario de cualquier
	// parte del disco.
	if err := system.SafeName(name); err != nil {
		return ""
	}
	for _, dir := range extensionDirs() {
		path := filepath.Join(dir, Prefix+name)
		info, err := os.Stat(path)
		if err == nil && !info.IsDir() && info.Mode().Perm()&0o111 != 0 {
			return path
		}
	}
	return ""
}

// Run ejecuta la extensión heredando la terminal.
func Run(name string, args []string) error {
	path := Find(name)
	if path == "" {
		return fmt.Errorf("no existe la extensión %s%s", Prefix, name)
	}
	cmd := exec.Command(path, args...)
	cmd.Stdin = os.Stdin
	cmd.Stdout = os.Stdout
	cmd.Stderr = os.Stderr
	return cmd.Run()
}

package ytmusic

import (
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
)

// El estado del reproductor: `player.json`, las rutas del dataDir, el techo de
// `play` y la identidad del proceso.
//
// La identidad es PID + startTime: el número solo se recicla y `stop`
// terminaría matando a otro (Y1).

type playerFile struct {
	PID     int    `json:"pid"`
	VideoID string `json:"videoId"`
	Title   string `json:"title"`
	Artist  string `json:"artist"`
	Seconds int    `json:"seconds,omitempty"`
	Session string `json:"session,omitempty"`
	Socket  string `json:"socket"`
	Started int64  `json:"startedAt"`
	// StartTime es el campo 22 de /proc/<pid>/stat. Es lo único que distingue
	// nuestro proceso de un PID reciclado: el número solo no alcanza (Y1).
	StartTime uint64 `json:"startTime,omitempty"`
}

func playerPath(dataDir string) string { return filepath.Join(dataDir, "player.json") }
func socketPath(dataDir string) string { return filepath.Join(dataDir, "mpv.sock") }

// playTimeout es el techo del trabajo de `play`: resolver la metadata con
// yt-dlp y esperar el socket de mpv. Sin este techo, un yt-dlp colgado por la
// red dejaba el comando esperando para siempre (Y6).
const playTimeout = 45 * time.Second

// killStarted mata el proceso que Play acaba de arrancar, cuando no se pudo
// guardar su estado (Y7). El PID es del proceso que este código lanzó, así
// que no hace falta validarlo como en `Stop`: no hay riesgo de Recycled PID.
//
// Se manda SIGTERM al grupo y, al final, SIGKILL al grupo sin condición: el
// `sh` puede haber forked a `yt-dlp` y `mpv` justo después del SIGTERM, y
// esos hijos tampoco pueden quedar vivos.
func killStarted(pid int) {
	if pid <= 0 {
		return
	}
	_ = killGroup(pid, signalTerm)
	deadline := time.Now().Add(600 * time.Millisecond)
	for time.Now().Before(deadline) {
		if !alive(pid) {
			break
		}
		time.Sleep(50 * time.Millisecond)
	}
	_ = killGroup(pid, signalKill)
	_ = killProcess(pid, signalKill)
}

func loadPlayer(dataDir string) (playerFile, error) {
	var state playerFile
	if err := readJSON(playerPath(dataDir), &state); err != nil {
		return playerFile{}, err
	}
	return state, nil
}

// processStartTime lee el campo 22 de /proc/<pid>/stat (starttime, en ticks
// desde el boot). Junto al PID es la identidad del proceso: el número solo se
// recicla y `stop` terminaría matando a otro (Y1).
//
// El campo `comm` (2) puede tener espacios y paréntesis, así que se corta
// después del último ')': los campos siguientes van separados por espacios.
func processStartTime(pid int) (uint64, bool) {
	raw, err := os.ReadFile(fmt.Sprintf("/proc/%d/stat", pid))
	if err != nil {
		return 0, false
	}
	text := string(raw)
	cut := strings.LastIndex(text, ")")
	if cut < 0 {
		return 0, false
	}
	fields := strings.Fields(text[cut+1:])
	// fields[0] es el estado (campo 3); starttime es el 22 → índice 19.
	if len(fields) < 20 {
		return 0, false
	}
	value, err := strconv.ParseUint(fields[19], 10, 64)
	if err != nil {
		return 0, false
	}
	return value, true
}

// ours dice si el PID guardado sigue siendo el proceso que arrancamos. Sin
// `startTime` (player.json de una versión anterior) no se puede probar y se
// responde que no: es preferible dejar un mpv huérfano a matar un ajeno.
func ours(state playerFile) bool {
	if state.PID <= 0 || state.StartTime == 0 {
		return false
	}
	if !alive(state.PID) {
		return false
	}
	current, ok := processStartTime(state.PID)
	return ok && current == state.StartTime
}

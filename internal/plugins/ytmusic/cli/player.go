package ytmusiccli

import (
	"context"
	"fmt"
	"strconv"
	"strings"
	"time"

	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins/ytmusic"
)

// runPlay arranca la reproducción de un videoId.
func (app *app) runPlay(args []string) int {
	f := parseArgs(args, "json")
	if err := f.missingErr(); err != nil {
		return app.fail(err, f.bools["json"])
	}
	if len(f.pos) == 0 && f.value("video", "") == "" {
		return app.fail(fmt.Errorf("play: falta el videoId"), f.bools["json"])
	}
	videoID := f.value("video", "")
	if videoID == "" {
		videoID = f.pos[0]
	}
	dataDir := ytmusic.DataDir(f.value("data-dir", ""))
	song := ytmusic.Song{
		VideoID:  videoID,
		Title:    f.value("title", ""),
		Artist:   f.value("artist", ""),
		Duration: f.value("duration", ""),
	}
	// El título NO se rellena con el videoId: si queda vacío, `Play` lo
	// resuelve con yt-dlp. Poner el id como título hacía que la playerbar
	// mostrara "Z85lxckrtzg" en lugar de "Thriller".
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	state, err := ytmusic.Play(ctx, dataDir, song, f.value("session", ""))
	if err != nil {
		return app.fail(err, f.bools["json"])
	}
	return app.emit(state, f.bools["json"], func() {
		fmt.Fprintf(app.out, "reproduciendo %s — %s (pid %d)\n", state.Title, state.Artist, state.PID)
	})
}

// runControl implementa `pause`, `resume`, `stop` y `seek`.
func (app *app) runControl(args []string, action string) int {
	f := parseArgs(args, "json")
	if err := f.missingErr(); err != nil {
		return app.fail(err, f.bools["json"])
	}
	dataDir := ytmusic.DataDir(f.value("data-dir", ""))
	var state ytmusic.PlayerState
	var err error
	switch action {
	case "pause":
		state, err = ytmusic.Pause(dataDir)
	case "resume":
		state, err = ytmusic.Resume(dataDir)
	case "stop":
		err = ytmusic.Stop(dataDir)
		state = ytmusic.PlayerState{Playing: false}
	case "seek":
		seconds := 0
		if len(f.pos) > 0 {
			// Un argumento que no es un número es un error: antes el error
			// de Sscanf se ignoraba y el comando saltaba a 0 en silencio
			// (Y16).
			parsed, err := strconv.Atoi(strings.TrimSpace(f.pos[0]))
			if err != nil {
				return app.fail(fmt.Errorf("seek: %q no es un número de segundos", f.pos[0]), f.bools["json"])
			}
			seconds = parsed
		} else {
			seconds = f.number("seconds", 0)
		}
		state, err = ytmusic.Seek(dataDir, seconds)
	}
	if err != nil {
		return app.fail(err, f.bools["json"])
	}
	return app.emit(state, f.bools["json"], func() {
		fmt.Fprintf(app.out, "%s: playing=%v paused=%v pos=%d\n", action, state.Playing, state.Paused, state.Position)
	})
}

// runStatus informa qué suena, la posición y la duración.
func (app *app) runStatus(args []string) int {
	f := parseArgs(args, "json")
	if err := f.missingErr(); err != nil {
		return app.fail(err, f.bools["json"])
	}
	dataDir := ytmusic.DataDir(f.value("data-dir", ""))
	state, err := ytmusic.Status(dataDir)
	if err != nil {
		return app.fail(err, f.bools["json"])
	}
	return app.emit(state, f.bools["json"], func() {
		if !state.Playing {
			fmt.Fprintln(app.out, "parado")
			return
		}
		fmt.Fprintf(app.out, "%s — %s  %s/%s  pausa=%v\n", state.Title, state.Artist,
			clock(state.Position), clock(state.Duration), state.Paused)
	})
}

// clock formatea los segundos como reloj del panel. Con horas: una pista de
// una hora se muestra como "1:00:00", no como "60:00" (Y15).
func clock(seconds int) string {
	return ytmusic.Clock(seconds)
}

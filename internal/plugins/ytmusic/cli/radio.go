package ytmusiccli

import (
	"context"
	"fmt"
	"time"

	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins/ytmusic"
)

// runRadio abre una radio de automix y crea la sesión.
func (app *app) runRadio(args []string) int {
	f := parseArgs(args, "json")
	if err := f.missingErr(); err != nil {
		return app.fail(err, f.bools["json"])
	}
	if len(f.pos) == 0 {
		return app.fail(fmt.Errorf("radio: falta el videoId"), f.bools["json"])
	}
	dataDir := ytmusic.DataDir(f.value("data-dir", ""))
	thumbsDir := f.value("thumbs", "")
	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()
	session, err := ytmusic.Radio(ctx, ytmusic.NewClient(), dataDir, f.pos[0], f.value("session", ""))
	if err != nil {
		return app.fail(err, f.bools["json"])
	}
	if thumbsDir != "" {
		session.Queue = ytmusic.Thumbs(ctx, thumbsDir, session.Queue, f.number("limit", 18))
	}
	return app.emit(session, f.bools["json"], func() {
		fmt.Fprintf(app.out, "radio %s · sesión %s · %d canciones\n", session.Seed, session.ID, len(session.Queue))
	})
}

// runStep implementa `next` y `prev`: avanza o retrocede en la cola.
func (app *app) runStep(args []string, direction string) int {
	f := parseArgs(args, "json", "play")
	if err := f.missingErr(); err != nil {
		return app.fail(err, f.bools["json"])
	}
	dataDir := ytmusic.DataDir(f.value("data-dir", ""))
	thumbsDir := f.value("thumbs", "")
	sessionID := f.value("session", "")
	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()

	var result ytmusic.NextResult
	var err error
	if direction == "next" {
		result, err = ytmusic.Next(ctx, ytmusic.NewClient(), dataDir, sessionID)
	} else {
		result, err = ytmusic.Previous(dataDir, sessionID)
	}
	if err != nil {
		return app.fail(err, f.bools["json"])
	}
	if thumbsDir != "" {
		resulted := ytmusic.Thumbs(ctx, thumbsDir, []ytmusic.Song{result.Song}, 1)
		result.Song = resulted[0]
	}
	payload := map[string]any{
		"session":      result.Session,
		"song":         result.Song,
		"cursor":       result.Cursor,
		"queueLength":  result.QueueLength,
		"fetchedMore":  result.FetchedMore,
		"continuation": result.Continuation,
	}
	if f.bools["play"] {
		// El play lleva su propio presupuesto: la metadata con yt-dlp no
		// puede dejar el comando colgado para siempre (Y6). No se deriva del
		// contexto del paso: si la radio tardó 35 s, al play le quedarían 5 s
		// y fallaría con una pista que antes sonaba.
		playCtx, cancelPlay := context.WithTimeout(context.Background(), 45*time.Second)
		state, playErr := ytmusic.Play(playCtx, dataDir, result.Song, result.Session)
		cancelPlay()
		if playErr != nil {
			return app.fail(playErr, f.bools["json"])
		}
		payload["player"] = state
	}
	return app.emit(payload, f.bools["json"], func() {
		fmt.Fprintf(app.out, "%d/%d  %s — %s\n", result.Cursor+1, result.QueueLength, result.Song.Title, result.Song.Artist)
	})
}

// runQueue devuelve la cola completa de la sesión.
func (app *app) runQueue(args []string) int {
	f := parseArgs(args, "json")
	if err := f.missingErr(); err != nil {
		return app.fail(err, f.bools["json"])
	}
	dataDir := ytmusic.DataDir(f.value("data-dir", ""))
	queue, err := ytmusic.Queue(dataDir, f.value("session", ""))
	if err != nil {
		return app.fail(err, f.bools["json"])
	}
	if thumbsDir := f.value("thumbs", ""); thumbsDir != "" {
		queue.Items = ytmusic.Thumbs(context.Background(), thumbsDir, queue.Items, f.number("limit", 20))
	}
	return app.emit(queue, f.bools["json"], func() {
		fmt.Fprintf(app.out, "cola %s · %d canciones · actual %d\n", queue.Session, len(queue.Items), queue.Cursor+1)
	})
}

// runShuffle mezcla la cola ya traída y deja la actual primero.
func (app *app) runShuffle(args []string) int {
	f := parseArgs(args, "json")
	if err := f.missingErr(); err != nil {
		return app.fail(err, f.bools["json"])
	}
	dataDir := ytmusic.DataDir(f.value("data-dir", ""))
	session, err := ytmusic.Shuffle(dataDir, f.value("session", ""))
	if err != nil {
		return app.fail(err, f.bools["json"])
	}
	view := ytmusic.QueueView{Session: session.ID, Seed: session.Seed, Items: session.Queue, Cursor: session.Cursor, Updated: time.Now().Unix()}
	return app.emit(view, f.bools["json"], func() {
		fmt.Fprintf(app.out, "shuffle · %d canciones · empieza en %s\n", len(session.Queue), session.Queue[0].Title)
	})
}

// Package ytmusiccli arma los comandos de `b3l0w ytmusic`. El parseo de
// argumentos y la salida viven acá; la red, el parseo de innertube y mpv están
// en el paquete ytmusic.
package ytmusiccli

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
)

// app es el contexto del CLI: los dos streams de salida y el despacho.
//
// `out` y `err` son interfaces, no los globals: con `fmt.Printf` directo los
// tests sólo pueden mirar el error, no lo que el usuario ve.
type app struct {
	out io.Writer
	err io.Writer
}

// newApp arma la aplicación sobre los dos streams.
func newApp(out, err io.Writer) *app {
	return &app{out: out, err: err}
}

// Run despacha un subcomando y devuelve el código de salida.
//
// La app se arma EN CADA llamada, leyendo `os.Stdout`/`os.Stderr` en ese
// momento: los tests reemplazan los globals y después llaman a Run, así que
// capturarlos al inicializar el paquete los rompería.
func Run(args []string) int {
	app := newApp(os.Stdout, os.Stderr)
	return app.run(args)
}

// run es el despacho de los subcomandos.
func (app *app) run(args []string) int {
	if len(args) == 0 {
		fmt.Fprint(app.out, usage)
		return 2
	}
	command := args[0]
	rest := args[1:]
	switch command {
	case "help", "-h", "--help":
		fmt.Fprint(app.out, usage)
		return 0
	case "home":
		return app.runFeed(rest, "home")
	case "charts":
		return app.runFeed(rest, "charts")
	case "search":
		return app.runFeed(rest, "search")
	case "radio":
		return app.runRadio(rest)
	case "next":
		return app.runStep(rest, "next")
	case "prev":
		return app.runStep(rest, "prev")
	case "queue":
		return app.runQueue(rest)
	case "shuffle":
		return app.runShuffle(rest)
	case "play":
		return app.runPlay(rest)
	case "pause":
		return app.runControl(rest, "pause")
	case "resume":
		return app.runControl(rest, "resume")
	case "stop":
		return app.runControl(rest, "stop")
	case "seek":
		return app.runControl(rest, "seek")
	case "status":
		return app.runStatus(rest)
	default:
		fmt.Fprintf(app.err, "comando desconocido: %s\n\n", command)
		fmt.Fprint(app.out, usage)
		return 2
	}
}

// emit escribe el resultado: JSON si el comando lo pide, si no la versión
// legible que le pasa el handler.
func (app *app) emit(value any, asJSON bool, human func()) int {
	if !asJSON {
		human()
		return 0
	}
	encoder := json.NewEncoder(app.out)
	encoder.SetEscapeHTML(false)
	if err := encoder.Encode(value); err != nil {
		fmt.Fprintln(app.err, "error de salida:", err)
		return 1
	}
	return 0
}

// fail informa el error: JSON en stdout si el comando lo pide, y el texto
// siempre en stderr.
func (app *app) fail(err error, asJSON bool) int {
	if asJSON {
		encoder := json.NewEncoder(app.out)
		encoder.SetEscapeHTML(false)
		_ = encoder.Encode(map[string]string{"error": err.Error()})
	}
	fmt.Fprintln(app.err, "error:", err)
	return 1
}

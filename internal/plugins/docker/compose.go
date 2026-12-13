package docker

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"sort"
	"strings"
	"time"
)

// TimeoutLargo es el plazo de las operaciones que tardan de verdad: un
// build, un pull de una imagen grande, un push, un exec o un compose.
//
// TimeoutLectura es el de las lecturas: preguntarle el estado a docker es
// rápido y no tiene por qué esperar.
const (
	TimeoutLargo   = 30 * time.Minute
	TimeoutLectura = 60 * time.Second
)

// Project agrupa los contenedores de un mismo stack de compose. Se arma desde
// las etiquetas del snapshot: `docker compose ls` no dice el estado agregado y
// obligaría a un proceso extra por refresco.
type Project struct {
	Name       string   `json:"name"`
	Services   []string `json:"services"`
	Containers int      `json:"containers"`
	Running    int      `json:"running"`
	Stopped    int      `json:"stopped"`
	Unhealthy  int      `json:"unhealthy"`
	State      string   `json:"state"` // running | partial | stopped
	ConfigFile string   `json:"configFile,omitempty"`
	Engine     string   `json:"engine"` // motor del que viene: docker | podman
}

// GroupProjects arma los stacks a partir de los contenedores ya listados.
func GroupProjects(containers []Container) []Project {
	porNombre := map[string]*Project{}
	// Los servicios ya agregados por proyecto: un servicio escalado
	// (`--scale web=2`) aparece en varios contenedores y no debe
	// repetirse en la lista (D16).
	serviciosVistos := map[string]map[string]bool{}
	for _, c := range containers {
		nombre := c.Project
		if nombre == "" {
			continue
		}
		p := porNombre[nombre]
		if p == nil {
			p = &Project{Name: nombre, Services: []string{}, State: "stopped"}
			porNombre[nombre] = p
		}
		p.Containers++
		if c.State == "running" {
			p.Running++
		} else {
			p.Stopped++
		}
		if c.Health == "unhealthy" {
			p.Unhealthy++
		}
		if c.Service != "" {
			vistos, ok := serviciosVistos[nombre]
			if !ok {
				vistos = map[string]bool{}
				serviciosVistos[nombre] = vistos
			}
			if !vistos[c.Service] {
				vistos[c.Service] = true
				p.Services = append(p.Services, c.Service)
			}
		}
	}
	out := make([]Project, 0, len(porNombre))
	for _, p := range porNombre {
		switch {
		case p.Running == p.Containers && p.Containers > 0:
			p.State = "running"
		case p.Running > 0:
			p.State = "partial"
		default:
			p.State = "stopped"
		}
		sort.Strings(p.Services)
		out = append(out, *p)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out
}

// ComposeFiles devuelve los archivos de compose de un proyecto que existen
// en disco.
//
// `docker compose ls --all --format json` los publica en ConfigFiles: puede
// ser más de uno (el compose base y el override), separados por comas. Los
// que ya no están en el disco se descartan: pasarlos a docker es un error.
func ComposeFiles(ctx context.Context, run Runner, project string) ([]string, error) {
	run = runnerDe(run)
	salida, err := run(ctx, "compose", "ls", "--all", "--format", "json")
	if err != nil {
		return nil, fmt.Errorf("docker compose ls: %w", err)
	}
	var proyectos []struct {
		Name        string `json:"Name"`
		Status      string `json:"Status"`
		ConfigFiles string `json:"ConfigFiles"`
	}
	if err := json.Unmarshal([]byte(salida), &proyectos); err != nil {
		return nil, fmt.Errorf("salida inesperada de compose ls: %w", err)
	}
	for _, p := range proyectos {
		if !strings.EqualFold(p.Name, project) {
			continue
		}
		archivos := []string{}
		for _, ruta := range strings.Split(p.ConfigFiles, ",") {
			ruta = strings.TrimSpace(ruta)
			if ruta == "" {
				continue
			}
			if _, err := os.Stat(ruta); err != nil {
				continue
			}
			archivos = append(archivos, ruta)
		}
		return archivos, nil
	}
	return nil, nil
}

// verbosConArchivo son los verbos que no funcionan sin el archivo de
// compose: sin él docker no sabe qué servicios levantar ni qué imágenes
// descargar. Los demás (down, restart, stop) se resuelven por la etiqueta
// del proyecto y siguen funcionando aunque los archivos ya no estén.
var verbosConArchivo = map[string]bool{
	"up": true, "pull": true, "create": true, "build": true, "run": true,
}

// ComposeAction corre `docker compose -p <proyecto> [-f ...] <accion>`.
//
// Los archivos de compose se resuelven con `docker compose ls`: sin `-f`,
// docker busca un compose.yaml en el directorio de trabajo del proceso (el
// del plugin, no el del proyecto) y responde "no configuration file
// provided" (A1).
func ComposeAction(ctx context.Context, run Runner, project, action string) (Action, error) {
	run = runnerDe(run)
	ctx, cancel := context.WithTimeout(ctx, TimeoutLargo)
	defer cancel()

	archivos, err := ComposeFiles(ctx, run, project)
	if err != nil && verbosConArchivo[action] {
		return Action{OK: false, Command: CommandPrefix + " compose -p " + project + " " + action, Output: err.Error()}, err
	}
	if len(archivos) == 0 && verbosConArchivo[action] {
		msg := fmt.Sprintf("no encontré el compose file de %s", project)
		return Action{OK: false, Command: CommandPrefix + " compose -p " + project + " " + action, Output: msg}, fmt.Errorf("%s", msg)
	}

	args := []string{"compose", "-p", project}
	for _, archivo := range archivos {
		args = append(args, "-f", archivo)
	}
	args = append(args, action)
	if action == "up" {
		args = append(args, "-d")
	}
	res := Action{Command: CommandPrefix + " " + strings.Join(args, " ")}
	out, err := run(ctx, args...)
	res.Output = strings.TrimSpace(out)
	if err != nil {
		res.OK = false
		return res, err
	}
	res.OK = true
	if len(res.Output) > 400 {
		res.Output = res.Output[:400]
	}
	return res, nil
}

// Event es una línea de `docker events` normalizada.
type Event struct {
	Time   string `json:"time"`
	Action string `json:"action"`
	Name   string `json:"name"`
	ID     string `json:"id"`
	Image  string `json:"image,omitempty"`
	Health string `json:"health,omitempty"`
	Exit   string `json:"exit,omitempty"`
}

type eventRaw struct {
	Type   string `json:"Type"`
	Action string `json:"Action"`
	Time   int64  `json:"time"`
	Actor  struct {
		ID         string            `json:"ID"`
		Attributes map[string]string `json:"Attributes"`
	} `json:"Actor"`
}

// Events devuelve los últimos eventos de contenedor. `docker events` sin
// `--until` no termina nunca: se acota la ventana para que el comando retorne.
func Events(ctx context.Context, run Runner, since string) ([]Event, error) {
	run = runnerDe(run)
	if since == "" {
		since = "6h"
	}
	ctx, cancel := context.WithTimeout(ctx, 20*time.Second)
	defer cancel()
	out, err := run(ctx, "events",
		"--since", since,
		"--until", "0s",
		"--filter", "type=container",
		"--format", "{{json .}}")
	// El error se propaga siempre: si docker falla después de haber
	// escrito algo, los eventos son parciales y hay que avisar (D9).
	if err != nil {
		return []Event{}, err
	}
	eventos := []Event{}
	for _, linea := range strings.Split(out, "\n") {
		linea = strings.TrimSpace(linea)
		if linea == "" || !strings.HasPrefix(linea, "{") {
			continue
		}
		var raw eventRaw
		if json.Unmarshal([]byte(linea), &raw) != nil {
			continue
		}
		accion := raw.Action
		if accion == "" {
			continue
		}
		ev := Event{
			Action: accion,
			Name:   raw.Actor.Attributes["name"],
			Image:  raw.Actor.Attributes["image"],
			Health: raw.Actor.Attributes["health_status"],
			Exit:   raw.Actor.Attributes["exitCode"],
			ID:     shortID(raw.Actor.ID),
		}
		if raw.Time > 0 {
			ev.Time = time.Unix(raw.Time, 0).Format("15:04:05")
		}
		eventos = append(eventos, ev)
	}
	// lo más nuevo primero, y sin crecer sin techo
	for i, j := 0, len(eventos)-1; i < j; i, j = i+1, j-1 {
		eventos[i], eventos[j] = eventos[j], eventos[i]
	}
	if len(eventos) > 60 {
		eventos = eventos[:60]
	}
	return eventos, nil
}

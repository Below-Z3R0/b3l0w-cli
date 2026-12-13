// Package docker habla con el daemon de Docker y devuelve un snapshot JSON que
// el plugin de Noctalia renderiza sin parsear nada.
//
// El plugin original hacía `docker ps --format '{{json .}}'` + `awk`/`cut` por
// contenedor y decodificaba de a 25 filas por tick; acá el trabajo pesado y el
// parseo de puertos viven en Go y el service sólo publica estado.
package docker

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os/exec"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Container es una fila de `docker ps`.
type Container struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	Image     string `json:"image"`
	State     string `json:"state"`  // running | exited | paused | created
	Status    string `json:"status"` // "Up 3 hours (healthy)"
	Health    string `json:"health"` // healthy | unhealthy | starting | ""
	Uptime    string `json:"uptime"` // "3 hours"
	Command   string `json:"command"`
	CreatedAt string `json:"createdAt"`
	Project   string `json:"project"` // label com.docker.compose.project
	Service   string `json:"service"` // label com.docker.compose.service
	Ports     []Port `json:"ports"`
	HasShell  bool   `json:"hasShell"` // el plugin puede ofrecer "abrir shell"
	Engine    string `json:"engine"`   // motor del que viene: docker | podman
}

// Image es una fila de `docker images`.
type Image struct {
	ID         string `json:"id"`
	Repository string `json:"repository"`
	Tag        string `json:"tag"`
	Size       string `json:"size"`
	CreatedAt  string `json:"createdAt"`
	Dangling   bool   `json:"dangling"`
	Engine     string `json:"engine"` // motor del que viene: docker | podman
}

// Volume es una fila de `docker volume ls`.
type Volume struct {
	Name       string `json:"name"`
	Driver     string `json:"driver"`
	Mountpoint string `json:"mountpoint"`
	Engine     string `json:"engine"` // motor del que viene: docker | podman
}

// Network es una fila de `docker network ls`.
type Network struct {
	ID      string `json:"id"`
	Name    string `json:"name"`
	Driver  string `json:"driver"`
	Scope   string `json:"scope"`
	Builtin bool   `json:"builtin"`
	Engine  string `json:"engine"` // motor del que viene: docker | podman
}

// Snapshot es todo lo que la UI necesita en una pasada.
type Snapshot struct {
	Containers []Container    `json:"containers"`
	Images     []Image        `json:"images"`
	Volumes    []Volume       `json:"volumes"`
	Networks   []Network      `json:"networks"`
	Projects   []Project      `json:"projects"`
	Running    int            `json:"running"`
	Stopped    int            `json:"stopped"`
	Unhealthy  int            `json:"unhealthy"`
	At         int64          `json:"at"`
	Error      string         `json:"error,omitempty"`
	Warnings   []string       `json:"warnings,omitempty"`
	Engine     string         `json:"engine"`  // motor del snapshot: docker | podman | all
	Engines    []EngineStatus `json:"engines"` // estado de cada motor conocido
}

// Runner ejecuta un comando y devuelve stdout. Se inyecta para poder testear.
type Runner func(ctx context.Context, args ...string) (string, error)

// ErrorDocker es el error de un comando de docker: la primera línea de su
// stderr (o de su stdout, si no escribió nada) y el código de salida.
//
// Antes el error se armaba con la salida y se perdía el código real: el
// mensaje podía ser una línea de progreso y el código de salida nunca
// llegaba a `ExecResult.Exit` (D6, D7, D21).
type ErrorDocker struct {
	Mensaje string
	Codigo  int
}

func (e *ErrorDocker) Error() string { return e.Mensaje }

// Exec es el runner real.
//
// stderr se guarda aparte: el mensaje del error sale de stderr (o del error
// de Go si docker no escribió nada), no de la primera línea de stdout, que
// en una salida progresiva es una línea de progreso y no el error (D6, D7).
//
// El valor devuelto sigue siendo stdout+stderr, como antes: `docker logs`
// escribe la salida del contenedor por stderr y `docker build` escribe el
// progreso por ahí. Los dos parsers que.Unmarshal de toda la salida
// (Inspect y GetInfo) aíslan el objeto JSON para que un warning no los
// rompa.
// bufferSeguro es un bytes.Buffer protegido con mutex. os/exec copia
// stdout y stderr en goroutines separadas: si los dos escriben en el mismo
// buffer sin candado, el detector de carreras lo marca (D7).
type bufferSeguro struct {
	mu  sync.Mutex
	buf bytes.Buffer
}

func (b *bufferSeguro) Write(p []byte) (int, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.Write(p)
}

func (b *bufferSeguro) String() string {
	b.mu.Lock()
	defer b.mu.Unlock()
	return b.buf.String()
}

func Exec(ctx context.Context, args ...string) (string, error) {
	return execCon(ctx, "docker", args...)
}

// execCon ejecuta un binario cualquiera con el contrato de Exec: el mismo
// manejo de stdout/stderr y el mismo tipo de error. Lo usa ExecBin para que
// podman se comporte igual que docker.
func execCon(ctx context.Context, bin string, args ...string) (string, error) {
	cmd := exec.CommandContext(ctx, bin, args...)
	var out, errOut bufferSeguro
	cmd.Stdout = &out
	cmd.Stderr = io.MultiWriter(&out, &errOut)
	if err := cmd.Run(); err != nil {
		codigo := 1
		var salida *exec.ExitError
		if errors.As(err, &salida) && salida.ExitCode() > 0 {
			codigo = salida.ExitCode()
		}
		mensaje := primeraLinea(errOut.String())
		if mensaje == "" {
			mensaje = primeraLinea(out.String())
		}
		if mensaje == "" {
			// Docker no escribió nada: el error real de Go (binario
			// ausente, contexto cancelado) es lo que hay que mostrar (D6).
			mensaje = err.Error()
		}
		return out.String(), &ErrorDocker{Mensaje: mensaje, Codigo: codigo}
	}
	return out.String(), nil
}

// codigoDeSalida saca el código de salida del error de docker. El runner
// real devuelve un *ErrorDocker; un runner de mentira puede devolver un
// error normal con el texto "exit status N".
func codigoDeSalida(err error) int {
	if err == nil {
		return 0
	}
	var de *ErrorDocker
	if errors.As(err, &de) && de.Codigo > 0 {
		return de.Codigo
	}
	const marca = "exit status "
	if idx := strings.LastIndex(err.Error(), marca); idx >= 0 {
		if n, err := strconv.Atoi(strings.TrimSpace(err.Error()[idx+len(marca):])); err == nil {
			return n
		}
	}
	// El comando falló pero no se puede saber el código: 1 (no 0, que
	// significaría "terminó bien").
	return 1
}

// runnerDe devuelve el runner a usar. Si no se inyectó ninguno cae en Exec
// (el runner real), para que un `nil` no sea un panic: el contrato es el
// mismo en todas las funciones del paquete.
func runnerDe(run Runner) Runner {
	if run == nil {
		return Exec
	}
	return run
}

// extraerJSON aísla el objeto JSON de una salida que puede venir con ruido
// antes (un warning de docker por stderr, D7). Si no hay JSON, devuelve el
// texto tal cual para que el error del unmarshal sea el de siempre.
func extraerJSON(texto string) string {
	limpio := strings.TrimSpace(texto)
	inicio := strings.Index(limpio, "{")
	if inicio < 0 {
		return limpio
	}
	final := strings.LastIndex(limpio, "}")
	if final < inicio {
		return limpio
	}
	return limpio[inicio : final+1]
}

func primeraLinea(texto string) string {
	texto = strings.TrimSpace(texto)
	if idx := strings.IndexByte(texto, '\n'); idx > 0 {
		texto = texto[:idx]
	}
	if len(texto) > 200 {
		texto = texto[:200]
	}
	return texto
}

// FormatoPS es el formato de `docker ps`: una línea JSON por contenedor y,
// detrás, las dos labels de compose que el front necesita.
//
// M1: los motores no mandan el mismo JSON (podman manda "Names" como lista,
// "Labels" como mapa y "Ports" como lista de objetos).
//
// B1: el texto de labels de docker no escapa las comas, así que un valor con
// coma partía el label en pedazos y podía falsear com.docker.compose.project.
// Por eso las dos labels se piden una por una con {{.Label}}: cada motor
// devuelve el valor exacto.
const FormatoPS = `{{json .}}` + "	" + `{{.Label "com.docker.compose.project"}}` + "	" + `{{.Label "com.docker.compose.service"}}`

type psRow struct {
	ID         string      `json:"ID"`
	Labels     labelsJSON  `json:"Labels"`
	Names      textoJSON   `json:"Names"`
	Image      string      `json:"Image"`
	State      string      `json:"State"`
	Status     string      `json:"Status"`
	Command    textoJSON   `json:"Command"`
	Ports      puertosJSON `json:"Ports"`
	CreatedAt  string      `json:"CreatedAt"`
	Created    creadoJSON  `json:"Created"`
	RunningFor string      `json:"RunningFor"`
	HealthStat string      `json:"HealthStatus"`
}

// puertoJSON es un puerto como lo escribe podman: los mismos datos que
// docker escribe como texto ("0.0.0.0:8080->80/tcp").
type puertoJSON struct {
	HostIP        string `json:"host_ip"`
	ContainerPort int    `json:"container_port"`
	HostPort      int    `json:"host_port"`
	Range         int    `json:"range"`
	Protocol      string `json:"protocol"`
}

// puertosJSON acepta el texto de docker o la lista de podman.
type puertosJSON struct {
	texto string
	lista []puertoJSON
}

func (p *puertosJSON) UnmarshalJSON(b []byte) error {
	var s string
	if err := json.Unmarshal(b, &s); err == nil {
		p.texto = s
		return nil
	}
	var lista []puertoJSON
	if err := json.Unmarshal(b, &lista); err != nil {
		return err
	}
	p.lista = lista
	return nil
}

// portsDePodman convierte la lista de puertos de podman en la misma
// estructura que devuelve ParsePorts para docker.
func portsDePodman(lista []puertoJSON) []Port {
	out := []Port{}
	for _, p := range lista {
		proto := p.Protocol
		if proto == "" {
			proto = "tcp"
		}
		rango := p.Range
		if rango <= 0 {
			rango = 1
		}
		for i := 0; i < rango; i++ {
			host := p.HostPort + i
			cont := p.ContainerPort + i
			if host <= 0 || cont <= 0 {
				continue
			}
			out = append(out, Port{
				HostIP:    p.HostIP,
				HostPort:  host,
				Container: cont,
				Proto:     proto,
				URL:       "http://localhost:" + strconv.Itoa(host),
			})
		}
	}
	return out
}

// valorLabel limpia el valor que devuelve {{.Label}}: podman escribe
// "<no value>" cuando la label no existe.
func valorLabel(v string) string {
	v = strings.TrimSpace(v)
	if v == "<no value>" {
		return ""
	}
	return v
}

// HealthStatus no viene en `docker ps` estándar; se deduce del Status cuando
// trae el sufijo "(healthy)" / "(unhealthy)".
//
// Docker escribe el estado de arranque como "(health: starting)", no como
// "(starting)": sin el prefijo el estado `starting` nunca se veía (D15).
func healthFromStatus(status, explicit string) string {
	if explicit != "" {
		return explicit
	}
	if idx := strings.LastIndex(status, "("); idx >= 0 {
		inner := strings.TrimSuffix(strings.TrimSpace(status[idx+1:]), ")")
		inner = strings.TrimSpace(strings.TrimPrefix(inner, "health:"))
		if inner == "healthy" || inner == "unhealthy" || inner == "starting" {
			return inner
		}
	}
	return ""
}

// labelsJSON acepta el mapa de podman o el texto de labels de docker.
//
// El texto de docker ("k=v,k2=v2") no escapa las comas: un valor con coma se
// parte en labels fantasma (B1). Por eso las labels de compose NO se sacan
// de acá sino de las columnas del formato (ver FormatoPS); este mapa es sólo
// el respaldo para los motores que no emiten esas columnas.
type labelsJSON map[string]string

func (l *labelsJSON) UnmarshalJSON(data []byte) error {
	var mapa map[string]string
	if err := json.Unmarshal(data, &mapa); err == nil {
		*l = mapa
		return nil
	}
	var texto string
	if err := json.Unmarshal(data, &texto); err == nil {
		*l = labelsDesdeTexto(texto)
		return nil
	}
	// null u otros: sin labels.
	*l = labelsJSON{}
	return nil
}

// labelsDesdeTexto parte el texto de labels de docker ("k=v,k2=v2").
//
// OJO: docker no escapa las comas, así que un valor con coma se parte mal.
// Por eso este parseo es sólo un respaldo: el camino normal son las columnas
// del formato (B1).
func labelsDesdeTexto(texto string) labelsJSON {
	out := labelsJSON{}
	for _, par := range strings.Split(texto, ",") {
		if idx := strings.Index(par, "="); idx > 0 {
			out[par[:idx]] = par[idx+1:]
		}
	}
	return out
}

// labelValue parte el texto de labels de docker ("k=v,k2=v2").
//
// OJO: docker no escapa las comas, así que un valor con coma se parte en
// labels fantasma (B1). Por eso el parser NO usa este texto para las labels
// de compose: las pide con {{.Label}} (ver FormatoPS), que devuelve el valor
// exacto. Esta función queda sólo para el texto de labels que se quiera
// mostrar entero.
func labelValue(labels, key string) string {
	return labelsDesdeTexto(labels)[key]
}

// Containers lee `docker ps` (con -a si se piden detenidos).
//
// M1: cada motor trae su propio JSON y los tipos son flexibles, así que una
// fila de podman se parsea igual que una de docker.
func Containers(ctx context.Context, run Runner, all bool) ([]Container, error) {
	lista, _, err := leerContenedores(ctx, run, all)
	return lista, err
}

// leerContenedores lee `docker ps` y devuelve, además, los avisos de las
// filas que no se pudieron leer.
//
// M1: una fila que no parsea no se descarta en silencio: el snapshot la
// avisa (y sale con código 0, porque las demás filas son válidas).
func leerContenedores(ctx context.Context, run Runner, all bool) ([]Container, []string, error) {
	run = runnerDe(run)
	raw, err := run(ctx, argsPS(all, FormatoPS)...)
	if err != nil {
		return nil, nil, err
	}
	var out []Container
	rotas := []string{}
	scanner := bufio.NewScanner(strings.NewReader(raw))
	scanner.Buffer(make([]byte, 0, 64*1024), 1<<20)
	for scanner.Scan() {
		// OJO: la línea NO se trimea. El formato de `ps` termina con dos
		// columnas (las labels de compose) y una vacía al final: si se
		// trimea, se pierde la distinction entre "sin label" y "no vino
		// la columna".
		linea := scanner.Text()
		if strings.TrimSpace(linea) == "" {
			continue
		}
		// La línea es el JSON de la fila y, detrás, las dos labels de
		// compose que pide el formato (ver FormatoPS).
		partes := strings.SplitN(linea, "	", 3)
		crudo := strings.TrimSpace(partes[0])
		if !strings.HasPrefix(crudo, "{") {
			continue
		}
		var row psRow
		if err := json.Unmarshal([]byte(crudo), &row); err != nil {
			rotas = append(rotas, err.Error())
			continue
		}
		// Las labels de compose salen de las columnas del formato, no del
		// texto de labels: ese texto no escapa las comas y un valor con
		// coma se partía en labels fantasma (B1).
		proyecto, servicio := "", ""
		if len(partes) > 1 {
			proyecto = valorLabel(partes[1])
			if len(partes) > 2 {
				servicio = valorLabel(partes[2])
			}
		} else {
			// Sin columnas: se usa el mapa de labels del JSON (el texto de
			// docker es ambiguo, pero es el único dato que hay).
			proyecto = labelValueDeMapa(row.Labels, "com.docker.compose.project")
			servicio = labelValueDeMapa(row.Labels, "com.docker.compose.service")
		}
		name := row.Names.primero()
		if idx := strings.IndexByte(name, ','); idx > 0 {
			name = name[:idx]
		}
		createdAt := row.CreatedAt
		if createdAt == "" {
			createdAt = string(row.Created)
		}
		container := Container{
			ID:        shortID(row.ID),
			Name:      name,
			Image:     row.Image,
			State:     strings.ToLower(row.State),
			Status:    row.Status,
			Health:    healthFromStatus(row.Status, row.HealthStat),
			Uptime:    uptimeFromStatus(row.Status),
			Command:   row.Command.unido(),
			CreatedAt: createdAt,
			Project:   proyecto,
			Service:   servicio,
			Ports:     portsPublicados(row.Ports),
		}
		if container.State == "" {
			if strings.HasPrefix(row.Status, "Up") {
				container.State = "running"
			} else {
				container.State = "exited"
			}
		}
		container.HasShell = container.State == "running"
		out = append(out, container)
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].Project != out[j].Project {
			return out[i].Project < out[j].Project
		}
		return out[i].Name < out[j].Name
	})
	if len(rotas) > 0 {
		// M1: una fila que no se pudo leer no se descarta en silencio: el
		// snapshot avisa, pero las filas buenas se devuelven igual.
		aviso := fmt.Sprintf("%d fila(s) no se pudieron leer: %s", len(rotas), strings.Join(rotas, "; "))
		return out, []string{aviso}, scanner.Err()
	}
	return out, nil, scanner.Err()
}

// argsPS arma los argumentos de `docker ps` con el formato pedido.
func argsPS(all bool, formato string) []string {
	if all {
		return []string{"ps", "-a", "--no-trunc", "--format", formato}
	}
	return []string{"ps", "--no-trunc", "--format", formato}
}

// labelValueDeMapa saca el valor de una label de un mapa.
func labelValueDeMapa(mapa labelsJSON, key string) string {
	if mapa == nil {
		return ""
	}
	return mapa[key]
}

// portsPublicados pasa los puertos de la fila a la lista que ve el front.
//
// M7: un puerto expuesto pero no publicado no se emite: el panel lo pintaba
// como "0→80", un puerto que no existe.
func portsPublicados(p puertosJSON) []Port {
	var ports []Port
	if p.texto != "" {
		ports = ParsePorts(p.texto)
	} else if len(p.lista) > 0 {
		ports = portsDePodman(p.lista)
	}
	out := []Port{}
	for _, puerto := range ports {
		if puerto.HostPort <= 0 {
			continue
		}
		out = append(out, puerto)
	}
	return out
}

func shortID(id string) string {
	if idx := strings.IndexByte(id, ':'); idx > 0 {
		return id[:idx]
	}
	if len(id) > 12 {
		return id[:12]
	}
	return id
}

// uptimeFromStatus saca "3 hours" de "Up 3 hours (healthy)".
func uptimeFromStatus(status string) string {
	if !strings.HasPrefix(status, "Up ") {
		return ""
	}
	resto := strings.TrimPrefix(status, "Up ")
	if idx := strings.LastIndex(resto, " ("); idx > 0 {
		resto = resto[:idx]
	}
	return strings.TrimSpace(resto)
}

// Images lee `docker images`.
func Images(ctx context.Context, run Runner) ([]Image, error) {
	run = runnerDe(run)
	raw, err := run(ctx, "images", "--format", "{{json .}}")
	if err != nil {
		return nil, err
	}
	var out []Image
	scanner := bufio.NewScanner(strings.NewReader(raw))
	scanner.Buffer(make([]byte, 0, 64*1024), 1<<20)
	for scanner.Scan() {
		linea := strings.TrimSpace(scanner.Text())
		if linea == "" || !strings.HasPrefix(linea, "{") {
			continue
		}
		// M1: podman manda "Size" como número, "Created" como unix y
		// "repository"/"tag" en minúscula: los tipos son flexibles.
		var row struct {
			ID         string     `json:"ID"`
			Repository string     `json:"Repository"`
			Tag        string     `json:"Tag"`
			Size       flexTamano `json:"Size"`
			CreatedAt  string     `json:"CreatedAt"`
			Created    creadoJSON `json:"Created"`
		}
		if err := json.Unmarshal([]byte(linea), &row); err != nil {
			continue
		}
		createdAt := row.CreatedAt
		if createdAt == "" {
			createdAt = string(row.Created)
		}
		out = append(out, Image{
			ID:         shortID(row.ID),
			Repository: row.Repository,
			Tag:        row.Tag,
			Size:       string(row.Size),
			CreatedAt:  createdAt,
			Dangling:   row.Repository == "<none>",
		})
	}
	return out, scanner.Err()
}

// Volumes lee `docker volume ls`.
func Volumes(ctx context.Context, run Runner) ([]Volume, error) {
	run = runnerDe(run)
	raw, err := run(ctx, "volume", "ls", "--format", "{{json .}}")
	if err != nil {
		return nil, err
	}
	var out []Volume
	for _, linea := range strings.Split(raw, "\n") {
		linea = strings.TrimSpace(linea)
		if linea == "" || !strings.HasPrefix(linea, "{") {
			continue
		}
		var row struct {
			Name       string `json:"Name"`
			Driver     string `json:"Driver"`
			Mountpoint string `json:"Mountpoint"`
		}
		if err := json.Unmarshal([]byte(linea), &row); err != nil {
			continue
		}
		out = append(out, Volume{Name: row.Name, Driver: row.Driver, Mountpoint: row.Mountpoint})
	}
	return out, nil
}

// Networks lee `docker network ls`.
func Networks(ctx context.Context, run Runner) ([]Network, error) {
	run = runnerDe(run)
	raw, err := run(ctx, "network", "ls", "--format", "{{json .}}")
	if err != nil {
		return nil, err
	}
	builtin := map[string]bool{"bridge": true, "host": true, "none": true}
	var out []Network
	for _, linea := range strings.Split(raw, "\n") {
		linea = strings.TrimSpace(linea)
		if linea == "" || !strings.HasPrefix(linea, "{") {
			continue
		}
		var row struct {
			ID     string `json:"ID"`
			Name   string `json:"Name"`
			Driver string `json:"Driver"`
			Scope  string `json:"Scope"`
		}
		if err := json.Unmarshal([]byte(linea), &row); err != nil {
			continue
		}
		out = append(out, Network{
			ID: row.ID, Name: row.Name, Driver: row.Driver, Scope: row.Scope,
			Builtin: builtin[row.Name],
		})
	}
	return out, nil
}

// Snapshot junta todo. Las imágenes/volúmenes/redes se piden en paralelo: en
// serie son cuatro procesos que el panel esperaba uno atrás del otro.
func Collect(ctx context.Context, run Runner, includeStopped bool) Snapshot {
	run = runnerDe(run)
	// Slices vacíos, no nil: en JSON un nil sale `null` y el plugin recibe nil
	// en vez de una lista (cualquier `#payload.images` explota).
	snap := Snapshot{
		At:         time.Now().Unix(),
		Containers: []Container{},
		Images:     []Image{},
		Volumes:    []Volume{},
		Networks:   []Network{},
		Projects:   []Project{},
	}
	// Cada goroutine devuelve su resultado por canal. Escribir el struct
	// compartido desde tres goroutines es una carrera aunque los campos sean
	// distintos (lo detecta `go test -race`).
	type imagenesRes struct {
		lista []Image
		err   error
	}
	type volumenesRes struct {
		lista []Volume
		err   error
	}
	type redesRes struct {
		lista []Network
		err   error
	}
	canalImg := make(chan imagenesRes, 1)
	canalVol := make(chan volumenesRes, 1)
	canalRed := make(chan redesRes, 1)
	go func() {
		lista, err := Images(ctx, run)
		canalImg <- imagenesRes{lista, err}
	}()
	go func() {
		lista, err := Volumes(ctx, run)
		canalVol <- volumenesRes{lista, err}
	}()
	go func() {
		lista, err := Networks(ctx, run)
		canalRed <- redesRes{lista, err}
	}()

	contenedores, avisos, err := leerContenedores(ctx, run, includeStopped)
	if err != nil {
		snap.Error = err.Error()
	}
	// M1: las filas que no se pudieron leer son una advertencia, no un
	// error: el snapshot sigue siendo utilizable y no se pierde nada en
	// silencio.
	for _, aviso := range avisos {
		snap.Warnings = append(snap.Warnings, aviso)
	}
	// Igual que imágenes/volúmenes/redes: si no vino nada, se queda la lista
	// vacía. Un nil sale `null` en JSON y el plugin hace #payload.containers
	// sobre null.
	if contenedores != nil {
		snap.Containers = contenedores
	}

	if img := <-canalImg; img.err != nil {
		if snap.Error == "" {
			snap.Error = img.err.Error()
		}
	} else if img.lista != nil {
		snap.Images = img.lista
	}
	if vol := <-canalVol; vol.err != nil {
		if snap.Error == "" {
			snap.Error = vol.err.Error()
		}
	} else if vol.lista != nil {
		snap.Volumes = vol.lista
	}
	if red := <-canalRed; red.err != nil {
		if snap.Error == "" {
			snap.Error = red.err.Error()
		}
	} else if red.lista != nil {
		snap.Networks = red.lista
	}
	for _, c := range snap.Containers {
		if c.State == "running" {
			snap.Running++
		} else {
			snap.Stopped++
		}
		if c.Health == "unhealthy" {
			snap.Unhealthy++
		}
	}
	snap.Projects = GroupProjects(snap.Containers)
	return snap
}

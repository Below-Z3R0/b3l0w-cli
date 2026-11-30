package docker

import (
	"context"
	"encoding/json"
	"fmt"
	"os/exec"
	"sync"
	"time"
)

// Engine es un motor de contenedores: docker o podman.
//
// El módulo habla con los dos con el mismo código: lo que cambia es el
// binario que se ejecuta, no el contrato de cada comando.
type Engine struct {
	Name string `json:"name"`
	Bin  string `json:"bin"`
}

// Docker y Podman son los motores que el módulo conoce.
var (
	Docker = Engine{Name: "docker", Bin: "docker"}
	Podman = Engine{Name: "podman", Bin: "podman"}
)

// CommandPrefix es el binario que se pone delante de las etiquetas de los
// comandos ("docker start web"). El CLI lo ajusta al motor elegido: con
// podman la etiqueta sale "podman start web".
var CommandPrefix = "docker"

// lookupPath busca un binario en el PATH. Es una variable para que los tests
// puedan simular qué motores hay instalados.
var lookupPath = exec.LookPath

// Known devuelve los motores soportados, Docker primero.
func Known() []Engine {
	return []Engine{Docker, Podman}
}

// EngineStatus es lo que se sabe de un motor en una pasada.
//
// Available dice si el binario del motor está en el PATH; Version es la que
// respondió el motor (vacía si no respondió).
type EngineStatus struct {
	Name      string `json:"name"`
	Version   string `json:"version"`
	Available bool   `json:"available"`
}

// ExecBin devuelve un runner que ejecuta el binario indicado.
//
// Mismo contrato que Exec (stdout, stderr y error con el código de salida),
// pero con otro binario: es lo que permite hablar con podman sin duplicar el
// módulo.
func ExecBin(bin string) Runner {
	return func(ctx context.Context, args ...string) (string, error) {
		return execCon(ctx, bin, args...)
	}
}

// Available dice si el binario del motor está en el PATH.
//
// No lanza ningún proceso: es lo que decide el modo "auto" del CLI sin gastar
// un `version` por comando.
func Available(motor Engine) bool {
	_, err := lookupPath(motor.Bin)
	return err == nil
}

// EstadoDe devuelve el estado de un motor: si su binario está en el PATH y qué
// versión responde.
//
// El runner ya está atado a ese motor (ver ExecBin): se le pide
// `version --format '{{json .}}'`.
//
// Un motor que no está no es un error: sale con Available false y sin versión.
func EstadoDe(ctx context.Context, run Runner, motor Engine) EngineStatus {
	st := EngineStatus{Name: motor.Name}
	if !Available(motor) {
		return st
	}
	st.Available = true
	if run == nil {
		return st
	}
	salida, _ := run(ctx, "version", "--format", "{{json .}}")
	// La versión se parsea aunque el comando haya fallado: `docker version`
	// responde con el cliente aunque el daemon no esté.
	st.Version = versionDe(salida)
	return st
}

// Detect devuelve el estado de cada motor conocido.
//
// El runner recibe el binario del motor como primer argumento y el resto son
// los argumentos del comando: run(ctx, "podman", "version", "--format",
// "{{json .}}"). Con run nil no se consulta la versión: sólo se mira el PATH.
//
// Nunca falla duro: un motor que no está sale con Available false.
func Detect(ctx context.Context, run Runner) []EngineStatus {
	motores := Known()
	estados := make([]EngineStatus, len(motores))
	// Las sondas van en paralelo: el runner tiene que ser seguro para uso
	// concurrente (el mismo contrato que Collect, que lanza tres goroutines).
	var grupo sync.WaitGroup
	for i, motor := range motores {
		grupo.Add(1)
		go func(i int, motor Engine) {
			defer grupo.Done()
			st := EngineStatus{Name: motor.Name}
			if !Available(motor) {
				estados[i] = st
				return
			}
			st.Available = true
			if run != nil {
				salida, _ := run(ctx, motor.Bin, "version", "--format", "{{json .}}")
				st.Version = versionDe(salida)
			}
			estados[i] = st
		}(i, motor)
	}
	grupo.Wait()
	return estados
}

// versionDe saca la versión del JSON de `version --format '{{json .}}'`: la del
// servidor si está, si no la del cliente (podman no siempre tiene servidor).
func versionDe(salida string) string {
	var payload struct {
		Client struct {
			Version string `json:"Version"`
		} `json:"Client"`
		Server struct {
			Version string `json:"Version"`
		} `json:"Server"`
	}
	if err := json.Unmarshal([]byte(extraerJSON(salida)), &payload); err != nil {
		return ""
	}
	if payload.Server.Version != "" {
		return payload.Server.Version
	}
	return payload.Client.Version
}

// CollectEngine arma el snapshot de un motor: llama al Collect actual con el
// runner que le pasan y etiqueta cada recurso con el motor del que viene.
//
// El runner ya está atado al motor (ver ExecBin).
func CollectEngine(ctx context.Context, run Runner, all bool, eng Engine) Snapshot {
	snap := Collect(ctx, run, all)
	snap.Engine = eng.Name
	// Lista vacía, nunca nil: en JSON un nil sale `null` y el plugin hace
	// `#payload.engines` sobre null (D14).
	if snap.Engines == nil {
		snap.Engines = []EngineStatus{}
	}
	for i := range snap.Containers {
		snap.Containers[i].Engine = eng.Name
	}
	for i := range snap.Images {
		snap.Images[i].Engine = eng.Name
	}
	for i := range snap.Volumes {
		snap.Volumes[i].Engine = eng.Name
	}
	for i := range snap.Networks {
		snap.Networks[i].Engine = eng.Name
	}
	for i := range snap.Projects {
		snap.Projects[i].Engine = eng.Name
	}
	return snap
}

// MergeSnapshots junta los snapshots de varios motores: las listas se
// concatenan y los contadores se suman. Cada recurso conserva el motor del
// que vino. El root queda con Engine "all".
func MergeSnapshots(snaps []Snapshot) Snapshot {
	merged := Snapshot{
		At:         time.Now().Unix(),
		Containers: []Container{},
		Images:     []Image{},
		Volumes:    []Volume{},
		Networks:   []Network{},
		Projects:   []Project{},
		Engines:    []EngineStatus{},
	}
	for _, snap := range snaps {
		merged.Containers = append(merged.Containers, snap.Containers...)
		merged.Images = append(merged.Images, snap.Images...)
		merged.Volumes = append(merged.Volumes, snap.Volumes...)
		merged.Networks = append(merged.Networks, snap.Networks...)
		merged.Projects = append(merged.Projects, snap.Projects...)
		merged.Engines = append(merged.Engines, snap.Engines...)
		merged.Running += snap.Running
		merged.Stopped += snap.Stopped
		merged.Unhealthy += snap.Unhealthy
		if merged.Error == "" {
			merged.Error = snap.Error
		}
	}
	merged.Engine = "all"
	return merged
}

// RunnerPorMotor devuelve un runner que ejecuta el binario que recibe como
// primer argumento: es el runner que espera Detect.
//
//	run(ctx, "podman", "version", "--format", "{{json .}}")
func RunnerPorMotor() Runner {
	return func(ctx context.Context, args ...string) (string, error) {
		if len(args) == 0 {
			return "", fmt.Errorf("falta el binario del motor")
		}
		return ExecBin(args[0])(ctx, args[1:]...)
	}
}

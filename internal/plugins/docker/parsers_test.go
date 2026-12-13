package docker

import (
	"context"
	"strings"
	"testing"
)

// M1: una fila de podman tiene otra forma que una de docker: "Names" como
// lista, "Labels" como mapa, "Ports" como lista de objetos y "Size" como
// número. Antes el unmarshal fallaba y la fila se descartaba en silencio.
const filaPodman = `{"AutoRemove":false,"Command":["sleep","300"],"Created":"2026-11-30T01:28:24.51438235-05:00","CreatedAt":"","Id":"a11e9b7faf2580a3d936f269a487a5c8f2f8aceb4d3ea06f1b66eed87c34e5ee","Image":"docker.io/library/alpine:latest","Labels":{"com.docker.compose.project":"probe","com.docker.compose.service":"web"},"Names":["probe-podman2"],"Ports":[{"host_ip":"127.0.0.1","container_port":6333,"host_port":6333,"range":2,"protocol":"tcp"}],"Size":null,"State":"running","Status":""}`

func TestContainersParseaLaFilaDePodman(t *testing.T) {
	run := nuevoFake().con("ps --no-trunc --format "+FormatoPS, filaPodman+"\tprobe\tweb\n")
	lista, err := Containers(context.Background(), run.run, false)
	if err != nil {
		t.Fatalf("Containers: %v", err)
	}
	if len(lista) != 1 {
		t.Fatalf("esperaba 1 contenedor, obtuve %d: %+v", len(lista), lista)
	}
	c := lista[0]
	if c.Name != "probe-podman2" {
		t.Errorf("Name = %q, quería probe-podman2", c.Name)
	}
	if c.Image != "docker.io/library/alpine:latest" {
		t.Errorf("Image = %q", c.Image)
	}
	if c.State != "running" {
		t.Errorf("State = %q, quería running", c.State)
	}
	if c.Project != "probe" || c.Service != "web" {
		t.Errorf("labels de compose mal: %+v", c)
	}
	if len(c.Ports) != 2 {
		t.Fatalf("puertos mal: %+v", c.Ports)
	}
	if c.Ports[0].HostPort != 6333 || c.Ports[0].Container != 6333 {
		t.Errorf("primer puerto mal: %+v", c.Ports[0])
	}
	if c.Ports[0].HostIP != "127.0.0.1" {
		t.Errorf("HostIP = %q", c.Ports[0].HostIP)
	}
	if c.Ports[1].HostPort != 6334 || c.Ports[1].Container != 6334 {
		t.Errorf("el rango de puertos no se expandió: %+v", c.Ports)
	}
}

// M1: si la línea no trae las columnas de labels (motor que no sabe de
// {{.Label}}), las labels salen del mapa del JSON. Podman lo manda como mapa
// real: sin el mapa, un valor con coma se parte en labels fantasma (B1).
func TestContainersTomaLasLabelsDelMapaDePodman(t *testing.T) {
	run := nuevoFake().con("ps --no-trunc --format "+FormatoPS, filaPodman+"\n")
	lista, err := Containers(context.Background(), run.run, false)
	if err != nil {
		t.Fatalf("Containers: %v", err)
	}
	if len(lista) != 1 {
		t.Fatalf("esperaba 1 contenedor, obtuve %d", len(lista))
	}
	if lista[0].Project != "probe" || lista[0].Service != "web" {
		t.Errorf("labels mal: %+v", lista[0])
	}
}

// M1: las imágenes de podman mandan "Size" como número y "repository"/"tag"
// en minúscula.
func TestImagesParseaLaFilaDePodman(t *testing.T) {
	fila := `{"repository":"docker.io/library/alpine","tag":"latest","Id":"3ea06e4cb95e726ea6c6cc4377570ac4c4050d78710004cbd631ca809daf7e8e","Created":1793901628,"Size":8725601}`
	run := nuevoFake().con("images --format {{json .}}", fila+"\n")
	lista, err := Images(context.Background(), run.run)
	if err != nil {
		t.Fatalf("Images: %v", err)
	}
	if len(lista) != 1 {
		t.Fatalf("esperaba 1 imagen, obtuve %d", len(lista))
	}
	if lista[0].Repository != "docker.io/library/alpine" || lista[0].Tag != "latest" {
		t.Errorf("imagen mal: %+v", lista[0])
	}
	if lista[0].Size != "8.726MB" {
		t.Errorf("Size = %q, quería 8.726MB", lista[0].Size)
	}
	if lista[0].CreatedAt == "" {
		t.Error("CreatedAt quedó vacío")
	}
}

// M7: un puerto expuesto pero NO publicado (hostPort 0) no se emite: el
// front lo pintaba como "0→80", un puerto que no existe.
func TestContainersNoEmitePuertosSinPublicar(t *testing.T) {
	run := nuevoFake().con("ps --no-trunc --format "+FormatoPS,
		`{"ID":"c1","Names":"web","State":"running","Status":"Up 1 minute","Ports":"80/tcp"}`+"\n")
	lista, err := Containers(context.Background(), run.run, false)
	if err != nil {
		t.Fatalf("Containers: %v", err)
	}
	if len(lista[0].Ports) != 0 {
		t.Errorf("un puerto sin publicar no debería emitirse: %+v", lista[0].Ports)
	}
}

func TestContainersSiEmiteLosPuertosPublicados(t *testing.T) {
	run := nuevoFake().con("ps --no-trunc --format "+FormatoPS,
		`{"ID":"c1","Names":"web","State":"running","Status":"Up 1 minute","Ports":"0.0.0.0:8080->80/tcp"}`+"\n")
	lista, err := Containers(context.Background(), run.run, false)
	if err != nil {
		t.Fatalf("Containers: %v", err)
	}
	if len(lista[0].Ports) != 1 || lista[0].Ports[0].HostPort != 8080 {
		t.Errorf("el puerto publicado debería estar: %+v", lista[0].Ports)
	}
}

// B1: el texto de labels de docker no escapa las comas. Con el texto
// partido, "x=hola,com.docker.compose.project=SPOOF" parecía un label de
// compose y falseaba el proyecto. Las columnas del formato traen el valor
// exacto.
func TestContainersNoFalseaElProyectoConUnLabelConComa(t *testing.T) {
	fila := `{"ID":"c1","Names":"web","State":"running","Status":"Up 1 minute","Labels":"x=hola,com.docker.compose.project=SPOOF"}`
	run := nuevoFake().con("ps --no-trunc --format "+FormatoPS, fila+"\tproyecto-real\tservicio-real\n")
	lista, err := Containers(context.Background(), run.run, false)
	if err != nil {
		t.Fatalf("Containers: %v", err)
	}
	if lista[0].Project != "proyecto-real" {
		t.Errorf("Project = %q, quería proyecto-real (el texto de labels no se parte)", lista[0].Project)
	}
	if lista[0].Service != "servicio-real" {
		t.Errorf("Service = %q, quería servicio-real", lista[0].Service)
	}
}

// M1: una fila que no se puede leer no se descarta en silencio: el snapshot
// la avisa, pero las filas buenas se devuelven igual.
func TestContainersAvisaLasFilasQueNoSePuedenLeer(t *testing.T) {
	run := nuevoFake().con("ps --no-trunc --format "+FormatoPS, strings.Join([]string{
		`{"ID":"roto","Names":`,
		`{"ID":"c1","Names":"bueno","State":"running","Status":"Up 1 minute"}`,
	}, "\n")+"\n")
	lista, err := Containers(context.Background(), run.run, false)
	if err != nil {
		t.Fatalf("una fila rota no puede tirar la llamada entera: %v", err)
	}
	if len(lista) != 1 || lista[0].Name != "bueno" {
		t.Errorf("la fila buena tiene que volver: %+v", lista)
	}
	run.con("images --format {{json .}}", "").
		con("volume ls --format {{json .}}", "").
		con("network ls --format {{json .}}", "")
	snap := Collect(context.Background(), run.run, false)
	if len(snap.Warnings) == 0 {
		t.Fatal("la fila que no se pudo leer tiene que quedar avisada")
	}
	if !strings.Contains(snap.Warnings[0], "no se pudieron leer") {
		t.Errorf("el aviso no explica qué pasó: %v", snap.Warnings)
	}
	if snap.Error != "" {
		t.Errorf("una fila rota no puede tirar el snapshot: %s", snap.Error)
	}
}

// B3: `df` corre `docker system df` UNA sola vez y el total sale de las
// mismas filas.

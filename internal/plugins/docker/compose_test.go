package docker

import (
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestGroupProjectsAgrupaYOrdena(t *testing.T) {
	contenedores := []Container{
		{ID: "1", Name: "web", Project: "shop", Service: "web", State: "running"},
		{ID: "2", Name: "db", Project: "shop", Service: "db", State: "running", Health: "unhealthy"},
		{ID: "3", Name: "cache", Project: "shop", Service: "cache", State: "exited"},
		{ID: "4", Name: "api", Project: "otro", Service: "api", State: "running"},
		{ID: "5", Name: "suelto", State: "running"},
	}
	proyectos := GroupProjects(contenedores)
	if len(proyectos) != 2 {
		t.Fatalf("esperaba 2 proyectos, obtuve %d: %+v", len(proyectos), proyectos)
	}
	// Ordenados por nombre.
	if proyectos[0].Name != "otro" || proyectos[1].Name != "shop" {
		t.Errorf("orden = %s, %s", proyectos[0].Name, proyectos[1].Name)
	}
	shop := proyectos[1]
	if shop.Containers != 3 || shop.Running != 2 || shop.Stopped != 1 {
		t.Errorf("conteos mal: %+v", shop)
	}
	if shop.State != "partial" {
		t.Errorf("State = %q, quería partial", shop.State)
	}
	if shop.Unhealthy != 1 {
		t.Errorf("Unhealthy = %d, quería 1", shop.Unhealthy)
	}
	if strings.Join(shop.Services, ",") != "cache,db,web" {
		t.Errorf("Services = %v, quería ordenados", shop.Services)
	}
	// El contenedor sin proyecto no arma ninguno.
	for _, p := range proyectos {
		if p.Name == "" {
			t.Error("un contenedor sin proyecto no debería crear un proyecto")
		}
	}
}

func TestGroupProjectsEstados(t *testing.T) {
	casos := []struct {
		nombre  string
		estados []string
		quiere  string
	}{
		{"todos corriendo", []string{"running", "running"}, "running"},
		{"mixto", []string{"running", "exited"}, "partial"},
		{"todos parados", []string{"exited", "created"}, "stopped"},
	}
	for _, c := range casos {
		var contenedores []Container
		for i, e := range c.estados {
			contenedores = append(contenedores, Container{ID: string(rune('a' + i)), Project: "p", State: e})
		}
		proyectos := GroupProjects(contenedores)
		if len(proyectos) != 1 {
			t.Fatalf("%s: esperaba 1 proyecto", c.nombre)
		}
		if proyectos[0].State != c.quiere {
			t.Errorf("%s: State = %q, quería %q", c.nombre, proyectos[0].State, c.quiere)
		}
	}
}

func TestGroupProjectsSinContenedores(t *testing.T) {
	if proyectos := GroupProjects(nil); len(proyectos) != 0 {
		t.Errorf("esperaba 0, obtuve %d", len(proyectos))
	}
}

func TestComposeActionAgregaDetachedAlUp(t *testing.T) {
	archivos := archivosDePrueba(t)
	f := composeFalso(t, "shop", archivos[0]).
		con("compose -p shop -f "+archivos[0]+" up -d", "contenedor creado")
	res, err := ComposeAction(context.Background(), f.run, "shop", "up")
	if err != nil {
		t.Fatalf("ComposeAction: %v", err)
	}
	if !res.OK {
		t.Error("debería estar OK")
	}
	if res.Command != "docker compose -p shop -f "+archivos[0]+" up -d" {
		t.Errorf("Command = %q", res.Command)
	}
}

func TestComposeActionSinDetachedEnOtherAcciones(t *testing.T) {
	for _, accion := range []string{"down", "restart", "stop", "pull"} {
		archivos := archivosDePrueba(t)
		f := composeFalso(t, "shop", archivos[0]).
			con("compose -p shop -f "+archivos[0]+" "+accion, "ok")
		res, err := ComposeAction(context.Background(), f.run, "shop", accion)
		if err != nil {
			t.Fatalf("%s: %v", accion, err)
		}
		if res.Command != "docker compose -p shop -f "+archivos[0]+" "+accion {
			t.Errorf("%s: Command = %q", accion, res.Command)
		}
	}
}

func TestComposeActionCortaLaSalidaLarga(t *testing.T) {
	archivos := archivosDePrueba(t)
	f := composeFalso(t, "shop", archivos[0]).
		con("compose -p shop -f "+archivos[0]+" pull", strings.Repeat("x", 900))
	res, err := ComposeAction(context.Background(), f.run, "shop", "pull")
	if err != nil {
		t.Fatalf("ComposeAction: %v", err)
	}
	if len(res.Output) != 400 {
		t.Errorf("la salida debería quedar en 400 caracteres, quedó en %d", len(res.Output))
	}
}

func TestComposeActionPropagaElError(t *testing.T) {
	f := novoFakeCompose(t)
	res, err := ComposeAction(context.Background(), f.run, "shop", "up")
	if err == nil {
		t.Fatal("el error debería volver")
	}
	if res.OK {
		t.Error("no debería estar OK")
	}
}

func novoFakeCompose(t *testing.T) *fakeRunner {
	archivos := archivosDePrueba(t)
	return composeFalso(t, "shop", archivos[0]).
		falla("compose -p shop -f "+archivos[0]+" up -d", "no such service", errors.New("no such service"))
}

// composeFalso arma un runner falso que responde el `compose ls` con un
// proyecto y los archivos de compose que se le pasan.
func composeFalso(t *testing.T, proyecto string, archivos ...string) *fakeRunner {
	t.Helper()
	ls := fmt.Sprintf(`[{"Name":%q,"Status":"running(1)","ConfigFiles":%q}]`, proyecto, strings.Join(archivos, ","))
	return nuevoFake().con("compose ls --all --format json", ls)
}

// archivosDePrueba crea los archivos de compose de un stack: el base y el
// override.
func archivosDePrueba(t *testing.T) []string {
	t.Helper()
	dir := t.TempDir()
	archivos := []string{
		filepath.Join(dir, "compose.yaml"),
		filepath.Join(dir, "docker-compose.override.yml"),
	}
	for _, ruta := range archivos {
		if err := os.WriteFile(ruta, []byte("services: {}\n"), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	return archivos
}

func TestEventsParseaElJSON(t *testing.T) {
	salida := strings.Join([]string{
		`{"Type":"container","Action":"start","time":1700000000,"Actor":{"ID":"abc123def456789","Attributes":{"name":"web","image":"nginx:latest"}}}`,
		`{"Type":"container","Action":"die","time":1700000100,"Actor":{"ID":"def456abc123789","Attributes":{"name":"viejo","exitCode":"1"}}}`,
	}, "\n")
	f := nuevoFake().con("events --since 6h --until 0s --filter type=container --format {{json .}}", salida)
	eventos, err := Events(context.Background(), f.run, "")
	if err != nil {
		t.Fatalf("Events: %v", err)
	}
	if len(eventos) != 2 {
		t.Fatalf("esperaba 2 eventos, obtuve %d", len(eventos))
	}
	// Lo más nuevo primero.
	if eventos[0].Action != "die" || eventos[1].Action != "start" {
		t.Errorf("orden = %s, %s (quería die, start)", eventos[0].Action, eventos[1].Action)
	}
	if eventos[1].Name != "web" || eventos[1].Image != "nginx:latest" {
		t.Errorf("atributos mal: %+v", eventos[1])
	}
	if eventos[1].ID != "abc123def456" {
		t.Errorf("ID = %q, quería el corto", eventos[1].ID)
	}
	if eventos[0].Exit != "1" {
		t.Errorf("Exit = %q, quería 1", eventos[0].Exit)
	}
}

func TestEventsUsaLaVentanaPorDefecto(t *testing.T) {
	f := nuevoFake().con("events --since 6h --until 0s --filter type=container --format {{json .}}", "")
	if _, err := Events(context.Background(), f.run, ""); err != nil {
		t.Fatalf("Events: %v", err)
	}
	if !f.llamado("events --since 6h --until 0s --filter type=container --format {{json .}}") {
		t.Errorf("llamó %v", f.pedidos())
	}
}

func TestEventsRespetaLaVentanaPedida(t *testing.T) {
	f := nuevoFake().con("events --since 30m --until 0s --filter type=container --format {{json .}}", "")
	if _, err := Events(context.Background(), f.run, "30m"); err != nil {
		t.Fatalf("Events: %v", err)
	}
	if !f.llamado("events --since 30m --until 0s --filter type=container --format {{json .}}") {
		t.Errorf("llamó %v", f.pedidos())
	}
}

func TestEventsSaltaLineasBasura(t *testing.T) {
	salida := strings.Join([]string{
		"",
		"no es json",
		`{"Type":"container","Action":`,
		`{"Type":"container"}`,
		`{"Type":"container","Action":"start","Actor":{"Attributes":{"name":"web"}}}`,
	}, "\n")
	f := nuevoFake().con("events --since 6h --until 0s --filter type=container --format {{json .}}", salida)
	eventos, err := Events(context.Background(), f.run, "")
	if err != nil {
		t.Fatalf("Events: %v", err)
	}
	if len(eventos) != 1 || eventos[0].Action != "start" {
		t.Fatalf("solo debía quedar el evento válido: %+v", eventos)
	}
}

func TestEventsPropagaElError(t *testing.T) {
	f := nuevoFake().falla("events --since 6h --until 0s --filter type=container --format {{json .}}", "", errors.New("daemon caído"))
	if _, err := Events(context.Background(), f.run, ""); err == nil {
		t.Fatal("el error debería volver")
	}
}

// ── A1: compose up/pull resuelven el archivo del proyecto ──────────────

// TestComposeActionPasaLosArchivosDelProyecto: el `up` lleva `-f` de cada
// archivo del proyecto. Sin eso docker busca un compose.yaml en el
// directorio del proceso y responde "no configuration file provided".
func TestComposeActionPasaLosArchivosDelProyecto(t *testing.T) {
	archivos := archivosDePrueba(t)
	f := composeFalso(t, "shop", archivos...).
		con("compose -p shop -f "+archivos[0]+" -f "+archivos[1]+" up -d", "contenedor creado")
	res, err := ComposeAction(context.Background(), f.run, "shop", "up")
	if err != nil {
		t.Fatalf("ComposeAction: %v", err)
	}
	if !res.OK {
		t.Error("debería estar OK")
	}
	querido := "docker compose -p shop -f " + archivos[0] + " -f " + archivos[1] + " up -d"
	if res.Command != querido {
		t.Errorf("Command = %q, quería %q", res.Command, querido)
	}
}

// TestComposeActionSinComposeFileDaErrorPropio: si el proyecto no tiene
// archivos, el error es propio y no se invoca al binario.
func TestComposeActionSinComposeFileDaErrorPropio(t *testing.T) {
	f := composeFalso(t, "shop", filepath.Join(t.TempDir(), "compose.yaml"))
	res, err := ComposeAction(context.Background(), f.run, "shop", "up")
	if err == nil {
		t.Fatal("el error debería volver")
	}
	if !strings.Contains(err.Error(), "no encontré el compose file de shop") {
		t.Errorf("error = %v, quería el error propio", err)
	}
	if res.OK {
		t.Error("no debería estar OK")
	}
	for _, pedido := range f.pedidos() {
		if strings.Contains(pedido, "-p shop") {
			t.Errorf("invocó al binario sin compose file: %v", f.pedidos())
		}
	}
}

// TestComposeActionIgnoraLosArchivosQueNoExisten: un archivo que ya no está
// en disco no se pasa a docker (docker fallaría con "no such file").
func TestComposeActionIgnoraLosArchivosQueNoExisten(t *testing.T) {
	archivos := archivosDePrueba(t)
	f := composeFalso(t, "shop", archivos[0], filepath.Join(t.TempDir(), "override.yml")).
		con("compose -p shop -f "+archivos[0]+" pull", "ok")
	res, err := ComposeAction(context.Background(), f.run, "shop", "pull")
	if err != nil {
		t.Fatalf("ComposeAction: %v", err)
	}
	if res.Command != "docker compose -p shop -f "+archivos[0]+" pull" {
		t.Errorf("Command = %q", res.Command)
	}
}

// TestComposeActionProyectoDesconocidoDaErrorPropio: un proyecto que no
// está en `compose ls` no tiene archivo.
func TestComposeActionProyectoDesconocidoDaErrorPropio(t *testing.T) {
	f := composeFalso(t, "otro", archivosDePrueba(t)...)
	_, err := ComposeAction(context.Background(), f.run, "shop", "up")
	if err == nil || !strings.Contains(err.Error(), "no encontré el compose file de shop") {
		t.Fatalf("error = %v, quería el error propio", err)
	}
}

// TestComposeActionDownSinArchivoNoFalla: `down` se resuelve por la
// etiqueta del proyecto, así que sin archivo sigue funcionando.
func TestComposeActionDownSinArchivoNoFalla(t *testing.T) {
	f := composeFalso(t, "shop", filepath.Join(t.TempDir(), "compose.yaml")).
		con("compose -p shop down", "ok")
	res, err := ComposeAction(context.Background(), f.run, "shop", "down")
	if err != nil {
		t.Fatalf("ComposeAction: %v", err)
	}
	if res.Command != "docker compose -p shop down" {
		t.Errorf("Command = %q", res.Command)
	}
}

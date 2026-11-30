package wecli

// Los bordes de `we wallhaven search` (Ronda B, tester en contexto cero).
//
// Todo hermético: el único servidor es un `httptest` apuntado desde
// `servidorCLI`, y las claves son falsas. Lo que los tests fijan como
// comportamiento (aunque sea raro) lo dicen en el comentario.

import (
	"encoding/json"
	"net/http"
	"net/url"
	"strings"
	"testing"
)

// TestEdgeWallhavenCLIPaginaInvalida fija que `--page` sólo acepta un entero
// >= 1, en las dos formas (`--page N` y `--page=N`). `--page -1` sale 1 por el
// rechazo del token que empieza con `-`, no por el rango: el mensaje dice
// "necesita un valor", no "inválido" (documentado, no es un fallo de exit).
func TestEdgeWallhavenCLIPaginaInvalida(t *testing.T) {
	casos := [][]string{
		{"wallhaven", "search", "--page", "abc"},
		{"wallhaven", "search", "--page", "-1"},
		{"wallhaven", "search", "--page", "0"},
		{"wallhaven", "search", "--page", "1e3"},
		{"wallhaven", "search", "--page="},
		{"wallhaven", "search", "--page", "2.5"},
	}
	for _, args := range casos {
		codigo, salida, errSalida := correr(t, args...)
		if codigo != 1 {
			t.Errorf("%v: código = %d, quería 1 (stderr: %s)", args, codigo, errSalida)
			continue
		}
		if strings.TrimSpace(salida) != "" {
			t.Errorf("%v: stdout = %q, un uso inválido no escribe nada", args, salida)
		}
		if !strings.Contains(errSalida, "--page") {
			t.Errorf("%v: stderr = %q, quería que nombre --page", args, errSalida)
		}
	}
}

// TestEdgeWallhavenCLIPaginaRepetida fija que el último `--page` gana (el
// parser pisa el valor, no acumula).
func TestEdgeWallhavenCLIPaginaRepetida(t *testing.T) {
	var visto *url.URL
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		visto = r.URL
		_, _ = w.Write([]byte(fixtureCLI))
	})
	codigo, _, errSalida := correr(t, "wallhaven", "search", "--page", "2", "--page", "5", "--json")
	if codigo != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", codigo, errSalida)
	}
	if visto == nil {
		t.Fatal("el comando no llamó a la API")
	}
	if got := visto.Query().Get("page"); got != "5" {
		t.Errorf("page = %q, quería 5 (gana el último)", got)
	}
}

// TestEdgeWallhavenCLIJSONRepetido fija `--json` como bandera sin valor: se
// puede repetir, y `--json=true` no es una forma aceptada (el parser no mira
// el `=valor` de los booleanos).
func TestEdgeWallhavenCLIJSONRepetido(t *testing.T) {
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write([]byte(fixtureCLI))
	})
	codigo, salida, errSalida := correr(t, "wallhaven", "search", "--json", "--json")
	if codigo != 0 {
		t.Fatalf("--json repetido: código = %d, quería 0 (stderr: %s)", codigo, errSalida)
	}
	var doc map[string]any
	if err := json.Unmarshal([]byte(salida), &doc); err != nil {
		t.Fatalf("--json repetido no dio un único documento: %v (%q)", err, salida)
	}

	for _, token := range []string{"--json=true", "--json=false", "--json=1"} {
		codigo, salida, errSalida := correr(t, "wallhaven", "search", token)
		if codigo != 1 {
			t.Errorf("%s: código = %d, quería 1", token, codigo)
			continue
		}
		if strings.TrimSpace(salida) != "" {
			t.Errorf("%s: stdout = %q, quería nada", token, salida)
		}
		if !strings.Contains(errSalida, "opción desconocida: --json") {
			t.Errorf("%s: stderr = %q, quería la opción desconocida", token, errSalida)
		}
	}
}

// TestEdgeWallhavenCLIDobleGuion fija que `--` no es terminador: un `--` suelto
// es una opción desconocida y no puede tragarse el resto de los argumentos.
// La única forma de pasar un valor que empieza con `-` es `--flag=valor`.
func TestEdgeWallhavenCLIDobleGuion(t *testing.T) {
	codigo, salida, errSalida := correr(t, "wallhaven", "search", "--", "--json")
	if codigo != 1 {
		t.Errorf("`-- --json`: código = %d, quería 1", codigo)
	}
	if strings.TrimSpace(salida) != "" {
		t.Errorf("`-- --json`: stdout = %q, quería nada", salida)
	}
	if !strings.Contains(errSalida, "opción desconocida: --") {
		t.Errorf("`-- --json`: stderr = %q, quería la opción desconocida", errSalida)
	}

	codigo, _, errSalida = correr(t, "wallhaven", "search", "--query", "--", "--json")
	if codigo != 1 || !strings.Contains(errSalida, "--query necesita un valor") {
		t.Errorf("`--query --`: código = %d, stderr = %q; quería el flag sin valor", codigo, errSalida)
	}

	// Con `=` el valor empieza con `-` y viaja entero: el limpiador de la
	// biblioteca conserva `-` y `_` (paridad con el `gsub("[^%w%s%-_]")` del
	// Luau), así que la query es `--json` y no `json`.
	var visto *url.URL
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		visto = r.URL
		_, _ = w.Write([]byte(fixtureCLI))
	})
	codigo, _, errSalida = correr(t, "wallhaven", "search", "--query=--json", "--json")
	if codigo != 0 {
		t.Fatalf("`--query=--json`: código = %d, quería 0 (stderr: %s)", codigo, errSalida)
	}
	if visto == nil || visto.Query().Get("q") != "--json" {
		t.Errorf("q = %v, quería --json (el `-` se conserva, como en el Luau)", visto)
	}
}

// TestEdgeWallhavenCLIAyudaDependeDelOrden fija la ayuda: si aparece antes de
// un flag inválido gana (exit 0); si aparece después, el parseo ya falló
// (exit 1). La ayuda nunca toca la red.
func TestEdgeWallhavenCLIAyudaDependeDelOrden(t *testing.T) {
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		t.Error("la ayuda no puede llamar a la API")
		_, _ = w.Write([]byte(fixtureCLI))
	})

	codigo, salida, _ := correr(t, "wallhaven", "search", "--help", "--page", "abc")
	if codigo != 0 || !strings.Contains(salida, "uso: b3l0w we wallhaven search") {
		t.Errorf("--help primero: código = %d, salida = %q", codigo, salida)
	}

	codigo, salida, errSalida := correr(t, "wallhaven", "search", "--page", "abc", "--help")
	if codigo != 1 {
		t.Errorf("--page abc --help: código = %d, quería 1 (el parseo falla antes)", codigo)
	}
	if strings.Contains(salida, "uso: b3l0w we wallhaven search") {
		t.Errorf("--page abc --help: imprimió la ayuda en stdout = %q", salida)
	}
	if !strings.Contains(errSalida, "--page") {
		t.Errorf("--page abc --help: stderr = %q, quería el error de --page", errSalida)
	}

	codigo, salida, _ = correr(t, "wallhaven", "search", "--json", "--help")
	if codigo != 0 || !strings.Contains(salida, "uso: b3l0w we wallhaven search") {
		t.Errorf("--json --help: código = %d, salida = %q", codigo, salida)
	}
	if strings.Contains(salida, `"items"`) {
		t.Errorf("--json --help emitió JSON: %q", salida)
	}

	codigo, salida, _ = correr(t, "wallhaven", "help", "search", "--json")
	if codigo != 0 || !strings.Contains(salida, "uso: b3l0w we wallhaven search") {
		t.Errorf("`help search`: código = %d, salida = %q", codigo, salida)
	}
}

// TestEdgeWallhavenCLIResFormas fija las formas de `--res` en el CLI: 2 a 5
// dígitos por lado, `x` o `X`, y nada alrededor. `1x1` no entra aunque la API
// tenga un ratio con ese nombre.
func TestEdgeWallhavenCLIResFormas(t *testing.T) {
	var visto *url.URL
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		visto = r.URL
		_, _ = w.Write([]byte(fixtureCLI))
	})

	validos := []struct{ valor, quiere string }{
		{"1920x1080", "atleast=1920x1080"},
		{"1920X1080", "atleast=1920x1080"},
		{"100x50", "atleast=100x50"},
		{"19200x10800", "atleast=19200x10800"},
	}
	for _, caso := range validos {
		codigo, _, errSalida := correr(t, "wallhaven", "search", "--res="+caso.valor, "--json")
		if codigo != 0 {
			t.Errorf("--res=%s: código = %d, quería 0 (stderr: %s)", caso.valor, codigo, errSalida)
			continue
		}
		if visto == nil || !strings.Contains(visto.RawQuery, caso.quiere) {
			t.Errorf("--res=%s: query = %v, quería %s", caso.valor, visto, caso.quiere)
		}
	}

	for _, malo := range []string{"1x1", "1920x1080x", "1920x1080 ", "1920-x1080", "x1080"} {
		codigo, salida, errSalida := correr(t, "wallhaven", "search", "--res", malo)
		if codigo != 1 {
			t.Errorf("--res %q: código = %d, quería 1", malo, codigo)
			continue
		}
		if strings.TrimSpace(salida) != "" {
			t.Errorf("--res %q: stdout = %q, quería nada", malo, salida)
		}
		if !strings.Contains(errSalida, "--res inválido") {
			t.Errorf("--res %q: stderr = %q, quería que nombre el flag", malo, errSalida)
		}
	}
}

// TestEdgeWallhavenCLIStdoutLimpioEn429 fija que un status de error no deja
// nada en stdout (ni un JSON a medias) y que el cuerpo del error se recorta.
func TestEdgeWallhavenCLIStdoutLimpioEn429(t *testing.T) {
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusTooManyRequests)
		_, _ = w.Write([]byte(strings.Repeat("x", 400)))
	})
	codigo, salida, errSalida := correr(t, "wallhaven", "search", "--json")
	if codigo != 1 {
		t.Fatalf("código = %d, quería 1", codigo)
	}
	if strings.TrimSpace(salida) != "" {
		t.Errorf("stdout = %q, un 429 no emite JSON", salida)
	}
	if !strings.Contains(errSalida, "429") {
		t.Errorf("stderr = %q, quería el status", errSalida)
	}
	if strings.Contains(errSalida, strings.Repeat("x", 200)) {
		t.Errorf("stderr = %q, quería el cuerpo recortado", errSalida)
	}
}

// TestEdgeWallhavenCLIKeyFalsaNoSeImprime fija que la key (falsa) no viaja en
// la URL ni en la salida. El riesgo de que `--api-key` quede en el argv del
// proceso (visible en /proc) no se puede observar desde acá y está documentado
// en tests.md: la recomendación es WALLHAVEN_API_KEY.
func TestEdgeWallhavenCLIKeyFalsaNoSeImprime(t *testing.T) {
	const claveFalsa = "FAKE-EDGE-KEY-0001"
	var visto *http.Request
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		visto = r.Clone(r.Context())
		_, _ = w.Write([]byte(fixtureCLI))
	})
	codigo, salida, errSalida := correr(t, "wallhaven", "search", "--api-key", claveFalsa, "--json")
	if codigo != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", codigo, errSalida)
	}
	if visto == nil {
		t.Fatal("el comando no llamó a la API")
	}
	if got := visto.Header.Get("X-API-Key"); got != claveFalsa {
		t.Errorf("X-API-Key = %q, quería la clave falsa", got)
	}
	if strings.Contains(visto.URL.RawQuery, claveFalsa) {
		t.Errorf("la key viajó en la URL: %s", visto.URL.RawQuery)
	}
	if strings.Contains(salida+errSalida, claveFalsa) {
		t.Errorf("la key se imprimió: stdout=%q stderr=%q", salida, errSalida)
	}
}

// TestEdgeWallhavenCLIQueryHostil fija que una query con sintaxis de URL llega
// como palabras separadas: ni `&` ni `#` ni `%` pueden agregar parámetros.
func TestEdgeWallhavenCLIQueryHostil(t *testing.T) {
	var visto *url.URL
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		visto = r.URL
		_, _ = w.Write([]byte(fixtureCLI))
	})
	codigo, _, errSalida := correr(t, "wallhaven", "search",
		"--query", "gato&negro=1#x%20y", "--json")
	if codigo != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", codigo, errSalida)
	}
	if visto == nil {
		t.Fatal("el comando no llamó a la API")
	}
	if got := visto.Query().Get("q"); got != "gato negro 1 x 20y" {
		t.Errorf("q = %q, quería las palabras separadas", got)
	}
	if _, ok := visto.Query()["negro"]; ok {
		t.Errorf("la query agregó un parámetro: %s", visto.RawQuery)
	}

	codigo, _, errSalida = correr(t, "wallhaven", "search", "--query", "!!!", "--json")
	if codigo != 0 {
		t.Fatalf("query vacía: código = %d (stderr: %s)", codigo, errSalida)
	}
	if _, ok := visto.Query()["q"]; ok {
		t.Errorf("una query que queda vacía no debería viajar: %s", visto.RawQuery)
	}
}

// TestEdgeWallhavenCLIKeyEnElErrorDeUso fija que una key inválida en el
// argv no se imprime cuando el comando falla por otra cosa: el flag se
// rechaza por su NOMBRE, nunca por su valor.
//
// Ojo con el riesgo que esto no cubre: `--api-key` en el argv es visible en
// `/proc/<pid>/cmdline` para cualquier proceso del mismo usuario. Por eso la
// recomendación es `WALLHAVEN_API_KEY` (el entorno), no el flag.
func TestEdgeWallhavenCLIKeyEnElErrorDeUso(t *testing.T) {
	const claveFalsa = "FAKE-EDGE-KEY-0008"
	// El flag existe pero con otro nombre: el error nombra el flag, no el valor.
	codigo, salida, errSalida := correr(t, "wallhaven", "search", "--api-key", claveFalsa, "--inventado")
	if codigo != 1 {
		t.Errorf("código = %d, quería 1", codigo)
	}
	if strings.TrimSpace(salida) != "" {
		t.Errorf("stdout = %q, quería nada", salida)
	}
	if strings.Contains(salida+errSalida, claveFalsa) {
		t.Errorf("la key se imprimió: stdout=%q stderr=%q", salida, errSalida)
	}
	if !strings.Contains(errSalida, "opción desconocida: --inventado") {
		t.Errorf("stderr = %q, quería el nombre del flag desconocido", errSalida)
	}

	// `--api-key` sin valor: el error nombra el flag, no imprime nada del valor.
	codigo, _, errSalida = correr(t, "wallhaven", "search", "--api-key")
	if codigo != 1 {
		t.Errorf("`--api-key` sin valor: código = %d, quería 1", codigo)
	}
	if !strings.Contains(errSalida, "--api-key") {
		t.Errorf("stderr = %q, quería que nombre el flag", errSalida)
	}
}

// TestEdgeWallhavenCLIFlagsConIgual fija que las formas `--flag=valor` de
// los flags con valor funcionan y viajan a la API: es la única forma de pasar
// un valor que empieza con `-`.
func TestEdgeWallhavenCLIFlagsConIgual(t *testing.T) {
	var visto *url.URL
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		visto = r.URL
		_, _ = w.Write([]byte(fixtureCLI))
	})

	codigo, _, errSalida := correr(t, "wallhaven", "search",
		"--page=3", "--query=gato", "--purity=nsfw", "--categories=anime",
		"--sorting=views", "--order=asc", "--res=1920x1080", "--ratios=16x9", "--json")
	if codigo != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", codigo, errSalida)
	}
	if visto == nil {
		t.Fatal("el comando no llamó a la API")
	}
	want := "page=3&purity=001&categories=010&sorting=views&order=asc&atleast=1920x1080&ratios=16x9&q=gato"
	if visto.RawQuery != want {
		t.Errorf("query =\n  %s\nquería\n  %s", visto.RawQuery, want)
	}
}

// TestEdgeWallhavenCLIResmodeExactoViaja fija que `--resmode exact` cambia
// el nombre del parámetro de la API: `resolutions` en vez de `atleast`.
func TestEdgeWallhavenCLIResmodeExactoViaja(t *testing.T) {
	var visto *url.URL
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		visto = r.URL
		_, _ = w.Write([]byte(fixtureCLI))
	})

	codigo, _, errSalida := correr(t, "wallhaven", "search",
		"--res", "1920x1080", "--resmode", "exact", "--json")
	if codigo != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", codigo, errSalida)
	}
	if visto == nil || !strings.Contains(visto.RawQuery, "resolutions=1920x1080") {
		t.Errorf("query = %v, quería resolutions=1920x1080", visto)
	}
	if strings.Contains(visto.RawQuery, "atleast=") {
		t.Errorf("query = %v, con --resmode exact no debe viajar atleast", visto)
	}
}

// TestEdgeWallhavenCLIRatiosInvalido falla por el flag, no por el default:
// un ratio que la API no conoce no puede volverse "todos" en silencio.
func TestEdgeWallhavenCLIRatiosInvalido(t *testing.T) {
	for _, malo := range []string{"4x5", "WIDE", "16x8", "", "16x9 "} {
		codigo, salida, errSalida := correr(t, "wallhaven", "search", "--ratios", malo)
		if codigo != 1 {
			t.Errorf("--ratios %q: código = %d, quería 1", malo, codigo)
			continue
		}
		if strings.TrimSpace(salida) != "" {
			t.Errorf("--ratios %q: stdout = %q, quería nada", malo, salida)
		}
		if !strings.Contains(errSalida, "--ratios inválido") {
			t.Errorf("--ratios %q: stderr = %q, quería que nombre el flag", malo, errSalida)
		}
	}
}

// TestEdgeWallhavenCLIPaginacionYPageEnLaURL fija que la página que se pide
// es la que viaja: `--page` es un filtro de la API, no un offset local.
func TestEdgeWallhavenCLIPaginacionYPageEnLaURL(t *testing.T) {
	var visto *url.URL
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		visto = r.URL
		_, _ = w.Write([]byte(fixtureCLI))
	})

	for _, pagina := range []string{"1", "7", "100"} {
		codigo, _, errSalida := correr(t, "wallhaven", "search", "--page", pagina, "--json")
		if codigo != 0 {
			t.Errorf("--page %s: código = %d, quería 0 (stderr: %s)", pagina, codigo, errSalida)
			continue
		}
		if visto == nil {
			t.Fatal("el comando no llamó a la API")
		}
		if got := visto.Query().Get("page"); got != pagina {
			t.Errorf("page = %q, quería %q", got, pagina)
		}
	}
}

// TestEdgeWallhavenCLISalidaVaciaEnError fija que un error del comando no
// escribe NADA en stdout, ni un JSON a medias ni una línea en blanco: un
// `we ... | jq` no puede recibir basura.
func TestEdgeWallhavenCLISalidaVaciaEnError(t *testing.T) {
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusInternalServerError)
		_, _ = w.Write([]byte("boom"))
	})

	for _, args := range [][]string{
		{"wallhaven", "search", "--json"},
		{"wallhaven", "search"},
		{"wallhaven", "search", "--query", "gato", "--json"},
	} {
		codigo, salida, _ := correr(t, args...)
		if codigo != 1 {
			t.Errorf("%v: código = %d, quería 1", args, codigo)
		}
		if salida != "" {
			t.Errorf("%v: stdout = %q, quería literalmente nada", args, salida)
		}
	}
}

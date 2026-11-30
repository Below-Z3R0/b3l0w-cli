package wecli

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"

	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins/we"
)

// fixtureCLI es la respuesta mínima de la API para los tests del comando.
const fixtureCLI = `{
  "data": [
    {"id":"8x9k2","url":"https://wallhaven.cc/w/8x9k2","resolution":"3840x2160",
     "file_size":2417345,"path":"https://w.wallhaven.cc/full/8x/wallhaven-8x9k2.jpg",
     "purity":"sfw","thumbs":{"large":"https://th.wallhaven.cc/lg/8x/8x9k2.jpg"}},
    {"id":"abc12","url":"https://wallhaven.cc/w/abc12","resolution":"1920x1080",
     "file_size":999,"path":"https://w.wallhaven.cc/full/ab/wallhaven-abc12.png",
     "purity":"sketchy"}
  ],
  "meta": {"current_page": 1, "last_page": 4}
}`

// servidorCLI levanta un httptest y apunta el cliente del comando ahí: la suite
// nunca sale a wallhaven.cc. Devuelve el handler visto por el servidor.
func servidorCLI(t *testing.T, handler http.HandlerFunc) *httptest.Server {
	t.Helper()
	srv := httptest.NewServer(handler)
	t.Cleanup(srv.Close)
	base, err := url.Parse(srv.URL)
	if err != nil {
		t.Fatalf("parsear %s: %v", srv.URL, err)
	}
	original := clienteWallhaven
	clienteWallhaven = &http.Client{Transport: reescribirHost{base: base}}
	t.Cleanup(func() {
		clienteWallhaven = original
		srv.Close()
	})
	return srv
}

// reescribirHost manda la petición (que apunta a wallhaven.cc) al httptest.
type reescribirHost struct{ base *url.URL }

func (r reescribirHost) RoundTrip(req *http.Request) (*http.Response, error) {
	copia := req.Clone(req.Context())
	copia.URL.Scheme = r.base.Scheme
	copia.URL.Host = r.base.Host
	return http.DefaultTransport.RoundTrip(copia)
}

func TestWallhavenSearchJSON(t *testing.T) {
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(fixtureCLI))
	})

	codigo, salida, errSalida := correr(t, "wallhaven", "search", "--page", "2", "--query", "gato", "--json")
	if codigo != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", codigo, errSalida)
	}
	var doc struct {
		Items []struct {
			ID       string `json:"id"`
			Title    string `json:"title"`
			Type     string `json:"type"`
			Full     string `json:"full"`
			ThumbURL string `json:"thumb_url"`
			PageURL  string `json:"page_url"`
			Bytes    int64  `json:"bytes"`
			Purity   string `json:"purity"`
		} `json:"items"`
		Page     int `json:"page"`
		LastPage int `json:"last_page"`
	}
	if err := json.Unmarshal([]byte(salida), &doc); err != nil {
		t.Fatalf("stdout no es un único JSON: %v (%q)", err, salida)
	}
	if doc.Page != 2 || doc.LastPage != 4 {
		t.Errorf("page/last_page = %d/%d, quería 2/4", doc.Page, doc.LastPage)
	}
	if len(doc.Items) != 2 {
		t.Fatalf("items = %d, quería 2", len(doc.Items))
	}
	primero := doc.Items[0]
	if primero.ID != "8x9k2" || primero.Type != "wallhaven" || primero.Title != "3840x2160" {
		t.Errorf("item[0] = %+v, quería el normalizado del Luau", primero)
	}
	if primero.ThumbURL != "https://th.wallhaven.cc/lg/8x/8x9k2.jpg" ||
		primero.PageURL != "https://wallhaven.cc/w/8x9k2" || primero.Bytes != 2417345 {
		t.Errorf("item[0] = %+v, quería los campos del panel", primero)
	}
}

func TestWallhavenSearchTabla(t *testing.T) {
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(fixtureCLI))
	})

	codigo, salida, errSalida := correr(t, "wallhaven", "search")
	if codigo != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", codigo, errSalida)
	}
	for _, esperado := range []string{"ID", "RESOLUCIÓN", "8x9k2", "3840x2160", "2.3 MB"} {
		if !strings.Contains(salida, esperado) {
			t.Errorf("stdout = %q, quería %q", salida, esperado)
		}
	}
	if !strings.Contains(errSalida, "2 resultados de la página 1 de 4") {
		t.Errorf("stderr = %q, quería el resumen de la página", errSalida)
	}
}

func TestWallhavenSearchArmaLaURL(t *testing.T) {
	var visto *url.URL
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		if strings.HasPrefix(r.URL.Path, "/api/v1/search") {
			visto = r.URL
		}
		w.Write([]byte(fixtureCLI))
	})

	codigo, _, errSalida := correr(t, "wallhaven", "search",
		"--page", "3", "--query", "gato negro", "--purity", "nsfw", "--categories", "anime",
		"--sorting", "views", "--order", "asc", "--res", "1920x1080", "--resmode", "exact", "--ratios", "16x9")
	if codigo != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", codigo, errSalida)
	}
	if visto == nil {
		t.Fatal("el comando no llamó a la API")
	}
	want := "page=3&purity=001&categories=010&sorting=views&order=asc&resolutions=1920x1080&ratios=16x9&q=gato+negro"
	if visto.RawQuery != want {
		t.Errorf("query =\n  %s\nquería\n  %s", visto.RawQuery, want)
	}
}

func TestWallhavenSearchUsaLaKeyDelEntorno(t *testing.T) {
	var cabeceras []string
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		cabeceras = append(cabeceras, r.Header.Get("X-API-Key"))
		w.Write([]byte(fixtureCLI))
	})

	t.Setenv("WALLHAVEN_API_KEY", "desde-el-entorno")
	if codigo, _, errSalida := correr(t, "wallhaven", "search", "--json"); codigo != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", codigo, errSalida)
	}
	// El flag manda sobre el entorno.
	if codigo, _, errSalida := correr(t, "wallhaven", "search", "--api-key", "desde-el-flag", "--json"); codigo != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", codigo, errSalida)
	}
	if len(cabeceras) != 2 {
		t.Fatalf("peticiones = %d, quería 2", len(cabeceras))
	}
	if cabeceras[0] != "desde-el-entorno" {
		t.Errorf("X-API-Key = %q, quería la del entorno", cabeceras[0])
	}
	if cabeceras[1] != "desde-el-flag" {
		t.Errorf("X-API-Key = %q, quería la del flag", cabeceras[1])
	}
}

func TestWallhavenSearchKeyVaciaDesactivaLaDelEntorno(t *testing.T) {
	// WI5: el flag manda también cuando viene vacío.
	var cabeceras []string
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		cabeceras = append(cabeceras, r.Header.Get("X-API-Key"))
		w.Write([]byte(fixtureCLI))
	})
	t.Setenv("WALLHAVEN_API_KEY", "del-entorno")

	if codigo, _, errSalida := correr(t, "wallhaven", "search", "--api-key=", "--json"); codigo != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", codigo, errSalida)
	}
	if codigo, _, errSalida := correr(t, "wallhaven", "search", "--json"); codigo != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", codigo, errSalida)
	}
	if len(cabeceras) != 2 {
		t.Fatalf("peticiones = %d, quería 2", len(cabeceras))
	}
	if cabeceras[0] != "" {
		t.Errorf("X-API-Key = %q, `--api-key=` vacío tenía que desactivar la del entorno", cabeceras[0])
	}
	if cabeceras[1] != "del-entorno" {
		t.Errorf("X-API-Key = %q, sin flag tiene que venir la del entorno", cabeceras[1])
	}
}

func TestWallhavenSearchNoImprimeLaKey(t *testing.T) {
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusForbidden)
		w.Write([]byte(`{"error":"invalid key"}`))
	})
	codigo, salida, errSalida := correr(t, "wallhaven", "search", "--api-key", "no-se-imprime", "--json")
	if codigo != 1 {
		t.Fatalf("código = %d, quería 1", codigo)
	}
	if strings.Contains(salida+errSalida, "no-se-imprime") {
		t.Errorf("la key se filtró: stdout=%q stderr=%q", salida, errSalida)
	}
}

func TestWallhavenSearchFallaSinJSONVacio(t *testing.T) {
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusInternalServerError)
		w.Write([]byte("boom interno"))
	})
	codigo, salida, errSalida := correr(t, "wallhaven", "search", "--json")
	if codigo != 1 {
		t.Fatalf("código = %d, quería 1", codigo)
	}
	if strings.TrimSpace(salida) != "" {
		t.Errorf("stdout = %q, quería nada: un error no emite JSON", salida)
	}
	if !strings.Contains(errSalida, "500") || !strings.Contains(errSalida, "boom interno") {
		t.Errorf("stderr = %q, quería el status y el cuerpo", errSalida)
	}
}

func TestWallhavenSearchTypoNoEcoaElValor(t *testing.T) {
	// WB1: un typo en el flag con `=valor` no puede imprimir el valor.
	for _, token := range []string{"--apikey=FAKE-SECRETO-0001", "--api_key=FAKE-SECRETO-0001"} {
		codigo, salida, errSalida := correr(t, "wallhaven", "search", token, "--json")
		if codigo != 1 {
			t.Errorf("%s: código = %d, quería 1", token, codigo)
		}
		if strings.TrimSpace(salida) != "" {
			t.Errorf("%s: stdout = %q, quería nada", token, salida)
		}
		if strings.Contains(salida+errSalida, "FAKE-SECRETO-0001") {
			t.Errorf("%s: el valor llegó a la salida: %q", token, errSalida)
		}
		if !strings.Contains(errSalida, "opción desconocida: --api") {
			t.Errorf("%s: stderr = %q, quería el nombre del flag", token, errSalida)
		}
	}
}

func TestWallhavenSearchValidaRes(t *testing.T) {
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(fixtureCLI))
	})
	for _, malo := range []string{"19201080", "a,b", "1920x1080px", "xx", "12x", "123456x1080"} {
		codigo, salida, errSalida := correr(t, "wallhaven", "search", "--res", malo)
		if codigo != 1 {
			t.Errorf("--res %q: código = %d, quería 1", malo, codigo)
			continue
		}
		if !strings.Contains(errSalida, "--res inválido") {
			t.Errorf("--res %q: stderr = %q, quería que nombre el flag", malo, errSalida)
		}
		if strings.TrimSpace(salida) != "" {
			t.Errorf("--res %q: stdout = %q, quería nada", malo, salida)
		}
	}
}

func TestWallhavenSearchNormalizaLaResMayuscula(t *testing.T) {
	var visto *url.URL
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		visto = r.URL
		w.Write([]byte(fixtureCLI))
	})
	codigo, _, errSalida := correr(t, "wallhaven", "search", "--res", "1920X1080", "--json")
	if codigo != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", codigo, errSalida)
	}
	if visto == nil || !strings.Contains(visto.RawQuery, "atleast=1920x1080") {
		t.Errorf("query = %v, quería atleast=1920x1080 normalizado", visto)
	}
}

func TestWallhavenSearchResmodeSinRes(t *testing.T) {
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(fixtureCLI))
	})
	for _, modo := range []string{"exact", "atleast"} {
		codigo, salida, errSalida := correr(t, "wallhaven", "search", "--resmode", modo)
		if codigo != 1 {
			t.Errorf("--resmode %s sin --res: código = %d, quería 1", modo, codigo)
			continue
		}
		if !strings.Contains(errSalida, "--resmode necesita --res") {
			t.Errorf("--resmode %s: stderr = %q, quería el error de uso", modo, errSalida)
		}
		if strings.TrimSpace(salida) != "" {
			t.Errorf("--resmode %s: stdout = %q, quería nada", modo, salida)
		}
	}
	// Con --res sí pasa y el modo viaja.
	codigo, _, errSalida := correr(t, "wallhaven", "search", "--resmode", "exact", "--res", "1920x1080", "--json")
	if codigo != 0 {
		t.Errorf("--resmode exact con --res: código = %d, quería 0 (stderr: %s)", codigo, errSalida)
	}
}

func TestWallhavenSearchArgumentosInvalidos(t *testing.T) {
	casos := []struct {
		args   []string
		quiere string
	}{
		{[]string{"wallhaven"}, "subcomando"},
		{[]string{"wallhaven", "inventado"}, "subcomando desconocido"},
		{[]string{"wallhaven", "search", "--sorting", "caro"}, "--sorting inválido"},
		{[]string{"wallhaven", "search", "--purity", "morado"}, "--purity inválido"},
		{[]string{"wallhaven", "search", "--categories", "paisaje"}, "--categories inválido"},
		{[]string{"wallhaven", "search", "--order", "arriba"}, "--order inválido"},
		{[]string{"wallhaven", "search", "--resmode", "casi"}, "--resmode inválido"},
		{[]string{"wallhaven", "search", "--ratios", "4x5"}, "--ratios inválido"},
		{[]string{"wallhaven", "search", "--page", "0"}, "--page inválido"},
		{[]string{"wallhaven", "search", "--page", "dos"}, "--page inválido"},
		{[]string{"wallhaven", "search", "--inventado"}, "opción desconocida"},
	}
	for _, caso := range casos {
		codigo, salida, errSalida := correr(t, caso.args...)
		if codigo != 1 {
			t.Errorf("%v: código = %d, quería 1", caso.args, codigo)
			continue
		}
		if !strings.Contains(errSalida, caso.quiere) {
			t.Errorf("%v: stderr = %q, quería %q", caso.args, errSalida, caso.quiere)
		}
		if strings.TrimSpace(salida) != "" {
			t.Errorf("%v: stdout = %q, quería nada", caso.args, salida)
		}
	}
}

func TestWallhavenSearchFlagsSinValor(t *testing.T) {
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(fixtureCLI))
	})
	for _, flag := range []string{"--page", "--query", "--purity", "--categories", "--sorting",
		"--order", "--res", "--resmode", "--ratios", "--seed", "--api-key"} {
		codigo, _, errSalida := correr(t, "wallhaven", "search", flag)
		if codigo != 1 {
			t.Errorf("%s: código = %d, quería 1", flag, codigo)
			continue
		}
		if !strings.Contains(errSalida, flag) || !strings.Contains(errSalida, "necesita") {
			t.Errorf("%s: stderr = %q, quería que pida el valor", flag, errSalida)
		}
	}
	// Un flag no se toma como valor del anterior (BUG-4).
	codigo, _, errSalida := correr(t, "wallhaven", "search", "--query", "--json")
	if codigo != 1 || !strings.Contains(errSalida, "--query") {
		t.Errorf("--query --json: código = %d, stderr = %q; quería el error del flag sin valor", codigo, errSalida)
	}
}

func TestWallhavenSearchUsaElClienteConPoliticaDeRedirects(t *testing.T) {
	// WB3: el cliente de producción no es http.DefaultClient.
	c, ok := clienteWallhaven.(*http.Client)
	if !ok {
		t.Fatalf("clienteWallhaven = %T, quería un *http.Client", clienteWallhaven)
	}
	if c.CheckRedirect == nil {
		t.Error("el cliente del comando no acota los redirects")
	}
	if c == http.DefaultClient {
		t.Error("el comando no puede usar http.DefaultClient: no filtra la key ni el esquema")
	}
}

func TestWallhavenSearchAyuda(t *testing.T) {
	for _, args := range [][]string{
		{"wallhaven", "--help"},
		{"wallhaven", "-h"},
		{"wallhaven", "help"},
		{"wallhaven", "search", "--help"},
	} {
		codigo, salida, _ := correr(t, args...)
		if codigo != 0 {
			t.Errorf("%v: código = %d, quería 0", args, codigo)
		}
		if !strings.Contains(salida, "uso: b3l0w we wallhaven search") {
			t.Errorf("%v: salida = %q, quería el uso", args, salida)
		}
	}
}

func TestWallhavenSearchNoNecesitaRedParaLaAyuda(t *testing.T) {
	// La ayuda no puede depender del cliente HTTP: sale sin tocarlo.
	clienteWallhaven = nil
	t.Cleanup(func() { clienteWallhaven = http.DefaultClient })
	if codigo, _, _ := correr(t, "wallhaven", "search", "--help"); codigo != 0 {
		t.Errorf("código = %d, quería 0", codigo)
	}
}

func TestValidWallhavenFlagsExistenParaElCLI(t *testing.T) {
	// El comando valida con las funciones del paquete: si alguna se va, el
	// default silencioso vuelve a entrar por la puerta de atrás.
	if !we.ValidWallhavenSorting("toplist") {
		t.Error("ValidWallhavenSorting no acepta el default")
	}
}

func TestWallhavenSearchSeedViajaALaAPI(t *testing.T) {
	var visto *url.URL
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		visto = r.URL
		_, _ = w.Write([]byte(`{"data":[],"meta":{"last_page":1,"seed":"aB3d5f"}}`))
	})
	// Las dos formas del flag son equivalentes y el seed llega a la URL.
	for _, args := range [][]string{
		{"wallhaven", "search", "--sorting", "random", "--seed", "aB3d5f", "--json"},
		{"wallhaven", "search", "--sorting", "random", "--seed=aB3d5f", "--json"},
	} {
		codigo, salida, errSalida := correr(t, args...)
		if codigo != 0 {
			t.Fatalf("%v: código = %d, quería 0 (stderr: %s)", args, codigo, errSalida)
		}
		if visto == nil || visto.Query().Get("seed") != "aB3d5f" {
			t.Fatalf("%v: query = %v, quería seed=aB3d5f", args, visto)
		}
		// El seed que devuelve la API viaja en el JSON para reusarlo en la
		// página siguiente.
		if !strings.Contains(salida, `"seed": "aB3d5f"`) {
			t.Errorf("%v: stdout = %q, quería el seed del meta", args, salida)
		}
	}
}

func TestWallhavenSearchSeedInvalido(t *testing.T) {
	servidorCLI(t, func(w http.ResponseWriter, r *http.Request) {
		t.Error("un --seed inválido no puede llamar a la API")
		_, _ = w.Write([]byte(fixtureCLI))
	})
	casos := [][]string{
		{"--seed", "abc12"},   // 5 caracteres
		{"--seed", "abcdefg"}, // 7 caracteres
		{"--seed", "abc-12"},  // guion fuera del alfabeto
		{"--seed", "aB3d5 "},  // espacio final
		{"--seed", "ÁÉÍÓÚ1"},  // fuera de ASCII
		{"--seed", ""},        // vacío explícito
		{"--seed="},           // vacío con `=`
		{"--seed"},            // sin valor
	}
	for _, args := range casos {
		codigo, salida, errSalida := correr(t, append([]string{"wallhaven", "search"}, args...)...)
		if codigo != 1 {
			t.Errorf("%v: código = %d, quería 1 (stderr: %s)", args, codigo, errSalida)
			continue
		}
		if strings.TrimSpace(salida) != "" {
			t.Errorf("%v: stdout = %q, quería nada", args, salida)
		}
		if !strings.Contains(errSalida, "--seed") {
			t.Errorf("%v: stderr = %q, quería que nombre el flag", args, errSalida)
		}
	}
	// El rechazo dice la forma que la API acepta.
	codigo, _, errSalida := correr(t, "wallhaven", "search", "--seed", "abc12")
	if codigo != 1 || !strings.Contains(errSalida, "6 caracteres alfanuméricos") {
		t.Errorf("--seed abc12: código = %d, stderr = %q; quería la forma esperada", codigo, errSalida)
	}
}

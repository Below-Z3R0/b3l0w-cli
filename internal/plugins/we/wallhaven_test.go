package we

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"
	"time"
)

// fixtureWallhaven es una respuesta con la forma real de la API: el segundo
// item no trae thumbs.large y el tercero no trae id (se descarta).
const fixtureWallhaven = `{
  "data": [
    {
      "id": "8x9k2",
      "url": "https://wallhaven.cc/w/8x9k2",
      "resolution": "3840x2160",
      "file_size": 2417345,
      "path": "https://w.wallhaven.cc/full/8x/wallhaven-8x9k2.jpg",
      "purity": "sfw",
      "thumbs": {"large": "https://th.wallhaven.cc/lg/8x/8x9k2.jpg", "small": "https://th.wallhaven.cc/sm/8x/8x9k2.jpg"}
    },
    {
      "id": "abc12",
      "url": "https://wallhaven.cc/w/abc12",
      "resolution": "1920x1080",
      "file_size": 999,
      "path": "https://w.wallhaven.cc/full/ab/wallhaven-abc12.png",
      "purity": "sketchy",
      "thumbs": {"small": "https://th.wallhaven.cc/sm/ab/abc12.jpg"}
    },
    {"resolution": "1920x1080"}
  ],
  "meta": {"current_page": 2, "last_page": 7, "per_page": 24, "total": 168}
}`

// redirigir manda la petición a wallhaven.cc al servidor de prueba sin tocar la
// URL original: así el handler puede verificar el path y la query reales.
type redirigir struct{ base *url.URL }

func (r redirigir) RoundTrip(req *http.Request) (*http.Response, error) {
	copia := req.Clone(req.Context())
	copia.URL.Scheme = r.base.Scheme
	copia.URL.Host = r.base.Host
	return http.DefaultTransport.RoundTrip(copia)
}

// servidorWallhaven levanta un httptest y devuelve el cliente que le pega.
func servidorWallhaven(t *testing.T, handler http.HandlerFunc) *http.Client {
	t.Helper()
	srv := httptest.NewServer(handler)
	t.Cleanup(srv.Close)
	base, err := url.Parse(srv.URL)
	if err != nil {
		t.Fatalf("parsear %s: %v", srv.URL, err)
	}
	return &http.Client{Transport: redirigir{base: base}}
}

func TestNewWallhavenHTTPClientCortaLaCadenaDeRedirects(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Redirect(w, r, "/otra", http.StatusFound)
	}))
	defer srv.Close()

	resp, err := NewWallhavenHTTPClient().Get(srv.URL)
	if err == nil {
		resp.Body.Close()
		t.Fatal("una cadena de redirects infinita debería cortar")
	}
	if !strings.Contains(err.Error(), "demasiados redirects") {
		t.Errorf("error = %v, quería el tope de saltos", err)
	}
}

func TestNewWallhavenHTTPClientRechazaBajarDeHTTPS(t *testing.T) {
	// En producción el origen es https: un salto a http en claro se rechaza.
	cliente := NewWallhavenHTTPClient()
	if cliente.CheckRedirect == nil {
		t.Fatal("el cliente de la API tiene que tener CheckRedirect")
	}
	via, _ := http.NewRequest(http.MethodGet, "https://wallhaven.cc/api/v1/search?page=1", nil)
	req, _ := http.NewRequest(http.MethodGet, "http://wallhaven.cc/api/v1/search?page=1", nil)
	err := cliente.CheckRedirect(req, []*http.Request{via})
	if err == nil {
		t.Fatal("https→http debería rechazarse")
	}
	if !strings.Contains(err.Error(), "sólo https") {
		t.Errorf("error = %v, quería el rechazo del esquema", err)
	}
}

func TestNewWallhavenHTTPClientNoMandaLaKeyAOtroHost(t *testing.T) {
	// WB3: net/http no borra una cabecera propia en un salto de host.
	var recibida []string
	destino := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		recibida = append(recibida, r.Header.Get("X-API-Key"))
		w.Write([]byte(`{"data":[],"meta":{"last_page":1}}`))
	}))
	defer destino.Close()
	origen := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Redirect(w, r, destino.URL+"/robado", http.StatusFound)
	}))
	defer origen.Close()

	req, err := http.NewRequest(http.MethodGet, origen.URL+"/api/v1/search", nil)
	if err != nil {
		t.Fatalf("request: %v", err)
	}
	req.Header.Set("X-API-Key", "FAKE-SECRETO-0003")
	resp, err := NewWallhavenHTTPClient().Do(req)
	if err != nil {
		t.Fatalf("Do: %v", err)
	}
	resp.Body.Close()

	if len(recibida) != 1 {
		t.Fatalf("el destino recibió %d peticiones, quería 1", len(recibida))
	}
	if recibida[0] != "" {
		t.Errorf("X-API-Key en el destino = %q, la key no puede viajar a otro host", recibida[0])
	}
}

func TestSearchWallhavenRespetaElClienteInyectado(t *testing.T) {
	// Con un HTTPDoer inyectado no se aplica la política del cliente propio:
	// el llamador manda (es lo que usan los tests y el CLI con su httptest).
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(`{"data":[],"meta":{"last_page":1}}`))
	})
	if _, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{}); err != nil {
		t.Fatalf("SearchWallhaven: %v", err)
	}
}

func TestBuildWallhavenURLParidadLuau(t *testing.T) {
	casos := []struct {
		nombre string
		opts   WallhavenOptions
		want   string
	}{
		{
			"vacío usa los defaults",
			WallhavenOptions{},
			"https://wallhaven.cc/api/v1/search?page=1&purity=100&categories=111&sorting=toplist",
		},
		{
			"page 0 y negativa se clampean a 1",
			WallhavenOptions{Page: 0},
			"https://wallhaven.cc/api/v1/search?page=1&purity=100&categories=111&sorting=toplist",
		},
		{
			"todos los filtros, en el orden del Luau",
			WallhavenOptions{
				Page: 3, Query: "gato negro", Purity: "nsfw", Categories: "anime",
				Sorting: "views", Order: "asc", Res: "1920x1080", Resmode: "exact", Ratios: "16x9",
			},
			"https://wallhaven.cc/api/v1/search?page=3&purity=001&categories=010&sorting=views" +
				"&order=asc&resolutions=1920x1080&ratios=16x9&q=gato+negro",
		},
		{
			"res sin resmode es un mínimo",
			WallhavenOptions{Res: "2560x1440"},
			"https://wallhaven.cc/api/v1/search?page=1&purity=100&categories=111&sorting=toplist&atleast=2560x1440",
		},
		{
			"res con basura alrededor se limpia",
			WallhavenOptions{Res: " 1920x1080 "},
			"https://wallhaven.cc/api/v1/search?page=1&purity=100&categories=111&sorting=toplist&atleast=1920x1080",
		},
		{
			// Paridad con el Luau: la `x` de "px" también es un separador, así
			// que la resolución va sin unidad.
			"res con unidad deja la x",
			WallhavenOptions{Res: "1920x1080px"},
			"https://wallhaven.cc/api/v1/search?page=1&purity=100&categories=111&sorting=toplist&atleast=1920x1080x",
		},
		{
			"res que queda vacía no se envía",
			WallhavenOptions{Res: "grande"},
			"https://wallhaven.cc/api/v1/search?page=1&purity=100&categories=111&sorting=toplist",
		},
		{
			"códigos crudos de pureza y categorías",
			WallhavenOptions{Purity: "110", Categories: "000"},
			"https://wallhaven.cc/api/v1/search?page=1&purity=110&categories=111&sorting=toplist",
		},
		{
			"pureza y sorting inválidos caen al default",
			WallhavenOptions{Purity: "purple", Sorting: "caro"},
			"https://wallhaven.cc/api/v1/search?page=1&purity=100&categories=111&sorting=toplist",
		},
		{
			"order inválido y ratio fuera de la lista no viajan",
			WallhavenOptions{Order: "sideways", Ratios: "4x5"},
			"https://wallhaven.cc/api/v1/search?page=1&purity=100&categories=111&sorting=toplist",
		},
		{
			"query con puntuación y espacios",
			WallhavenOptions{Query: "  gato,  negro!! "},
			"https://wallhaven.cc/api/v1/search?page=1&purity=100&categories=111&sorting=toplist&q=gato+negro",
		},
		{
			"query que queda vacía no se envía",
			WallhavenOptions{Query: "!!!"},
			"https://wallhaven.cc/api/v1/search?page=1&purity=100&categories=111&sorting=toplist",
		},
		{
			"la key no va en la URL",
			WallhavenOptions{APIKey: "secreto"},
			"https://wallhaven.cc/api/v1/search?page=1&purity=100&categories=111&sorting=toplist",
		},
	}
	for _, caso := range casos {
		t.Run(caso.nombre, func(t *testing.T) {
			if got := BuildWallhavenURL(caso.opts); got != caso.want {
				t.Errorf("BuildWallhavenURL() =\n  %s\nquería\n  %s", got, caso.want)
			}
		})
	}
}

func TestBuildWallhavenURLConservaGuionYGuionBajo(t *testing.T) {
	// El Luau deja pasar "-" y "_" en la búsqueda y descarta el resto.
	got := BuildWallhavenURL(WallhavenOptions{Query: "wall_paper 8k-gato"})
	if !strings.HasSuffix(got, "&q=wall_paper+8k-gato") {
		t.Errorf("URL = %s, quería la query con _ y - intactos", got)
	}
}

func TestBuildWallhavenURLPuntuacionSeparaPalabras(t *testing.T) {
	// WI1/WI2: la puntuación y los espacios Unicode separan palabras; no se
	// borran ni pegan dos términos en uno.
	casos := map[string]string{
		"gato,negro":      "gato+negro",
		"a&b=c#d%20e":     "a+b+c+d+20e",
		"gato\u00a0negro": "gato+negro", // NBSP
		"gato\u2009negro": "gato+negro", // thin space
		"café":            "caf",        // la é no es ASCII: separa y se descarta
		"  gato  ":        "gato",
	}
	for entrada, query := range casos {
		url := BuildWallhavenURL(WallhavenOptions{Query: entrada})
		if !strings.HasSuffix(url, "&q="+query) {
			t.Errorf("--query %q → %s, quería q=%s", entrada, url, query)
		}
	}
}

func TestValidWallhavenFlags(t *testing.T) {
	if !ValidWallhavenPurity("sketchy") || !ValidWallhavenPurity("011") || ValidWallhavenPurity("000") {
		t.Error("ValidWallhavenPurity no acepta los alias ni rechaza 000 (paridad con el Luau)")
	}
	if !ValidWallhavenCategories("people") || !ValidWallhavenCategories("000") || ValidWallhavenCategories("paisaje") {
		t.Error("ValidWallhavenCategories no acepta los códigos del panel")
	}
	if !ValidWallhavenSorting("hot") || ValidWallhavenSorting("caro") {
		t.Error("ValidWallhavenSorting no filtra los órdenes")
	}
	if !ValidWallhavenOrder("desc") || ValidWallhavenOrder("arriba") {
		t.Error("ValidWallhavenOrder no filtra asc/desc")
	}
	if !ValidWallhavenResmode("exact") || ValidWallhavenResmode("casi") {
		t.Error("ValidWallhavenResmode no filtra atleast/exact")
	}
	if !ValidWallhavenRatios("21x9") || ValidWallhavenRatios("4x5") {
		t.Error("ValidWallhavenRatios no filtra la lista de la API")
	}
}

func TestSearchWallhavenParseaYNormaliza(t *testing.T) {
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/api/v1/search" {
			t.Errorf("path = %q, quería /api/v1/search", r.URL.Path)
		}
		if r.Header.Get("Accept") != "application/json" {
			t.Errorf("Accept = %q, quería application/json", r.Header.Get("Accept"))
		}
		w.Header().Set("Content-Type", "application/json")
		w.Write([]byte(fixtureWallhaven))
	})

	res, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{Page: 2})
	if err != nil {
		t.Fatalf("SearchWallhaven: %v", err)
	}
	if res.Page != 2 || res.LastPage != 7 {
		t.Errorf("page/last_page = %d/%d, quería 2/7", res.Page, res.LastPage)
	}
	if len(res.Items) != 2 {
		t.Fatalf("items = %d, quería 2 (el que no trae id se descarta): %+v", len(res.Items), res.Items)
	}
	primero := res.Items[0]
	want := WallhavenItem{
		ID:       "8x9k2",
		Title:    "3840x2160",
		Type:     "wallhaven",
		Full:     "https://w.wallhaven.cc/full/8x/wallhaven-8x9k2.jpg",
		ThumbURL: "https://th.wallhaven.cc/lg/8x/8x9k2.jpg",
		PageURL:  "https://wallhaven.cc/w/8x9k2",
		Bytes:    2417345,
		Purity:   "sfw",
	}
	if primero != want {
		t.Errorf("item[0] = %+v\nquería %+v", primero, want)
	}
	// Sin thumbs.large, thumb_url queda vacío (el Luau lo deja nil).
	if segundo := res.Items[1]; segundo.ThumbURL != "" || segundo.Bytes != 999 {
		t.Errorf("item[1] = %+v, quería thumb vacío y 999 bytes", segundo)
	}
}

func TestSearchWallhavenJSONDelResultado(t *testing.T) {
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(fixtureWallhaven))
	})
	res, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{})
	if err != nil {
		t.Fatalf("SearchWallhaven: %v", err)
	}
	datos, err := json.Marshal(res)
	if err != nil {
		t.Fatalf("marshal: %v", err)
	}
	var doc map[string]any
	if err := json.Unmarshal(datos, &doc); err != nil {
		t.Fatalf("unmarshal: %v", err)
	}
	for _, clave := range []string{"items", "page", "last_page"} {
		if _, ok := doc[clave]; !ok {
			t.Errorf("falta la clave %q en %s", clave, datos)
		}
	}
	item := doc["items"].([]any)[1].(map[string]any)
	if _, ok := item["thumb_url"]; ok {
		t.Errorf("thumb_url vacío no debería viajar: %v", item)
	}
	if _, ok := item["bytes"]; !ok {
		t.Errorf("bytes siempre viaja, aunque sea 0: %v", item)
	}
}

func TestSearchWallhavenPideLaPaginaYLaKey(t *testing.T) {
	var visto *http.Request
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		visto = r.Clone(context.Background())
		w.Write([]byte(`{"data":[],"meta":{"last_page":1}}`))
	})
	_, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{
		Page: 4, Query: "gato negro", APIKey: "clave-de-prueba",
	})
	if err != nil {
		t.Fatalf("SearchWallhaven: %v", err)
	}
	q := visto.URL.Query()
	if q.Get("page") != "4" || q.Get("q") != "gato negro" {
		t.Errorf("query = %q, quería page=4&q=gato negro", visto.URL.RawQuery)
	}
	if got := visto.Header.Get("X-API-Key"); got != "clave-de-prueba" {
		t.Errorf("X-API-Key = %q, quería la key", got)
	}
	if strings.Contains(visto.URL.RawQuery, "clave-de-prueba") {
		t.Error("la key viajó en la URL")
	}
}

func TestSearchWallhavenSinKeyNoMandaElHeader(t *testing.T) {
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		if got := r.Header.Get("X-API-Key"); got != "" {
			t.Errorf("X-API-Key = %q, no debería viajar sin key", got)
		}
		w.Write([]byte(`{"data":[],"meta":{"last_page":1}}`))
	})
	if _, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{}); err != nil {
		t.Fatalf("SearchWallhaven: %v", err)
	}
}

func TestSearchWallhavenListaVaciaEsArray(t *testing.T) {
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(`{"data":[],"meta":{"last_page":3}}`))
	})
	res, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{})
	if err != nil {
		t.Fatalf("SearchWallhaven: %v", err)
	}
	if res.Items == nil {
		t.Fatal("Items = nil, quería una lista vacía")
	}
	if len(res.Items) != 0 || res.LastPage != 3 {
		t.Errorf("res = %+v, quería 0 items y last_page 3", res)
	}
	datos, _ := json.Marshal(res)
	if !strings.Contains(string(datos), `"items":[]`) {
		t.Errorf("JSON = %s, quería items:[] y no null", datos)
	}
}

func TestSearchWallhavenSinMetaUltimaPaginaUno(t *testing.T) {
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(`{"data":[{"id":"a1","resolution":"1920x1080"}]}`))
	})
	res, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{Page: 5})
	if err != nil {
		t.Fatalf("SearchWallhaven: %v", err)
	}
	if res.LastPage != 1 {
		t.Errorf("last_page = %d, quería el mínimo 1", res.LastPage)
	}
	if len(res.Items) != 1 || res.Items[0].Title != "1920x1080" {
		t.Errorf("items = %+v, quería el único item", res.Items)
	}
}

func TestSearchWallhavenErrorDeLaAPI(t *testing.T) {
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		w.Write([]byte(`{"error":"Unauthorized"}`))
	})
	_, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{})
	if err == nil {
		t.Fatal("un JSON sin data debería ser error")
	}
	if !strings.Contains(err.Error(), "Unauthorized") {
		t.Errorf("error = %v, quería el mensaje de la API", err)
	}
}

func TestSearchWallhavenSinDataNiError(t *testing.T) {
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(`{"meta":{"last_page":2}}`))
	})
	_, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{})
	if err == nil {
		t.Fatal("un JSON sin data debería ser error")
	}
	if !strings.Contains(err.Error(), "no devolvió resultados") {
		t.Errorf("error = %v, quería el mensaje genérico", err)
	}
}

func TestSearchWallhavenItemRaroNoHundeLaPagina(t *testing.T) {
	// WB4: un campo con otro tipo se coacciona o se saltea el item, pero la
	// página entera sobrevive.
	cuerpo := `{
	  "data": [
	    {"id": 12345, "resolution": "3840x2160"},
	    42,
	    {"id": "ok1", "resolution": 1920, "file_size": "2417345", "thumbs": null},
	    {"id": "", "resolution": "1920x1080"},
	    {"id": "ok2", "file_size": 1e40, "thumbs": "no soy objeto", "purity": "sfw"}
	  ],
	  "meta": {"last_page": "7"}
	}`
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(cuerpo))
	})
	res, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{})
	if err != nil {
		t.Fatalf("SearchWallhaven: %v (un item raro no puede hundir la página)", err)
	}
	if len(res.Items) != 2 {
		t.Fatalf("items = %+v, quería los 2 con id aplicable", res.Items)
	}
	if res.LastPage != 7 {
		t.Errorf("last_page = %d, quería 7 (string numérica)", res.LastPage)
	}
	primero, segundo := res.Items[0], res.Items[1]
	if primero.ID != "ok1" || primero.Title != "1920" || primero.Bytes != 2417345 || primero.ThumbURL != "" {
		t.Errorf("item[0] = %+v, quería id ok1, título 1920, 2417345 bytes y sin miniatura", primero)
	}
	if segundo.ID != "ok2" || segundo.Bytes != 0 || segundo.Purity != "sfw" {
		t.Errorf("item[1] = %+v, quería id ok2, 0 bytes y purity sfw", segundo)
	}
}

func TestSearchWallhavenStatusNo200RecortaElCuerpo(t *testing.T) {
	cuerpo := "límite de peticiones: " + strings.Repeat("x", 400)
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusTooManyRequests)
		w.Write([]byte(cuerpo))
	})
	_, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{})
	if err == nil {
		t.Fatal("un 429 debería ser error")
	}
	if !strings.Contains(err.Error(), "429") {
		t.Errorf("error = %v, quería el status", err)
	}
	recortado := strings.TrimPrefix(err.Error(), "wallhaven: status 429: ")
	if len([]rune(strings.TrimSuffix(recortado, "…"))) > wallhavenSnippetLen {
		t.Errorf("el cuerpo del error no se recortó a %d: %d caracteres", wallhavenSnippetLen, len([]rune(recortado)))
	}
	if strings.Contains(err.Error(), strings.Repeat("x", 200)) {
		t.Error("el cuerpo del error no se recortó")
	}
}

func TestSearchWallhavenTachaLaKeyEnUnErrorCon200(t *testing.T) {
	// WB2: la API (o un proxy) puede devolver 200 con `error` y la key adentro;
	// el tachado no puede vivir sólo en el camino status != 200.
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusOK)
		w.Write([]byte(`{"error":"invalid api key FAKE-SECRETO-0002"}`))
	})
	_, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{APIKey: "FAKE-SECRETO-0002"})
	if err == nil {
		t.Fatal("un 200 sin data debería ser error")
	}
	if strings.Contains(err.Error(), "FAKE-SECRETO-0002") {
		t.Errorf("error = %v, quería la key tachada", err)
	}
	if !strings.Contains(err.Error(), "invalid api key ***") {
		t.Errorf("error = %v, quería el mensaje de la API con la key tachada", err)
	}
}

func TestSearchWallhavenNoFiltraLaKeyEnElError(t *testing.T) {
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusForbidden)
		// Una API que repitiera la key en el cuerpo no puede hacer que el CLI la
		// imprima.
		w.Write([]byte(`{"error":"invalid key super-secreta"}`))
	})
	_, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{APIKey: "super-secreta"})
	if err == nil {
		t.Fatal("un 403 debería ser error")
	}
	if strings.Contains(err.Error(), "super-secreta") {
		t.Errorf("error = %v, quería la key tachada", err)
	}
	if !strings.Contains(err.Error(), "invalid key") {
		t.Errorf("error = %v, quería el mensaje de la API", err)
	}
}

func TestSearchWallhavenCuerpoDemasiadoGrande(t *testing.T) {
	// WB6: pasar el tope es un error de tamaño, no un "JSON inválido".
	relleno := strings.Repeat("x", wallhavenMaxBody)
	cuerpo := `{"data":[],"meta":{"last_page":1},"pad":"` + relleno + `"}`
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(cuerpo))
	})
	_, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{})
	if err == nil {
		t.Fatal("un cuerpo de más de 1 MiB debería ser error")
	}
	if !strings.Contains(err.Error(), "demasiado grande") {
		t.Errorf("error = %v, quería el diagnóstico del tope y no el del parser", err)
	}
	if strings.Contains(err.Error(), "JSON inválido") {
		t.Errorf("error = %v, diagnosticó el parser en vez del tamaño", err)
	}
}

func TestSearchWallhavenJSONInvalidoYVacio(t *testing.T) {
	casos := []struct {
		nombre, cuerpo, want string
	}{
		{"html", "<html>sin json</html>", "JSON inválido"},
		{"vacío", "", "respuesta vacía"},
		{"data con forma rara", `{"data":"no soy un array"}`, "data no es una lista"},
	}
	for _, caso := range casos {
		t.Run(caso.nombre, func(t *testing.T) {
			cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
				w.Write([]byte(caso.cuerpo))
			})
			_, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{})
			if err == nil {
				t.Fatalf("cuerpo %q debería ser error", caso.cuerpo)
			}
			if !strings.Contains(err.Error(), caso.want) {
				t.Errorf("error = %v, quería %q", err, caso.want)
			}
		})
	}
}

// doerFunc deja un HTTPDoer con una función: sirve para mirar la petición sin
// levantar un servidor.
type doerFunc func(*http.Request) (*http.Response, error)

func (f doerFunc) Do(req *http.Request) (*http.Response, error) { return f(req) }

func TestSearchWallhavenPoneDeadlineDeDiezSegundos(t *testing.T) {
	var visto *http.Request
	cliente := doerFunc(func(req *http.Request) (*http.Response, error) {
		visto = req
		cuerpo := `{"data":[],"meta":{"last_page":1}}`
		return &http.Response{
			StatusCode: http.StatusOK,
			Body:       io.NopCloser(strings.NewReader(cuerpo)),
		}, nil
	})
	if _, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{}); err != nil {
		t.Fatalf("SearchWallhaven: %v", err)
	}
	// El servidor HTTP no ve el deadline del cliente: se mira en la petición.
	deadline, ok := visto.Context().Deadline()
	if !ok {
		t.Fatal("la petición no lleva deadline")
	}
	if resta := time.Until(deadline); resta > wallhavenTimeout || resta < wallhavenTimeout-time.Second {
		t.Errorf("deadline a %s, quería ~%s", resta, wallhavenTimeout)
	}
}

func TestSearchWallhavenRespetaElDeadlineDelContexto(t *testing.T) {
	// El llamador ya puso su deadline: se respeta y no se agregan 10 s.
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		select {
		case <-r.Context().Done():
		case <-time.After(2 * time.Second):
		}
	})
	ctx, cancel := context.WithTimeout(context.Background(), 50*time.Millisecond)
	defer cancel()

	inicio := time.Now()
	_, err := SearchWallhaven(ctx, cliente, WallhavenOptions{})
	if err == nil {
		t.Fatal("un contexto vencido debería dar error")
	}
	if transcurrido := time.Since(inicio); transcurrido > time.Second {
		t.Errorf("tardó %s, quería cortar con el deadline del contexto", transcurrido)
	}
	if !strings.Contains(err.Error(), "context deadline exceeded") {
		t.Errorf("error = %v, quería el deadline del contexto", err)
	}
}

func TestBuildWallhavenURLSeedSoloSiSePasa(t *testing.T) {
	// Sin seed la URL default no cambia: la API elige su secuencia random en
	// cada página y el panel no puede mergear por id (D6).
	if got := BuildWallhavenURL(WallhavenOptions{Sorting: "random"}); strings.Contains(got, "seed=") {
		t.Errorf("URL sin seed = %s, no debería traer seed", got)
	}
	// Con seed viaja antes de q, en el mismo orden que el resto.
	got := BuildWallhavenURL(WallhavenOptions{Sorting: "random", Seed: "aB3d5f", Query: "gato"})
	if !strings.HasSuffix(got, "&seed=aB3d5f&q=gato") {
		t.Errorf("URL = %s, quería seed=aB3d5f antes de q", got)
	}
	// Una semilla con otra forma no entra: es el mismo contrato del CLI.
	for _, mala := range []string{"abc12", "abcdefg", "abc-12", "aB3d5f ", "a&b=c"} {
		if got := BuildWallhavenURL(WallhavenOptions{Seed: mala}); strings.Contains(got, "seed=") {
			t.Errorf("Seed %q → %s, una semilla inválida no debería viajar", mala, got)
		}
	}
}

func TestSearchWallhavenDevuelveSeedDelMeta(t *testing.T) {
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		if got := r.URL.Query().Get("seed"); got != "aB3d5f" {
			t.Errorf("seed de la query = %q, quería la pedida", got)
		}
		w.Write([]byte(`{"data":[{"id":"a1","resolution":"1920x1080"}],` +
			`"meta":{"last_page":3,"seed":"aB3d5f"}}`))
	})
	res, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{
		Sorting: "random", Seed: "aB3d5f",
	})
	if err != nil {
		t.Fatalf("SearchWallhaven: %v", err)
	}
	if res.Seed != "aB3d5f" {
		t.Errorf("Seed = %q, quería la del meta", res.Seed)
	}
	if res.LastPage != 3 || len(res.Items) != 1 {
		t.Errorf("res = %+v, quería 1 item y last_page 3", res)
	}
}

func TestSearchWallhavenJSONSeedOmitidoSiVacio(t *testing.T) {
	// El cambio es aditivo: sin seed, el documento es el de antes.
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		w.Write([]byte(`{"data":[],"meta":{"last_page":1}}`))
	})
	res, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{})
	if err != nil {
		t.Fatalf("SearchWallhaven: %v", err)
	}
	datos, err := json.Marshal(res)
	if err != nil {
		t.Fatalf("marshal: %v", err)
	}
	if strings.Contains(string(datos), `"seed"`) {
		t.Errorf("JSON = %s, un seed vacío no debería viajar", datos)
	}
	res.Seed = "aB3d5f"
	datos, err = json.Marshal(res)
	if err != nil {
		t.Fatalf("marshal: %v", err)
	}
	if !strings.Contains(string(datos), `"seed":"aB3d5f"`) {
		t.Errorf("JSON = %s, quería la semilla cuando existe", datos)
	}
}

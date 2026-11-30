package we

// Los bordes del cliente de Wallhaven (Ronda B, tester en contexto cero).
//
// Nada de red real: cada caso es un `httptest` o un `HTTPDoer` de mentira, y
// las únicas claves que aparecen son falsas. Los tests que fijan un
// comportamiento sospechoso (no necesariamente un bug) lo dicen en el
// comentario y quedan verdes; los que fijan un bug real quedan en rojo y
// nombran el archivo:línea del código.

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"strings"
	"testing"
	"time"
)

// busquedaEdge pide una búsqueda contra un cuerpo fijo y devuelve el
// resultado: el molde de los bordes de parseo.
func busquedaEdge(t *testing.T, cuerpo string) (WallhavenResult, error) {
	t.Helper()
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write([]byte(cuerpo))
	})
	return SearchWallhaven(context.Background(), cliente, WallhavenOptions{})
}

// TestEdgeWallhavenRespuestasConFormaRara mete cuerpos que la API no manda
// pero que un proxy, un captive portal o un 200 de error sí pueden mandar:
// ninguno puede entrar en pánico y cada forma tiene que diagnosticarse.
func TestEdgeWallhavenRespuestasConFormaRara(t *testing.T) {
	conError := []struct {
		nombre string
		cuerpo string
		quiere string
	}{
		{"objeto vacío", `{}`, "no devolvió resultados"},
		{"array en la raíz", `[]`, "JSON inválido"},
		{"null en la raíz", `null`, "no devolvió resultados"},
		{"data null", `{"data":null}`, "no devolvió resultados"},
		{"data objeto", `{"data":{}}`, "data no es una lista"},
		{"data texto", `{"data":"lista"}`, "data no es una lista"},
		{"data número", `{"data":42}`, "data no es una lista"},
		// Un `error` que es objeto no se desarma: sale el JSON crudo. Es fea
		// la salida, pero no pierde el diagnóstico.
		{"error objeto", `{"error":{"message":"boom"}}`, `{"message":"boom"}`},
	}
	for _, caso := range conError {
		t.Run(caso.nombre, func(t *testing.T) {
			_, err := busquedaEdge(t, caso.cuerpo)
			if err == nil {
				t.Fatalf("cuerpo %s debería ser error", caso.cuerpo)
			}
			if !strings.Contains(err.Error(), caso.quiere) {
				t.Errorf("error = %v, quería %q", err, caso.quiere)
			}
		})
	}

	// Las dos que no son error: lista vacía y lista de basura. Items nunca
	// es nil (el plugin recorre la lista sin mirar).
	for _, cuerpo := range []string{`{"data":[]}`, `{"data":[null,1,"x",{}]}`} {
		res, err := busquedaEdge(t, cuerpo)
		if err != nil {
			t.Errorf("cuerpo %s: error = %v, quería una página vacía", cuerpo, err)
			continue
		}
		if res.Items == nil {
			t.Errorf("cuerpo %s: Items = nil, quería lista vacía", cuerpo)
		}
		if len(res.Items) != 0 {
			t.Errorf("cuerpo %s: items = %+v, quería ninguno", cuerpo, res.Items)
		}
	}
}

// TestEdgeWallhavenMetaRara fija la coacción de meta.last_page: un valor que
// no es un entero positivo nunca puede bajar de 1 (si no, la paginación del
// panel daría last_page negativo o enorme).
func TestEdgeWallhavenMetaRara(t *testing.T) {
	casos := []struct {
		nombre, meta string
		want         int
	}{
		{"sin meta", ``, 1},
		{"meta null", `,"meta":null`, 1},
		{"meta vacío", `,"meta":{}`, 1},
		{"string numérica", `,"meta":{"last_page":"7"}`, 7},
		{"string decimal", `,"meta":{"last_page":"7.0"}`, 7},
		{"string basura", `,"meta":{"last_page":"abc"}`, 1},
		{"cero", `,"meta":{"last_page":0}`, 1},
		{"negativo", `,"meta":{"last_page":-5}`, 1},
		{"float trunca", `,"meta":{"last_page":2.9}`, 2},
		{"bool", `,"meta":{"last_page":true}`, 1},
		{"array", `,"meta":{"last_page":[7]}`, 1},
		{"1e300 fuera de int64", `,"meta":{"last_page":1e300}`, 1},
		{"string fuera de int64", `,"meta":{"last_page":"99999999999999999999"}`, 1},
		{"entero grande válido", `,"meta":{"last_page":1000000}`, 1000000},
	}
	for _, caso := range casos {
		t.Run(caso.nombre, func(t *testing.T) {
			res, err := busquedaEdge(t, `{"data":[]`+caso.meta+`}`)
			if err != nil {
				t.Fatalf("SearchWallhaven: %v", err)
			}
			if res.LastPage != caso.want {
				t.Errorf("last_page = %d, quería %d", res.LastPage, caso.want)
			}
		})
	}
}

// TestEdgeWallhavenCamposDeItemRaros fija cada campo de un item con el tipo
// equivocado: lo que se puede coaccionar se coacciona y el item sin id se
// saltea, pero ningún campo raro tumba la página.
func TestEdgeWallhavenCamposDeItemRaros(t *testing.T) {
	casos := []struct {
		nombre string
		item   string
		want   *WallhavenItem
	}{
		{"file_size string", `{"id":"a","file_size":"2417345"}`,
			&WallhavenItem{ID: "a", Title: "a", Bytes: 2417345}},
		{"file_size decimal string", `{"id":"b","file_size":"1.5"}`,
			&WallhavenItem{ID: "b", Title: "b", Bytes: 1}},
		{"file_size basura", `{"id":"c","file_size":"abc"}`,
			&WallhavenItem{ID: "c", Title: "c"}},
		{"file_size con espacios", `{"id":"d","file_size":" 42 "}`,
			&WallhavenItem{ID: "d", Title: "d", Bytes: 42}},
		{"file_size null", `{"id":"e","file_size":null}`,
			&WallhavenItem{ID: "e", Title: "e"}},
		{"file_size bool", `{"id":"f","file_size":true}`,
			&WallhavenItem{ID: "f", Title: "f"}},
		{"thumbs con large numérico", `{"id":"g","thumbs":{"large":123}}`,
			&WallhavenItem{ID: "g", Title: "g", ThumbURL: "123"}},
		{"thumbs string", `{"id":"h","thumbs":"https://x/y.jpg"}`,
			&WallhavenItem{ID: "h", Title: "h"}},
		{"thumbs array", `{"id":"i","thumbs":["https://x/y.jpg"]}`,
			&WallhavenItem{ID: "i", Title: "i"}},
		{"path numérico", `{"id":"j","path":123}`,
			&WallhavenItem{ID: "j", Title: "j", Full: "123"}},
		{"path null", `{"id":"k","path":null}`,
			&WallhavenItem{ID: "k", Title: "k"}},
		{"resolution null usa el id", `{"id":"l","resolution":null}`,
			&WallhavenItem{ID: "l", Title: "l"}},
		{"purity numérica", `{"id":"m","purity":5}`,
			&WallhavenItem{ID: "m", Title: "m", Purity: "5"}},
		{"id numérico se saltea", `{"id":123,"resolution":"1920x1080"}`, nil},
		{"id null se saltea", `{"id":null}`, nil},
		{"objeto sin id se saltea", `{}`, nil},
		{"elemento texto se saltea", `"texto"`, nil},
	}
	for _, caso := range casos {
		t.Run(caso.nombre, func(t *testing.T) {
			res, err := busquedaEdge(t, `{"data":[`+caso.item+`]}`)
			if err != nil {
				t.Fatalf("SearchWallhaven: %v", err)
			}
			if caso.want == nil {
				if len(res.Items) != 0 {
					t.Fatalf("items = %+v, quería el item salteado", res.Items)
				}
				return
			}
			if len(res.Items) != 1 {
				t.Fatalf("items = %+v, quería 1", res.Items)
			}
			caso.want.Type = "wallhaven"
			if got := res.Items[0]; got != *caso.want {
				t.Errorf("item = %+v\nquería %+v", got, *caso.want)
			}
			if caso.want.Full == "" {
				datos, _ := json.Marshal(res.Items[0])
				if strings.Contains(string(datos), `"full"`) {
					t.Errorf("un full vacío no debería viajar: %s", datos)
				}
			}
		})
	}
}

// TestEdgeWallhavenFileSizeFueraDeInt64 fija el bug del desborde silencioso:
//
//	wallhaven.go:428-432 — `case float64: if t > math.MaxInt64 …`. El
//	constante math.MaxInt64 se convierte a float64 (= 2^63), así que un
//	file_size de exactamente 2^63 pasa el chequeo y el `int64(t)` desborda a
//	-9223372036854775808. El contrato de asInt64 dice "cualquier otra cosa es
//	0", y acá el resultado es negativo: el CLI imprime un tamaño imposible.
//
// El mismo camino entra por un string: `strconv.ParseInt` falla con 2^63 y el
// fallback `ParseFloat` repite la comparación con el borde mal puesto
// (wallhaven.go:442-443).
func TestEdgeWallhavenFileSizeFueraDeInt64(t *testing.T) {
	casos := []struct{ nombre, size string }{
		{"número JSON", `9223372036854775808`},
		{"string numérica", `"9223372036854775808"`},
		{"float en notación científica", `9.223372036854775808e18`},
	}
	for _, caso := range casos {
		t.Run(caso.nombre, func(t *testing.T) {
			res, err := busquedaEdge(t, `{"data":[{"id":"x","file_size":`+caso.size+`}]}`)
			if err != nil {
				t.Fatalf("SearchWallhaven: %v", err)
			}
			if len(res.Items) != 1 {
				t.Fatalf("items = %+v, quería el item", res.Items)
			}
			if got := res.Items[0].Bytes; got != 0 {
				t.Errorf("Bytes = %d, quería 0 (fuera del rango de int64, wallhaven.go:428-443)", got)
			}
		})
	}
}

// TestEdgeWallhavenTopeDelCuerpoExacto fija el borde del tope de 1 MiB: justo
// en el tope se parsea y un byte más es el error de tamaño (WB6).
func TestEdgeWallhavenTopeDelCuerpoExacto(t *testing.T) {
	base := `{"data":[],"meta":{"last_page":1}}`
	exacto := base + strings.Repeat(" ", wallhavenMaxBody-len(base))
	if len(exacto) != wallhavenMaxBody {
		t.Fatalf("cuerpo de %d bytes, quería %d", len(exacto), wallhavenMaxBody)
	}
	res, err := busquedaEdge(t, exacto)
	if err != nil {
		t.Fatalf("un cuerpo de exactamente %d bytes debería parsear: %v", wallhavenMaxBody, err)
	}
	if res.LastPage != 1 {
		t.Errorf("last_page = %d, quería 1", res.LastPage)
	}

	_, err = busquedaEdge(t, exacto+" ")
	if err == nil {
		t.Fatal("un cuerpo de un byte más que el tope debería ser error")
	}
	if !strings.Contains(err.Error(), "demasiado grande") {
		t.Errorf("error = %v, quería el diagnóstico del tope", err)
	}
}

// cuerpoEdgeObservado anota si el cliente cerró el cuerpo.
type cuerpoEdgeObservado struct {
	io.Reader
	cerrado bool
}

func (c *cuerpoEdgeObservado) Close() error {
	c.cerrado = true
	return nil
}

// TestEdgeWallhavenCierraElBody fija que el cuerpo se cierra en los dos
// caminos: 200 parseado y status != 200.
func TestEdgeWallhavenCierraElBody(t *testing.T) {
	for _, status := range []int{http.StatusOK, http.StatusInternalServerError} {
		body := &cuerpoEdgeObservado{Reader: strings.NewReader(`{"data":[]}`)}
		cliente := doerFunc(func(*http.Request) (*http.Response, error) {
			return &http.Response{StatusCode: status, Header: http.Header{}, Body: body}, nil
		})
		_, _ = SearchWallhaven(context.Background(), cliente, WallhavenOptions{})
		if !body.cerrado {
			t.Errorf("status %d: el cuerpo quedó abierto", status)
		}
	}
}

// cuerpoEdgeCortado entrega un pedazo de JSON y después falla, como una
// conexión que se corta a mitad de la respuesta.
type cuerpoEdgeCortado struct{ entregado bool }

func (c *cuerpoEdgeCortado) Read(p []byte) (int, error) {
	if !c.entregado {
		c.entregado = true
		return copy(p, `{"data":[`), nil
	}
	return 0, errors.New("conexión cortada")
}

func (c *cuerpoEdgeCortado) Close() error { return nil }

// TestEdgeWallhavenErrorDeLectura fija que un cuerpo que falla a mitad de
// camino se diagnostica como lectura y no como JSON inválido.
func TestEdgeWallhavenErrorDeLectura(t *testing.T) {
	cliente := doerFunc(func(*http.Request) (*http.Response, error) {
		return &http.Response{StatusCode: http.StatusOK, Header: http.Header{}, Body: &cuerpoEdgeCortado{}}, nil
	})
	_, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{})
	if err == nil {
		t.Fatal("un cuerpo que falla a mitad debería ser error")
	}
	if !strings.Contains(err.Error(), "leer la respuesta") || !strings.Contains(err.Error(), "conexión cortada") {
		t.Errorf("error = %v, quería el diagnóstico de lectura con la causa", err)
	}
}

// TestEdgeWallhavenSinContentTypeParseaIgual fija que el parser no exige
// Content-Type: un proxy que lo omite no puede romper la búsqueda.
func TestEdgeWallhavenSinContentTypeParseaIgual(t *testing.T) {
	cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
		if ct := w.Header().Get("Content-Type"); ct != "" {
			t.Errorf("el handler no debería fijar Content-Type, hay %q", ct)
		}
		_, _ = w.Write([]byte(`{"data":[],"meta":{"last_page":2}}`))
	})
	res, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{})
	if err != nil {
		t.Fatalf("sin Content-Type: %v", err)
	}
	if res.LastPage != 2 {
		t.Errorf("last_page = %d, quería 2", res.LastPage)
	}
}

// TestEdgeWallhavenStatusRaros fija que cualquier status distinto de 200 es
// error con el status en el mensaje, incluido un 302 sin Location (que net/http
// entrega como respuesta final) y un 204 sin cuerpo.
func TestEdgeWallhavenStatusRaros(t *testing.T) {
	for _, status := range []int{
		http.StatusTooManyRequests, http.StatusInternalServerError,
		http.StatusFound, http.StatusNotFound, http.StatusNoContent,
	} {
		t.Run(strconv.Itoa(status), func(t *testing.T) {
			cliente := servidorWallhaven(t, func(w http.ResponseWriter, r *http.Request) {
				w.WriteHeader(status)
			})
			_, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{})
			if err == nil {
				t.Fatalf("status %d debería ser error", status)
			}
			if !strings.Contains(err.Error(), strconv.Itoa(status)) {
				t.Errorf("error = %v, quería el status %d", err, status)
			}
		})
	}
}

// servidorDeSaltos arma una cadena de `saltos` redirects que termina en un
// 200, y devuelve el cliente de la API apuntado ahí.
func servidorDeSaltos(t *testing.T, saltos int) (HTTPDoer, *int) {
	t.Helper()
	vistos := 0
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		vistos++
		if r.URL.Path == "/api/v1/search" {
			http.Redirect(w, r, "/r1", http.StatusFound)
			return
		}
		n, err := strconv.Atoi(strings.TrimPrefix(r.URL.Path, "/r"))
		if err != nil {
			t.Errorf("path inesperado %q", r.URL.Path)
			return
		}
		if n >= saltos {
			_, _ = w.Write([]byte(`{"data":[],"meta":{"last_page":1}}`))
			return
		}
		http.Redirect(w, r, fmt.Sprintf("/r%d", n+1), http.StatusFound)
	}))
	t.Cleanup(srv.Close)
	base, err := url.Parse(srv.URL)
	if err != nil {
		t.Fatalf("parsear %s: %v", srv.URL, err)
	}
	cliente := NewWallhavenHTTPClient()
	cliente.Transport = redirigir{base: base}
	return cliente, &vistos
}

// TestEdgeWallhavenTopeDeRedirects fija el contrato del tope de saltos.
//
//	wallhaven.go:161-162 — "wallhavenMaxRedirects es el tope de saltos que
//	sigue una búsqueda" (= 5), y el doc de NewWallhavenHTTPClient dice
//	"máximo 5 saltos". Pero el chequeo `len(via) >= wallhavenMaxRedirects`
//	(wallhaven.go:171) corta cuando ya se siguieron 5, así que en la práctica
//	sólo se siguen 4: una respuesta que necesita el quinto salto se rechaza.
//
// Los tres subtests juntos dejan ver la discrepancia: 4 entran, 5 debería
// entrar (doc) y no entra, 6 se rechaza.
func TestEdgeWallhavenTopeDeRedirects(t *testing.T) {
	t.Run("cuatro saltos entran", func(t *testing.T) {
		cliente, _ := servidorDeSaltos(t, 4)
		if _, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{}); err != nil {
			t.Fatalf("4 redirects deberían entrar: %v", err)
		}
	})
	t.Run("cinco saltos entran", func(t *testing.T) {
		cliente, _ := servidorDeSaltos(t, 5)
		if _, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{}); err != nil {
			t.Fatalf("5 redirects es el tope documentado (wallhaven.go:161-171) y se rechazó: %v", err)
		}
	})
	t.Run("seis saltos se rechazan", func(t *testing.T) {
		cliente, _ := servidorDeSaltos(t, 6)
		_, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{})
		if err == nil {
			t.Fatal("6 redirects deberían cortar")
		}
		if !strings.Contains(err.Error(), "demasiados redirects") {
			t.Errorf("error = %v, quería el tope de saltos", err)
		}
	})
}

// TestEdgeWallhavenBOMYBasuraAlFinal fija qué pasa con un cuerpo que no es
// JSON limpio: BOM, basura al final o dos documentos son error, y whitespace
// al final no.
func TestEdgeWallhavenBOMYBasuraAlFinal(t *testing.T) {
	malos := []struct{ nombre, cuerpo string }{
		{"BOM", "\ufeff{\"data\":[]}"},
		{"basura al final", `{"data":[]} basura`},
		{"dos documentos", `{"data":[]}{"data":[]}`},
		{"coma final", `{"data":[],}`},
	}
	for _, caso := range malos {
		t.Run(caso.nombre, func(t *testing.T) {
			_, err := busquedaEdge(t, caso.cuerpo)
			if err == nil {
				t.Fatalf("cuerpo %q debería ser error", caso.cuerpo)
			}
			if !strings.Contains(err.Error(), "JSON inválido") {
				t.Errorf("error = %v, quería el diagnóstico de JSON", err)
			}
		})
	}

	if _, err := busquedaEdge(t, "{\"data\":[]}\n\t  \n"); err != nil {
		t.Errorf("whitespace al final no es error: %v", err)
	}
}

// TestEdgeWallhavenURLResCoaccionadaComoElLuau fija la limpieza de --res en la
// biblioteca. La X mayúscula y una resolución sin dígitos se coaccionan igual
// que el `gsub("[^%dx]")` de lib/wallhaven.luau: es paridad, no un arreglo.
// En el CLI no llegan porque `--res` exige ANCHOxALTO.
func TestEdgeWallhavenURLResCoaccionadaComoElLuau(t *testing.T) {
	casos := []struct{ res, quiere string }{
		{"1920x1080", "atleast=1920x1080"},
		{"1920X1080", "atleast=19201080"}, // la X se cae: paridad con el Luau
		{"1920 x 1080", "atleast=1920x1080"},
		{"x", "atleast=x"}, // sin dígitos, igual viaja: paridad con el Luau
		{"0000x0000", "atleast=0000x0000"},
	}
	for _, caso := range casos {
		got := BuildWallhavenURL(WallhavenOptions{Res: caso.res})
		if !strings.HasSuffix(got, caso.quiere) {
			t.Errorf("Res %q → %s, quería el sufijo %q", caso.res, got, caso.quiere)
		}
	}
}

// TestEdgeWallhavenURLQueryHostil fija que nada de la query del usuario llega
// cruda a la URL: `&`, `=`, `#` y `%` son separadores, no sintaxis.
func TestEdgeWallhavenURLQueryHostil(t *testing.T) {
	conQuery := map[string]string{
		"gato&negro":     "q=gato+negro",
		"gato=negro":     "q=gato+negro",
		"gato#negro":     "q=gato+negro",
		"gato%20negro":   "q=gato+20negro",
		"🎨 gato":         "q=gato",
		"?page=9":        "q=page+9",
		"tab\tnewline\n": "q=tab+newline",
		"a b":            "q=a+b",
	}
	for entrada, quiere := range conQuery {
		got := BuildWallhavenURL(WallhavenOptions{Query: entrada})
		if strings.ContainsAny(got, "#") {
			t.Errorf("--query %q metió un fragmento en la URL: %s", entrada, got)
		}
		if strings.Count(got, "?") != 1 {
			t.Errorf("--query %q metió un segundo ?: %s", entrada, got)
		}
		if !strings.HasSuffix(got, "&"+quiere) {
			t.Errorf("--query %q → %s, quería el sufijo %q", entrada, got, quiere)
		}
	}

	for _, vacia := range []string{"", "   ", "!!!", "···", "+"} {
		got := BuildWallhavenURL(WallhavenOptions{Query: vacia})
		if strings.Contains(got, "q=") {
			t.Errorf("--query %q no debería viajar: %s", vacia, got)
		}
	}

	larga := strings.Repeat("ab ", 5000)
	got := BuildWallhavenURL(WallhavenOptions{Query: larga})
	quiere := "q=" + strings.TrimSuffix(strings.Repeat("ab+", 5000), "+")
	if !strings.HasSuffix(got, quiere) {
		t.Errorf("query larga: la URL tiene %d bytes y no termina en la query esperada (%d bytes)",
			len(got), len(quiere))
	}
}

// TestEdgeWallhavenMetaConTipoDistinto fija que un `meta` con otro tipo no
// hunde la página.
//
// Es el mismo contrato que WB4 fijó para los items: "un campo con otro tipo
// no puede hundir la página entera". Pero el sobre (`wallhavenEnvelope`,
// wallhaven.go:273-281) tipa `meta` como `*wallhavenMeta`, así que un `meta`
// que no es un objeto hace fallar el `json.Unmarshal` de TODO el sobre
// (wallhaven.go:348) y la lista de items se pierde aunque venga perfecta:
//
//	{"data":[{"id":"a","resolution":"1920x1080"}],"meta":"x"}
//
//	→ "wallhaven: JSON inválido: json: cannot unmarshal string into Go
//	   struct field wallhavenEnvelope.meta of type we.wallhavenMeta"
//
// El Luau no pierde nada: `type(meta) == "table"` es falso, `last` queda en 1
// y la página se devuelve entera (verificado con el módulo real de Luau).
//
// BUG REAL: queda en rojo hasta que producción tipifique `meta` como `any`.
func TestEdgeWallhavenMetaConTipoDistinto(t *testing.T) {
	casos := []struct {
		nombre string
		meta   string
	}{
		{"meta string", `,"meta":"x"`},
		{"meta array", `,"meta":[]`},
		{"meta número", `,"meta":5`},
		{"meta bool", `,"meta":true`},
	}
	for _, caso := range casos {
		t.Run(caso.nombre, func(t *testing.T) {
			cuerpo := `{"data":[{"id":"a","resolution":"1920x1080"}]` + caso.meta + `}`
			res, err := busquedaEdge(t, cuerpo)
			if err != nil {
				t.Fatalf("SearchWallhaven: %v (un meta raro no puede hundir la página: wallhaven.go:273-281 y 348)", err)
			}
			if len(res.Items) != 1 {
				t.Errorf("items = %+v, quería el item", res.Items)
			}
			if res.LastPage != 1 {
				t.Errorf("last_page = %d, quería 1", res.LastPage)
			}
		})
	}
}

// redirigirTLS manda la petición a un servidor TLS de prueba: reescribe el
// host de wallhaven.cc al del servidor y deja pasar el resto (por ejemplo un
// redirect a otro host) por el transporte que confía en el certificado de
// prueba.
type redirigirTLS struct {
	base  *url.URL
	inner http.RoundTripper
}

func (r redirigirTLS) RoundTrip(req *http.Request) (*http.Response, error) {
	// Sólo se reescribe la petición a la API: un redirect a otro host tiene
	// que ir tal cual, para poder observar qué recibe.
	if req.URL.Host != "wallhaven.cc" {
		return r.inner.RoundTrip(req)
	}
	copia := req.Clone(req.Context())
	copia.URL.Scheme = r.base.Scheme
	copia.URL.Host = r.base.Host
	return r.inner.RoundTrip(copia)
}

// TestEdgeWallhavenRedirectAOtroHostNoMandaLaKey fija, de punta a punta, que
// la key no viaja a un host distinto: la búsqueda manda `X-API-Key` y el
// destino del redirect tiene que recibir la petición SIN la cabecera.
//
// El destino es un servidor TLS distinto del origen: como el `Location` es
// https, la regla de esquema (wallhaven.go:177) no muerde y queda la del host
// (wallhaven.go:180-183).
func TestEdgeWallhavenRedirectAOtroHostNoMandaLaKey(t *testing.T) {
	var recibida string
	destino := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		recibida = r.Header.Get("X-API-Key")
		_, _ = w.Write([]byte(`{"data":[],"meta":{"last_page":1}}`))
	}))
	t.Cleanup(destino.Close)

	origen := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Redirect(w, r, destino.URL+"/destino", http.StatusFound)
	}))
	t.Cleanup(origen.Close)

	base, err := url.Parse(origen.URL)
	if err != nil {
		t.Fatalf("parsear %s: %v", origen.URL, err)
	}
	cliente := NewWallhavenHTTPClient()
	cliente.Transport = redirigirTLS{base: base, inner: origen.Client().Transport}

	if _, err := SearchWallhaven(context.Background(), cliente, WallhavenOptions{
		APIKey: "FAKE-SECRETO-EDGE-0007",
	}); err != nil {
		t.Fatalf("SearchWallhaven: %v", err)
	}
	if recibida != "" {
		t.Errorf("X-API-Key en el otro host = %q, la key no puede viajar a otro host (wallhaven.go:180-183)", recibida)
	}
}

// TestEdgeWallhavenRedirectAEsquemaDistinto fija que un salto a http:// se
// rechaza aunque el servidor de prueba sea http: la regla mira el esquema
// del ORIGEN (https, como en producción), no el del salto.
func TestEdgeWallhavenRedirectAEsquemaDistinto(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Redirect(w, r, "http://otro-host/robado", http.StatusFound)
	}))
	t.Cleanup(srv.Close)

	base, err := url.Parse(srv.URL)
	if err != nil {
		t.Fatalf("parsear %s: %v", srv.URL, err)
	}
	cliente := NewWallhavenHTTPClient()
	cliente.Transport = redirigir{base: base}

	_, err = SearchWallhaven(context.Background(), cliente, WallhavenOptions{})
	if err == nil {
		t.Fatal("un redirect a http:// debería rechazarse")
	}
	if !strings.Contains(err.Error(), "sólo https") {
		t.Errorf("error = %v, quería el rechazo del esquema (wallhaven.go:177-179)", err)
	}
}

// TestEdgeWallhavenTimeoutDelServidorLento fija que un servidor que duerme
// más que el deadline corta la búsqueda: no se espera al servidor y el error
// dice qué pasó. El servidor también tiene que ver al cliente irse.
func TestEdgeWallhavenTimeoutDelServidorLento(t *testing.T) {
	desconectado := make(chan struct{})
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		select {
		case <-r.Context().Done():
			close(desconectado)
		case <-time.After(3 * time.Second):
		}
	}))
	t.Cleanup(srv.Close)

	base, err := url.Parse(srv.URL)
	if err != nil {
		t.Fatalf("parsear %s: %v", srv.URL, err)
	}
	cliente := &http.Client{Transport: redirigir{base: base}}

	ctx, cancel := context.WithTimeout(context.Background(), 100*time.Millisecond)
	defer cancel()

	inicio := time.Now()
	_, err = SearchWallhaven(ctx, cliente, WallhavenOptions{})
	if err == nil {
		t.Fatal("un servidor colgado debería dar error")
	}
	if transcurrido := time.Since(inicio); transcurrido > 2*time.Second {
		t.Errorf("tardó %s, el deadline tenía que cortar la búsqueda", transcurrido)
	}
	if !strings.Contains(err.Error(), "context deadline exceeded") {
		t.Errorf("error = %v, quería el diagnóstico del deadline", err)
	}
	select {
	case <-desconectado:
	case <-time.After(2 * time.Second):
		t.Error("el servidor no vio al cliente irse: la conexión quedó colgada")
	}
}

// TestEdgeWallhavenParidadDeItemsConElLuau documenta, caso por caso, dónde
// el cliente Go coacciona distinto del Luau del plugin
// (wallpaper/lib/wallhaven.luau). Los valores del Luau se sacaron corriendo
// ese módulo real con el intérprete de Luau; acá sólo se fija el
// comportamiento de Go y se anota el del Luau al lado.
//
// Go es más tolerante a propósito (WB4: un campo con otro tipo no puede hundir
// la página) salvo en `meta`, donde es MENOS tolerante que el Luau.
func TestEdgeWallhavenParidadDeItemsConElLuau(t *testing.T) {
	casos := []struct {
		nombre string
		item   string
		quiere *WallhavenItem
		luau   string
	}{
		{
			"resolution numérico",
			`{"id":"a","resolution":1920}`,
			&WallhavenItem{ID: "a", Title: "1920"},
			`title = id ("a"): el Luau exige que la resolución sea un string`,
		},
		{
			"path numérico",
			`{"id":"a","path":123}`,
			&WallhavenItem{ID: "a", Title: "a", Full: "123"},
			`full = nil: el Luau exige que el path sea un string`,
		},
		{
			"purity numérico",
			`{"id":"a","purity":5}`,
			&WallhavenItem{ID: "a", Title: "a", Purity: "5"},
			`purity = nil: el Luau exige que la pureza sea un string`,
		},
		{
			"thumbs.large numérico",
			`{"id":"a","thumbs":{"large":123}}`,
			&WallhavenItem{ID: "a", Title: "a", ThumbURL: "123"},
			`thumb_url = nil: el Luau exige que la miniatura sea un string`,
		},
		{
			"file_size decimal string",
			`{"id":"a","file_size":"1.5"}`,
			&WallhavenItem{ID: "a", Title: "a", Bytes: 1},
			`bytes = 1.5: el Luau deja el float (tonumber), Go trunca al int64`,
		},
		{
			"id vacío",
			`{"id":"","resolution":"1920x1080"}`,
			nil,
			`lo CONSERVA (id = ""): el Luau no descarta el item sin id (WI4)`,
		},
		{
			"path vacío",
			`{"id":"a","path":""}`,
			&WallhavenItem{ID: "a", Title: "a"},
			`full = "": el Luau lo deja como string vacío (Go lo omite del JSON)`,
		},
	}
	for _, caso := range casos {
		t.Run(caso.nombre, func(t *testing.T) {
			res, err := busquedaEdge(t, `{"data":[`+caso.item+`]}`)
			if err != nil {
				t.Fatalf("SearchWallhaven: %v", err)
			}
			if caso.quiere == nil {
				if len(res.Items) != 0 {
					t.Fatalf("items = %+v, quería el item salteado", res.Items)
				}
				return
			}
			if len(res.Items) != 1 {
				t.Fatalf("items = %+v, quería 1", res.Items)
			}
			caso.quiere.Type = "wallhaven"
			if got := res.Items[0]; got != *caso.quiere {
				t.Errorf("item = %+v\nquería %+v", got, *caso.quiere)
			}
		})
	}

	// `meta.last_page`: el Luau sólo acepta un número.
	meta := []struct {
		nombre, meta string
		quiere       int
		luau         string
	}{
		{"string numérica", `,"meta":{"last_page":"7"}`, 7, `last = 1: el Luau exige que sea un número`},
		{"float enorme", `,"meta":{"last_page":1e300}`, 1, `last = 1e300: el Luau no acota el float`},
		{"decimal", `,"meta":{"last_page":2.9}`, 2, `last = 2: el Luau aplica math.floor`},
	}
	for _, caso := range meta {
		t.Run("last_page "+caso.nombre, func(t *testing.T) {
			res, err := busquedaEdge(t, `{"data":[]`+caso.meta+`}`)
			if err != nil {
				t.Fatalf("SearchWallhaven: %v", err)
			}
			if res.LastPage != caso.quiere {
				t.Errorf("last_page = %d, quería %d", res.LastPage, caso.quiere)
			}
		})
	}
}

// TestEdgeWallhavenMetaBasuraSinSeed fija que leer `meta.seed` no cambia la
// tolerancia del `meta`: uno que no es objeto, sin seed o con un seed que no es
// string deja Seed vacío, y la página se devuelve entera (el mismo contrato de
// HW3). Un seed escalar se coacciona a texto, como el resto de los campos.
func TestEdgeWallhavenMetaBasuraSinSeed(t *testing.T) {
	casos := []struct {
		nombre, meta, quiere string
		lastPage             int
	}{
		{"sin meta", ``, "", 1},
		{"meta null", `,"meta":null`, "", 1},
		{"meta string", `,"meta":"x"`, "", 1},
		{"meta array", `,"meta":[]`, "", 1},
		{"meta número", `,"meta":5`, "", 1},
		{"meta bool", `,"meta":true`, "", 1},
		{"meta sin seed", `,"meta":{"last_page":2}`, "", 2},
		{"seed vacía", `,"meta":{"seed":""}`, "", 1},
		{"seed null", `,"meta":{"seed":null}`, "", 1},
		{"seed array", `,"meta":{"seed":["a"]}`, "", 1},
		{"seed numérica", `,"meta":{"seed":123456}`, "123456", 1},
		{"seed y last_page", `,"meta":{"last_page":4,"seed":"aB3d5f"}`, "aB3d5f", 4},
	}
	for _, caso := range casos {
		t.Run(caso.nombre, func(t *testing.T) {
			cuerpo := `{"data":[{"id":"a","resolution":"1920x1080"}]` + caso.meta + `}`
			res, err := busquedaEdge(t, cuerpo)
			if err != nil {
				t.Fatalf("SearchWallhaven: %v (un meta raro no puede hundir la página)", err)
			}
			if len(res.Items) != 1 {
				t.Errorf("items = %+v, quería el item", res.Items)
			}
			if res.Seed != caso.quiere {
				t.Errorf("Seed = %q, quería %q", res.Seed, caso.quiere)
			}
			if res.LastPage != caso.lastPage {
				t.Errorf("last_page = %d, quería %d", res.LastPage, caso.lastPage)
			}
		})
	}
}

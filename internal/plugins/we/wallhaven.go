package we

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"net/http"
	"strconv"
	"strings"
	"time"
)

// WallhavenAPIBase es la base de la API pública de Wallhaven. La búsqueda vive
// en <base>/search.
const WallhavenAPIBase = "https://wallhaven.cc/api/v1"

const (
	// wallhavenTimeout es el techo de una búsqueda cuando el contexto no trae
	// deadline propio: una API colgada no puede colgar al panel.
	wallhavenTimeout = 10 * time.Second
	// wallhavenMaxBody acota lo que se lee del cuerpo; si el cuerpo lo pasa se
	// avisa por tamaño en vez de parsear un JSON cortado (WB6).
	wallhavenMaxBody = 1 << 20
	// wallhavenSnippetLen es lo que se muestra del cuerpo cuando el status no
	// es 200: suficiente para entender el error y corto para un mensaje.
	wallhavenSnippetLen = 160
	// Defaults de la API, los mismos del Luau (lib/wallhaven.luau).
	wallhavenPurityDefault     = "sfw"
	wallhavenCategoriesDefault = "all"
	wallhavenSortingDefault    = "toplist"
	// wallhavenSeedLen es el largo de una semilla de la API: `meta.seed` trae
	// 6 alfanuméricos y `seed=` acepta la misma forma.
	wallhavenSeedLen = 6
)

// Wallhaven filtra por bits de tres dígitos (sfw, sketchy, nsfw): los nombres
// son un alias de la combinación. Los códigos crudos se aceptan por paridad
// con el panel, que puede mandar "010" en vez de "anime".
var (
	wallhavenPurities = map[string]string{
		"sfw":     "100",
		"sketchy": "010",
		"nsfw":    "001",
		"all":     "111",
		"100":     "100",
		"110":     "110",
		"101":     "101",
		"011":     "011",
		"111":     "111",
	}
	wallhavenCategories = map[string]string{
		"general": "100",
		"anime":   "010",
		"people":  "001",
		"all":     "111",
		"000":     "111", // ninguna categoría marcada es "todas"
		"001":     "001",
		"010":     "010",
		"011":     "011",
		"100":     "100",
		"101":     "101",
		"110":     "110",
		"111":     "111",
	}
	wallhavenSortings = map[string]bool{
		"relevance":  true,
		"random":     true,
		"date_added": true,
		"toplist":    true,
		"views":      true,
		"favorites":  true,
		"hot":        true,
	}
	// Proporciones que acepta la API (las mismas que expone el sitio).
	wallhavenRatios = map[string]bool{
		"landscape": true,
		"portrait":  true,
		"16x9":      true,
		"16x10":     true,
		"21x9":      true,
		"32x9":      true,
		"48x9":      true,
		"9x16":      true,
		"10x16":     true,
		"9x18":      true,
		"1x1":       true,
		"3x2":       true,
		"4x3":       true,
		"5x4":       true,
	}
)

// ValidWallhavenPurity dice si el valor es una pureza aceptada. Estas funciones
// existen para que el CLI rechace un flag inválido con un error de uso en vez de
// caer al default en silencio.
func ValidWallhavenPurity(v string) bool {
	_, ok := wallhavenPurities[v]
	return ok
}

// ValidWallhavenCategories dice si el valor es una categoría aceptada.
func ValidWallhavenCategories(v string) bool {
	_, ok := wallhavenCategories[v]
	return ok
}

// ValidWallhavenSorting dice si el valor es un orden aceptado.
func ValidWallhavenSorting(v string) bool { return wallhavenSortings[v] }

// ValidWallhavenOrder dice si el valor es asc o desc.
func ValidWallhavenOrder(v string) bool { return v == "asc" || v == "desc" }

// ValidWallhavenResmode dice si el valor es atleast o exact.
func ValidWallhavenResmode(v string) bool { return v == "atleast" || v == "exact" }

// ValidWallhavenRatios dice si la proporción está en la lista de la API.
func ValidWallhavenRatios(v string) bool { return wallhavenRatios[v] }

// ValidWallhavenSeed dice si el valor tiene la forma de una semilla de la API:
// 6 caracteres alfanuméricos, la misma que devuelve `meta.seed` con
// `sorting=random`. Sin esa forma la secuencia random no es reproducible.
func ValidWallhavenSeed(v string) bool {
	if len(v) != wallhavenSeedLen {
		return false
	}
	for i := 0; i < len(v); i++ {
		c := v[i]
		if (c < 'a' || c > 'z') && (c < 'A' || c > 'Z') && (c < '0' || c > '9') {
			return false
		}
	}
	return true
}

// WallhavenOptions son los filtros de una búsqueda. Los vacíos toman el default
// del Luau: página 1, sfw, todas las categorías y toplist. Seed sólo aplica a
// `sorting=random`: es la semilla que fija la secuencia entre páginas.
type WallhavenOptions struct {
	Page       int
	Query      string
	Purity     string
	Categories string
	Sorting    string
	Order      string
	Res        string
	Resmode    string
	Ratios     string
	Seed       string
	APIKey     string
}

// WallhavenItem es un resultado normalizado a la forma que usa el panel: es el
// mismo objeto que arma `to_items` en el Luau, así el plugin no cambia nada.
type WallhavenItem struct {
	ID       string `json:"id"`
	Title    string `json:"title"`
	Type     string `json:"type"`
	Full     string `json:"full,omitempty"`
	ThumbURL string `json:"thumb_url,omitempty"`
	PageURL  string `json:"page_url,omitempty"`
	Bytes    int64  `json:"bytes"`
	Purity   string `json:"purity,omitempty"`
}

// WallhavenResult es una página de resultados. Items nunca es nil: el plugin
// recorre la lista sin distinguir null de []. Seed es la semilla que la API usó
// con `sorting=random`: repetirla pide la misma secuencia en la página
// siguiente. Viaja sólo si el `meta` la trae, así que en el resto de los
// órdenes el JSON no cambia.
type WallhavenResult struct {
	Items    []WallhavenItem `json:"items"`
	Page     int             `json:"page"`
	LastPage int             `json:"last_page"`
	Seed     string          `json:"seed,omitempty"`
}

// HTTPDoer es lo mínimo de *http.Client que usa una búsqueda. Inyectarlo deja
// los tests en un servidor httptest, sin red.
type HTTPDoer interface {
	Do(*http.Request) (*http.Response, error)
}

// wallhavenMaxRedirects es el tope de saltos que sigue una búsqueda: cinco
// redirects entran, el sexto corta (HW2).
const wallhavenMaxRedirects = 5

// NewWallhavenHTTPClient es el cliente de la API: máximo 5 saltos, sin bajar de
// https a otro esquema y sin la key cuando el salto cambia de host. net/http
// sólo borra Authorization y Cookie en un salto a otro dominio: una cabecera
// propia como X-API-Key viajaría a donde diga el Location (WB3).
func NewWallhavenHTTPClient() *http.Client {
	return &http.Client{
		CheckRedirect: func(req *http.Request, via []*http.Request) error {
			// `via` trae las peticiones ya hechas: con 5 hechas, esta es el
			// quinto salto y todavía entra.
			if len(via) > wallhavenMaxRedirects {
				return fmt.Errorf("wallhaven: demasiados redirects (>%d)", wallhavenMaxRedirects)
			}
			// En producción el origen es https, así que cualquier salto a otro
			// esquema (http en claro) se rechaza. La regla se expresa respecto
			// del origen para que un httptest sobre http pueda probar el resto.
			if len(via) > 0 && via[0].URL.Scheme == "https" && req.URL.Scheme != "https" {
				return fmt.Errorf("wallhaven: redirect a esquema %q rechazado (sólo https)", req.URL.Scheme)
			}
			if len(via) > 0 && req.URL.Host != via[0].URL.Host {
				// La key es de wallhaven.cc: no viaja a otro host.
				req.Header.Del("X-API-Key")
			}
			return nil
		},
	}
}

// BuildWallhavenURL arma la URL de búsqueda con el mismo orden de parámetros
// que el Luau: page, purity, categories, sorting, order, res, ratios, seed, q.
// `seed` se agrega al final, sólo cuando tiene la forma de la API.
func BuildWallhavenURL(opts WallhavenOptions) string {
	page := opts.Page
	if page < 1 {
		page = 1
	}
	parts := []string{
		"page=" + strconv.Itoa(page),
		"purity=" + pickWallhaven(wallhavenPurities, opts.Purity, wallhavenPurityDefault),
		"categories=" + pickWallhaven(wallhavenCategories, opts.Categories, wallhavenCategoriesDefault),
		"sorting=" + pickSorting(opts.Sorting),
	}
	if opts.Order == "asc" || opts.Order == "desc" {
		parts = append(parts, "order="+opts.Order)
	}
	// Con resmode=exact la API pide `resolutions`; si no, la resolución es un
	// mínimo (`atleast`).
	if res := cleanWallhavenRes(opts.Res); res != "" {
		key := "atleast"
		if opts.Resmode == "exact" {
			key = "resolutions"
		}
		parts = append(parts, key+"="+res)
	}
	if opts.Ratios != "" && wallhavenRatios[opts.Ratios] {
		parts = append(parts, "ratios="+opts.Ratios)
	}
	// La semilla sólo viaja con la forma de la API: sin seed la URL default no
	// cambia y una basura no puede meterse en la query (el CLI ya la rechazó).
	if ValidWallhavenSeed(opts.Seed) {
		parts = append(parts, "seed="+opts.Seed)
	}
	if q := cleanWallhavenQuery(opts.Query); q != "" {
		parts = append(parts, "q="+q)
	}
	return WallhavenAPIBase + "/search?" + strings.Join(parts, "&")
}

// pickWallhaven resuelve un alias o código; lo que no conoce cae al default,
// igual que `pick` en el Luau.
func pickWallhaven(table map[string]string, value, fallback string) string {
	if code, ok := table[value]; ok {
		return code
	}
	return table[fallback]
}

// pickSorting resuelve el orden con default toplist. El CLI ya rechazó lo
// inválido: acá sólo se protege al llamador de biblioteca.
func pickSorting(v string) string {
	if wallhavenSortings[v] {
		return v
	}
	return wallhavenSortingDefault
}

// cleanWallhavenRes deja sólo dígitos y la `x` minúscula del separador; una
// resolución que queda vacía no se envía. Es el `gsub("[^%dx]")` del Luau.
func cleanWallhavenRes(res string) string {
	var b strings.Builder
	for _, r := range res {
		if (r >= '0' && r <= '9') || r == 'x' {
			b.WriteRune(r)
		}
	}
	return b.String()
}

// cleanWallhavenQuery arma la búsqueda: letras ASCII, dígitos, `-` y `_` se
// conservan y todo lo demás cuenta como separador. Los espacios se colapsan y
// se unen con `+`; así `"gato,negro"` busca dos palabras y no una
// (`"gato,negro"` → `gato+negro`). El Luau borraba la puntuación y pegaba las
// palabras, y con espacios Unicode se comía el separador.
func cleanWallhavenQuery(q string) string {
	var b strings.Builder
	for _, r := range q {
		switch {
		case r >= 'a' && r <= 'z', r >= 'A' && r <= 'Z', r >= '0' && r <= '9', r == '-', r == '_':
			b.WriteRune(r)
		default:
			b.WriteRune(' ')
		}
	}
	return strings.Join(strings.Fields(b.String()), "+")
}

// wallhavenEnvelope es la respuesta cruda: `data` se decodifica aparte para
// distinguir "sin data" (error de la API) de "data vacía" (búsqueda sin hits).
type wallhavenEnvelope struct {
	Data  json.RawMessage `json:"data"`
	Meta  json.RawMessage `json:"meta"`
	Error json.RawMessage `json:"error"`
}

// wallhavenEntry decodifica cada campo como `any` y se coacciona después: un
// campo con otro tipo no puede hundir la página entera (WB4).
type wallhavenEntry struct {
	ID         any `json:"id"`
	Resolution any `json:"resolution"`
	Path       any `json:"path"`
	URL        any `json:"url"`
	FileSize   any `json:"file_size"`
	Purity     any `json:"purity"`
	Thumbs     any `json:"thumbs"`
}

// SearchWallhaven pide una página a la API y la normaliza. Si el contexto no
// trae deadline se le pone uno de 10 s.
func SearchWallhaven(ctx context.Context, client HTTPDoer, opts WallhavenOptions) (WallhavenResult, error) {
	if client == nil {
		client = NewWallhavenHTTPClient()
	}
	if _, ok := ctx.Deadline(); !ok {
		var cancel context.CancelFunc
		ctx, cancel = context.WithTimeout(ctx, wallhavenTimeout)
		defer cancel()
	}

	req, err := http.NewRequestWithContext(ctx, http.MethodGet, BuildWallhavenURL(opts), nil)
	if err != nil {
		return WallhavenResult{}, fmt.Errorf("armar la petición: %w", err)
	}
	req.Header.Set("Accept", "application/json")
	// La key viaja sólo en la cabecera: nunca en la URL, que va a los logs.
	if opts.APIKey != "" {
		req.Header.Set("X-API-Key", opts.APIKey)
	}

	resp, err := client.Do(req)
	if err != nil {
		return WallhavenResult{}, fmt.Errorf("wallhaven: %w", err)
	}
	defer resp.Body.Close()

	// Se lee un byte de más para distinguir "llegó al tope" de "terminó justo".
	body, err := io.ReadAll(io.LimitReader(resp.Body, wallhavenMaxBody+1))
	if err != nil {
		return WallhavenResult{}, fmt.Errorf("leer la respuesta de wallhaven: %w", err)
	}
	if len(body) > wallhavenMaxBody {
		return WallhavenResult{}, fmt.Errorf("wallhaven: respuesta demasiado grande (>%d MiB)",
			wallhavenMaxBody>>20)
	}
	if resp.StatusCode != http.StatusOK {
		return WallhavenResult{}, fmt.Errorf("wallhaven: status %d: %s",
			resp.StatusCode, wallhavenSnippet(body, opts.APIKey))
	}
	return parseWallhaven(body, opts.Page, opts.APIKey)
}

// parseWallhaven decodifica y normaliza el cuerpo. Sin `data` es error con el
// `error` de la API si existe; `last_page` nunca baja de 1. La key se pasa para
// tacharla del mensaje de la API: un 200 con `{"error": …}` también puede
// repetirla.
func parseWallhaven(body []byte, page int, apiKey string) (WallhavenResult, error) {
	if len(bytes.TrimSpace(body)) == 0 {
		return WallhavenResult{}, fmt.Errorf("wallhaven: respuesta vacía")
	}
	var env wallhavenEnvelope
	if err := json.Unmarshal(body, &env); err != nil {
		return WallhavenResult{}, fmt.Errorf("wallhaven: JSON inválido: %w", err)
	}
	if len(env.Data) == 0 || string(bytes.TrimSpace(env.Data)) == "null" {
		msg := redactKey(wallhavenAPIMessage(env.Error), apiKey)
		if msg == "" {
			msg = "la API no devolvió resultados"
		}
		return WallhavenResult{}, fmt.Errorf("wallhaven: %s", msg)
	}
	var entries []json.RawMessage
	if err := json.Unmarshal(env.Data, &entries); err != nil {
		return WallhavenResult{}, fmt.Errorf("wallhaven: data no es una lista: %w", err)
	}

	last := wallhavenLastPage(env.Meta)
	seed := wallhavenSeed(env.Meta)
	if page < 1 {
		page = 1
	}
	items := make([]WallhavenItem, 0, len(entries))
	for _, raw := range entries {
		var e wallhavenEntry
		// Un elemento que no es un objeto se saltea: la página sigue.
		if err := json.Unmarshal(raw, &e); err != nil {
			continue
		}
		// Un id que no es string no se puede aplicar; se saltea el item y el
		// resto de la página se devuelve igual. Con id vacío también se
		// descarta, aunque el Luau lo conserve: sin id no hay nada que aplicar.
		id, ok := e.ID.(string)
		if !ok || id == "" {
			continue
		}
		title := asString(e.Resolution)
		if title == "" {
			title = id
		}
		items = append(items, WallhavenItem{
			ID:       id,
			Title:    title,
			Type:     "wallhaven",
			Full:     asString(e.Path),
			ThumbURL: thumbLarge(e.Thumbs),
			PageURL:  asString(e.URL),
			Bytes:    asInt64(e.FileSize),
			Purity:   asString(e.Purity),
		})
	}
	return WallhavenResult{Items: items, Page: page, LastPage: last, Seed: seed}, nil
}

// wallhavenSeed saca meta.seed, la semilla de `sorting=random`. Un `meta` que no
// es un objeto, un seed que no es escalar o la falta de seed dan vacío: el meta
// raro no hunde la página (HW3), el resultado sólo no trae semilla.
func wallhavenSeed(raw json.RawMessage) string {
	if len(raw) == 0 || string(bytes.TrimSpace(raw)) == "null" {
		return ""
	}
	var obj map[string]any
	if err := json.Unmarshal(raw, &obj); err != nil {
		return ""
	}
	return asString(obj["seed"])
}

// wallhavenLastPage saca meta.last_page. Un `meta` que no es un objeto (string,
// array, número, bool, null) o un last_page que no es numérico dan 1: un meta
// raro no puede hundir la página (HW3).
func wallhavenLastPage(raw json.RawMessage) int {
	if len(raw) == 0 || string(bytes.TrimSpace(raw)) == "null" {
		return 1
	}
	var obj map[string]any
	if err := json.Unmarshal(raw, &obj); err != nil {
		return 1
	}
	if n := asInt64(obj["last_page"]); n > 1 {
		return int(n)
	}
	return 1
}

// asString coacciona un campo JSON a texto: los números salen como los escribió
// la API y lo que no es escalar queda vacío.
func asString(v any) string {
	switch t := v.(type) {
	case string:
		return t
	case json.Number:
		return t.String()
	case float64:
		return strconv.FormatFloat(t, 'f', -1, 64)
	}
	return ""
}

// asInt64 coacciona un número o un string numérico; cualquier otra cosa es 0.
func asInt64(v any) int64 {
	switch t := v.(type) {
	case float64:
		if n, ok := floatToInt64(t); ok {
			return n
		}
	case json.Number:
		if n, err := t.Int64(); err == nil {
			return n
		}
		if f, err := t.Float64(); err == nil {
			if n, ok := floatToInt64(f); ok {
				return n
			}
		}
	case string:
		s := strings.TrimSpace(t)
		if n, err := strconv.ParseInt(s, 10, 64); err == nil {
			return n
		}
		if f, err := strconv.ParseFloat(s, 64); err == nil {
			if n, ok := floatToInt64(f); ok {
				return n
			}
		}
	}
	return 0
}

// wallhavenInt64Limit es el primer entero que int64 no puede representar
// (2^63). En float64 ese valor es exacto, así que la comparación con la
// constante es la que evita el desborde de `int64(f)` (HW1).
const wallhavenInt64Limit = 1 << 63

// floatToInt64 convierte float a int64 sin desbordar: lo que no entra en el
// rango es 0, nunca un negativo gigante.
func floatToInt64(f float64) (int64, bool) {
	if math.IsNaN(f) || f >= wallhavenInt64Limit || f < -wallhavenInt64Limit {
		return 0, false
	}
	return int64(f), true
}

// thumbLarge saca thumbs.large si `thumbs` es un objeto; si no, no hay miniatura.
func thumbLarge(v any) string {
	if m, ok := v.(map[string]any); ok {
		return asString(m["large"])
	}
	return ""
}

// wallhavenAPIMessage saca el texto del `error` de la API, que a veces es un
// string y a veces un objeto.
func wallhavenAPIMessage(raw json.RawMessage) string {
	if len(raw) == 0 {
		return ""
	}
	var msg string
	if err := json.Unmarshal(raw, &msg); err == nil {
		return strings.TrimSpace(msg)
	}
	return strings.TrimSpace(string(raw))
}

// redactKey tacha la key en un texto que viene de la API: un error no puede
// imprimir la credencial (ni en un status != 200 ni en un 200 con `error`).
func redactKey(text, apiKey string) string {
	if apiKey == "" {
		return text
	}
	return strings.ReplaceAll(text, apiKey, "***")
}

// wallhavenSnippet recorta el cuerpo del error a 160 caracteres en una línea y
// borra la key si la API la repitiera: un error no se loguea con credenciales.
func wallhavenSnippet(body []byte, apiKey string) string {
	text := redactKey(strings.Join(strings.Fields(string(body)), " "), apiKey)
	runes := []rune(text)
	if len(runes) > wallhavenSnippetLen {
		return string(runes[:wallhavenSnippetLen]) + "…"
	}
	return text
}

package we

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"
	"unicode"
)

// WallhavenAPIBase es la base de la API pública de Wallhaven. La búsqueda vive
// en <base>/search.
const WallhavenAPIBase = "https://wallhaven.cc/api/v1"

const (
	// wallhavenTimeout es el techo de una búsqueda cuando el contexto no trae
	// deadline propio: una API colgada no puede colgar al panel.
	wallhavenTimeout = 10 * time.Second
	// wallhavenMaxBody acota lo que se lee del cuerpo; la API nunca manda más.
	wallhavenMaxBody = 1 << 20
	// wallhavenSnippetLen es lo que se muestra del cuerpo cuando el status no
	// es 200: suficiente para entender el error y corto para un mensaje.
	wallhavenSnippetLen = 160
	// Defaults de la API, los mismos del Luau (lib/wallhaven.luau).
	wallhavenPurityDefault     = "sfw"
	wallhavenCategoriesDefault = "all"
	wallhavenSortingDefault    = "toplist"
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

// WallhavenOptions son los filtros de una búsqueda. Los vacíos toman el default
// del Luau: página 1, sfw, todas las categorías y toplist.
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
// recorre la lista sin distinguir null de [].
type WallhavenResult struct {
	Items    []WallhavenItem `json:"items"`
	Page     int             `json:"page"`
	LastPage int             `json:"last_page"`
}

// HTTPDoer es lo mínimo de *http.Client que usa una búsqueda. Inyectarlo deja
// los tests en un servidor httptest, sin red.
type HTTPDoer interface {
	Do(*http.Request) (*http.Response, error)
}

// BuildWallhavenURL arma la URL de búsqueda con el mismo orden de parámetros
// que el Luau: page, purity, categories, sorting, order, res, ratios, q.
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

// cleanWallhavenQuery limpia la búsqueda como el Luau (sólo letras, dígitos,
// espacio, `-` y `_`) y une las palabras con `+`.
func cleanWallhavenQuery(q string) string {
	var b strings.Builder
	for _, r := range q {
		switch {
		case r >= 'a' && r <= 'z', r >= 'A' && r <= 'Z', r >= '0' && r <= '9', r == '-', r == '_':
			b.WriteRune(r)
		case unicode.IsSpace(r):
			b.WriteRune(' ')
		}
	}
	return strings.Join(strings.Fields(b.String()), "+")
}

// wallhavenEnvelope es la respuesta cruda: `data` se decodifica aparte para
// distinguir "sin data" (error de la API) de "data vacía" (búsqueda sin hits).
type wallhavenEnvelope struct {
	Data  json.RawMessage `json:"data"`
	Meta  *wallhavenMeta  `json:"meta"`
	Error json.RawMessage `json:"error"`
}

type wallhavenMeta struct {
	LastPage float64 `json:"last_page"`
}

type wallhavenEntry struct {
	ID         string `json:"id"`
	Resolution string `json:"resolution"`
	Path       string `json:"path"`
	URL        string `json:"url"`
	FileSize   int64  `json:"file_size"`
	Purity     string `json:"purity"`
	Thumbs     struct {
		Large string `json:"large"`
	} `json:"thumbs"`
}

// SearchWallhaven pide una página a la API y la normaliza. Si el contexto no
// trae deadline se le pone uno de 10 s.
func SearchWallhaven(ctx context.Context, client HTTPDoer, opts WallhavenOptions) (WallhavenResult, error) {
	if client == nil {
		client = http.DefaultClient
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

	body, err := io.ReadAll(io.LimitReader(resp.Body, wallhavenMaxBody))
	if err != nil {
		return WallhavenResult{}, fmt.Errorf("leer la respuesta de wallhaven: %w", err)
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
	var entries []wallhavenEntry
	if err := json.Unmarshal(env.Data, &entries); err != nil {
		return WallhavenResult{}, fmt.Errorf("wallhaven: data con forma inesperada: %w", err)
	}

	last := 1
	if env.Meta != nil && env.Meta.LastPage > 1 {
		last = int(env.Meta.LastPage)
	}
	if page < 1 {
		page = 1
	}
	items := make([]WallhavenItem, 0, len(entries))
	for _, e := range entries {
		// Sin id no hay forma de aplicarlo: se descarta, como en el Luau.
		if e.ID == "" {
			continue
		}
		title := e.Resolution
		if title == "" {
			title = e.ID
		}
		items = append(items, WallhavenItem{
			ID:       e.ID,
			Title:    title,
			Type:     "wallhaven",
			Full:     e.Path,
			ThumbURL: e.Thumbs.Large,
			PageURL:  e.URL,
			Bytes:    e.FileSize,
			Purity:   e.Purity,
		})
	}
	return WallhavenResult{Items: items, Page: page, LastPage: last}, nil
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

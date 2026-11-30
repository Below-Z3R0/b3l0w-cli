package wecli

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"regexp"
	"strconv"
	"strings"
	"text/tabwriter"

	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins/we"
)

const wallhavenUsage = `uso: b3l0w we wallhaven search [opciones]

  b3l0w we wallhaven search --page 1 --query gato --json

Búsqueda en la API pública de Wallhaven (https://wallhaven.cc/help/api). Sin
--api-key (o WALLHAVEN_API_KEY) la API sólo devuelve SFW.

Opciones:
  --page N           página, mínimo 1            (default 1)
  --query TXT        texto a buscar; se limpia a letras, dígitos, "-" y "_"
  --purity P         sfw | sketchy | nsfw | all | NNN   (default sfw)
  --categories C     all | general | anime | people | NNN (default all)
  --sorting S        relevance | random | date_added | toplist | views | favorites | hot
                                                 (default toplist)
  --order O          asc | desc
  --res RxA          resolución, p. ej. 1920x1080
  --resmode M        atleast (mínimo) | exact     (default atleast)
  --ratios R         landscape | portrait | 16x9 | 16x10 | 21x9 | 32x9 | 48x9 |
                     9x16 | 10x16 | 9x18 | 1x1 | 3x2 | 4x3 | 5x4
  --seed S           6 alfanuméricos; fija la secuencia de --sorting random
  --api-key K        clave de la API (también WALLHAVEN_API_KEY); no se imprime
  --json             un único documento {items, page, last_page, seed?}
`

// clienteWallhaven es el cliente HTTP del comando. Es una variable para que los
// tests lo apunten a un httptest: la suite nunca sale a la red. El de
// producción acota los redirects y no manda la key a otro host (WB3).
var clienteWallhaven we.HTTPDoer = we.NewWallhavenHTTPClient()

// wallhavenResRE es la forma aceptada de `--res`: ANCHOxALTO con 2 a 5 dígitos
// por lado (`x` o `X`; el CLI normaliza a minúsculas).
var wallhavenResRE = regexp.MustCompile(`^\d{2,5}[xX]\d{2,5}$`)

// flagName devuelve sólo el nombre del flag: un token desconocido con `=valor`
// no puede ecoar el valor (que puede ser una API key) en un mensaje de error.
func flagName(token string) string {
	if name, _, found := strings.Cut(token, "="); found {
		return name
	}
	return token
}

// cmdWallhaven atiende `we wallhaven <subcomando>`.
func cmdWallhaven(args []string) int {
	if len(args) == 0 {
		return fail("falta el subcomando: uso: b3l0w we wallhaven search [opciones]")
	}
	switch args[0] {
	case "search":
		return cmdWallhavenSearch(args[1:])
	case "help", "-h", "--help":
		fmt.Print(wallhavenUsage)
		return 0
	}
	return fail("subcomando desconocido: %s (sólo search)", args[0])
}

// cmdWallhavenSearch arma la búsqueda, la pide y la imprime.
func cmdWallhavenSearch(args []string) int {
	opts := we.WallhavenOptions{Page: 1}
	asJSON := false
	resmodeDado := false
	apiKeyDado := false
	for i := 0; i < len(args); i++ {
		a := args[i]
		// value lee el valor del flag actual; un token que empieza con "-" no es
		// un valor (BUG-4), salvo que venga con "=".
		value := func() (string, bool) {
			if _, after, found := strings.Cut(a, "="); found {
				return after, true
			}
			if i+1 < len(args) && !strings.HasPrefix(args[i+1], "-") {
				i++
				return args[i], true
			}
			return "", false
		}
		switch {
		case a == "-h" || a == "--help":
			fmt.Print(wallhavenUsage)
			return 0
		case a == "--json":
			asJSON = true
		case a == "--page" || strings.HasPrefix(a, "--page="):
			v, ok := value()
			if !ok {
				return fail("--page necesita un valor")
			}
			n, err := strconv.Atoi(v)
			if err != nil || n < 1 {
				return fail("--page inválido: %s (entero >= 1)", v)
			}
			opts.Page = n
		case a == "--query" || strings.HasPrefix(a, "--query="):
			v, ok := value()
			if !ok {
				return fail("--query necesita un valor")
			}
			opts.Query = v
		case a == "--purity" || strings.HasPrefix(a, "--purity="):
			v, ok := value()
			if !ok {
				return fail("--purity necesita un valor")
			}
			if !we.ValidWallhavenPurity(v) {
				return fail("--purity inválido: %s (sfw|sketchy|nsfw|all|NNN)", v)
			}
			opts.Purity = v
		case a == "--categories" || strings.HasPrefix(a, "--categories="):
			v, ok := value()
			if !ok {
				return fail("--categories necesita un valor")
			}
			if !we.ValidWallhavenCategories(v) {
				return fail("--categories inválido: %s (all|general|anime|people|NNN)", v)
			}
			opts.Categories = v
		case a == "--sorting" || strings.HasPrefix(a, "--sorting="):
			v, ok := value()
			if !ok {
				return fail("--sorting necesita un valor")
			}
			// Sin fallback: un orden que la API no conoce no puede volverse
			// toplist en silencio.
			if !we.ValidWallhavenSorting(v) {
				return fail("--sorting inválido: %s (relevance|random|date_added|toplist|views|favorites|hot)", v)
			}
			opts.Sorting = v
		case a == "--order" || strings.HasPrefix(a, "--order="):
			v, ok := value()
			if !ok {
				return fail("--order necesita un valor")
			}
			if !we.ValidWallhavenOrder(v) {
				return fail("--order inválido: %s (asc|desc)", v)
			}
			opts.Order = v
		case a == "--res" || strings.HasPrefix(a, "--res="):
			v, ok := value()
			if !ok {
				return fail("--res necesita un valor")
			}
			// Sólo ANCHOxALTO. La biblioteca sanea igual, pero un `--res` con
			// basura no puede llegar a la API como una resolución inventada
			// (WB5); `1920X1080` se acepta y se normaliza a minúsculas.
			if !wallhavenResRE.MatchString(v) {
				return fail("--res inválido: %s (ANCHOxALTO, p.ej. 1920x1080)", v)
			}
			opts.Res = strings.ToLower(v)
		case a == "--resmode" || strings.HasPrefix(a, "--resmode="):
			v, ok := value()
			if !ok {
				return fail("--resmode necesita un valor")
			}
			if !we.ValidWallhavenResmode(v) {
				return fail("--resmode inválido: %s (atleast|exact)", v)
			}
			opts.Resmode = v
			resmodeDado = true
		case a == "--ratios" || strings.HasPrefix(a, "--ratios="):
			v, ok := value()
			if !ok {
				return fail("--ratios necesita un valor")
			}
			if !we.ValidWallhavenRatios(v) {
				return fail("--ratios inválido: %s (landscape|portrait|16x9|…)", v)
			}
			opts.Ratios = v
		case a == "--seed" || strings.HasPrefix(a, "--seed="):
			v, ok := value()
			if !ok {
				return fail("--seed necesita un valor")
			}
			// La API usa 6 alfanuméricos: sin esa forma la secuencia de
			// `--sorting random` no es la misma entre páginas y el merge por
			// id pierde resultados (D6). Un seed inválido no cae al default.
			if !we.ValidWallhavenSeed(v) {
				return fail("--seed inválido: %s (6 caracteres alfanuméricos)", v)
			}
			opts.Seed = v
		case a == "--api-key" || strings.HasPrefix(a, "--api-key="):
			v, ok := value()
			if !ok {
				return fail("--api-key necesita un valor")
			}
			opts.APIKey = v
			apiKeyDado = true
		default:
			// Un typo con `=valor` no ecoa el valor: `--apikey=«key»` no puede
			// mandar la credencial a stderr, que es lo que se guarda (WB1).
			return fail("opción desconocida: %s", flagName(a))
		}
	}
	// `--resmode` sin `--res` no filtra nada: sería un filtro fantasma (WI3).
	if resmodeDado && opts.Res == "" {
		return fail("--resmode necesita --res (p.ej. --res 1920x1080)")
	}
	// La key del entorno entra sólo si el flag no vino: `--api-key=` vacío
	// desactiva la del entorno a propósito (WI5).
	if !apiKeyDado {
		opts.APIKey = os.Getenv("WALLHAVEN_API_KEY")
	}

	res, err := we.SearchWallhaven(context.Background(), clienteWallhaven, opts)
	if err != nil {
		return fail("%v", err)
	}
	if res.Items == nil {
		res.Items = make([]we.WallhavenItem, 0)
	}

	if asJSON {
		enc := json.NewEncoder(os.Stdout)
		enc.SetIndent("", "  ")
		if err := enc.Encode(res); err != nil {
			return fail("serializar: %v", err)
		}
		return 0
	}

	tw := tabwriter.NewWriter(os.Stdout, 0, 0, 2, ' ', 0)
	fmt.Fprintln(tw, "ID\tRESOLUCIÓN\tPUREZA\tTAMAÑO")
	for _, it := range res.Items {
		fmt.Fprintf(tw, "%s\t%s\t%s\t%s\n", it.ID, it.Title, it.Purity, humanBytes(it.Bytes))
	}
	if err := tw.Flush(); err != nil {
		return fail("escribir tabla: %v", err)
	}
	fmt.Fprintf(os.Stderr, "\n%d resultados de la página %d de %d\n", len(res.Items), res.Page, res.LastPage)
	return 0
}

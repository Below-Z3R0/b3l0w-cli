package ytmusic

// Tests adversariales del bloque A (paquete `ytmusic`).
//
// Atacan las costuras nuevas del refactor (`parse_json`, `durations`,
// `player_state`, `store`) con entradas hostiles: números que desbordan,
// NaN/Inf, directorios que no existen, JSON truncado, ids de sesión
// inválidos y procesos que fallan.
//
// Se reusan los dobles existentes: el servidor innertube falso
// (`newFakeInnertube`), el `yt-dlp` falso en el PATH (`fakeYTDLP`) y el
// socket unix falso (`fakeMPV`). No se crea un segundo fake de ninguna de
// esas interfaces.
//
// Un test que reproduce un bug queda ROJO: es evidencia, no un arreglo.

import (
	"context"
	"math"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// ── números hostiles ─────────────────────────────────────────────────────

// TestTesterParseSecondsConUnInfinitoNoDaNegativo: `parseSeconds` no tiene
// techo, a diferencia de `durationToSeconds` (Y12). La salida de `yt-dlp` es
// texto libre: si trae "inf" o "NaN", `strconv.ParseFloat` los acepta y el
// `int(...)` de Go se desborda a un entero NEGATIVO gigante.
//
// ROJO a propósito: la duración negativa viaja al panel como una duración
// negativa (o, peor, como un reloj imposible).
func TestTesterParseSecondsConUnInfinitoNoDaNegativo(t *testing.T) {
	casos := []string{"inf", "+Inf", "-inf", "NaN", "1e999", "1e309", "-1e309"}
	for _, entrada := range casos {
		got := parseSeconds(entrada)
		if got < 0 {
			t.Errorf("parseSeconds(%q) = %d: un entero negativo gigante (sin techo)", entrada, got)
		}
		if got > maxDurationSeconds {
			t.Errorf("parseSeconds(%q) = %d: una duración absurda (sin techo)", entrada, got)
		}
	}
}

// TestTesterAsIntConUnFloatEnormeNoSeConvierteEnNegativo: `asInt` convierte
// un float64 a int sin techo. `int(1e30)` es indefinido en Go y en amd64
// queda en el entero mínimo: un `width` de la red así es un width NEGATIVO.
//
// ROJO a propósito: el `width` negativo rompe la elección de portada (ver el
// test siguiente).
func TestTesterAsIntConUnFloatEnormeNoSeConvierteEnNegativo(t *testing.T) {
	for _, valor := range []float64{1e30, 1e19, math.MaxFloat64} {
		got := asInt(valor)
		if got < 0 {
			t.Errorf("asInt(%v) = %d: un entero negativo (overflow sin techo)", valor, got)
		}
	}
}

// TestTesterUnaPortadaDeAnchoEnormeNoDesaparece: si la red manda un ancho
// que desborda el int, la portada se pierde entera: `pickThumb` descarta los
// anchos negativos (no son `<= 400` "grandes") y no los guarda como fallback,
// así que la fila sale sin imagen.
//
// ROJO a propósito: una sola portada con `width` desbordado deja la fila
// vacía de imagen aunque la URL sea válida.
func TestTesterUnaPortadaDeAnchoEnormeNoDesaparece(t *testing.T) {
	renderer := map[string]any{
		"thumbnail": map[string]any{
			"thumbnails": []any{
				map[string]any{"url": "https://example.test/544.jpg", "width": 1e30},
			},
		},
	}
	if got := bestThumb(renderer); got == "" {
		t.Fatal("bestThumb se quedó sin portada: un width desbordado no puede borrar la imagen")
	}
}

// ── el dataDir sin HOME ──────────────────────────────────────────────────

// TestTesterDataDirSinHomeNoDevuelveCadenaVacia: `DataDir("")` devuelve ""
// si `os.UserHomeDir()` falla (HOME vacío). Con un dataDir vacío,
// `sessionPath`/`playerPath` se resuelven con rutas RELATIVAS: el paquete
// lee y escribe `current.json` y `player.json` en el directorio de trabajo
// del proceso.
//
// ROJO a propósito: un dataDir vacío tiene que ser un error, no el CWD.
func TestTesterDataDirSinHomeNoDevuelveCadenaVacia(t *testing.T) {
	t.Setenv("HOME", "")
	t.Setenv("NOCTALIA_STATE_HOME", "")
	got := DataDir("")
	if got == "" {
		t.Error("DataDir(\"\") devolvió una cadena vacía: los archivos de sesión y del player caerían en el directorio de trabajo")
	}
}

// TestTesterLoadSessionConUnDataDirVacioNoLeeElDirectorioDeTrabajo: la
// consecuencia de un dataDir vacío. Se corre en un directorio temporal
// propio para no tocar el del repo.
func TestTesterLoadSessionConUnDataDirVacioNoLeeElDirectorioDeTrabajo(t *testing.T) {
	dir := t.TempDir()
	t.Chdir(dir)
	// Un "current.json"plantado en el directorio de trabajo.
	if err := os.WriteFile(filepath.Join(dir, "current.json"), []byte(`{"session":"splantado"}`), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(filepath.Join(dir, "sessions"), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "sessions", "splantado.json"),
		[]byte(`{"id":"splantado","queue":[{"videoId":"abc"}],"cursor":0}`), 0o600); err != nil {
		t.Fatal(err)
	}
	session, err := LoadSession("", "")
	if err == nil {
		t.Errorf("LoadSession con dataDir vacío leyó %+v del directorio de trabajo", session)
	}
}

// ── JSON truncado, nulo y de tipos raros ─────────────────────────────────

// TestTesterLoadSessionConUnJSONNuloNoSeComeLaSesion: un archivo de sesión
// con `null` deserializa sin error (json.Unmarshal acepta null y deja la
// struct en cero). El cursor 0 sobre una cola vacía tiene que ser un error
// explícito, no una sesión vacía.
func TestTesterLoadSessionConUnJSONNuloNoSeComeLaSesion(t *testing.T) {
	dir := t.TempDir()
	if err := os.MkdirAll(filepath.Join(dir, "sessions"), 0o700); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "sessions", "snulo.json"), []byte("null"), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := LoadSession(dir, "snulo"); err == nil {
		t.Error("una sesión con `null` tiene que ser error, no una sesión vacía")
	}
}

// TestTesterReadJSONConUnDirectorioEsError: `readJSON` sobre un directorio
// tiene que fallar con un error legible, no devolver una struct vacía.
func TestTesterReadJSONConUnDirectorioEsError(t *testing.T) {
	dir := t.TempDir()
	var out map[string]any
	if err := readJSON(dir, &out); err == nil {
		t.Error("leer un directorio tiene que ser error")
	}
}

// TestTesterStatusConUnPlayerJSONNuloNoDiceQueEstaReproduciendo: un
// `player.json` con `null` es un estado roto, no "parado".
func TestTesterStatusConUnPlayerJSONNuloNoDiceQueEstaReproduciendo(t *testing.T) {
	dir := t.TempDir()
	if err := os.WriteFile(playerPath(dir), []byte("null"), 0o600); err != nil {
		t.Fatal(err)
	}
	state, err := Status(dir)
	if err == nil {
		t.Errorf("un player.json con `null` tiene que ser error, no %+v", state)
	}
	if state.Playing {
		t.Error("un estado nulo no puede estar reproduciendo")
	}
}

// TestTesterElClienteConUnCuerpoQueNoEsUnObjetoEsError: innertube siempre
// devuelve un objeto. Un array o un escalar tienen que ser error, no un feed
// vacío con exit 0.
func TestTesterElClienteConUnCuerpoQueNoEsUnObjetoEsError(t *testing.T) {
	fake := newFakeInnertube(t, func(w http.ResponseWriter, r *http.Request, body map[string]any) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`[1,2,3]`))
	})
	if _, err := fake.client.Post(context.Background(), "https://music.youtube.com/youtubei/v1/browse", fake.client.Body(nil)); err == nil {
		t.Error("un cuerpo que no es un objeto JSON tiene que ser error")
	}
}

// ── las portadas repetidas ───────────────────────────────────────────────

// TestTesterThumbsConVideoIdsRepetidosNoPierdeLaPortada: dos canciones con
// el mismo videoId descargan al MISMO temporal (`<id>.jpg.part`). Las dos
// escrituras se pisan: una gana el rename y la otra recibe ENOENT, así que
// una de las dos filas queda sin imagen.
//
// ROJO a propósito: el temporal tiene que ser único por descarga (o el
// destino tiene que ser único por canción).
func TestTesterThumbsConDosDescargasDelMismoVideoIDNoPierdeLaPortada(t *testing.T) {
	server := newServidorDePortadas(t)
	for ronda := 0; ronda < 3; ronda++ {
		dir := t.TempDir()
		// Dos descargas del MISMO videoId al mismo directorio: es lo que pasa
		// cuando el plugin y una llamada del CLI bajan la misma portada a la
		// vez. `downloadThumb` usa un temporal FIJO (`<id>.jpg.part`), así que
		// las dos se pisan el mismo archivo.
		var grupo sync.WaitGroup
		resultados := make([][]Song, 2)
		for indice := range resultados {
			grupo.Add(1)
			go func(indice int) {
				defer grupo.Done()
				songs := []Song{{VideoID: "abc", ThumbURL: server + "/abc.jpg"}}
				resultados[indice] = Thumbs(context.Background(), dir, songs, 10)
			}(indice)
		}
		grupo.Wait()
		perdidas := 0
		for indice, songs := range resultados {
			if songs[0].Thumb == "" {
				perdidas++
				continue
			}
			info, err := os.Stat(songs[0].Thumb)
			if err != nil || info.Size() < 512 {
				t.Errorf("ronda %d, descarga %d: la portada guardada está rota o vacía: %v", ronda, indice, err)
			}
		}
		if perdidas > 0 {
			t.Errorf("ronda %d: %d de 2 descargas del mismo videoId quedaron sin portada: el temporal \"<id>.jpg.part\" es fijo y las dos descargas se lo disputan", ronda, perdidas)
		}
	}
}

// newServidorDePortadas levanta un servidor de imágenes que tarda un poco:
// sin la pausa, las dos descargas del mismo videoId nunca se solapan y el
// choque no se ve.
func newServidorDePortadas(t *testing.T) string {
	t.Helper()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		time.Sleep(120 * time.Millisecond)
		_, _ = w.Write(portadaFalsa())
	}))
	t.Cleanup(server.Close)
	return server.URL
}

// ── el player con un yt-dlp roto ─────────────────────────────────────────

// fakeMPVEnPATH pone un `mpv` roto (que sale con error) delante del PATH:
// sin esto, el pipeline de `Play` podría arrancar el mpv REAL del host y
// dejar un reproductor vivo y un socket abierto.
func fakeMPVEnPATH(t *testing.T) {
	t.Helper()
	dir := t.TempDir()
	script := "#!/bin/sh\nexit 1\n"
	if err := os.WriteFile(filepath.Join(dir, "mpv"), []byte(script), 0o755); err != nil {
		t.Fatalf("escribiendo el mpv falso: %v", err)
	}
	t.Setenv("PATH", dir+string(os.PathListSeparator)+os.Getenv("PATH"))
}

// TestTesterPlayConUnYTDLPQueFallaTieneQueFallar: `Play` se traga el error
// de `resolveMetadata` cuando el contexto NO se venció: sólo el timeout se
// reporta. Con un yt-dlp roto, `Play` sigue, lanza el pipeline (que también
// falla) y devuelve un estado SIN error y con `Playing=true`: el CLI sale con
// 0 y el panel muestra una pista que no suena.
//
// ROJO a propósito: un reproductor que no arrancó tiene que ser error.
func TestTesterPlayConUnYTDLPQueFallaTieneQueFallar(t *testing.T) {
	fakeMPVEnPATH(t)
	fakeYTDLP(t, "#!/bin/sh\nexit 1\n")
	dir := t.TempDir()
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	state, err := Play(ctx, dir, Song{VideoID: "abc123"}, "")
	if err == nil {
		t.Errorf("con el yt-dlp roto, Play tiene que fallar: devolvió %+v ( Playing=%v )", state, state.Playing)
	}
	if state.Playing {
		t.Error("playing = true con un yt-dlp roto: no hay música sonando")
	}
}

// TestTesterPlaySinYTDLPEnElPATHTieneQueFallar: lo mismo con el binario
// directamente ausente del PATH (yt-dlp no instalado). El PATH tiene un mpv
// roto (para no arrancar el mpv real) pero ningún yt-dlp.
func TestTesterPlaySinYTDLPEnElPATHTieneQueFallar(t *testing.T) {
	bin := t.TempDir()
	if err := os.WriteFile(filepath.Join(bin, "mpv"), []byte("#!/bin/sh\nexit 1\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", bin)
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	if _, err := Play(ctx, t.TempDir(), Song{VideoID: "abc123"}, ""); err == nil {
		t.Error("sin yt-dlp, Play tiene que fallar")
	}
}

// ── el store y el player en los bordes ───────────────────────────────────

// TestTesterWriteJSONEnUnDirectorioInexistenteFalla: escribir en un
// directorio que no existe tiene que ser error, no un archivo perdido.
func TestTesterWriteJSONEnUnDirectorioInexistenteFalla(t *testing.T) {
	dir := t.TempDir()
	if err := writeJSON(filepath.Join(dir, "no", "existe", "estado.json"), map[string]string{"a": "b"}); err == nil {
		t.Error("escribir en un directorio inexistente tiene que ser error")
	}
}

// TestTesterEnsureDirConUnArchivoEnMedioFalla: si un padre es un archivo,
// `MkdirAll` falla y el error tiene que llegar intacto.
func TestTesterEnsureDirConUnArchivoEnMedioFalla(t *testing.T) {
	dir := t.TempDir()
	bloqueo := filepath.Join(dir, "bloqueo")
	if err := os.WriteFile(bloqueo, []byte("x"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := EnsureDir(filepath.Join(bloqueo, "dentro")); err == nil {
		t.Error("un archivo en el camino tiene que hacer fallar EnsureDir")
	}
}

// TestTesterStatusConUnPlayerJSONVacioNoDiceQueEstaReproduciendo: un
// `player.json` de 0 bytes es un estado roto (el archivo vacío ya se
// detecta), no "parado".
func TestTesterStatusConUnPlayerJSONVacioNoDiceQueEstaReproduciendo(t *testing.T) {
	dir := t.TempDir()
	if err := os.WriteFile(playerPath(dir), []byte{}, 0o600); err != nil {
		t.Fatal(err)
	}
	state, err := Status(dir)
	if err == nil {
		t.Errorf("un player.json vacío tiene que ser error, no %+v", state)
	}
	if state.Playing {
		t.Error("un estado vacío no puede estar reproduciendo")
	}
}

// ── sesiones e ids ───────────────────────────────────────────────────────

// TestTesterRadioConUnIDDeSesionInvalidoNoGuardaNada: un `--session` con
// traversal no puede escribir una sesión fuera de `sessions/`.
func TestTesterRadioConUnIDDeSesionInvalidoNoGuardaNada(t *testing.T) {
	fake := newFakeInnertube(t, func(w http.ResponseWriter, r *http.Request, body map[string]any) {
		jsonResponse(w, radioPayload([]any{panelSong("vidA", "Canción", "Artista", "3:45")}, ""))
	})
	dir := t.TempDir()
	if _, err := Radio(context.Background(), fake.client, dir, "vidA", "../escapada"); err == nil {
		t.Error("un id de sesión con traversal tiene que ser error")
	}
	if _, err := os.Stat(filepath.Join(dir, "..", "escapada.json")); err == nil {
		t.Error("escribió la sesión fuera de sessions/")
	}
}

// TestTesterSessionIDValidoEnElLimite: el límite de 64 caracteres del id de
// sesión es el contrato; los bordes tienen que ser exactos.
func TestTesterSessionIDValidoEnElLimite(t *testing.T) {
	if !sessionIDValido(strings.Repeat("a", 64)) {
		t.Error("un id de 64 caracteres es válido")
	}
	if sessionIDValido(strings.Repeat("a", 65)) {
		t.Error("un id de 65 caracteres no puede ser válido")
	}
	for _, id := range []string{"con espacio", "con/parra", "..", ".", "ñ", "con\ttab"} {
		if sessionIDValido(id) {
			t.Errorf("sessionIDValido(%q) = true, quería false", id)
		}
	}
}

// TestTesterSafeThumbNameEnElLimiteDeLongitud: el id de la portada se
// sanea; el límite de 64 caracteres tiene que ser exacto.
func TestTesterSafeThumbNameEnElLimiteDeLongitud(t *testing.T) {
	if _, ok := safeThumbName(strings.Repeat("a", 64)); !ok {
		t.Error("un id de 64 caracteres es válido")
	}
	if _, ok := safeThumbName(strings.Repeat("a", 65)); ok {
		t.Error("un id de 65 caracteres no puede ser válido")
	}
	for _, id := range []string{"con espacio", "a/b", "a.b", "ñ", "a\nb"} {
		if _, ok := safeThumbName(id); ok {
			t.Errorf("safeThumbName(%q) = válido, quería inválido", id)
		}
	}
}

// ── el parseo con entradas raras ─────────────────────────────────────────

// TestTesterDurationToSecondsConMuchasPartesNoRevienta: una duración con
// decenas de segmentos (viene de la red) no puede desbordar la pila ni el
// entero.
func TestTesterDurationToSecondsConMuchasPartesNoRevienta(t *testing.T) {
	got := durationToSeconds(strings.Repeat("1:", 5000) + "1")
	if got < 0 || got > maxDurationSeconds {
		t.Errorf("durationToSeconds con 5001 segmentos = %d", got)
	}
	if got != 0 {
		t.Errorf("durationToSeconds con 5001 segmentos = %d, quería 0 (supera el techo)", got)
	}
}

// TestTesterFindRendererConUnaClaveQueNoEsMapaNoRevienta: innertube manda
// claves con cualquier tipo de valor. Ninguno puede romper el recorrido.
func TestTesterFindRendererConUnaClaveQueNoEsMapaNoRevienta(t *testing.T) {
	casos := []any{
		map[string]any{"musicResponsiveListItemRenderer": "texto"},
		map[string]any{"musicResponsiveListItemRenderer": []any{"a", "b"}},
		map[string]any{"musicResponsiveListItemRenderer": 42},
		map[string]any{"musicResponsiveListItemRenderer": nil},
	}
	for index, payload := range casos {
		if got := findRenderer(payload, "musicResponsiveListItemRenderer"); got != nil {
			t.Errorf("caso %d: findRenderer = %v, quería nil (el valor no es un mapa)", index, got)
		}
	}
}

// TestTesterTextOfConRunsQueNoSonMapasNoRevienta: `runs` con entradas que no
// son mapas (o con `text` que no es texto) no puede reventar el parseo.
func TestTesterTextOfConRunsQueNoSonMapasNoRevienta(t *testing.T) {
	valor := map[string]any{
		"runs": []any{
			"texto pelado",
			map[string]any{"text": 123},
			map[string]any{},
			nil,
		},
	}
	if got := textOf(valor); got != "" {
		t.Errorf("textOf = %q, quería \"\" (nada legible)", got)
	}
}

// ── el cliente y el contexto ─────────────────────────────────────────────

// TestTesterElClienteConUnContextoCanceladoNoEsperaElReintento: con el
// contexto ya cancelado, la llamada falla pero el reintento espera 400 ms
// igual. Un panel que cancela no puede pagar esa espera.
func TestTesterElClienteConUnContextoCanceladoNoEsperaElReintento(t *testing.T) {
	fake := newFakeInnertube(t, func(w http.ResponseWriter, r *http.Request, body map[string]any) {
		t.Error("no debía consultar la red con el contexto cancelado")
	})
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	var esperas atomic.Int64
	original := retrySleep
	retrySleep = func(d time.Duration) { esperas.Add(1) }
	t.Cleanup(func() { retrySleep = original })

	inicio := time.Now()
	if _, err := fake.client.Post(ctx, "https://music.youtube.com/youtubei/v1/browse", fake.client.Body(nil)); err == nil {
		t.Fatal("con el contexto cancelado, la llamada tiene que fallar")
	}
	if esperas.Load() != 0 {
		t.Errorf("esperó %d veces con el contexto ya cancelado", esperas.Load())
	}
	if tardanza := time.Since(inicio); tardanza > 200*time.Millisecond {
		t.Errorf("tardó %s con el contexto cancelado", tardanza)
	}
}

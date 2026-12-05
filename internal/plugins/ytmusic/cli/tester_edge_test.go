package ytmusiccli

// Tests adversariales del bloque A (CLI).
//
// El CLI es la costura más débil del refactor: `App` se arma por llamada, el
// parseo de flags es propio y el despacho reparte en `feed/radio/player`.
// Estos tests atacan el CLI con entradas hostiles SIN red: las sesiones se
// escriben a mano en `t.TempDir()` y los comandos que tocarían YouTube
// (`home`, `charts`, `search` con consulta) no se ejecutan.
//
// No se toca producción: los tests que reproducen un bug quedan ROJOS.

import (
	"bytes"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// ── dobles ───────────────────────────────────────────────────────────────

// writerQueFalla simula un stdout que no acepta escritura (pipe roto, disco
// lleno). El CLI tiene que reportarlo, no tragárselo.
type writerQueFalla struct{}

func (writerQueFalla) Write(p []byte) (int, error) {
	return 0, errors.New("disco lleno")
}

// sesionEnDisco escribe una sesión válida en `<dataDir>/sessions/<id>.json`.
// Es el mismo formato que produce `SaveSession`, escrito a mano para poder
// fijar el cursor y la cola sin red.
func sesionEnDisco(t *testing.T, dataDir, id string, cursor int, videoIDs []string) {
	t.Helper()
	queue := make([]map[string]any, 0, len(videoIDs))
	for _, videoID := range videoIDs {
		queue = append(queue, map[string]any{
			"videoId": videoID,
			"title":   "canción " + videoID,
			"artist":  "artista " + videoID,
		})
	}
	session := map[string]any{
		"id":         id,
		"seed":       "seed123",
		"playlistId": "RDAMVMseed123",
		"queue":      queue,
		"cursor":     cursor,
		"createdAt":  1700000000,
	}
	raw, err := json.Marshal(session)
	if err != nil {
		t.Fatalf("serializando la sesión: %v", err)
	}
	dir := filepath.Join(dataDir, "sessions")
	if err := os.MkdirAll(dir, 0o700); err != nil {
		t.Fatalf("creando sessions/: %v", err)
	}
	if err := os.WriteFile(filepath.Join(dir, id+".json"), raw, 0o600); err != nil {
		t.Fatalf("escribiendo la sesión: %v", err)
	}
}

// ── app.emit / app.fail: las dos rutas de error ──────────────────────────

// TestTesterElJSONDeSalidaSeRompeConUnWriterQueFalla: `emit` no puede
// tragarse un fallo de escritura: el panel leería un JSON vacío y creería
// que el comando no devolvió nada. Tiene que salir con 1 y avisar por stderr.
func TestTesterElJSONDeSalidaSeRompeConUnWriterQueFalla(t *testing.T) {
	errBuf := &bytes.Buffer{}
	app := newApp(writerQueFalla{}, errBuf)
	code := app.run([]string{"status", "--json", "--data-dir", t.TempDir()})
	if code != 1 {
		t.Errorf("código = %d, quería 1: si no se puede escribir el JSON, es un fallo", code)
	}
	if !strings.Contains(errBuf.String(), "error de salida") {
		t.Errorf("stderr = %q, quería que avise del fallo de escritura", errBuf.String())
	}
}

// TestTesterElErrorJSONNoSePierdeSiElWriterFalla: `fail` escribe el error
// como JSON en stdout y como texto en stderr. Si stdout falla, el texto de
// stderr tiene que quedar igual: es lo único que ve el humano.
func TestTesterElErrorJSONNoSePierdeSiElWriterFalla(t *testing.T) {
	errBuf := &bytes.Buffer{}
	app := newApp(writerQueFalla{}, errBuf)
	code := app.run([]string{"queue", "--json", "--data-dir", t.TempDir()})
	if code != 1 {
		t.Errorf("código = %d, quería 1", code)
	}
	if !strings.Contains(errBuf.String(), "error:") {
		t.Errorf("stderr = %q, quería el texto del error", errBuf.String())
	}
}

// ── el estado del player roto, por el CLI ────────────────────────────────

// TestTesterElEstadoCorruptoSaleConErrorYNoConParado: un `player.json`
// corrupto (truncado) es un error con exit 1, no "parado": el panel tiene que
// poder distinguir "no suena nada" de "el estado está roto".
func TestTesterElEstadoCorruptoSaleConErrorYNoConParado(t *testing.T) {
	dataDir := t.TempDir()
	roto := filepath.Join(dataDir, "player.json")
	if err := os.WriteFile(roto, []byte(`{"pid": 123, "title":`), 0o600); err != nil {
		t.Fatalf("escribiendo el player.json roto: %v", err)
	}
	app, out, _ := appDePrueba()
	code := app.run([]string{"status", "--json", "--data-dir", dataDir})
	if code != 1 {
		t.Errorf("código = %d, quería 1: un estado corrupto no es \"parado\"", code)
	}
	var payload map[string]string
	if err := json.Unmarshal(out.Bytes(), &payload); err != nil {
		t.Fatalf("stdout = %q, no es JSON: %v", out.String(), err)
	}
	if !strings.Contains(payload["error"], "roto") {
		t.Errorf("error = %q, quería que dijera que el estado está roto", payload["error"])
	}
	if _, err := os.Stat(roto); !os.IsNotExist(err) {
		t.Errorf("el player.json roto sigue en disco: el estado se tiene que limpiar")
	}
}

// TestTesterElEstadoVacioSaleConError: un `player.json` de 0 bytes tampoco es
// "parado": es un estado roto.
func TestTesterElEstadoVacioSaleConError(t *testing.T) {
	dataDir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dataDir, "player.json"), []byte{}, 0o600); err != nil {
		t.Fatalf("escribiendo el player.json vacío: %v", err)
	}
	app, out, _ := appDePrueba()
	code := app.run([]string{"status", "--json", "--data-dir", dataDir})
	if code != 1 {
		t.Errorf("código = %d, quería 1", code)
	}
	if !strings.Contains(out.String(), "error") {
		t.Errorf("stdout = %q, quería el JSON del error", out.String())
	}
}

// ── la cola local: next / prev / shuffle / queue sin red ─────────────────

// TestTesterNextAvanzaLaColaLocalSinRed: `next` con una sesión en disco
// avanza el cursor y no toca la red (la cola tiene canciones de sobra).
func TestTesterNextAvanzaLaColaLocalSinRed(t *testing.T) {
	dataDir := t.TempDir()
	sesionEnDisco(t, dataDir, "sabc1234", 0, []string{"vidA", "vidB", "vidC"})
	app, out, errBuf := appDePrueba()
	code := app.run([]string{"next", "--session", "sabc1234", "--data-dir", dataDir, "--json"})
	if code != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", code, errBuf.String())
	}
	var payload struct {
		Session     string `json:"session"`
		Cursor      int    `json:"cursor"`
		QueueLength int    `json:"queueLength"`
		Song        struct {
			VideoID string `json:"videoId"`
			Title   string `json:"title"`
		} `json:"song"`
	}
	if err := json.Unmarshal(out.Bytes(), &payload); err != nil {
		t.Fatalf("stdout = %q, no es JSON: %v", out.String(), err)
	}
	if payload.Cursor != 1 {
		t.Errorf("cursor = %d, quería 1", payload.Cursor)
	}
	if payload.QueueLength != 3 {
		t.Errorf("queueLength = %d, quería 3", payload.QueueLength)
	}
	if payload.Song.VideoID != "vidB" {
		t.Errorf("song.videoId = %q, quería vidB", payload.Song.VideoID)
	}
	if payload.Session != "sabc1234" {
		t.Errorf("session = %q, quería sabc1234", payload.Session)
	}
}

// TestTesterPrevRetrocedeLaColaLocal: `prev` devuelve a la canción anterior.
func TestTesterPrevRetrocedeLaColaLocal(t *testing.T) {
	dataDir := t.TempDir()
	sesionEnDisco(t, dataDir, "sabc1234", 2, []string{"vidA", "vidB", "vidC"})
	app, out, errBuf := appDePrueba()
	code := app.run([]string{"prev", "--session", "sabc1234", "--data-dir", dataDir, "--json"})
	if code != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", code, errBuf.String())
	}
	var payload struct {
		Cursor int `json:"cursor"`
		Song   struct {
			VideoID string `json:"videoId"`
		} `json:"song"`
	}
	if err := json.Unmarshal(out.Bytes(), &payload); err != nil {
		t.Fatalf("stdout = %q, no es JSON: %v", out.String(), err)
	}
	if payload.Cursor != 1 {
		t.Errorf("cursor = %d, quería 1", payload.Cursor)
	}
	if payload.Song.VideoID != "vidB" {
		t.Errorf("song.videoId = %q, quería vidB", payload.Song.VideoID)
	}
}

// TestTesterPrevEnLaPrimeraCancionFalla: en el cursor 0 no hay hacia atrás:
// tiene que ser un error legible, no un crash ni un salto.
func TestTesterPrevEnLaPrimeraCancionFalla(t *testing.T) {
	dataDir := t.TempDir()
	sesionEnDisco(t, dataDir, "sabc1234", 0, []string{"vidA", "vidB"})
	app, _, errBuf := appDePrueba()
	code := app.run([]string{"prev", "--session", "sabc1234", "--data-dir", dataDir})
	if code != 1 {
		t.Errorf("código = %d, quería 1", code)
	}
	if !strings.Contains(errBuf.String(), "primera") {
		t.Errorf("stderr = %q, quería que diga que ya está en la primera", errBuf.String())
	}
}

// TestTesterShuffleDejaLaActualPrimero: un shuffle no puede cambiar lo que
// está sonando: la canción actual queda primera.
func TestTesterShuffleDejaLaActualPrimero(t *testing.T) {
	dataDir := t.TempDir()
	sesionEnDisco(t, dataDir, "sabc1234", 0, []string{"vidA", "vidB"})
	app, out, errBuf := appDePrueba()
	code := app.run([]string{"shuffle", "--session", "sabc1234", "--data-dir", dataDir, "--json"})
	if code != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", code, errBuf.String())
	}
	var payload struct {
		Cursor int `json:"cursor"`
		Items  []struct {
			VideoID string `json:"videoId"`
		} `json:"items"`
	}
	if err := json.Unmarshal(out.Bytes(), &payload); err != nil {
		t.Fatalf("stdout = %q, no es JSON: %v", out.String(), err)
	}
	if payload.Cursor != 0 {
		t.Errorf("cursor = %d, quería 0: el shuffle reinicia el cursor", payload.Cursor)
	}
	if len(payload.Items) != 2 {
		t.Fatalf("items = %d, quería 2", len(payload.Items))
	}
	if payload.Items[0].VideoID != "vidA" {
		t.Errorf("items[0] = %q, quería vidA: la actual no se mueve", payload.Items[0].VideoID)
	}
}

// TestTesterShuffleEnUnaColaDeUnaSolaNoRevienta: una cola de una canción no
// se puede mezclar, pero tampoco puede reventar (índice 0 de una cola vacía).
func TestTesterShuffleEnUnaColaDeUnaSolaNoRevienta(t *testing.T) {
	dataDir := t.TempDir()
	sesionEnDisco(t, dataDir, "sabc1234", 0, []string{"vidA"})
	app, out, errBuf := appDePrueba()
	code := app.run([]string{"shuffle", "--session", "sabc1234", "--data-dir", dataDir, "--json"})
	if code != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", code, errBuf.String())
	}
	if !strings.Contains(out.String(), "vidA") {
		t.Errorf("stdout = %q, quería la canción de la cola", out.String())
	}
}

// TestTesterQueueDevuelveLaColaCompleta: `queue` devuelve los items y el
// cursor.
func TestTesterQueueDevuelveLaColaCompleta(t *testing.T) {
	dataDir := t.TempDir()
	sesionEnDisco(t, dataDir, "sabc1234", 1, []string{"vidA", "vidB"})
	app, out, errBuf := appDePrueba()
	code := app.run([]string{"queue", "--session", "sabc1234", "--data-dir", dataDir, "--json"})
	if code != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", code, errBuf.String())
	}
	var payload struct {
		Session string `json:"session"`
		Cursor  int    `json:"cursor"`
		Items   []struct {
			VideoID string `json:"videoId"`
		} `json:"items"`
	}
	if err := json.Unmarshal(out.Bytes(), &payload); err != nil {
		t.Fatalf("stdout = %q, no es JSON: %v", out.String(), err)
	}
	if len(payload.Items) != 2 {
		t.Errorf("items = %d, quería 2", len(payload.Items))
	}
	if payload.Cursor != 1 {
		t.Errorf("cursor = %d, quería 1", payload.Cursor)
	}
	if payload.Session != "sabc1234" {
		t.Errorf("session = %q, quería sabc1234", payload.Session)
	}
}

// TestTesterLaSesionConTraversalSeRechazaPorElCLI: un id de sesión con
// "../../" no puede leer ningún JSON de fuera del directorio de sesiones.
func TestTesterLaSesionConTraversalSeRechazaPorElCLI(t *testing.T) {
	dataDir := t.TempDir()
	app, _, errBuf := appDePrueba()
	code := app.run([]string{"queue", "--session", "../../etc/passwd", "--data-dir", dataDir, "--json"})
	if code != 1 {
		t.Errorf("código = %d, quería 1", code)
	}
	if !strings.Contains(errBuf.String(), "sesión") {
		t.Errorf("stderr = %q, quería que hable de la sesión", errBuf.String())
	}
}

// TestTesterLaSesionInexistenteFalla: una sesión que no existe es un error
// con exit 1, no una cola vacía con exit 0.
func TestTesterLaSesionInexistenteFalla(t *testing.T) {
	app, out, errBuf := appDePrueba()
	code := app.run([]string{"queue", "--session", "noexiste", "--data-dir", t.TempDir(), "--json"})
	if code != 1 {
		t.Errorf("código = %d, quería 1", code)
	}
	if !strings.Contains(out.String(), "error") {
		t.Errorf("stdout = %q, quería el JSON del error", out.String())
	}
	_ = errBuf
}

// ── flags hostiles ───────────────────────────────────────────────────────

// TestTesterUnFlagSinValorSeConvierteEnBandera: `--data-dir` sin valor no
// puede terminar en el default: el default es el state dir REAL del usuario
// y el comando leería el player.json de la casa del usuario.
//
// ROJO a propósito: `parseArgs` mete el flag sin valor en `bools`, así que
// `f.value("data-dir", "")` devuelve "" y `DataDir("")` cae al state dir real.
// Un flag que espera un valor y no lo tiene tiene que ser un error.
func TestTesterUnFlagSinValorSeConvierteEnBandera(t *testing.T) {
	f := parseArgs([]string{"--data-dir"}, "json")
	if _, ok := f.values["data-dir"]; ok {
		return // bien: el valor está presente
	}
	if f.bools["data-dir"] {
		t.Errorf("`--data-dir` sin valor quedó como bandera: el comando usaría el state dir real del usuario (data-dir=%q)", f.value("data-dir", ""))
	}
}

// TestTesterUnFlagDesconocidoSeIgnoraEnSilencio: `--limti 5` (typo) se
// ignora y el límite queda en el default. No hay error: el contrato congelado
// no lo contempla, pero queda documentado como riesgo de uso.
func TestTesterUnFlagDesconocidoSeIgnoraEnSilencio(t *testing.T) {
	f := parseArgs([]string{"--limti", "5"}, "json")
	if got := f.number("limit", 24); got != 24 {
		t.Errorf("limit = %d, quería 24 (el typo se ignora en silencio)", got)
	}
}

// TestTesterLosGuionesHostilesNoRevientan: "--", "---json" y "--json=false"
// no pueden romper el parseo.
func TestTesterLosGuionesHostilesNoRevientan(t *testing.T) {
	f := parseArgs([]string{"--", "---json", "--json=false", "--limit=12abc"}, "json")
	if f.bools["json"] {
		t.Error("`--json=false` no debería activar la salida JSON")
	}
	if got := f.number("limit", 24); got != 12 {
		t.Logf("limit = %d: `Sscanf %%d` se come el prefijo numérico de \"12abc\"", got)
	}
}

// TestTesterElValorRepetidoGanaElUltimo: `--limit 5 --limit 7` deja 7.
func TestTesterElValorRepetidoGanaElUltimo(t *testing.T) {
	f := parseArgs([]string{"--limit", "5", "--limit", "7"}, "json")
	if got := f.number("limit", 24); got != 7 {
		t.Errorf("limit = %d, quería 7", got)
	}
}

// ── comandos con argumentos faltantes o imposibles ───────────────────────

// TestTesterPlaySinVideoIdFalla: `play` sin videoId (ni posicional ni
// `--video`) es un error con exit 1.
func TestTesterPlaySinVideoIdFalla(t *testing.T) {
	app, _, errBuf := appDePrueba()
	code := app.run([]string{"play", "--data-dir", t.TempDir()})
	if code != 1 {
		t.Errorf("código = %d, quería 1", code)
	}
	if !strings.Contains(errBuf.String(), "videoId") {
		t.Errorf("stderr = %q, quería que mencione el videoId", errBuf.String())
	}
}

// TestTesterPlayConVideoVacioFalla: `--video=` (vacío) tampoco es un
// videoId: tiene que fallar, no arrancar un player con id vacío.
func TestTesterPlayConVideoVacioFalla(t *testing.T) {
	app, _, errBuf := appDePrueba()
	code := app.run([]string{"play", "--video=", "--data-dir", t.TempDir()})
	if code != 1 {
		t.Errorf("código = %d, quería 1", code)
	}
	if !strings.Contains(errBuf.String(), "videoId") {
		t.Errorf("stderr = %q, quería que mencione el videoId", errBuf.String())
	}
}

// TestTesterRadioSinVideoIdFalla: `radio` sin semilla es un error.
func TestTesterRadioSinVideoIdFalla(t *testing.T) {
	app, _, errBuf := appDePrueba()
	code := app.run([]string{"radio", "--data-dir", t.TempDir()})
	if code != 1 {
		t.Errorf("código = %d, quería 1", code)
	}
	if !strings.Contains(errBuf.String(), "videoId") {
		t.Errorf("stderr = %q, quería que mencione el videoId", errBuf.String())
	}
}

// TestTesterSeekConUnNumeroGiganteFalla: un entero que no entra en int es un
// error de parseo, no un salto silencioso a 0.
func TestTesterSeekConUnNumeroGiganteFalla(t *testing.T) {
	app, _, errBuf := appDePrueba()
	code := app.run([]string{"seek", "99999999999999999999", "--data-dir", t.TempDir()})
	if code != 1 {
		t.Errorf("código = %d, quería 1", code)
	}
	if !strings.Contains(errBuf.String(), "número") {
		t.Errorf("stderr = %q, quería que diga que no es un número", errBuf.String())
	}
}

// TestTesterSeekConUnNumeroNegativoNoEsUnErrorDeParseo: un salto negativo es
// legal (se clava en 0): el error, si lo hay, es del player, no del número.
func TestTesterSeekConUnNumeroNegativoNoEsUnErrorDeParseo(t *testing.T) {
	app, _, errBuf := appDePrueba()
	code := app.run([]string{"seek", "-5", "--data-dir", t.TempDir()})
	if code != 1 {
		t.Errorf("código = %d, quería 1 (no hay player.json)", code)
	}
	if strings.Contains(errBuf.String(), "no es un número") {
		t.Errorf("stderr = %q, un negativo es un número", errBuf.String())
	}
}

// TestTesterNextConPlayYUnReproductorRotoFalla: `next --play` es lo que el
// panel llama para cambiar de pista. Si el reproductor no arranca (aquí:
// sin `yt-dlp` en el PATH), el comando tiene que fallar con exit 1: el
// panel no puede seguir como si la pista nueva estuviera sonando.
//
// ROJO a propósito: `Play` se traga el fallo del player y devuelve un estado
// "parado" sin error, así que el CLI sale con 0.
func TestTesterNextConPlayYUnReproductorRotoFalla(t *testing.T) {
	dataDir := t.TempDir()
	sesionEnDisco(t, dataDir, "sabc1234", 0, []string{"vidA", "vidB"})
	// Un PATH sin yt-dlp ni mpv: el reproductor no puede arrancar.
	t.Setenv("PATH", t.TempDir())
	app, _, errBuf := appDePrueba()
	code := app.run([]string{"next", "--session", "sabc1234", "--data-dir", dataDir, "--json", "--play"})
	if code != 1 {
		t.Errorf("código = %d, quería 1: el reproductor no arrancó (stderr: %s)", code, errBuf.String())
	}
}

// ── la salida legible (sin --json) ───────────────────────────────────────

// TestTesterLaSalidaHumanaDeNextMuestraElCursor: sin `--json` el comando
// escribe la versión legible: "2/3  título — artista". El plugin usa el JSON,
// pero la línea humana es la que ve el usuario en una terminal.
func TestTesterLaSalidaHumanaDeNextMuestraElCursor(t *testing.T) {
	dataDir := t.TempDir()
	sesionEnDisco(t, dataDir, "sabc1234", 0, []string{"vidA", "vidB", "vidC"})
	app, out, errBuf := appDePrueba()
	code := app.run([]string{"next", "--session", "sabc1234", "--data-dir", dataDir})
	if code != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", code, errBuf.String())
	}
	if !strings.Contains(out.String(), "2/3") {
		t.Errorf("stdout = %q, quería el cursor 2/3", out.String())
	}
	if !strings.Contains(out.String(), "canción vidB") {
		t.Errorf("stdout = %q, quería el título de la canción", out.String())
	}
}

// TestTesterLaSalidaHumanaDeQueueMuestraLaCola: la versión legible de `queue`.
func TestTesterLaSalidaHumanaDeQueueMuestraLaCola(t *testing.T) {
	dataDir := t.TempDir()
	sesionEnDisco(t, dataDir, "sabc1234", 1, []string{"vidA", "vidB"})
	app, out, errBuf := appDePrueba()
	code := app.run([]string{"queue", "--session", "sabc1234", "--data-dir", dataDir})
	if code != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", code, errBuf.String())
	}
	if !strings.Contains(out.String(), "2 canciones") {
		t.Errorf("stdout = %q, quería el conteo de canciones", out.String())
	}
	if !strings.Contains(out.String(), "actual 2") {
		t.Errorf("stdout = %q, quería la posición actual", out.String())
	}
}

// TestTesterLaSalidaHumanaDeStatusDiceParado: sin player.json, la versión
// legible dice "parado" y sale con 0.
func TestTesterLaSalidaHumanaDeStatusDiceParado(t *testing.T) {
	app, out, errBuf := appDePrueba()
	code := app.run([]string{"status", "--data-dir", t.TempDir()})
	if code != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", code, errBuf.String())
	}
	if !strings.Contains(out.String(), "parado") {
		t.Errorf("stdout = %q, quería \"parado\"", out.String())
	}
}

// ── stop / pause / resume ─────────────────────────────────────────────────

// TestTesterStopLimpiaElEstadoRotoYSaleConCero: `stop` con un player.json
// corrupto no falla: limpia el archivo roto y sale con 0.
func TestTesterStopLimpiaElEstadoRotoYSaleConCero(t *testing.T) {
	dataDir := t.TempDir()
	roto := filepath.Join(dataDir, "player.json")
	if err := os.WriteFile(roto, []byte("{roto"), 0o600); err != nil {
		t.Fatal(err)
	}
	app, _, errBuf := appDePrueba()
	code := app.run([]string{"stop", "--data-dir", dataDir})
	if code != 0 {
		t.Errorf("código = %d, quería 0 (stderr: %s)", code, errBuf.String())
	}
	if _, err := os.Stat(roto); !os.IsNotExist(err) {
		t.Error("el estado roto no se limpió")
	}
}

// TestTesterPauseSinPlayerFalla: pausar sin player.json es un error con
// exit 1, no un "parado" silencioso.
func TestTesterPauseSinPlayerFalla(t *testing.T) {
	app, _, errBuf := appDePrueba()
	code := app.run([]string{"pause", "--data-dir", t.TempDir()})
	if code != 1 {
		t.Errorf("código = %d, quería 1", code)
	}
	if errBuf.Len() == 0 {
		t.Error("stderr vacío: tiene que decir por qué no pudo pausar")
	}
}

// TestTesterResumeSinPlayerFalla: igual que pausar.
func TestTesterResumeSinPlayerFalla(t *testing.T) {
	app, _, errBuf := appDePrueba()
	code := app.run([]string{"resume", "--data-dir", t.TempDir()})
	if code != 1 {
		t.Errorf("código = %d, quería 1", code)
	}
	if errBuf.Len() == 0 {
		t.Error("stderr vacío: tiene que decir por qué no pudo reanudar")
	}
}

// ── el dispatcher ─────────────────────────────────────────────────────────

// TestTesterComandoDesconocidoNoEscribeEnOutComoJSON: un comando inválido
// avisa por stderr; stdout sólo lleva la ayuda.
func TestTesterComandoDesconocidoNoEscribeEnOutComoJSON(t *testing.T) {
	app, out, errBuf := appDePrueba()
	code := app.run([]string{"inventado", "--json"})
	if code != 2 {
		t.Errorf("código = %d, quería 2", code)
	}
	if !strings.Contains(errBuf.String(), "comando desconocido: inventado") {
		t.Errorf("stderr = %q", errBuf.String())
	}
	if strings.HasPrefix(strings.TrimSpace(out.String()), "{") {
		t.Errorf("stdout = %q, un comando inválido no emite JSON", out.String())
	}
}

// TestTesterLasBanderasDeAyudaSalenConCero: `-h` y `--help` son las tres
// ayuda: exit 0.
func TestTesterLasBanderasDeAyudaSalenConCero(t *testing.T) {
	for _, args := range [][]string{{"help"}, {"-h"}, {"--help"}} {
		app, out, _ := appDePrueba()
		if code := app.run(args); code != 0 {
			t.Errorf("%v: código = %d, quería 0", args, code)
		}
		if !strings.Contains(out.String(), "uso:") {
			t.Errorf("%v: stdout = %q, quería la ayuda", args, out.String())
		}
	}
}

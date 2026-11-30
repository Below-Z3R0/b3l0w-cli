package we

// Tests de borde del manejo de procesos: entradas hostiles, estado corrupto,
// pids reciclados o ajenos, y concurrencia. Son deliberadamente maliciosos:
// asumen que `process.go` está mal y buscan la evidencia.
//
// Aislamiento: todo test apunta WE_STATE_DIR a un t.TempDir() y reemplaza
// procScan por la lista de sus propios fakes. Ninguno recorre el /proc del
// usuario ni toca wallpapers reales.

import (
	"encoding/json"
	"errors"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"
)

// salidasHostiles son los nombres que un usuario (o un script) puede pasar
// como --output. Ninguno puede salir del state dir ni compartir archivo.
var salidasHostiles = []string{
	"..", "../x", "../../etc/passwd", "/etc/passwd", "a/b", "a\\b",
	"eDP 1", " eDP-1 ", "%2e%2e%2f", "..%2fx", "eDP-1—ü", "日本語",
	"", ".", "...", "eDP/1", "eDP_1", "\x00", "con\nsalto", "-",
}

func TestEdgeSafeNameNoEscapaDelEstado(t *testing.T) {
	dir := t.TempDir()
	vistos := make(map[string]string, len(salidasHostiles))
	for _, out := range salidasHostiles {
		for _, path := range []string{pidPath(dir, out), logPath(dir, out)} {
			limpio := filepath.Clean(path)
			if filepath.Dir(limpio) != dir {
				t.Fatalf("salida %q: el archivo %q sale de %q", out, path, dir)
			}
			base := filepath.Base(limpio)
			if base == "." || base == ".." || base == "" {
				t.Fatalf("salida %q: nombre base inútil %q", out, base)
			}
			if strings.ContainsAny(base, "/\x00") {
				t.Fatalf("salida %q: el nombre %q trae separadores o NUL", out, base)
			}
			if !strings.Contains(base, hash8(out)) {
				t.Fatalf("salida %q: el nombre %q no lleva su hash", out, base)
			}
			if previo, ok := vistos[limpio]; ok {
				t.Fatalf("salidas %q y %q comparten archivo %q", previo, out, path)
			}
			vistos[limpio] = out
		}
	}
	if pidPath(dir, "eDP-1") != pidPath(dir, "eDP-1") {
		t.Fatalf("pidPath no es determinístico")
	}
}

// TestEdgeApplySalidaHostilNoEscribeFuera aplica con salidas que intentan
// escaparse del state dir y verifica que no se cree nada fuera.
func TestEdgeApplySalidaHostilNoEscribeFuera(t *testing.T) {
	stubMotorVivo(t)
	base := t.TempDir()
	dir := filepath.Join(base, "estado")
	t.Setenv("WE_STATE_DIR", dir)
	aislarBarrido(t)

	var pids []int
	for _, out := range []string{"../canary", "a/b", "/etc/passwd"} {
		res, err := Apply(ApplyRequest{Kind: KindEngine, ID: "1", Output: out})
		if err != nil {
			t.Fatalf("apply %q: %v", out, err)
		}
		pids = append(pids, res.PID)
		if _, err := os.Stat(pidPath(dir, out)); err != nil {
			t.Fatalf("apply %q no dejó el pidfile dentro del estado: %v", out, err)
		}
		if res.Output != strings.TrimSpace(out) {
			t.Fatalf("apply %q devolvió output %q", out, res.Output)
		}
	}
	t.Cleanup(func() {
		for _, pid := range pids {
			matarGrupo(t, pid)
		}
	})

	var sueltos []string
	err := filepath.WalkDir(base, func(path string, d os.DirEntry, err error) error {
		if err != nil {
			return err
		}
		if d.IsDir() {
			return nil
		}
		if filepath.Dir(path) == dir {
			return nil
		}
		sueltos = append(sueltos, path)
		return nil
	})
	if err != nil {
		t.Fatalf("recorrer %s: %v", base, err)
	}
	if len(sueltos) != 0 {
		t.Fatalf("un apply con salida hostil escribió fuera del estado: %v", sueltos)
	}

	for _, out := range []string{"../canary", "a/b", "/etc/passwd"} {
		if _, err := Stop([]string{out}); err != nil {
			t.Fatalf("stop %q: %v", out, err)
		}
	}
	for _, pid := range pids {
		if pidAlive(pid) {
			t.Fatalf("stop no bajó el proceso de una salida hostil (pid %d)", pid)
		}
	}
}

// TestEdgeApplySalidaLargaFallaSinPanic: un --output de miles de caracteres no
// puede tumbar el proceso ni dejar estado a medias.
func TestEdgeApplySalidaLargaFallaSinPanic(t *testing.T) {
	stubMotorVivo(t)
	dir := estadoAislado(t)
	larga := strings.Repeat("e", 4096)

	_, err := Apply(ApplyRequest{Kind: KindEngine, ID: "1", Output: larga})
	if err == nil {
		t.Fatalf("apply aceptó una salida de %d bytes: el nombre de archivo no entra en NAME_MAX", len(larga))
	}
	entries, _ := os.ReadDir(dir)
	for _, e := range entries {
		if strings.HasSuffix(e.Name(), ".json") {
			t.Fatalf("un apply fallido dejó el pidfile %s", e.Name())
		}
	}
}

// TestEdgeOptionsArgvNoCuelaBasura: NaN, Inf, texto donde va un número y
// valores fuera de rango no pueden llegar al argv del motor.
func TestEdgeOptionsArgvNoCuelaBasura(t *testing.T) {
	argv, warnings := OptionsArgv(map[string]any{
		"fps":           math.NaN(),
		"volume":        math.Inf(-1),
		"scaling":       "",
		"clamp":         42,
		"layer":         "below",
		"silent":        "true",
		"disable_mouse": nil,
		"noautomute":    true,
	})
	if got, quiero := strings.Join(argv, " "), "--layer bottom --noautomute"; got != quiero {
		t.Fatalf("argv = %q, quería %q", got, quiero)
	}
	if got, quiero := strings.Join(warnings, ","), "fps,scaling,clamp,volume,silent"; got != quiero {
		t.Fatalf("warnings = %q, quería %q", got, quiero)
	}
	for _, token := range argv {
		for _, veneno := range []string{"NaN", "Inf", "null", "true"} {
			if strings.Contains(token, veneno) {
				t.Fatalf("el argv se llevó %q: %q", veneno, argv)
			}
		}
	}

	casos := []struct {
		key string
		v   any
		ok  bool
	}{
		{"fps", float64(240), true},
		{"fps", float64(241), false},
		{"fps", float64(0), false},
		{"fps", float64(-1), false},
		{"fps", float64(30.5), false},
		{"fps", math.Inf(1), false},
		{"volume", float64(0), true},
		{"volume", float64(100), true},
		{"volume", float64(100.5), false},
		{"volume", float64(-0.1), false},
		{"scaling", "stretch", true},
		{"scaling", "stretched", false},
		{"layer", "below", true},
		{"silent", false, true},
		{"silent", "false", false},
	}
	for _, c := range casos {
		if got := ValidOpt(c.key, c.v); got != c.ok {
			t.Fatalf("ValidOpt(%q, %#v) = %v, quería %v", c.key, c.v, got, c.ok)
		}
	}
}

// TestEdgeOptionsArgvNumeroJSON: el camino json.Number (llamador Go) no puede
// colar un decimal donde va un entero ni una basura.
func TestEdgeOptionsArgvNumeroJSON(t *testing.T) {
	argv, warnings := OptionsArgv(map[string]any{"fps": json.Number("30")})
	if strings.Join(argv, " ") != "--fps 30" || len(warnings) != 0 {
		t.Fatalf("argv = %q, warnings = %v; quería --fps 30", argv, warnings)
	}
	for _, roto := range []string{"30.5", "nan", "1e309", ""} {
		argv, warnings := OptionsArgv(map[string]any{"fps": json.Number(roto)})
		if len(argv) != 0 || len(warnings) != 1 || warnings[0] != "fps" {
			t.Fatalf("fps=%q: argv = %q, warnings = %v; quería descartarlo", roto, argv, warnings)
		}
	}
}

// TestEdgePropertiesArgvValoresHostiles: el valor viaja como UN argumento y un
// texto vacío o de un tipo que no se serializa no emite flag.
func TestEdgePropertiesArgvValoresHostiles(t *testing.T) {
	argv := PropertiesArgv(map[string]any{
		"a b":   "--silent",
		"big":   true,
		"frac":  float64(30.5),
		"neg":   int64(-5),
		"vac":   "",
		"nil":   nil,
		"lista": []any{1, 2},
		"mapa":  map[string]any{"x": 1},
	})
	quiero := []string{
		"--set-property", "a b=--silent",
		"--set-property", "big=1",
		"--set-property", "frac=30.5",
		"--set-property", "neg=-5",
	}
	if strings.Join(argv, "|") != strings.Join(quiero, "|") {
		t.Fatalf("argv = %q, quería %q", argv, quiero)
	}
	if len(argv)%2 != 0 {
		t.Fatalf("argv impar: %q", argv)
	}
}

// TestEdgePropertiesArgvNumeroFueraDeInt64: numberText trunca a int64 cuando el
// float es entero; con 1e21 eso desborda y la propiedad viaja con otro número.
// BUG: process.go:163-168.
func TestEdgePropertiesArgvNumeroFueraDeInt64(t *testing.T) {
	for _, valor := range []float64{1e21, -1e21, 1e19} {
		argv := PropertiesArgv(map[string]any{"n": valor})
		var texto string
		for i := 0; i+1 < len(argv); i += 2 {
			if argv[i] != "--set-property" {
				t.Fatalf("argv = %q", argv)
			}
			if k, v, ok := strings.Cut(argv[i+1], "="); ok && k == "n" {
				texto = v
			}
		}
		if texto == "" {
			continue // descartarla es aceptable; mentir sobre el valor no
		}
		ida, err := strconv.ParseFloat(texto, 64)
		if err != nil || ida != valor {
			t.Fatalf("la propiedad n=%v viajó como %q (process.go:163-168: int64(n) desborda)", valor, texto)
		}
	}
}

// TestEdgePidfileCorruptoNoRompeElResto: un JSON de basura se saltea y no
// impide bajar ni listar las otras salidas.
func TestEdgePidfileCorruptoNoRompeElResto(t *testing.T) {
	stubMotorVivo(t)
	dir := estadoAislado(t)
	if err := os.WriteFile(pidPath(dir, "roto"), []byte(`{"pid": "no",`), 0o644); err != nil {
		t.Fatal(err)
	}

	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: "1", Output: "eDP-1"})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })

	items, err := Status(nil)
	if err != nil || len(items) != 1 || items[0].Output != "eDP-1" {
		t.Fatalf("Status = %+v, %v; quería sólo la salida sana", items, err)
	}
	if items, err := Status([]string{"roto"}); err != nil || len(items) != 0 {
		t.Fatalf("Status de un pidfile corrupto = %+v, %v; quería vacío sin error", items, err)
	}
	if baja, err := Stop([]string{"roto"}); err != nil || len(baja.Stopped) != 0 {
		t.Fatalf("Stop de un pidfile corrupto = %+v, %v", baja, err)
	}

	// El corrupto no frena la baja de todo lo demás.
	if baja, err := Stop(nil); err != nil {
		t.Fatalf("Stop(nil): %v", err)
	} else if len(baja.Stopped) != 1 {
		t.Fatalf("Stop(nil) = %+v, quería bajar la salida sana", baja)
	}
	if pidAlive(res.PID) {
		t.Fatalf("el pidfile corrupto impidió la baja de eDP-1")
	}
}

// TestEdgePidfilePidInexistente: un pid que ya no existe da una fila muerta y
// una baja sin error, no un pánico.
func TestEdgePidfilePidInexistente(t *testing.T) {
	dir := estadoAislado(t)
	// Un pid por encima de pid_max típico: /proc no lo tiene.
	const fantasma = 1 << 22
	st := ProcState{PID: fantasma, ID: "1", Output: "eDP-1", Kind: KindEngine,
		Binary: EngineBin, StartTime: 7, Started: time.Now().Unix()}
	if err := writeState(dir, st); err != nil {
		t.Fatal(err)
	}

	items, err := Status([]string{"eDP-1"})
	if err != nil || len(items) != 1 || items[0].Alive || items[0].PID != fantasma {
		t.Fatalf("Status = %+v, %v; quería una fila muerta con el pid", items, err)
	}
	baja, err := Stop([]string{"eDP-1"})
	if err != nil || len(baja.Stopped) != 0 {
		t.Fatalf("Stop = %+v, %v; quería nada bajado y ningún error", baja, err)
	}
	if _, err := os.Stat(pidPath(dir, "eDP-1")); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("el pidfile de un pid inexistente quedó en disco")
	}
}

// TestEdgeStatusPidfileSinStarttimeNoAdoptaUnAjeno: sin starttime (pidfile de
// una versión anterior) la única defensa es el binario del cmdline.
func TestEdgeStatusPidfileSinStarttimeNoAdoptaUnAjeno(t *testing.T) {
	dir := estadoAislado(t)
	sleepBin, err := exec.LookPath("sleep")
	if err != nil {
		t.Skipf("sin sleep: %v", err)
	}
	cmd := exec.Command(sleepBin, "300")
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if err := cmd.Start(); err != nil {
		t.Fatalf("lanzar el sleep: %v", err)
	}
	pid := cmd.Process.Pid
	t.Cleanup(func() { matarGrupo(t, pid) })
	_ = cmd.Process.Release()

	st := ProcState{PID: pid, ID: "1", Output: "eDP-1", Kind: KindEngine, Binary: EngineBin}
	if err := writeState(dir, st); err != nil {
		t.Fatal(err)
	}
	items, err := Status(nil)
	if err != nil || len(items) != 1 || items[0].Alive {
		t.Fatalf("Status = %+v, %v; un sleep no es el motor", items, err)
	}
	if baja, err := Stop([]string{"eDP-1"}); err != nil || len(baja.Stopped) != 0 {
		t.Fatalf("Stop = %+v, %v", baja, err)
	}
	if !pidAlive(pid) {
		t.Fatalf("stop mató un proceso ajeno sin starttime")
	}
}

// TestEdgeStatusZombieNoEstaVivo: un hijo no recolectado está en /proc pero no
// corre; status no puede decir que el wallpaper está vivo.
func TestEdgeStatusZombieNoEstaVivo(t *testing.T) {
	dir := estadoAislado(t)
	cmd := exec.Command("/bin/sh", "-c", "exit 0")
	if err := cmd.Start(); err != nil {
		t.Skipf("sin /bin/sh: %v", err)
	}
	pid := cmd.Process.Pid
	t.Cleanup(func() {
		_, _ = cmd.Process.Wait()
		matarGrupo(t, pid)
	})
	time.Sleep(150 * time.Millisecond)

	st := ProcState{PID: pid, ID: "1", Output: "eDP-1", Kind: KindEngine,
		Binary: EngineBin, StartTime: procStartTime(pid)}
	if err := writeState(dir, st); err != nil {
		t.Fatal(err)
	}
	items, err := Status([]string{"eDP-1"})
	if err != nil || len(items) != 1 {
		t.Fatalf("Status = %+v, %v", items, err)
	}
	if items[0].Alive {
		t.Fatalf("status dio vivo un zombie (pid %d)", pid)
	}
	if baja, err := Stop([]string{"eDP-1"}); err != nil || len(baja.Stopped) != 0 {
		t.Fatalf("Stop = %+v, %v; un zombie no es una baja", baja, err)
	}
	if _, err := os.Stat(pidPath(dir, "eDP-1")); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("el pidfile del zombie quedó en disco")
	}
}

// TestEdgeStopDosVecesEsIdempotente: la segunda baja no falla ni inventa una
// salida.
func TestEdgeStopDosVecesEsIdempotente(t *testing.T) {
	stubMotorVivo(t)
	estadoAislado(t)
	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: "1", Output: "eDP-1"})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })

	if _, err := Stop([]string{"eDP-1"}); err != nil {
		t.Fatalf("primer stop: %v", err)
	}
	baja, err := Stop([]string{"eDP-1"})
	if err != nil {
		t.Fatalf("segundo stop: %v", err)
	}
	if len(baja.Stopped) != 0 || baja.Swept != 0 {
		t.Fatalf("segundo stop = %+v; quería vacío", baja)
	}
	if items, err := Status(nil); err != nil || len(items) != 0 {
		t.Fatalf("Status = %+v, %v; quería vacío", items, err)
	}
}

// TestEdgeStopSalidaDesconocidaNoTocaOtras: pedir una salida que no existe no
// puede llevarse por delante el wallpaper de otra. La misma salida con espacios
// de más sí es eDP-1 y se baja (BUG-3): antes esta lista incluía "eDP-1 ", que
// es una contradicción con el contrato de apply.
func TestEdgeStopSalidaDesconocidaNoTocaOtras(t *testing.T) {
	stubMotorVivo(t)
	estadoAislado(t)
	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: "1", Output: "eDP-1"})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })
	aislarBarrido(t, res.PID)

	for _, out := range []string{"DP-9", "", "  "} {
		if _, err := Stop([]string{out}); err != nil {
			t.Fatalf("Stop(%q): %v", out, err)
		}
		if !pidAlive(res.PID) {
			t.Fatalf("Stop(%q) mató el wallpaper de eDP-1", out)
		}
	}

	// Con espacios de más la salida sigue siendo eDP-1: se recorta y se baja.
	baja, err := Stop([]string{"eDP-1 "})
	if err != nil {
		t.Fatalf("Stop(\"eDP-1 \"): %v", err)
	}
	if len(baja.Stopped) != 1 || baja.Stopped[0].Output != "eDP-1" {
		t.Fatalf("Stop(\"eDP-1 \") = %+v, quería bajar eDP-1", baja.Stopped)
	}
	if pidAlive(res.PID) {
		t.Fatalf("la salida con espacios de más no bajó el wallpaper")
	}
}

// TestEdgeStopNoMataLaSalidaDelPidfileAjeno: `stop --output DP-1` cuya pidfile
// (copiado o de otra versión) declara la salida eDP-1 no puede bajar eDP-1.
// BUG: process.go:907-926 usa st.Output y nunca lo compara con la salida pedida.
func TestEdgeStopNoMataLaSalidaDelPidfileAjeno(t *testing.T) {
	stubMotorVivo(t)
	dir := estadoAislado(t)
	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: "111", Output: "eDP-1"})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })

	raw, err := os.ReadFile(pidPath(dir, "eDP-1"))
	if err != nil {
		t.Fatal(err)
	}
	// El pidfile de eDP-1 aparece, además, con el nombre de DP-1.
	if err := os.WriteFile(pidPath(dir, "DP-1"), raw, 0o644); err != nil {
		t.Fatal(err)
	}

	baja, err := Stop([]string{"DP-1"})
	if err != nil {
		t.Fatalf("Stop: %v", err)
	}
	if !pidAlive(res.PID) {
		t.Fatalf("stop --output DP-1 mató el proceso de eDP-1 (process.go:907-926)")
	}
	if len(baja.Stopped) != 0 {
		t.Fatalf("stop --output DP-1 reportó una baja de %+v", baja.Stopped)
	}
	if _, err := os.Stat(pidPath(dir, "eDP-1")); err != nil {
		t.Fatalf("stop --output DP-1 borró el pidfile de eDP-1: %v", err)
	}
}

// TestEdgeStopTrimmeaLaSalidaComoApply: apply recorta la salida, así que stop
// tiene que recortarla igual o el wallpaper queda vivo y la baja dice "nada".
// BUG: process.go:752 recorta, process.go:907-917 no.
func TestEdgeStopTrimmeaLaSalidaComoApply(t *testing.T) {
	stubMotorVivo(t)
	dir := estadoAislado(t)
	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: "1", Output: "  eDP-1  "})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })
	if res.Output != "eDP-1" {
		t.Fatalf("apply guardó %q; se esperaba recortada", res.Output)
	}

	baja, err := Stop([]string{"  eDP-1  "})
	if err != nil {
		t.Fatalf("Stop: %v", err)
	}
	if len(baja.Stopped) != 1 {
		t.Fatalf("stop con la misma salida que apply no bajó nada: %+v (process.go:752 vs 907-917)", baja.Stopped)
	}
	if pidAlive(res.PID) {
		t.Fatalf("el wallpaper de %q sobrevivió a stop con la misma salida", "  eDP-1  ")
	}
	if _, err := os.Stat(pidPath(dir, "eDP-1")); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("el pidfile quedó en disco")
	}
}

// TestEdgeApplySalidaConEspacios: una salida con espacio es un argumento, no
// dos: el pidfile, status y stop la tratan como una.
func TestEdgeApplySalidaConEspacios(t *testing.T) {
	stubMotorVivo(t)
	dir := estadoAislado(t)
	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: "1", Output: "eDP 1"})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })
	if strings.Contains(filepath.Base(pidPath(dir, "eDP 1")), string(filepath.Separator)) {
		t.Fatalf("el pidfile de una salida con espacio no quedó plano")
	}
	if items, err := Status([]string{"eDP 1"}); err != nil || len(items) != 1 || !items[0].Alive {
		t.Fatalf("Status = %+v, %v", items, err)
	}
	if baja, err := Stop([]string{"eDP 1"}); err != nil || len(baja.Stopped) != 1 {
		t.Fatalf("Stop = %+v, %v", baja, err)
	}
	if pidAlive(res.PID) {
		t.Fatalf("el proceso de una salida con espacio sobrevivió")
	}
}

// TestEdgeStateDirSinEscritura: sin permiso de escritura, apply y stop fallan
// con error, no con un pánico ni un falso éxito.
func TestEdgeStateDirSinEscritura(t *testing.T) {
	if os.Getuid() == 0 {
		t.Skip("como root los permisos no aplican")
	}
	stubMotorVivo(t)
	dir := t.TempDir()
	t.Setenv("WE_STATE_DIR", dir)
	aislarBarrido(t)
	if err := os.Chmod(dir, 0o500); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.Chmod(dir, 0o700) })

	if _, err := Stop(nil); err == nil {
		t.Fatalf("stop sin permiso de escritura no falló")
	}
	if _, err := Apply(ApplyRequest{Kind: KindEngine, ID: "1", Output: "eDP-1"}); err == nil {
		t.Fatalf("apply sin permiso de escritura no falló")
	}
	entries, _ := os.ReadDir(dir)
	if len(entries) != 0 {
		t.Fatalf("quedaron archivos en un estado sin escritura: %v", entries)
	}
}

// TestEdgeApplyLogNoEscribible: si el log es un directorio, apply falla antes de
// lanzar nada y no deja pidfile.
func TestEdgeApplyLogNoEscribible(t *testing.T) {
	stubMotorVivo(t)
	dir := estadoAislado(t)
	if err := os.MkdirAll(logPath(dir, "eDP-1"), 0o755); err != nil {
		t.Fatal(err)
	}
	_, err := Apply(ApplyRequest{Kind: KindEngine, ID: "1", Output: "eDP-1"})
	if err == nil || !strings.Contains(err.Error(), "log") {
		t.Fatalf("error = %v, quería el del log", err)
	}
	if _, err := os.Stat(pidPath(dir, "eDP-1")); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("un apply que no pudo abrir el log dejó pidfile")
	}
	if items, err := Status(nil); err != nil || len(items) != 0 {
		t.Fatalf("Status = %+v, %v; quería vacío", items, err)
	}
}

// TestEdgeConcurrentApplyMismaSalida: dos apply al mismo tiempo, con el lock,
// dejan UN proceso vivo y el pidfile apunta a él. No puede colgarse.
func TestEdgeConcurrentApplyMismaSalida(t *testing.T) {
	stubMotorVivo(t)
	dir := estadoAislado(t)
	probarConcurrencia(t, dir, []ApplyRequest{
		{Kind: KindEngine, ID: "1", Output: "eDP-1"},
		{Kind: KindEngine, ID: "2", Output: "eDP-1"},
	}, 1)
}

// TestEdgeConcurrentApplySalidasDistintas: el lock serializa sin perder ninguna
// salida.
func TestEdgeConcurrentApplySalidasDistintas(t *testing.T) {
	stubMotorVivo(t)
	dir := estadoAislado(t)
	probarConcurrencia(t, dir, []ApplyRequest{
		{Kind: KindEngine, ID: "1", Output: "eDP-1"},
		{Kind: KindEngine, ID: "2", Output: "DP-1"},
	}, 2)
}

// probarConcurrencia corre los pedidos en paralelo, con deadline, y deja
// exactamente vivos los procesos de las salidas distintas (1 si se repiten).
func probarConcurrencia(t *testing.T, dir string, reqs []ApplyRequest, vivos int) {
	t.Helper()
	type salida struct {
		res ApplyResult
		err error
	}
	ch := make(chan salida, len(reqs))
	inicio := time.Now()
	for _, req := range reqs {
		go func(req ApplyRequest) {
			res, err := Apply(req)
			ch <- salida{res, err}
		}(req)
	}

	var pids []int
	timeout := time.After(20 * time.Second)
	for range reqs {
		select {
		case s := <-ch:
			if s.err != nil {
				t.Fatalf("apply concurrente: %v", s.err)
			}
			pids = append(pids, s.res.PID)
		case <-timeout:
			t.Fatalf("los apply concurrentes se colgaron (más de 20 s con lockTimeout de %v)", lockTimeout)
		}
	}
	t.Cleanup(func() {
		for _, pid := range pids {
			matarGrupo(t, pid)
		}
	})

	var vivosPids []int
	for _, pid := range pids {
		if pidAlive(pid) {
			vivosPids = append(vivosPids, pid)
		}
	}
	if len(vivosPids) != vivos {
		t.Fatalf("quedaron %d procesos vivos (%v) y se esperaban %d: el lock no serializó", len(vivosPids), vivosPids, vivos)
	}

	entries, err := os.ReadDir(dir)
	if err != nil {
		t.Fatal(err)
	}
	jsones := 0
	var pidDelEstado int
	for _, e := range entries {
		switch {
		case strings.HasSuffix(e.Name(), ".json"):
			jsones++
			st, err := decodeState(filepath.Join(dir, e.Name()))
			if err != nil {
				t.Fatalf("pidfile %s: %v", e.Name(), err)
			}
			pidDelEstado = st.PID
		case strings.Contains(e.Name(), ".json."):
			t.Fatalf("quedó el temporal %s", e.Name())
		}
	}
	if jsones != vivos {
		t.Fatalf("hay %d pidfiles y %d salidas vivas", jsones, vivos)
	}
	if vivos == 1 && pidDelEstado != vivosPids[0] {
		t.Fatalf("el pidfile apunta a %d y el vivo es %d", pidDelEstado, vivosPids[0])
	}
	if elapsed := time.Since(inicio); elapsed > 15*time.Second {
		t.Fatalf("los apply tardaron %v: el lock no acota la espera", elapsed)
	}
}

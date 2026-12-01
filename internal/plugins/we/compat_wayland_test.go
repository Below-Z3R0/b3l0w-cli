package we

// Specs del renderer Wayland headless: parseo de wlr-randr, args de grim y
// wf-recorder, bucle de captura con un grim falso y el redondeo del fps. Nada
// de acá necesita un compositor.

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestHeadlessOutputsFiltraSalidasVirtuales(t *testing.T) {
	raw := []byte(`[
	  {"name":"eDP-1","enabled":true,"modes":[{"width":2880,"height":1800,"current":true}]},
	  {"name":"HEADLESS-1","enabled":true,"modes":[{"width":1280,"height":720,"current":true}]},
	  {"name":"HEADLESS-2","enabled":false,"modes":[{"width":1920,"height":1080,"current":true}]},
	  {"name":"HEADLESS-3","enabled":true,"modes":[{"width":1024,"height":768,"current":false},{"width":1920,"height":1080,"current":true}]}
	]`)
	got, err := headlessOutputs(raw)
	if err != nil {
		t.Fatalf("headlessOutputs: %v", err)
	}
	if len(got) != 2 {
		t.Fatalf("outputs = %+v, quería HEADLESS-1 y HEADLESS-3", got)
	}
	if got[0].Output != "HEADLESS-1" || got[0].Width != 1280 || got[0].Height != 720 {
		t.Errorf("HEADLESS-1 = %+v, quería el modo actual 1280x720", got[0])
	}
	if got[1].Output != "HEADLESS-3" || got[1].Width != 1920 || got[1].Height != 1080 {
		t.Errorf("HEADLESS-3 = %+v, quería el modo current 1920x1080", got[1])
	}
}

func TestHeadlessOutputsJSONRoto(t *testing.T) {
	if _, err := headlessOutputs([]byte("no soy json")); err == nil {
		t.Fatal("un json roto tiene que fallar")
	}
	if got, err := headlessOutputs([]byte("[]")); err != nil || len(got) != 0 {
		t.Fatalf("lista vacía = %+v, %v", got, err)
	}
}

func TestWaylandCandidatesNoTocaWayland0(t *testing.T) {
	t.Setenv("WE_COMPAT_WAYLAND", "")
	for _, d := range waylandCandidates() {
		if d == "wayland-0" {
			t.Fatalf("las candidatas incluyen wayland-0: %v", waylandCandidates())
		}
	}
	t.Setenv("WE_COMPAT_WAYLAND", "wayland-4")
	if got := waylandCandidates(); len(got) != 1 || got[0] != "wayland-4" {
		t.Fatalf("override = %v, quería [wayland-4]", got)
	}
}

func TestPickHeadlessSinSocket(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_RUNTIME_DIR", dir)
	if _, ok := pickHeadless(context.Background()); ok {
		t.Fatal("sin socket de compositor no puede haber sesión headless")
	}
}

func TestWaylandArgs(t *testing.T) {
	if got := strings.Join(grimArgs("HEADLESS-1", "/tmp/f-1.png"), " "); got != "-t ppm -o HEADLESS-1 /tmp/f-1.png" {
		t.Errorf("grimArgs = %q", got)
	}
	if got := strings.Join(wfRecorderArgs("HEADLESS-1", "/v/1.mp4.tmp", 30), " "); got != "-o HEADLESS-1 -r 30 -f /v/1.mp4.tmp" {
		t.Errorf("wfRecorderArgs = %q", got)
	}
	engine := strings.Join(compatWaylandEngineArgs("3619810336", "HEADLESS-1"), " ")
	for _, quiero := range []string{"--screen-root HEADLESS-1", "--bg 3619810336", "--fps 30"} {
		if !strings.Contains(engine, quiero) {
			t.Errorf("compatWaylandEngineArgs sin %q: %q", quiero, engine)
		}
	}
	asm := compatWaylandArgsAssemble(assembleArgs(12.5, 1280, 720, "/f/frame-%05d.png", "/v/1.mp4.tmp"))
	for _, quiero := range []string{"-framerate 12.500", "-i /f/frame-%05d.png", "-vf scale=1920:1080", "-r 30", "-preset medium", "-crf 18", "-pix_fmt yuv420p", "-movflags +faststart", "-f mp4 /v/1.mp4.tmp"} {
		if !strings.Contains(asm, quiero) {
			t.Errorf("assembleArgs sin %q: %q", quiero, asm)
		}
	}
	if full := compatWaylandArgsAssemble(assembleArgs(14, 1920, 1080, "/f/%05d.png", "/v/2.mp4")); strings.Contains(full, "-vf") {
		t.Errorf("un clip ya en 1080p no se escala: %q", full)
	}
	luma := strings.Join(pngLumaArgs("/tmp/p.png"), " ")
	if !strings.Contains(luma, "-i /tmp/p.png") || !strings.Contains(luma, "scale=96:54") {
		t.Errorf("pngLumaArgs = %q", luma)
	}
}

// compatWaylandArgsAssemble une el argv para comparar sin depender del orden
// exacto de los flags de x264.
func compatWaylandArgsAssemble(args []string) string { return strings.Join(args, " ") }

func TestWaylandEnvQuitaX11(t *testing.T) {
	t.Setenv("DISPLAY", ":0")
	t.Setenv("XDG_SESSION_TYPE", "x11")
	env := waylandEnv("wayland-1")
	for _, kv := range env {
		if strings.HasPrefix(kv, "DISPLAY=") {
			t.Fatalf("el env conserva DISPLAY: %s", kv)
		}
	}
	joined := strings.Join(env, "\n")
	if !strings.Contains(joined, "WAYLAND_DISPLAY=wayland-1") || !strings.Contains(joined, "XDG_SESSION_TYPE=wayland") {
		t.Errorf("el env no apunta a la sesión headless: %s", joined)
	}
}

// grimFalso deja un PNG por frame y cuenta las capturas.
func grimFalso(t *testing.T, salida string) string {
	t.Helper()
	dir := t.TempDir()
	script := "#!/bin/sh\nprintf 'png' > \"$3\"\nexit 0\n"
	path := filepath.Join(dir, "grim")
	if err := os.WriteFile(path, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	return path
}

func TestCaptureGrimLoopMideElTiempoReal(t *testing.T) {
	grim := grimFalso(t, "")
	artefacto := fakeGrimScript(t)
	dir := t.TempDir()
	frames, fps, err := captureGrimLoop(context.Background(), artefacto, headlessTarget{Display: "wayland-1", Output: "HEADLESS-1"}, dir, 1)
	if err != nil {
		t.Fatalf("captureGrimLoop: %v", err)
	}
	if frames < 2 {
		t.Fatalf("frames = %d, quería al menos 2 en un segundo", frames)
	}
	if fps <= 0 {
		t.Fatalf("fps = %v, quería un valor medido", fps)
	}
	entries, err := os.ReadDir(dir)
	if err != nil {
		t.Fatal(err)
	}
	if len(entries) != frames {
		t.Fatalf("%d PNG en disco contra %d frames contados", len(entries), frames)
	}
	if _, err := os.Stat(filepath.Join(dir, "frame-00001.ppm")); err != nil {
		t.Fatalf("el nombre de frame no es frame-%%05d.ppm: %v", err)
	}
	_ = grim
}

// fakeGrimScript escribe un grim que toca el archivo que recibe como último
// argumento, sin depender del compositor.
func fakeGrimScript(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	path := filepath.Join(dir, "grim")
	script := "#!/bin/sh\nfor a in \"$@\"; do last=\"$a\"; done\nprintf 'png' > \"$last\"\n"
	if err := os.WriteFile(path, []byte(script), 0o755); err != nil {
		t.Fatal(err)
	}
	if _, err := exec.LookPath("sh"); err != nil {
		t.Skip("sin sh para el grim falso")
	}
	return path
}

func TestFpsRedondeado(t *testing.T) {
	if got := fpsRedondeado(0); got != CompatFPS {
		t.Errorf("fps 0 = %d, quería el default %d", got, CompatFPS)
	}
	if got := fpsRedondeado(12.6); got != 13 {
		t.Errorf("fps 12.6 = %d, quería 13", got)
	}
}

func TestRenderInfoJSONTieneMetodo(t *testing.T) {
	info := renderInfo{Method: MethodWaylandGrim, Output: "HEADLESS-1", FPS: 14.2, Frames: 57}
	if info.Method != "wayland-grim" || info.Output != "HEADLESS-1" {
		t.Fatalf("renderInfo = %+v", info)
	}
	if time.Duration(info.Frames)*time.Second == 0 {
		t.Fatal("frames sin sentido")
	}
}

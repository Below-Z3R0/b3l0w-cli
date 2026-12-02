package we

// Specs de compatibilidad: clasificación, rutas, índice, sidecar, lock y argv
// de la conversión. Nada de acá toca Xvfb ni el estado del usuario.

import (
	"context"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"
)

func TestClassifyLog(t *testing.T) {
	casos := []struct {
		nombre string
		log    string
		quiero string
	}{
		{"limpio", "Loaded wallpaper 3619810336\nCreating context\n", CompatFull},
		{"endif mismatched", "ERROR: 0:12: '#endif' : syntax error -- mismatched #endif\n", CompatPartial},
		{"glsl explicito", "WARN GLSL shader failed to link\n", CompatPartial},
		{"compilacion", "ERROR: 0:1(1): error: compilation errors\n", CompatPartial},
		{"parsing", "ERROR: GLSL 0:21: Parsing Failed\n", CompatPartial},
		{"objeto", "Failed to setup object: 123\n", CompatPartial},
		{"scriptengine", "ScriptEngine: failed to load module\n", CompatPartial},
		{"layer script", "createLayerScript failed for layer 2\n", CompatPartial},
		{"syntaxerror", "Uncaught SyntaxError: unexpected token\n", CompatPartial},
		{"mayusculas", "FAILED TO SETUP OBJECT\n", CompatPartial},
		{"vacio", "   \n\t\n", CompatUnknown},
		{"sin texto", "", CompatUnknown},
	}
	for _, c := range casos {
		if got := ClassifyLog(c.log); got != c.quiero {
			t.Errorf("%s: ClassifyLog = %q, quería %q", c.nombre, got, c.quiero)
		}
	}
}

func TestProbeDurationRedondeaHaciaArriba(t *testing.T) {
	prev := probeDurationMeta
	t.Cleanup(func() { probeDurationMeta = prev })

	probeDurationMeta = func(context.Context, string) (Meta, error) {
		return Meta{Duration: 3.84}, nil
	}
	if got := ProbeDuration(context.Background(), "/tmp/preview.gif"); got != 4 {
		t.Errorf("ProbeDuration(3.84) = %v, quería 4", got)
	}
	probeDurationMeta = func(context.Context, string) (Meta, error) {
		return Meta{Duration: 0.2}, nil
	}
	if got := ProbeDuration(context.Background(), "/tmp/preview.gif"); got != 1 {
		t.Errorf("ProbeDuration(0.2) = %v, quería 1", got)
	}
}

func TestProbeDurationFallback(t *testing.T) {
	prev := probeDurationMeta
	t.Cleanup(func() { probeDurationMeta = prev })
	probeDurationMeta = func(context.Context, string) (Meta, error) {
		return Meta{}, errors.New("ffprobe no está")
	}
	if got := ProbeDuration(context.Background(), "/tmp/preview.gif"); got != CompatFallbackDuration {
		t.Errorf("sin ffprobe = %v, quería %d", got, CompatFallbackDuration)
	}
	if got := ProbeDuration(context.Background(), ""); got != CompatFallbackDuration {
		t.Errorf("sin preview = %v, quería %d", got, CompatFallbackDuration)
	}
	probeDurationMeta = func(context.Context, string) (Meta, error) { return Meta{Duration: 0}, nil }
	if got := ProbeDuration(context.Background(), "/tmp/preview.gif"); got != CompatFallbackDuration {
		t.Errorf("duración 0 = %v, quería %d", got, CompatFallbackDuration)
	}
}

func TestCompatPaths(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("WE_COMPAT_DIR", dir)
	t.Setenv("WE_COMPAT_INDEX", filepath.Join(dir, "state", "compat.json"))

	got, err := CompatPath("3619810336")
	if err != nil {
		t.Fatalf("CompatPath: %v", err)
	}
	if got != filepath.Join(dir, "3619810336.mp4") {
		t.Errorf("CompatPath = %q", got)
	}
	sidecar, err := CompatSidecarPath("3619810336")
	if err != nil || sidecar != filepath.Join(dir, "3619810336.json") {
		t.Errorf("CompatSidecarPath = %q, %v", sidecar, err)
	}
	for _, malo := range []string{"", "../x", "12a", "1/2", strings.Repeat("9", 40)} {
		if _, err := CompatPath(malo); err == nil {
			t.Errorf("CompatPath(%q) no falló", malo)
		}
	}
	if p, _ := CompatIndexPath(); p != filepath.Join(dir, "state", "compat.json") {
		t.Errorf("CompatIndexPath = %q", p)
	}
}

func TestCompatIndexPathOrden(t *testing.T) {
	t.Setenv("WE_COMPAT_INDEX", "")
	t.Setenv("WE_STATE_DIR", "/tmp/estado-we")
	if p, _ := CompatIndexPath(); p != "/tmp/estado-we/compat/compat.json" {
		t.Errorf("con WE_STATE_DIR = %q", p)
	}
	t.Setenv("WE_STATE_DIR", "")
	t.Setenv("XDG_STATE_HOME", "/tmp/xdg-state")
	if p, _ := CompatIndexPath(); p != "/tmp/xdg-state/b3l0w/we/compat.json" {
		t.Errorf("con XDG_STATE_HOME = %q", p)
	}
}

func TestCompatIndexCorruptoYFusion(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "compat.json")

	idx := LoadCompatIndex(path)
	if idx.Version != CompatVersion || idx.Entries == nil {
		t.Fatalf("índice ausente = %+v", idx)
	}
	if err := os.WriteFile(path, []byte("{no es json"), 0o644); err != nil {
		t.Fatal(err)
	}
	idx = LoadCompatIndex(path)
	if len(idx.Entries) != 0 || idx.Version != CompatVersion {
		t.Errorf("índice corrupto = %+v, se esperaba vacío", idx)
	}

	if err := SaveCompatIndex(path, CompatIndex{Entries: map[string]CompatEntry{
		"1": {State: CompatPartial, Video: "/v/1.mp4"},
	}}); err != nil {
		t.Fatalf("SaveCompatIndex: %v", err)
	}
	idx = LoadCompatIndex(path)
	if idx.Entries["1"].State != CompatPartial {
		t.Fatalf("roundtrip = %+v", idx)
	}
	if err := SaveCompatIndex(path, func() CompatIndex {
		idx.Entries["2"] = CompatEntry{State: CompatFull}
		return idx
	}()); err != nil {
		t.Fatalf("segundo guardado: %v", err)
	}
	idx = LoadCompatIndex(path)
	if len(idx.Entries) != 2 || idx.Entries["1"].Video != "/v/1.mp4" {
		t.Errorf("merge pisó filas: %+v", idx)
	}
}

func TestSetCompatYAttach(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("WE_COMPAT_INDEX", filepath.Join(dir, "compat.json"))
	t.Setenv("WE_STATE_DIR", filepath.Join(dir, "state"))

	if got := CompatFor("9"); got.State != CompatUnknown {
		t.Errorf("CompatFor sin fila = %q", got.State)
	}
	if err := SetCompat("9", CompatEntry{State: CompatPartial, Video: "/v/9.mp4"}); err != nil {
		t.Fatalf("SetCompat: %v", err)
	}
	if err := SetCompat("9", CompatEntry{State: ""}); err != nil {
		t.Fatalf("SetCompat vacío: %v", err)
	}
	if got := CompatFor("9"); got.State != CompatUnknown || got.Video != "/v/9.mp4" {
		t.Errorf("SetCompat con estado vacío = %+v", got)
	}
	// Un video que no existe no se publica en list.
	items := AttachCompat([]Item{{ID: "9"}, {ID: "10"}})
	if items[0].Compat == nil || items[0].Compat.State != CompatUnknown || items[0].Compat.Video != "" {
		t.Errorf("item 9 = %+v", items[0].Compat)
	}
	if items[1].Compat == nil || items[1].Compat.State != CompatUnknown {
		t.Errorf("item 10 = %+v", items[1].Compat)
	}

	video := filepath.Join(dir, "9.mp4")
	if err := os.WriteFile(video, []byte("mp4"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := SetCompat("9", CompatEntry{State: CompatPartial, Video: video}); err != nil {
		t.Fatal(err)
	}
	items = AttachCompat([]Item{{ID: "9"}})
	if items[0].Compat.Video != video || items[0].Compat.State != CompatPartial {
		t.Errorf("con video existente = %+v", items[0].Compat)
	}

	rows := AttachCompatStatus([]ProcStatus{{ID: "9"}, {ID: "nada"}})
	if rows[0].Compat == nil || rows[0].Compat.State != CompatPartial {
		t.Errorf("status = %+v", rows[0].Compat)
	}
	if rows[1].Compat == nil || rows[1].Compat.State != CompatUnknown {
		t.Errorf("status sin fila = %+v", rows[1].Compat)
	}
}

func TestLockStaleYVivo(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("WE_COMPAT_INDEX", filepath.Join(dir, "compat.json"))
	lockPath, err := compatLockPath("42")
	if err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(filepath.Dir(lockPath), 0o755); err != nil {
		t.Fatal(err)
	}

	// Pid muerto: el lock stale se descarta y se puede tomar.
	fin := exec.Command("true")
	if err := fin.Run(); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(lockPath, []byte("999999\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	l, err := Lock("42")
	if err != nil {
		t.Fatalf("Lock con pid muerto: %v", err)
	}
	l.Unlock()
	if _, err := os.Stat(lockPath); !errors.Is(err, os.ErrNotExist) {
		t.Errorf("Unlock dejó %s", lockPath)
	}

	// Pid vivo (el del test): el segundo pedido no espera ni pisa el lock.
	if err := os.WriteFile(lockPath, []byte("999999\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if CompatConverting("42") {
		t.Errorf("un pid muerto no debería contar como conversión viva")
	}
	if err := os.WriteFile(lockPath, []byte(strconv.Itoa(os.Getpid())+"\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if !CompatConverting("42") {
		t.Fatalf("el pid del test debería contar como vivo")
	}
	if _, err := Lock("42"); err == nil || !strings.Contains(err.Error(), "conversión en curso") {
		t.Errorf("Lock con pid vivo = %v", err)
	}
	_ = os.Remove(lockPath)
}

func TestCompatArgv(t *testing.T) {
	if got := strings.Join(xvfbArgs(":98"), " "); got != ":98 -screen 0 1920x1080x24 -nolisten tcp" {
		t.Errorf("xvfbArgs = %q", got)
	}
	engine := strings.Join(compatEngineArgs("3619810336"), " ")
	for _, quiero := range []string{"--screen-root screen", "--bg 3619810336", "--fps 30", "--silent", "--noautomute"} {
		if !strings.Contains(engine, quiero) {
			t.Errorf("compatEngineArgs sin %q: %q", quiero, engine)
		}
	}
	ff := compatFfmpegArgs(":97", 4, "/v/1.mp4.tmp")
	if ff[0] != "-y" {
		t.Errorf("ffmpeg no pisa el tmp: %v", ff)
	}
	joined := strings.Join(ff, " ")
	for _, quiero := range []string{"-f x11grab", "-video_size 1920x1080", "-framerate 30", "-i :97.0", "-frames:v 120", "-r 30",
		"-c:v libx264", "-crf 20", "-pix_fmt yuv420p", "-movflags +faststart", "-f mp4 /v/1.mp4.tmp"} {
		if !strings.Contains(joined, quiero) {
			t.Errorf("ffmpeg sin %q: %q", quiero, joined)
		}
	}
	if ff[len(ff)-3] != "-f" || ff[len(ff)-2] != "mp4" || ff[len(ff)-1] != "/v/1.mp4.tmp" {
		t.Errorf("el formato mp4 tiene que ir antes de la salida: %v", ff)
	}
}

func TestCompatEnvFuerzaX11(t *testing.T) {
	t.Setenv("WAYLAND_DISPLAY", "wayland-0")
	t.Setenv("DISPLAY", ":0")
	t.Setenv("XDG_SESSION_TYPE", "wayland")
	env := strings.Join(compatEnv(":95"), "\n")
	if strings.Contains(env, "WAYLAND_DISPLAY=") {
		t.Errorf("el env conserva WAYLAND_DISPLAY: %s", env)
	}
	if strings.Contains(env, "XDG_SESSION_TYPE=wayland") {
		t.Errorf("el env conserva Wayland: %s", env)
	}
	for _, quiero := range []string{"DISPLAY=:95", "XDG_SESSION_TYPE=x11", "LIBGL_ALWAYS_SOFTWARE=1"} {
		if !strings.Contains(env, quiero) {
			t.Errorf("el env no tiene %q: %s", quiero, env)
		}
	}
}

func TestLoopCrossfadeArgs(t *testing.T) {
	args := strings.Join(loopCrossfadeArgs("/v/1.mp4", "/v/1.loop.mp4", 4), " ")
	for _, quiero := range []string{
		"trim=start=0.8:duration=4",
		"trim=start=0:duration=0.8",
		"xfade=transition=fade:duration=0.8:offset=3.2",
		"-map [out]",
		"-crf 18",
		"-f mp4 /v/1.loop.mp4",
	} {
		if !strings.Contains(args, quiero) {
			t.Errorf("crossfade sin %q: %q", quiero, args)
		}
	}
}

func TestLumaYProbeArgs(t *testing.T) {
	if got := lumaMedia(nil); got != 0 {
		t.Errorf("lumaMedia(nil) = %v", got)
	}
	if got := lumaMedia([]byte{0, 0, 0, 0}); got != 0 {
		t.Errorf("lumaMedia(negro) = %v", got)
	}
	if got := lumaMedia([]byte{100, 200}); got != 150 {
		t.Errorf("lumaMedia = %v", got)
	}
	// El cuadro negro medido da ~4,5; el de la escena, ~47.
	if lumaMedia([]byte{4, 5, 5, 4}) >= compatLumaMin {
		t.Error("un cuadro negro no puede pasar el umbral")
	}
	if lumaMedia([]byte{47, 48, 46, 45}) < compatLumaMin {
		t.Error("la escena pintada tiene que pasar el umbral")
	}
	probe := strings.Join(compatProbeArgs(":91"), " ")
	for _, quiero := range []string{"-f x11grab", "-i :91.0", "-frames:v 1", "scale=96:54,format=gray", "-f rawvideo"} {
		if !strings.Contains(probe, quiero) {
			t.Errorf("probe sin %q: %q", quiero, probe)
		}
	}
}

func TestFileFingerprint(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "motor")
	if err := os.WriteFile(path, []byte("abc"), 0o755); err != nil {
		t.Fatal(err)
	}
	// sha256("abc") = ba7816bf8f01cfea…
	if got := fileFingerprint(path); got != "sha256:ba7816bf8f01" {
		t.Errorf("fileFingerprint = %q", got)
	}
	if got := fileFingerprint(filepath.Join(dir, "nada")); got != "" {
		t.Errorf("sin archivo = %q", got)
	}
}

func TestSidecarRoundtrip(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("WE_COMPAT_DIR", dir)
	sc := CompatSidecar{
		Version: CompatVersion, ID: "7", Title: "Crimson",
		Source: CompatSource{File: "scene.pkg", Size: 100, MTime: 200},
		Engine: "r643", Duration: 4, FPS: 30, Width: 1920, Height: 1080, Codec: "h264",
	}
	if err := SaveCompatSidecar("7", sc); err != nil {
		t.Fatalf("SaveCompatSidecar: %v", err)
	}
	got, err := LoadCompatSidecar("7")
	if err != nil {
		t.Fatalf("LoadCompatSidecar: %v", err)
	}
	if got != sc {
		t.Errorf("sidecar = %+v, quería %+v", got, sc)
	}
	if err := os.WriteFile(filepath.Join(dir, "7.json"), []byte("{roto"), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := LoadCompatSidecar("7"); err == nil {
		t.Error("un sidecar corrupto tiene que ser error")
	}
}

func TestCleanCompatYBorraIndice(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("WE_COMPAT_DIR", dir)
	t.Setenv("WE_COMPAT_INDEX", filepath.Join(dir, "state", "compat.json"))

	video := filepath.Join(dir, "5.mp4")
	if err := os.WriteFile(video, []byte("mp4"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := SaveCompatSidecar("5", CompatSidecar{ID: "5"}); err != nil {
		t.Fatal(err)
	}
	if err := SetCompat("5", CompatEntry{State: CompatPartial, Video: video}); err != nil {
		t.Fatal(err)
	}
	removed, err := CleanCompat("5")
	if err != nil {
		t.Fatalf("CleanCompat: %v", err)
	}
	if len(removed) != 2 {
		t.Errorf("borró %v, quería mp4+sidecar", removed)
	}
	if _, err := os.Stat(video); !errors.Is(err, os.ErrNotExist) {
		t.Error("el MP4 quedó")
	}
	if got := CompatFor("5"); got.State != CompatUnknown {
		t.Errorf("el índice conserva %+v", got)
	}
	if removed, err := CleanCompat("404"); err != nil || len(removed) != 0 {
		t.Errorf("CleanCompat de un id ausente = %v, %v", removed, err)
	}
}

func TestCleanOrphans(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("WE_COMPAT_DIR", dir)
	t.Setenv("WE_COMPAT_INDEX", filepath.Join(dir, "state", "compat.json"))
	for _, id := range []string{"1", "2"} {
		if err := os.WriteFile(filepath.Join(dir, id+".mp4"), []byte("mp4"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	if err := os.WriteFile(filepath.Join(dir, "nota.txt"), []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
	removed, err := CleanCompatOrphans(map[string]bool{"1": true})
	if err != nil {
		t.Fatalf("CleanCompatOrphans: %v", err)
	}
	if len(removed) != 1 || !strings.HasSuffix(removed[0], "2.mp4") {
		t.Errorf("borró %v, quería sólo 2.mp4", removed)
	}
	if _, err := os.Stat(filepath.Join(dir, "1.mp4")); err != nil {
		t.Error("borró un id que está en el catálogo")
	}
	if _, err := os.Stat(filepath.Join(dir, "nota.txt")); err != nil {
		t.Error("borró un archivo ajeno")
	}
}

func TestRecordCompatClasificaElLog(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("WE_STATE_DIR", dir)
	t.Setenv("WE_COMPAT_INDEX", filepath.Join(dir, "compat", "compat.json"))

	log := logPath(dir, "DP-1")
	if err := os.WriteFile(log, []byte("ERROR: GLSL Parsing Failed\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	e, err := RecordCompat("3619810336", "DP-1")
	if err != nil {
		t.Fatalf("RecordCompat: %v", err)
	}
	if e.State != CompatPartial {
		t.Errorf("estado = %q", e.State)
	}

	// Un log vacío no borra el estado ya clasificado.
	if err := os.WriteFile(log, nil, 0o644); err != nil {
		t.Fatal(err)
	}
	e, err = RecordCompat("3619810336", "DP-1")
	if err != nil {
		t.Fatal(err)
	}
	if e.State != CompatPartial {
		t.Errorf("un log vacío pisó el estado: %q", e.State)
	}
}

func TestParseFramemd5(t *testing.T) {
	out := []byte("#format: frame checksums\n#version: 2\n#hash: MD5\n" +
		"0, 0, 0, 1, 124416, 2f0b8c1f\n0, 1, 1, 1, 124416, 2f0b8c1f\n0, 2, 2, 1, 124416, 9a3c4e7d\n")
	total, unicos := parseFramemd5(out)
	if total != 3 || unicos != 2 {
		t.Fatalf("parseFramemd5 = (%d, %d), quería (3, 2)", total, unicos)
	}
	if total, unicos := parseFramemd5([]byte("# solo cabecera\n")); total != 0 || unicos != 0 {
		t.Fatalf("vacío = (%d, %d), quería (0, 0)", total, unicos)
	}
}

func TestFrameStats(t *testing.T) {
	if _, err := exec.LookPath("ffmpeg"); err != nil {
		t.Skip("sin ffmpeg")
	}
	out := filepath.Join(t.TempDir(), "test.mp4")
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	if err := Run(ctx, "ffmpeg", "-y", "-nostdin", "-v", "error", "-f", "lavfi",
		"-i", "testsrc=duration=1:size=64x64:rate=10", "-pix_fmt", "yuv420p", out); err != nil {
		t.Fatalf("generar el clip: %v", err)
	}
	total, uniq, err := frameStats(ctx, "ffmpeg", out)
	if err != nil {
		t.Fatalf("framemd5: %v", err)
	}
	if total != 10 || uniq != 10 {
		t.Fatalf("frameStats = (%d, %d), quería (10, 10)", total, uniq)
	}
}

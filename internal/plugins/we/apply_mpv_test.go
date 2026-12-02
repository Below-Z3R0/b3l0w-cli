package we

// Specs del modo mpv de `apply`: la escena partial/unsupported sale por su MP4
// con mpvpaper, la conversión que falla cae al motor y stop/status ven ambos
// tipos de proceso. Nada de acá lanza Xvfb: la conversión se reemplaza por un
// seam.

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// escenaCompat arma un workshop falso con una escena y, si conVideo, su MP4 y
// sidecar frescos en la carpeta de compatibilidad.
func escenaCompat(t *testing.T, id string, conVideo bool) (video string) {
	t.Helper()
	home := t.TempDir()
	itemDir := filepath.Join(home, ".steam", "steam", WorkshopSub, id)
	if err := os.MkdirAll(itemDir, 0o755); err != nil {
		t.Fatalf("mkdir %s: %v", itemDir, err)
	}
	proj := `{"title":"Escena","type":"scene","file":"scene.pkg"}`
	if err := os.WriteFile(filepath.Join(itemDir, "project.json"), []byte(proj), 0o644); err != nil {
		t.Fatal(err)
	}
	pkg := filepath.Join(itemDir, "scene.pkg")
	if err := os.WriteFile(pkg, []byte("pkg"), 0o644); err != nil {
		t.Fatal(err)
	}
	t.Setenv("HOME", home)
	compatDir := filepath.Join(home, "videos")
	t.Setenv("WE_COMPAT_DIR", compatDir)
	video = filepath.Join(compatDir, id+".mp4")
	if !conVideo {
		return video
	}
	if err := os.MkdirAll(compatDir, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(video, []byte("mp4"), 0o644); err != nil {
		t.Fatal(err)
	}
	st, err := os.Stat(pkg)
	if err != nil {
		t.Fatal(err)
	}
	sc := CompatSidecar{
		Version: CompatVersion, ID: id, Title: "Escena",
		Source:   CompatSource{File: "scene.pkg", Size: st.Size(), MTime: st.ModTime().Unix()},
		Duration: 4, FPS: 30, Width: 1920, Height: 1080, Codec: "h264",
	}
	if err := SaveCompatSidecar(id, sc); err != nil {
		t.Fatalf("sidecar: %v", err)
	}
	return video
}

// stubConDump escribe un binario que anota su argv en dump y sigue vivo.
func stubConDump(t *testing.T, name, dump string) {
	t.Helper()
	fakeScript(t, name, "#!/bin/sh\nprintf '%s\\n' \"$@\" > "+dump+"\nsleep 30\n")
}

func TestApplyEscenaParcialUsaMpvpaper(t *testing.T) {
	dir := estadoAislado(t)
	id := "3619810336"
	video := escenaCompat(t, id, true)
	SetCompat(id, CompatEntry{State: CompatPartial, Video: video})

	dump := filepath.Join(t.TempDir(), "argv.txt")
	stubConDump(t, VideoBin, dump)
	// El motor no tiene que arrancar: si lo hace, deja su marca.
	marca := filepath.Join(t.TempDir(), "motor.txt")
	fakeScript(t, EngineBin, "#!/bin/sh\necho motor > "+marca+"\nsleep 30\n")

	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: id, Output: "DP-9", Wait: 120 * time.Millisecond})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })
	if res.Kind != KindMpv || res.ID != id || res.PID <= 1 {
		t.Fatalf("resultado = %+v", res)
	}
	b, err := os.ReadFile(dump)
	if err != nil {
		t.Fatalf("argv de mpvpaper: %v", err)
	}
	// El argv capturado se deja en el log del test: es el contrato con mpvpaper.
	t.Logf("argv capturado: %s", strings.ReplaceAll(strings.TrimRight(string(b), "\n"), "\n", " "))
	quiero := "-vs\n-p\n-a\nFULL\n-o\nno-audio loop hwdec=auto-safe\nDP-9\n" + video
	if got := strings.TrimRight(string(b), "\n"); got != quiero {
		t.Fatalf("argv =\n%s\nquería\n%s", got, quiero)
	}
	if _, err := os.Stat(marca); err == nil {
		t.Error("apply no puede lanzar el motor cuando sirve el MP4")
	}
	st := leerPidfile(t, dir, "DP-9")
	if st.Kind != KindMpv || st.Binary != VideoBin {
		t.Fatalf("pidfile = %+v", st)
	}
	if st.Compat == nil || st.Compat.State != CompatPartial || st.Compat.Video != video {
		t.Fatalf("pidfile sin compat del índice: %+v", st.Compat)
	}
}

func TestApplyEscenaParcialSinMp4Convierte(t *testing.T) {
	estadoAislado(t)
	id := "3619810336"
	video := escenaCompat(t, id, false)
	SetCompat(id, CompatEntry{State: CompatPartial})

	prev := compatEnsure
	t.Cleanup(func() { compatEnsure = prev })
	calls := 0
	compatEnsure = func(_ context.Context, got string) (string, error) {
		calls++
		if got != id {
			t.Errorf("compatEnsure(%q), quería %q", got, id)
		}
		if err := os.MkdirAll(filepath.Dir(video), 0o755); err != nil {
			return "", err
		}
		if err := os.WriteFile(video, []byte("mp4"), 0o644); err != nil {
			return "", err
		}
		return video, nil
	}
	dump := filepath.Join(t.TempDir(), "argv.txt")
	stubConDump(t, VideoBin, dump)

	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: id, Output: "DP-9", Wait: 120 * time.Millisecond})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })
	if calls != 1 {
		t.Fatalf("conversiones = %d, quería 1", calls)
	}
	if res.Kind != KindMpv {
		t.Fatalf("kind = %q, quería mpv", res.Kind)
	}
	b, err := os.ReadFile(dump)
	if err != nil {
		t.Fatalf("argv de mpvpaper: %v", err)
	}
	if !strings.HasSuffix(strings.TrimRight(string(b), "\n"), "\n"+video) {
		t.Fatalf("mpvpaper no recibió el MP4 convertido:\n%s", b)
	}
}

func TestApplyConversionFallidaCaeAlMotor(t *testing.T) {
	dir := estadoAislado(t)
	id := "3619810336"
	escenaCompat(t, id, false)
	SetCompat(id, CompatEntry{State: CompatPartial})

	prev := compatEnsure
	t.Cleanup(func() { compatEnsure = prev })
	compatEnsure = func(context.Context, string) (string, error) {
		return "", errors.New("sin Xvfb en el PATH")
	}
	stubConDump(t, EngineBin, filepath.Join(t.TempDir(), "motor.txt"))

	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: id, Output: "DP-9", Wait: 120 * time.Millisecond})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })
	if res.Kind != KindEngine {
		t.Fatalf("kind = %q, quería engine", res.Kind)
	}
	if len(res.Notices) != 1 || !strings.Contains(res.Notices[0], "sin Xvfb") {
		t.Fatalf("notices = %v", res.Notices)
	}
	if b := readFileString(logPath(dir, "DP-9")); !strings.Contains(b, "sin Xvfb") {
		t.Fatalf("el log no explica la caída al motor: %q", b)
	}
	if res.PID <= 1 {
		t.Fatalf("sin pid del motor: %+v", res)
	}
}

// TestApplyEscenaFullUsaMpv fija el contrato nuevo: aunque el índice diga full,
// una escena del catálogo se sirve por su MP4 (el log no decide cómo se sirve).
func TestApplyEscenaFullUsaMpv(t *testing.T) {
	estadoAislado(t)
	id := "3619810336"
	video := escenaCompat(t, id, true)
	SetCompat(id, CompatEntry{State: CompatFull, Video: video})
	dump := filepath.Join(t.TempDir(), "argv.txt")
	stubConDump(t, VideoBin, dump)
	// Si el motor arranca, deja su marca: no puede pasar.
	marca := filepath.Join(t.TempDir(), "motor.txt")
	fakeScript(t, EngineBin, "#!/bin/sh\necho motor > "+marca+"\nsleep 30\n")

	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: id, Output: "DP-9", Wait: 120 * time.Millisecond})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })
	if res.Kind != KindMpv {
		t.Fatalf("una escena full tiene que ir por su MP4: %+v", res)
	}
	if _, err := os.Stat(marca); err == nil {
		t.Fatal("apply no puede lanzar el motor para una escena")
	}
	b, err := os.ReadFile(dump)
	if err != nil {
		t.Fatalf("argv de mpvpaper: %v", err)
	}
	if !strings.HasSuffix(strings.TrimRight(string(b), "\n"), "\n"+video) {
		t.Fatalf("mpvpaper no recibió el MP4:\\n%s", b)
	}
}

// TestApplyEscenaDesconocidaUsaMpv cubre la escena que el índice nunca vio
// (unknown): se convierte y se sirve por MP4.
func TestApplyEscenaDesconocidaUsaMpv(t *testing.T) {
	estadoAislado(t)
	id := "3619810336"
	video := escenaCompat(t, id, true)
	dump := filepath.Join(t.TempDir(), "argv.txt")
	stubConDump(t, VideoBin, dump)
	marca := filepath.Join(t.TempDir(), "motor.txt")
	fakeScript(t, EngineBin, "#!/bin/sh\necho motor > "+marca+"\nsleep 30\n")

	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: id, Output: "DP-9", Wait: 120 * time.Millisecond})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })
	if res.Kind != KindMpv {
		t.Fatalf("una escena unknown tiene que ir por su MP4: %+v", res)
	}
	if _, err := os.Stat(marca); err == nil {
		t.Fatal("apply no puede lanzar el motor para una escena")
	}
	b, err := os.ReadFile(dump)
	if err != nil {
		t.Fatalf("argv de mpvpaper: %v", err)
	}
	if !strings.HasSuffix(strings.TrimRight(string(b), "\n"), "\n"+video) {
		t.Fatalf("mpvpaper no recibió el MP4:\n%s", b)
	}
}

// TestApplyVideoYWebVanAlMotor: el tipo del catálogo manda; video y web no se
// convierten y siguen por el engine.
func TestApplyVideoYWebVanAlMotor(t *testing.T) {
	for _, tipo := range []string{"video", "web"} {
		t.Run(tipo, func(t *testing.T) {
			estadoAislado(t)
			id := "3619810336"
			escenaCompat(t, id, false)
			marca := filepath.Join(t.TempDir(), "motor.txt")
			fakeScript(t, EngineBin, "#!/bin/sh\necho motor > "+marca+"\nsleep 30\n")
			prev := applyCatalogType
			t.Cleanup(func() { applyCatalogType = prev })
			applyCatalogType = func(string) string { return tipo }

			res, err := Apply(ApplyRequest{Kind: KindEngine, ID: id, Output: "DP-9", Wait: 120 * time.Millisecond})
			if err != nil {
				t.Fatalf("Apply: %v", err)
			}
			t.Cleanup(func() { matarGrupo(t, res.PID) })
			if res.Kind != KindEngine {
				t.Fatalf("tipo %s: kind = %q, quería engine", tipo, res.Kind)
			}
			if _, err := os.Stat(marca); err != nil {
				t.Fatalf("el motor no arrancó para el tipo %s", tipo)
			}
		})
	}
}

// TestApplySinCatalogoVaAlMotor: si el catálogo no responde (id fuera del
// workshop) no hay tipo que consultar y se sigue con el engine.
func TestApplySinCatalogoVaAlMotor(t *testing.T) {
	estadoAislado(t)
	prev := applyCatalogType
	t.Cleanup(func() { applyCatalogType = prev })
	applyCatalogType = func(string) string { return "" }
	marca := filepath.Join(t.TempDir(), "motor.txt")
	fakeScript(t, EngineBin, "#!/bin/sh\necho motor > "+marca+"\nsleep 30\n")

	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: "3619810336", Output: "DP-9", Wait: 120 * time.Millisecond})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	t.Cleanup(func() { matarGrupo(t, res.PID) })
	if res.Kind != KindEngine {
		t.Fatalf("sin catálogo tiene que ir al motor: %+v", res)
	}
	if _, err := os.Stat(marca); err != nil {
		t.Fatal("el motor no arrancó sin catálogo")
	}
}

func TestStopYStatusVenElProcesoMpv(t *testing.T) {
	dir := estadoAislado(t)
	id := "3619810336"
	video := escenaCompat(t, id, true)
	SetCompat(id, CompatEntry{State: CompatPartial, Video: video})
	stubConDump(t, VideoBin, filepath.Join(t.TempDir(), "argv.txt"))

	res, err := Apply(ApplyRequest{Kind: KindEngine, ID: id, Output: "DP-9", Wait: 120 * time.Millisecond})
	if err != nil {
		t.Fatalf("Apply: %v", err)
	}
	if res.Kind != KindMpv || !pidAlive(res.PID) {
		t.Fatalf("resultado = %+v", res)
	}

	items, err := Status([]string{"DP-9"})
	if err != nil || len(items) != 1 {
		t.Fatalf("Status = %+v, %v", items, err)
	}
	items = AttachCompatStatus(items)
	if items[0].Kind != KindMpv || !items[0].Alive {
		t.Fatalf("status = %+v", items[0])
	}
	if items[0].Compat == nil || items[0].Compat.State != CompatPartial {
		t.Fatalf("status sin compat: %+v", items[0].Compat)
	}

	out, err := Stop([]string{"DP-9"})
	if err != nil {
		t.Fatalf("Stop: %v", err)
	}
	if len(out.Stopped) != 1 || out.Stopped[0].PID != res.PID {
		t.Fatalf("stop = %+v, quería %d", out.Stopped, res.PID)
	}
	for i := 0; i < 100 && pidAlive(res.PID); i++ {
		time.Sleep(20 * time.Millisecond)
	}
	if pidAlive(res.PID) {
		matarGrupo(t, res.PID)
		t.Fatalf("mpvpaper %d sigue vivo después de stop", res.PID)
	}
	if _, err := os.Stat(pidPath(dir, "DP-9")); !errors.Is(err, os.ErrNotExist) {
		t.Errorf("el pidfile quedó: %v", err)
	}
}

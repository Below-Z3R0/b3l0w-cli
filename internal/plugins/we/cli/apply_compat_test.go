package wecli

// Specs del apply con MP4: una escena partial sale por mpvpaper y status/stop
// la reportan con kind "mpv".

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins/we"
)

// escenaParcialCLI arma el workshop con la escena, su MP4+sidecar frescos y la
// fila partial en el índice. Devuelve la ruta del MP4.
func escenaParcialCLI(t *testing.T, id string) string {
	t.Helper()
	root := homeConWorkshop(t, map[string]string{
		id: `{"title":"Crimson","type":"scene","file":"scene.pkg"}`,
	})
	pkg := filepath.Join(root, id, "scene.pkg")
	escribirArchivo(t, pkg, "pkg")

	compatDir := t.TempDir()
	t.Setenv("WE_COMPAT_DIR", compatDir)
	video := filepath.Join(compatDir, id+".mp4")
	escribirArchivo(t, video, "mp4")

	st, err := os.Stat(pkg)
	if err != nil {
		t.Fatalf("stat scene.pkg: %v", err)
	}
	sc := we.CompatSidecar{
		Version: we.CompatVersion, ID: id, Title: "Crimson",
		Source:   we.CompatSource{File: "scene.pkg", Size: st.Size(), MTime: st.ModTime().Unix()},
		Duration: 4, FPS: 30, Width: 1920, Height: 1080, Codec: "h264",
	}
	if err := we.SaveCompatSidecar(id, sc); err != nil {
		t.Fatalf("sidecar: %v", err)
	}
	if err := we.SetCompat(id, we.CompatEntry{State: we.CompatPartial, Video: video}); err != nil {
		t.Fatalf("índice: %v", err)
	}
	return video
}

func TestApplyEscenaParcialUsaMpvDesdeElCLI(t *testing.T) {
	id := "3619810336"
	estadoTemporal(t)
	video := escenaParcialCLI(t, id)
	dump := filepath.Join(t.TempDir(), "argv.txt")
	stubEnPATH(t, "mpvpaper", "#!/bin/sh\nprintf '%s\\n' \"$@\" > "+dump+"\nsleep 30\n")

	code, out, errOut := correr(t, "apply", "--id", id, "--output", "HDMI-A-1", "--json")
	if code != 0 {
		t.Fatalf("apply: exit = %d, stderr = %s", code, errOut)
	}
	var res we.ApplyResult
	if err := json.Unmarshal([]byte(out), &res); err != nil {
		t.Fatalf("json %q: %v", out, err)
	}
	if !res.OK || res.Kind != we.KindMpv || res.ID != id || res.PID <= 1 {
		t.Fatalf("resultado = %+v", res)
	}

	code, out, errOut = correr(t, "status", "--json")
	if code != 0 {
		t.Fatalf("status: exit = %d, stderr = %s", code, errOut)
	}
	for _, quiero := range []string{`"kind":"mpv"`, `"compat":{"state":"partial"`, `"alive":true`} {
		if !strings.Contains(out, quiero) {
			t.Fatalf("status sin %q: %s", quiero, out)
		}
	}

	code, out, errOut = correr(t, "stop", "--output", "HDMI-A-1", "--json")
	if code != 0 {
		t.Fatalf("stop: exit = %d, stderr = %s", code, errOut)
	}
	if !strings.Contains(out, `"stopped":[{"output":"HDMI-A-1"`) {
		t.Fatalf("stop = %q", out)
	}
	if b, err := os.ReadFile(dump); err != nil || !strings.HasSuffix(strings.TrimRight(string(b), "\n"), "\n"+video) {
		t.Fatalf("argv de mpvpaper = %q, %v", b, err)
	}
}

func TestApplyEscenaParcialSinMp4CaeAlMotor(t *testing.T) {
	id := "3619810336"
	estadoTemporal(t)
	// La escena está partial pero no hay MP4 ni herramientas de conversión: el
	// apply tiene que seguir con el motor, no fallar.
	homeConWorkshop(t, map[string]string{
		id: `{"title":"Crimson","type":"scene","file":"scene.pkg"}`,
	})
	t.Setenv("WE_COMPAT_DIR", t.TempDir())
	if err := we.SetCompat(id, we.CompatEntry{State: we.CompatPartial}); err != nil {
		t.Fatal(err)
	}
	pathSinBinarios(t)
	// Un motor vivo sin depender de /bin/sleep: el PATH quedó vacío.
	stubEnPATH(t, "linux-wallpaperengine", "#!/bin/sh\nwhile :; do :; done\n")

	code, out, errOut := correr(t, "apply", "--id", id, "--output", "HDMI-A-1", "--json")
	if code != 0 {
		t.Fatalf("apply: exit = %d, stderr = %s", code, errOut)
	}
	var res we.ApplyResult
	if err := json.Unmarshal([]byte(out), &res); err != nil {
		t.Fatalf("json %q: %v", out, err)
	}
	if res.Kind != we.KindEngine {
		t.Fatalf("kind = %q, quería engine", res.Kind)
	}
	if len(res.Notices) == 0 || !strings.Contains(errOut, "compat de "+id) {
		t.Fatalf("el fallback no se avisó: notices %v, stderr %q", res.Notices, errOut)
	}
	if code, _, _ := correr(t, "stop"); code != 0 {
		t.Fatalf("stop: exit = %d", code)
	}
}

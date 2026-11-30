package wecli

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
	"time"

	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins/we"
)

// estadoTemporal apunta WE_STATE_DIR a un directorio del test y baja lo que
// quede vivo al terminar: ningún `sleep` de los stubs sobrevive a la corrida.
func estadoTemporal(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	t.Setenv("WE_STATE_DIR", dir)
	// El barrido no recorre el /proc del usuario: ve una lista vacía (RM5).
	restore := we.SetProcScanForTests(func() []int { return nil })
	t.Cleanup(restore)
	t.Cleanup(func() {
		entries, err := os.ReadDir(dir)
		if err != nil {
			return
		}
		for _, e := range entries {
			if e.IsDir() || !strings.HasSuffix(e.Name(), ".json") {
				continue
			}
			b, err := os.ReadFile(filepath.Join(dir, e.Name()))
			if err != nil {
				continue
			}
			var st struct {
				PID int `json:"pid"`
			}
			if json.Unmarshal(b, &st) != nil || st.PID <= 1 {
				continue
			}
			_ = syscall.Kill(-st.PID, syscall.SIGKILL)
			_ = syscall.Kill(st.PID, syscall.SIGKILL)
		}
	})
	return dir
}

// stubMotor escribe un `linux-wallpaperengine` de mentira que anota su argv y
// sigue vivo, para que `apply` lo vea sano a los 400 ms.
func stubMotor(t *testing.T) (dir, dump string) {
	t.Helper()
	root := t.TempDir()
	dump = filepath.Join(root, "argv.txt")
	cuerpo := "#!/bin/sh\nprintf '%s\\n' \"$@\" > " + dump + "\nsleep 30\n"
	dir = stubEnPATH(t, "linux-wallpaperengine", cuerpo)
	return dir, dump
}

func TestApplyEscribeElArgvDelMotor(t *testing.T) {
	_, dump := stubMotor(t)
	estadoTemporal(t)

	code, out, errOut := correr(t, "apply", "--id", "123", "--output", "eDP-1",
		"--opts", `{"fps":30,"silent":true}`, "--props", `{"color":"#ff0000"}`, "--json")
	if code != 0 {
		t.Fatalf("exit = %d, stderr = %s", code, errOut)
	}
	var res struct {
		OK       bool     `json:"ok"`
		Kind     string   `json:"kind"`
		ID       string   `json:"id"`
		Output   string   `json:"output"`
		PID      int      `json:"pid"`
		Warnings []string `json:"warnings"`
	}
	if err := json.Unmarshal([]byte(out), &res); err != nil {
		t.Fatalf("json %q: %v", out, err)
	}
	if !res.OK || res.Kind != "engine" || res.ID != "123" || res.Output != "eDP-1" || res.PID <= 1 {
		t.Fatalf("resultado = %+v", res)
	}
	if res.Warnings == nil || len(res.Warnings) != 0 {
		t.Fatalf("warnings = %#v, quería []", res.Warnings)
	}

	b, err := os.ReadFile(dump)
	if err != nil {
		t.Fatalf("argv del stub: %v", err)
	}
	quiero := "--screen-root\neDP-1\n--bg\n123\n--fps\n30\n--silent\n--set-property\ncolor=#ff0000"
	if strings.TrimRight(string(b), "\n") != quiero {
		t.Fatalf("argv =\n%s\nquería\n%s", b, quiero)
	}
}

func TestApplySinJSONImprimeUnaLinea(t *testing.T) {
	stubMotor(t)
	estadoTemporal(t)
	code, out, errOut := correr(t, "apply", "--id", "123", "--output", "eDP-1")
	if code != 0 {
		t.Fatalf("exit = %d, stderr = %s", code, errOut)
	}
	if !strings.HasPrefix(out, "aplicado 123 en eDP-1 (pid ") {
		t.Fatalf("salida = %q", out)
	}
}

func TestApplyVideoConMpvpaper(t *testing.T) {
	dir := t.TempDir()
	dump := filepath.Join(dir, "argv.txt")
	stubEnPATH(t, "mpvpaper", "#!/bin/sh\nprintf '%s\\n' \"$@\" > "+dump+"\nsleep 30\n")
	estadoTemporal(t)
	video := filepath.Join(dir, "v.mp4")
	escribirArchivo(t, video, "x")

	code, out, errOut := correr(t, "apply", "--kind", "video", "--file", video,
		"--output", "HDMI-A-1", "--no-video-loop", "--video-options", "--vf=hflip", "--json")
	if code != 0 {
		t.Fatalf("exit = %d, stderr = %s", code, errOut)
	}
	if !strings.Contains(out, `"kind":"video"`) || !strings.Contains(out, `"id":"`+video+`"`) {
		t.Fatalf("json = %q", out)
	}
	b, err := os.ReadFile(dump)
	if err != nil {
		t.Fatalf("argv: %v", err)
	}
	quiero := "-l\nbackground\n-o\n--no-audio --hwdec=auto-safe --vf=hflip\nHDMI-A-1\n" + video
	if strings.TrimRight(string(b), "\n") != quiero {
		t.Fatalf("argv =\n%s\nquería\n%s", b, quiero)
	}
}

func TestApplyAvisaLasOpcionesInvalidas(t *testing.T) {
	stubMotor(t)
	estadoTemporal(t)
	code, out, errOut := correr(t, "apply", "--id", "1", "--output", "eDP-1",
		"--opts", `{"fps":300,"nada":1}`, "--json")
	if code != 0 {
		t.Fatalf("exit = %d, stderr = %s", code, errOut)
	}
	if !strings.Contains(out, `"warnings":["fps","nada"]`) {
		t.Fatalf("json = %q", out)
	}
}

func TestApplyFlagsFaltantesYErrores(t *testing.T) {
	estadoTemporal(t)
	casos := []struct{ args, quiere []string }{
		{[]string{"apply", "--id", "1"}, []string{"--output"}},
		{[]string{"apply", "--output", "eDP-1"}, []string{"--id"}},
		{[]string{"apply", "--kind", "video", "--output", "eDP-1"}, []string{"--file"}},
		{[]string{"apply", "--kind", "gif", "--id", "1", "--output", "eDP-1"}, []string{"--kind inválido"}},
		{[]string{"apply", "--id", "1", "--output", "eDP-1", "--opts", "{roto"}, []string{"--opts"}},
		{[]string{"apply", "--id", "1", "--output", "eDP-1", "--props", "[1]"}, []string{"--props"}},
		{[]string{"apply", "--id", "1", "--output", "eDP-1", "--nada"}, []string{"opción desconocida"}},
	}
	for _, c := range casos {
		code, _, errOut := correr(t, c.args...)
		if code != 1 {
			t.Fatalf("%v: exit = %d, quería 1", c.args, code)
		}
		if !strings.Contains(errOut, c.quiere[len(c.quiere)-1]) {
			t.Fatalf("%v: stderr = %q, quería %q", c.args, errOut, c.quiere[len(c.quiere)-1])
		}
	}
}

func TestApplySinMotorEnPATH(t *testing.T) {
	estadoTemporal(t)
	pathSinBinarios(t)
	code, _, errOut := correr(t, "apply", "--id", "1", "--output", "eDP-1")
	if code != 1 || !strings.Contains(errOut, "linux-wallpaperengine") {
		t.Fatalf("exit = %d, stderr = %q", code, errOut)
	}
}

func TestStatusYStopCiclo(t *testing.T) {
	stubMotor(t)
	estadoTemporal(t)

	code, out, errOut := correr(t, "apply", "--id", "123", "--output", "eDP-1", "--json")
	if code != 0 {
		t.Fatalf("apply: exit = %d, stderr = %s", code, errOut)
	}
	var aplicado struct {
		PID int `json:"pid"`
	}
	if err := json.Unmarshal([]byte(out), &aplicado); err != nil {
		t.Fatalf("json apply: %v", err)
	}
	time.Sleep(50 * time.Millisecond)

	code, out, errOut = correr(t, "status", "--json")
	if code != 0 {
		t.Fatalf("status: exit = %d, stderr = %s", code, errOut)
	}
	if !strings.Contains(out, `"items":[{"output":"eDP-1"`) || !strings.Contains(out, `"alive":true`) {
		t.Fatalf("status = %q", out)
	}

	code, out, errOut = correr(t, "stop", "--output", "eDP-1", "--json")
	if code != 0 {
		t.Fatalf("stop: exit = %d, stderr = %s", code, errOut)
	}
	if !strings.Contains(out, `"stopped":[{"output":"eDP-1","pid":`) {
		t.Fatalf("stop = %q", out)
	}

	code, out, errOut = correr(t, "status", "--json")
	if code != 0 {
		t.Fatalf("status: exit = %d, stderr = %s", code, errOut)
	}
	if strings.TrimSpace(out) != `{"ok":true,"items":[]}` {
		t.Fatalf("status final = %q, quería items vacíos", out)
	}
}

func TestStatusYStopVaciosSerializanListas(t *testing.T) {
	estadoTemporal(t)
	code, out, errOut := correr(t, "status", "--json")
	if code != 0 || strings.TrimSpace(out) != `{"ok":true,"items":[]}` {
		t.Fatalf("status: exit = %d, out = %q, stderr = %q", code, out, errOut)
	}
	code, out, errOut = correr(t, "stop", "--json")
	if code != 0 || strings.TrimSpace(out) != `{"ok":true,"stopped":[],"swept":0}` {
		t.Fatalf("stop: exit = %d, out = %q, stderr = %q", code, out, errOut)
	}
}

func TestStopStatusFlagsFallanConExitUno(t *testing.T) {
	estadoTemporal(t)
	// Un `--output` sin valor no puede convertirse en "parar todo" (RM6): sale
	// 1 y no imprime JSON.
	for _, args := range [][]string{
		{"stop", "--nada"},
		{"status", "--nada"},
		{"stop", "--output"},
		{"status", "--output"},
	} {
		code, out, errOut := correr(t, args...)
		if code != 1 {
			t.Fatalf("%v: exit = %d, quería 1 (stderr %q)", args, code, errOut)
		}
		if strings.Contains(out, "\"stopped\"") || strings.Contains(out, "\"items\"") {
			t.Fatalf("%v: un flag inválido no puede producir JSON: %q", args, out)
		}
		if !strings.Contains(errOut, "b3l0w we:") {
			t.Fatalf("%v: stderr = %q, quería el error del comando", args, errOut)
		}
	}
	for _, args := range [][]string{
		{"stop", "--help"},
		{"status", "--help"},
		{"apply", "--help"},
	} {
		if code, _, _ := correr(t, args...); code != 0 {
			t.Fatalf("%v: exit = %d, quería 0", args, code)
		}
	}
}

func TestStatusSinJSONImprimeUnaLinea(t *testing.T) {
	stubMotor(t)
	estadoTemporal(t)
	if code, _, errOut := correr(t, "apply", "--id", "123", "--output", "eDP-1"); code != 0 {
		t.Fatalf("apply: %s", errOut)
	}
	code, out, errOut := correr(t, "status", "--output", "eDP-1")
	if code != 0 {
		t.Fatalf("status: exit = %d, stderr = %s", code, errOut)
	}
	if !strings.Contains(out, "eDP-1") || !strings.Contains(out, "vivo") {
		t.Fatalf("salida = %q", out)
	}
	if code, _, _ := correr(t, "stop"); code != 0 {
		t.Fatalf("stop: exit = %d", code)
	}
}

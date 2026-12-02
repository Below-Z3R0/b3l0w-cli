package wecli

// Specs de `we compat` y de los campos compat en list/status.

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/Below-Z3R0/b3l0w-cli/internal/plugins/we"
)

func TestCompatSinSubcomandoImprimeUso(t *testing.T) {
	code, out, _ := correr(t, "compat")
	if code != 0 {
		t.Fatalf("exit = %d", code)
	}
	for _, quiero := range []string{"status <id>", "ensure <id>", "clean --id"} {
		if !strings.Contains(out, quiero) {
			t.Errorf("usage sin %q: %s", quiero, out)
		}
	}
	if code, out, _ := correr(t, "compat", "--help"); code != 0 || !strings.Contains(out, "compat") {
		t.Errorf("--help: exit %d, %q", code, out)
	}
	if code, _, errOut := correr(t, "compat", "nada"); code != 1 || !strings.Contains(errOut, "nada") {
		t.Errorf("subcomando inválido: exit %d, %q", code, errOut)
	}
}

func TestCompatStatusJSON(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("WE_COMPAT_DIR", filepath.Join(dir, "videos"))
	t.Setenv("WE_COMPAT_INDEX", filepath.Join(dir, "compat.json"))

	code, out, errOut := correr(t, "compat", "status", "3619810336", "--json")
	if code != 0 {
		t.Fatalf("exit = %d, stderr = %s", code, errOut)
	}
	var st we.CompatStatus
	if err := json.Unmarshal([]byte(out), &st); err != nil {
		t.Fatalf("json: %v (%s)", err, out)
	}
	if st.ID != "3619810336" || st.State != we.CompatUnknown || st.Exists || st.Converting {
		t.Errorf("status = %+v", st)
	}

	if code, _, errOut := correr(t, "compat", "status"); code != 1 || !strings.Contains(errOut, "falta el id") {
		t.Errorf("sin id: exit %d, %q", code, errOut)
	}
	if code, _, _ := correr(t, "compat", "status", "12", "../x"); code != 1 {
		t.Error("un argumento de más tiene que fallar")
	}
}

func TestCompatEnsureValidaFlags(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("WE_COMPAT_DIR", filepath.Join(dir, "videos"))
	t.Setenv("WE_COMPAT_INDEX", filepath.Join(dir, "compat.json"))

	casos := []struct {
		args   []string
		quiero string
	}{
		{[]string{"compat", "ensure"}, "falta el id"},
		{[]string{"compat", "ensure", "1", "--duration", "0"}, "fuera de rango"},
		{[]string{"compat", "ensure", "1", "--duration", "-2"}, "necesita un valor"},
		{[]string{"compat", "ensure", "1", "--duration"}, "necesita un valor"},
		{[]string{"compat", "ensure", "1", "--nada"}, "opción desconocida"},
	}
	for _, c := range casos {
		code, out, errOut := correr(t, c.args...)
		if code != 1 || !strings.Contains(errOut, c.quiero) {
			t.Errorf("%v: exit %d, stderr %q", c.args, code, errOut)
		}
		if out != "" {
			t.Errorf("%v: stdout no vacío: %q", c.args, out)
		}
	}
}

func TestCompatCleanBorraPorID(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("WE_COMPAT_DIR", dir)
	t.Setenv("WE_COMPAT_INDEX", filepath.Join(dir, "state", "compat.json"))

	for _, name := range []string{"9.mp4", "9.json"} {
		escribirArchivo(t, filepath.Join(dir, name), "x")
	}
	if err := we.SetCompat("9", we.CompatEntry{State: we.CompatPartial, Video: filepath.Join(dir, "9.mp4")}); err != nil {
		t.Fatal(err)
	}

	code, out, errOut := correr(t, "compat", "clean", "--id", "9", "--json")
	if code != 0 {
		t.Fatalf("exit = %d, stderr = %s", code, errOut)
	}
	var resp struct {
		OK      bool     `json:"ok"`
		Removed []string `json:"removed"`
	}
	if err := json.Unmarshal([]byte(out), &resp); err != nil {
		t.Fatalf("json: %v (%s)", err, out)
	}
	if !resp.OK || len(resp.Removed) != 2 {
		t.Errorf("resp = %+v", resp)
	}
	if _, err := os.Stat(filepath.Join(dir, "9.mp4")); err == nil {
		t.Error("el MP4 quedó")
	}
	if got := we.CompatFor("9"); got.State != we.CompatUnknown {
		t.Errorf("el índice conserva %+v", got)
	}

	if code, _, errOut := correr(t, "compat", "clean"); code != 1 || !strings.Contains(errOut, "--id") {
		t.Errorf("clean sin flags: exit %d, %q", code, errOut)
	}
	if code, _, _ := correr(t, "compat", "clean", "--orphans", "--id", "9"); code != 1 {
		t.Error("--orphans con --id tiene que fallar")
	}
	if code, out, _ := correr(t, "compat", "clean", "--id", "404", "--json"); code != 0 || !strings.Contains(out, `"removed":[]`) {
		t.Errorf("clean de un id ausente: exit %d, %q", code, out)
	}
}

func TestListJSONTraeCompat(t *testing.T) {
	homeConWorkshop(t, map[string]string{
		"111": `{"title":"Uno","type":"scene","file":"scene.pkg"}`,
		"222": `{"title":"Dos","type":"video","file":"video.mp4"}`,
	})
	dir := t.TempDir()
	t.Setenv("WE_COMPAT_DIR", filepath.Join(dir, "videos"))
	t.Setenv("WE_COMPAT_INDEX", filepath.Join(dir, "compat.json"))
	if err := we.SetCompat("111", we.CompatEntry{State: we.CompatPartial}); err != nil {
		t.Fatal(err)
	}

	code, out, errOut := correr(t, "list", "--json")
	if code != 0 {
		t.Fatalf("exit = %d, stderr = %s", code, errOut)
	}
	var items []we.Item
	if err := json.Unmarshal([]byte(out), &items); err != nil {
		t.Fatalf("json: %v (%s)", err, out)
	}
	if len(items) != 2 {
		t.Fatalf("items = %d", len(items))
	}
	for _, it := range items {
		if it.Compat == nil {
			t.Fatalf("%s sin compat: %s", it.ID, out)
		}
		switch it.ID {
		case "111":
			if it.Compat.State != we.CompatPartial {
				t.Errorf("111 = %+v", it.Compat)
			}
		case "222":
			if it.Compat.State != we.CompatUnknown {
				t.Errorf("222 = %+v", it.Compat)
			}
		}
	}
	if !strings.Contains(out, `"compat"`) {
		t.Errorf("el JSON no expone compat: %s", out)
	}
}

package settingscli

import (
	"os"
	"strings"
	"testing"
)

func readFileIfExists(path string) ([]byte, error) { return os.ReadFile(path) }

// TestCatalogKinds pasa cada catálogo al CLI con argv separado y devuelve el
// mismo JSON que el comando de b3l0w.
func TestCatalogKinds(t *testing.T) {
	casos := []struct {
		kind    string
		key     string
		wantLog string
	}{
		{"apps", "programs", "b3l0w list --json"},
		{"plugins", "plugins", "b3l0w plugins list --json"},
		{"services", "services", "b3l0w services list --json"},
		{"system", "profiles", "b3l0w system --json"},
	}
	for _, c := range casos {
		t.Run(c.kind, func(t *testing.T) {
			sandbox := newSandbox(t)
			code, payload, stderr := sandbox.run("catalog", c.kind)
			if code != 0 {
				t.Fatalf("código = %d, quería 0 (stderr: %s)", code, stderr)
			}
			if ok, _ := payload["ok"].(bool); !ok {
				t.Fatalf("ok = false: %v", payload)
			}
			if _, ok := payload[c.key]; !ok {
				t.Fatalf("falta la clave %q en %v", c.key, payload)
			}
			log := sandbox.readFile(sandbox.Log)
			if !strings.Contains(log, c.wantLog) {
				t.Fatalf("log = %q, quería %q", log, c.wantLog)
			}
		})
	}
}

func TestCatalogDesconocido(t *testing.T) {
	sandbox := newSandbox(t)
	code, payload, _ := sandbox.run("catalog", "nope")
	if code != 1 {
		t.Fatalf("código = %d, quería 1", code)
	}
	if ok, _ := payload["ok"].(bool); ok {
		t.Fatalf("ok = true en error: %v", payload)
	}
}

func TestCatalogJSONInvalido(t *testing.T) {
	sandbox := newSandbox(t)
	t.Setenv("FAKE_B3L0W_GARBAGE", "1")
	code, payload, stderr := sandbox.run("catalog", "apps")
	if code != 1 {
		t.Fatalf("código = %d, quería 1 (stderr: %s)", code, stderr)
	}
	if ok, _ := payload["ok"].(bool); ok {
		t.Fatalf("ok = true con salida no JSON: %v", payload)
	}
	if !strings.Contains(payload["error"].(string), "JSON inválido") {
		t.Fatalf("error = %q", payload["error"])
	}
}

func TestUpdateComandos(t *testing.T) {
	casos := []struct {
		args    []string
		key     string
		wantLog string
	}{
		{[]string{"update", "check"}, "available", "b3l0w update --check --json"},
		{[]string{"update", "status"}, "base", "b3l0w status --json"},
		{[]string{"update", "doctor"}, "checks", "b3l0w doctor --json"},
		{[]string{"update", "channel"}, "channel", "b3l0w channel --json"},
		{[]string{"update", "channel", "edge"}, "channel", "b3l0w channel edge --json"},
	}
	for _, c := range casos {
		t.Run(strings.Join(c.args, "_"), func(t *testing.T) {
			sandbox := newSandbox(t)
			code, payload, stderr := sandbox.run(c.args...)
			if code != 0 {
				t.Fatalf("código = %d, quería 0 (stderr: %s)", code, stderr)
			}
			if ok, _ := payload["ok"].(bool); !ok {
				t.Fatalf("ok = false: %v", payload)
			}
			if _, ok := payload[c.key]; !ok {
				t.Fatalf("falta %q en %v", c.key, payload)
			}
			log := sandbox.readFile(sandbox.Log)
			if !strings.Contains(log, c.wantLog) {
				t.Fatalf("log = %q, quería %q", log, c.wantLog)
			}
		})
	}
}

func TestUpdateCanalInvalidoNoEjecutaCLI(t *testing.T) {
	sandbox := newSandbox(t)
	code, payload, _ := sandbox.run("update", "channel", "nightly")
	if code != 2 {
		t.Fatalf("código = %d, quería 2", code)
	}
	if ok, _ := payload["ok"].(bool); ok {
		t.Fatalf("ok = true: %v", payload)
	}
	if _, err := readFileIfExists(sandbox.Log); err == nil {
		log := sandbox.readFile(sandbox.Log)
		if strings.Contains(log, "b3l0w") {
			t.Fatalf("se ejecutó el CLI con canal inválido: %q", log)
		}
	}
}

func TestCatalogInstallYUninstall(t *testing.T) {
	sandbox := newSandbox(t)
	code, payload, stderr := sandbox.run("catalog", "install", "demo", "--yes")
	if code != 0 {
		t.Fatalf("install código = %d (stderr: %s)", code, stderr)
	}
	if payload["action"] != "install" || payload["name"] != "demo" {
		t.Fatalf("payload = %v", payload)
	}
	if out, _ := payload["output"].(string); !strings.Contains(out, "demo v1.0.0") {
		t.Fatalf("output = %q", out)
	}
	log := sandbox.readFile(sandbox.Log)
	if !strings.Contains(log, "b3l0w install demo") {
		t.Fatalf("log = %q", log)
	}

	code, payload, stderr = sandbox.run("catalog", "uninstall", "demo", "--yes")
	if code != 0 {
		t.Fatalf("uninstall código = %d (stderr: %s)", code, stderr)
	}
	if payload["action"] != "uninstall" || payload["name"] != "demo" {
		t.Fatalf("payload = %v", payload)
	}
	log = sandbox.readFile(sandbox.Log)
	if !strings.Contains(log, "b3l0w uninstall demo") {
		t.Fatalf("log = %q", log)
	}
}

func TestCatalogInstallExigeConfirmacion(t *testing.T) {
	sandbox := newSandbox(t)
	code, payload, _ := sandbox.run("catalog", "install", "demo")
	if code != 2 {
		t.Fatalf("código = %d, quería 2", code)
	}
	if ok, _ := payload["ok"].(bool); ok {
		t.Fatalf("ok = true: %v", payload)
	}
	if _, err := readFileIfExists(sandbox.Log); err == nil {
		if strings.Contains(sandbox.readFile(sandbox.Log), "b3l0w install") {
			t.Fatal("se ejecutó install sin --yes")
		}
	}
}

func TestCatalogInstallNombreInvalido(t *testing.T) {
	for _, name := range []string{"../x", "--force", "a;rm -rf", "system"} {
		t.Run(name, func(t *testing.T) {
			sandbox := newSandbox(t)
			code, payload, _ := sandbox.run("catalog", "install", name, "--yes")
			if code == 0 {
				t.Fatalf("código = 0 con nombre inválido (%v)", payload)
			}
			if _, err := readFileIfExists(sandbox.Log); err == nil {
				if strings.Contains(sandbox.readFile(sandbox.Log), "b3l0w install") {
					t.Fatal("se ejecutó install con nombre inválido")
				}
			}
		})
	}
}

func TestCatalogInstallFallaCLI(t *testing.T) {
	sandbox := newSandbox(t)
	t.Setenv("FAKE_B3L0W_FAIL", "1")
	code, payload, _ := sandbox.run("catalog", "install", "demo", "--yes")
	if code != 1 {
		t.Fatalf("código = %d, quería 1", code)
	}
	if ok, _ := payload["ok"].(bool); ok {
		t.Fatalf("ok = true: %v", payload)
	}
	if !strings.Contains(payload["error"].(string), "fallo simulado") {
		t.Fatalf("error = %q", payload["error"])
	}
}

func TestCatalogFaltaArgumentos(t *testing.T) {
	sandbox := newSandbox(t)
	if code, _, _ := sandbox.run("catalog"); code != 1 {
		t.Fatalf("catalog sin subcomando: código = %d", code)
	}
	if code, _, _ := sandbox.run("catalog", "apps", "extra"); code != 1 {
		t.Fatalf("catalog apps extra: código = %d", code)
	}
	if code, _, _ := sandbox.run("catalog", "install"); code != 1 {
		t.Fatalf("catalog install sin nombre: código = %d", code)
	}
	if code, _, _ := sandbox.run("update"); code != 1 {
		t.Fatalf("update sin subcomando: código = %d", code)
	}
}

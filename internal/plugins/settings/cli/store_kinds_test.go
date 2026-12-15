package settingscli

import (
	"strings"
	"testing"
)

// TestCatalogInstallPorTipo: cada tipo de catálogo despacha su comando. Los
// programas van a `b3l0w install|uninstall`, los plugins a
// `b3l0w plugins install|remove` y los servicios a
// `b3l0w services install|remove`.
func TestCatalogInstallPorTipo(t *testing.T) {
	casos := []struct {
		kind    string
		name    string
		verb    string
		wantLog string
	}{
		{"apps", "demo", "install", "b3l0w install demo"},
		{"plugins", "b3l0w/anilist", "install", "b3l0w plugins install b3l0w/anilist"},
		{"services", "argos", "install", "b3l0w services install argos"},
		{"apps", "demo", "uninstall", "b3l0w uninstall demo"},
		{"plugins", "b3l0w/anilist", "uninstall", "b3l0w plugins remove b3l0w/anilist"},
		{"services", "argos", "uninstall", "b3l0w services remove argos"},
	}
	for _, c := range casos {
		t.Run(c.kind+"_"+c.verb, func(t *testing.T) {
			sandbox := newSandbox(t)
			code, payload, stderr := sandbox.run("catalog", c.verb, c.kind, c.name, "--yes")
			if code != 0 {
				t.Fatalf("código = %d, quería 0 (stderr: %s)", code, stderr)
			}
			if payload["action"] != c.verb || payload["name"] != c.name {
				t.Fatalf("payload = %v", payload)
			}
			log := sandbox.readFile(sandbox.Log)
			if !strings.Contains(log, c.wantLog) {
				t.Fatalf("log = %q, quería %q", log, c.wantLog)
			}
		})
	}
}

// TestCatalogSinTipoEsApps: el contrato viejo (`catalog install <nombre>`) se
// sigue aceptando y se trata como un programa.
func TestCatalogSinTipoEsApps(t *testing.T) {
	sandbox := newSandbox(t)
	code, payload, stderr := sandbox.run("catalog", "install", "demo", "--yes")
	if code != 0 {
		t.Fatalf("código = %d, quería 0 (stderr: %s)", code, stderr)
	}
	if payload["action"] != "install" || payload["name"] != "demo" {
		t.Fatalf("payload = %v", payload)
	}
	log := sandbox.readFile(sandbox.Log)
	if !strings.Contains(log, "b3l0w install demo") {
		t.Fatalf("log = %q", log)
	}
}

// TestCatalogRechazaSystem: `system` es un catálogo de lectura, no una
// categoría instalable desde la tienda.
func TestCatalogRechazaSystem(t *testing.T) {
	for _, args := range [][]string{
		{"catalog", "install", "system", "demo", "--yes"},
		{"catalog", "uninstall", "system", "demo", "--yes"},
	} {
		sandbox := newSandbox(t)
		code, payload, _ := sandbox.run(args...)
		if code != 2 {
			t.Fatalf("%v: código = %d, quería 2", args, code)
		}
		if ok, _ := payload["ok"].(bool); ok {
			t.Fatalf("%v: ok = true: %v", args, payload)
		}
		if _, err := readFileIfExists(sandbox.Log); err == nil {
			if strings.Contains(sandbox.readFile(sandbox.Log), "b3l0w install") {
				t.Fatalf("%v: ejecutó el CLI con system", args)
			}
		}
	}
}

// TestCatalogTipoDesconocido: un tipo que no existe es error de uso.
func TestCatalogTipoDesconocido(t *testing.T) {
	sandbox := newSandbox(t)
	code, payload, _ := sandbox.run("catalog", "install", "gamer", "demo", "--yes")
	if code != 1 {
		t.Fatalf("código = %d, quería 1", code)
	}
	if ok, _ := payload["ok"].(bool); ok {
		t.Fatalf("ok = true: %v", payload)
	}
	if _, err := readFileIfExists(sandbox.Log); err == nil {
		if strings.Contains(sandbox.readFile(sandbox.Log), "b3l0w install") {
			t.Fatal("ejecutó el CLI con un tipo desconocido")
		}
	}
}

// TestCatalogNombreSegunTipo: el id de un plugin necesita `autor/nombre`; el
// de un programa o servicio no puede traer barra.
func TestCatalogNombreSegunTipo(t *testing.T) {
	casos := []struct {
		kind string
		name string
		ok   bool
	}{
		{"plugins", "b3l0w/anilist", true},
		{"plugins", "anilist", false},
		{"plugins", "b3l0w/", false},
		{"plugins", "/anilist", false},
		{"plugins", "b3l0w/anilist/x", false},
		{"apps", "demo", true},
		{"apps", "b3l0w/anilist", false},
		{"services", "argos", true},
		{"services", "b3l0w/anilist", false},
	}
	for _, c := range casos {
		t.Run(c.kind+"_"+c.name, func(t *testing.T) {
			sandbox := newSandbox(t)
			code, _, _ := sandbox.run("catalog", "install", c.kind, c.name, "--yes")
			if c.ok && code != 0 {
				t.Fatalf("código = %d, quería 0", code)
			}
			if !c.ok && code == 0 {
				t.Fatalf("código = 0 con un nombre inválido para %s", c.kind)
			}
			if !c.ok {
				if _, err := readFileIfExists(sandbox.Log); err == nil {
					if strings.Contains(sandbox.readFile(sandbox.Log), "b3l0w install") {
						t.Fatal("ejecutó el CLI con un nombre inválido")
					}
				}
			}
		})
	}
}

// TestCatalogFaltaNombreConTipo: `catalog install apps` sin nombre es error de
// uso, no una mutación.
func TestCatalogFaltaNombreConTipo(t *testing.T) {
	sandbox := newSandbox(t)
	code, _, _ := sandbox.run("catalog", "install", "apps", "--yes")
	if code != 1 {
		t.Fatalf("código = %d, quería 1", code)
	}
}

// TestCatalogExigeConfirmacionPorTipo: la mutación pide --yes siempre, con o
// sin tipo.
func TestCatalogExigeConfirmacionPorTipo(t *testing.T) {
	for _, args := range [][]string{
		{"catalog", "install", "plugins", "b3l0w/anilist"},
		{"catalog", "uninstall", "services", "argos"},
	} {
		sandbox := newSandbox(t)
		code, _, _ := sandbox.run(args...)
		if code != 2 {
			t.Fatalf("%v: código = %d, quería 2", args, code)
		}
		if _, err := readFileIfExists(sandbox.Log); err == nil {
			if strings.Contains(sandbox.readFile(sandbox.Log), "b3l0w plugins") ||
				strings.Contains(sandbox.readFile(sandbox.Log), "b3l0w services") {
				t.Fatalf("%v: se ejecutó sin --yes", args)
			}
		}
	}
}

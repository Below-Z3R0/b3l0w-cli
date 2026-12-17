package doctor

import (
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// fakeRunner devuelve salidas por comando: la clave es "binario arg1 …".
func fakeRunner(salidas map[string]string, errs map[string]error) commandRunner {
	return func(name string, args ...string) (string, error) {
		clave := name + " " + strings.Join(args, " ")
		if errs != nil {
			if err := errs[clave]; err != nil {
				return "", err
			}
		}
		return salidas[clave], nil
	}
}

// homeConConfigs arma un HOME con las configs que miran los chequeos.
func homeConConfigs(t *testing.T) string {
	t.Helper()
	home := t.TempDir()
	for _, p := range []string{
		".config/umbriel/config.toml",
		".config/noctalia/config.toml",
		".config/kitty/kitty.conf",
		".config/fish/config.fish",
	} {
		full := filepath.Join(home, p)
		if err := os.MkdirAll(filepath.Dir(full), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(full, []byte("# config\n"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	return home
}

func TestCheckHermesDetectaClaveDeprecada(t *testing.T) {
	run := func(name string, args ...string) (string, error) {
		return "⚠ session_reset.mode: both is no longer applied: ...\n", nil
	}
	res := checkHermes(run)
	if len(res) != len(hermesProfiles) {
		t.Fatalf("esperaba un resultado por perfil (%d), obtuve %d", len(hermesProfiles), len(res))
	}
	for _, r := range res {
		if r.Level != LevelError {
			t.Errorf("perfil deprecado: esperaba error, obtuve %v (%s)", r.Level, r.Message)
		}
		if !strings.Contains(r.Message, "session_reset") {
			t.Errorf("el mensaje no nombra la clave: %q", r.Message)
		}
	}
}

func TestCheckHermesLimpio(t *testing.T) {
	run := func(name string, args ...string) (string, error) {
		return "✓ No deprecated config keys or env vars\n", nil
	}
	for _, r := range checkHermes(run) {
		if r.Level != LevelOk {
			t.Errorf("esperaba ok, obtuve %v (%s)", r.Level, r.Message)
		}
	}
}

func TestCheckHermesSinBinarioSeOmite(t *testing.T) {
	run := func(name string, args ...string) (string, error) {
		return "", exec.ErrNotFound
	}
	if res := checkHermes(run); len(res) != 0 {
		t.Errorf("sin hermes debería omitirse, obtuve %d resultados", len(res))
	}
}

func TestCheckUmbrielValida(t *testing.T) {
	home := homeConConfigs(t)
	ok := fakeRunner(map[string]string{
		"umbriel config validate -c " + filepath.Join(home, ".config/umbriel/config.toml"): "config: ok",
	}, nil)
	if res := checkUmbriel(ok, home); len(res) != 1 || res[0].Level != LevelOk {
		t.Errorf("umbriel ok: %v", res)
	}

	malo := fakeRunner(map[string]string{
		"umbriel config validate -c " + filepath.Join(home, ".config/umbriel/config.toml"): "error: línea 51: expected off|sloppy|always",
	}, nil)
	if res := checkUmbriel(malo, home); len(res) != 1 || res[0].Level != LevelError {
		t.Errorf("umbriel inválido: %v", res)
	}
}

func TestCheckKittyCuentaLineasConProblema(t *testing.T) {
	home := homeConConfigs(t)
	cfg := filepath.Join(home, ".config/kitty/kitty.conf")

	ok := func(name string, args ...string) (string, error) { return "0", nil }
	if res := checkKitty(ok, home); len(res) != 1 || res[0].Level != LevelOk {
		t.Errorf("kitty ok: %v", res)
	}

	malo := func(name string, args ...string) (string, error) {
		return "2\n  BadLine('old_option', ...)\n  BadLine('otra', ...)", nil
	}
	res := checkKitty(malo, home)
	if len(res) != 1 || res[0].Level != LevelError {
		t.Fatalf("kitty con problemas: %v", res)
	}
	if !strings.Contains(res[0].Message, "2 línea(s)") {
		t.Errorf("no cuenta las líneas: %q", res[0].Message)
	}
	_ = cfg
}

func TestCheckFishErrorDeSintaxis(t *testing.T) {
	home := homeConConfigs(t)
	run := func(name string, args ...string) (string, error) {
		return "config.fish (Line 3): Unexpected end of string", errors.New("exit status 1")
	}
	res := checkFish(run, home)
	if len(res) != 1 || res[0].Level != LevelError {
		t.Errorf("fish con error: %v", res)
	}
}

func TestCheckNvimDeprecadas(t *testing.T) {
	run := func(name string, args ...string) (string, error) {
		return "vim.deprecated: ✅\n- ✅ OK No deprecated functions detected\n", nil
	}
	if res := checkNvim(run); len(res) != 1 || res[0].Level != LevelOk {
		t.Errorf("nvim ok: %v", res)
	}
	run = func(name string, args ...string) (string, error) {
		return "- ❌ ERROR deprecated function vim.highlight.set", nil
	}
	if res := checkNvim(run); len(res) != 1 || res[0].Level != LevelWarn {
		t.Errorf("nvim con deprecadas: %v", res)
	}
}

func TestCheckNoctaliaValida(t *testing.T) {
	home := homeConConfigs(t)
	ok := fakeRunner(map[string]string{
		"noctalia config validate " + filepath.Join(home, ".config/noctalia/config.toml"): "✓ Config is valid",
	}, nil)
	if res := checkNoctalia(ok, home); len(res) != 1 || res[0].Level != LevelOk {
		t.Errorf("noctalia ok: %v", res)
	}
}

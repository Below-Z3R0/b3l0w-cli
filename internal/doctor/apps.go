package doctor

import (
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"time"
)

// commandRunner ejecuta un comando y devuelve su salida combinada.
//
// Es la costura para los tests: con un runner falso cada validador se
// prueba sin lanzar hermes, kitty ni nvim de verdad.
type commandRunner func(name string, args ...string) (string, error)

// hermesProfiles son los perfiles de Hermes que se validan con su doctor.
// El informe del perfil activo no cubre a los otros.
var hermesProfiles = []string{"coding", "work", "know", "parallel", "uny"}

// runCommand ejecuta un comando con timeout y devuelve la salida combinada.
//
// El timeout es de 180 s: hermes doctor hace probes de red y con los 5
// perfiles en paralelo bajo carga pasa los 40 s con facilidad. Con 40 s el
// timeout devolvía salida vacía y el chequeo marcaba "el doctor no reportó
// el estado de las claves" como falso aviso.
func runCommand(name string, args ...string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 180*time.Second)
	defer cancel()
	out, err := exec.CommandContext(ctx, name, args...).CombinedOutput()
	return strings.TrimSpace(string(out)), err
}

// checkAppConfigs corre los validadores de config de las apps y traduce
// cada salida a un Result. Una app que no está instalada se omite: no
// es un problema de la máquina.
//
// Las apps corren en paralelo: `hermes doctor` tarda ~18 s por perfil y
// encadenar las 5 más nvim, kitty y el resto pasaba los 2 minutos.
func checkAppConfigs(run commandRunner) []Result {
	home, _ := os.UserHomeDir()
	partes := make([][]Result, 6)
	var wg sync.WaitGroup
	wg.Add(len(partes))
	go func() { defer wg.Done(); partes[0] = checkHermes(run) }()
	go func() { defer wg.Done(); partes[1] = checkUmbriel(run, home) }()
	go func() { defer wg.Done(); partes[2] = checkNoctalia(run, home) }()
	go func() { defer wg.Done(); partes[3] = checkKitty(run, home) }()
	go func() { defer wg.Done(); partes[4] = checkFish(run, home) }()
	go func() { defer wg.Done(); partes[5] = checkNvim(run) }()
	wg.Wait()

	total := 0
	for _, p := range partes {
		total += len(p)
	}
	out := make([]Result, 0, total)
	for _, p := range partes {
		out = append(out, p...)
	}
	return out
}

// checkHermes corre el doctor de Hermes en cada perfil y busca claves
// deprecadas: una clave vieja la app la ignora sin avisar. Los perfiles
// van en paralelo y el orden del informe se conserva.
func checkHermes(run commandRunner) []Result {
	partes := make([][]Result, len(hermesProfiles))
	var wg sync.WaitGroup
	wg.Add(len(hermesProfiles))
	for i, p := range hermesProfiles {
		go func(i int, perfil string) {
			defer wg.Done()
			raw, err := run("hermes", "--profile", perfil, "doctor")
			if missingBinary(err) {
				return
			}
			switch {
			case lineaDeprecada(raw) != "":
				partes[i] = []Result{{Level: LevelError,
					Message: fmt.Sprintf("hermes/%s: clave deprecada en config.yaml (%s)", perfil, lineaDeprecada(raw))}}
			case strings.Contains(raw, "No deprecated config keys"):
				partes[i] = []Result{{Level: LevelOk,
					Message: fmt.Sprintf("hermes/%s: config sin claves deprecadas", perfil)}}
			default:
				partes[i] = []Result{{Level: LevelWarn,
					Message: fmt.Sprintf("hermes/%s: el doctor no reportó el estado de las claves", perfil)}}
			}
		}(i, p)
	}
	wg.Wait()

	var out []Result
	for _, p := range partes {
		out = append(out, p...)
	}
	return out
}

// lineaDeprecada devuelve la línea que avisa de la clave deprecada, o ""
// si no hay ninguna. El cartel sano "No deprecated config keys or env
// vars" también contiene la palabra "deprecated": no es un hallazgo.
func lineaDeprecada(raw string) string {
	for _, l := range strings.Split(raw, "\n") {
		t := strings.TrimSpace(l)
		if strings.Contains(t, "No deprecated config keys") {
			continue
		}
		if strings.Contains(t, "is no longer applied") || strings.Contains(t, "deprecated env var") {
			if len(t) > 140 {
				t = t[:140] + "…"
			}
			return t
		}
	}
	return ""
}

// checkUmbriel valida la config TOML de Umbriel; rechaza enums viejos
// como follows_mouse = true.
func checkUmbriel(run commandRunner, home string) []Result {
	cfg := filepath.Join(home, ".config", "umbriel", "config.toml")
	if _, err := os.Stat(cfg); err != nil {
		return nil
	}
	out, err := run("umbriel", "config", "validate", "-c", cfg)
	if missingBinary(err) {
		return nil
	}
	if strings.Contains(out, "config: ok") {
		return []Result{{Level: LevelOk, Message: "umbriel: config ok"}}
	}
	return []Result{{Level: LevelError, Message: "umbriel: " + primeraLinea(out)}}
}

// checkNoctalia valida la config TOML de Noctalia.
func checkNoctalia(run commandRunner, home string) []Result {
	cfg := filepath.Join(home, ".config", "noctalia", "config.toml")
	if _, err := os.Stat(cfg); err != nil {
		return nil
	}
	out, err := run("noctalia", "config", "validate", cfg)
	if missingBinary(err) {
		return nil
	}
	if strings.Contains(strings.ToLower(out), "valid") {
		return []Result{{Level: LevelOk, Message: "noctalia: config válida"}}
	}
	return []Result{{Level: LevelError, Message: "noctalia: " + primeraLinea(out)}}
}

// checkKitty usa el parser de kitty porque la app no tiene doctor:
// kitty +runpy carga la config y junta las líneas con problema.
func checkKitty(run commandRunner, home string) []Result {
	cfg := filepath.Join(home, ".config", "kitty", "kitty.conf")
	if _, err := os.Stat(cfg); err != nil {
		return nil
	}
	script := fmt.Sprintf(`from kitty.config import load_config
bad = []
load_config(%q, accumulate_bad_lines=bad)
print(len(bad))
for b in bad[:4]: print(" ", str(b)[:160])`, cfg)
	out, err := run("kitty", "+runpy", script)
	if missingBinary(err) {
		return nil
	}
	lineas := strings.Split(out, "\n")
	n, convErr := strconv.Atoi(strings.TrimSpace(lineas[0]))
	if convErr != nil {
		return []Result{{Level: LevelWarn, Message: "kitty: no pude interpretar la salida del parser"}}
	}
	if n == 0 {
		return []Result{{Level: LevelOk, Message: "kitty: config sin opciones inválidas"}}
	}
	detalle := ""
	if len(lineas) > 1 {
		detalle = " (" + strings.Join(lineas[1:], "; ") + ")"
	}
	return []Result{{Level: LevelError, Message: fmt.Sprintf("kitty: %d línea(s) con problema%s", n, detalle)}}
}

// checkFish valida la sintaxis de config.fish.
func checkFish(run commandRunner, home string) []Result {
	cfg := filepath.Join(home, ".config", "fish", "config.fish")
	if _, err := os.Stat(cfg); err != nil {
		return nil
	}
	out, err := run("fish", "-n", cfg)
	if missingBinary(err) {
		return nil
	}
	if err != nil {
		return []Result{{Level: LevelError, Message: "fish: " + primeraLinea(out)}}
	}
	return []Result{{Level: LevelOk, Message: "fish: sintaxis ok"}}
}

// checkNvim corre checkhealth vim.deprecated en headless. Es lo único
// que delata APIs deprecadas de Neovim y de los plugins.
func checkNvim(run commandRunner) []Result {
	script := "+lua vim.cmd('checkhealth vim.deprecated'); vim.wait(1500); local l=vim.api.nvim_buf_get_lines(0,0,-1,false); print(table.concat(l,'\n'))"
	out, err := run("nvim", "--headless", script, "+qa!")
	if missingBinary(err) {
		return nil
	}
	switch {
	case strings.Contains(out, "No deprecated functions detected"):
		return []Result{{Level: LevelOk, Message: "nvim: sin funciones deprecadas"}}
	case strings.Contains(out, "ERROR"), strings.Contains(out, "deprecated"):
		return []Result{{Level: LevelWarn, Message: "nvim: checkhealth reporta hallazgos (nvim --headless +checkhealth)"}}
	default:
		return []Result{{Level: LevelOk, Message: "nvim: checkhealth sin deprecaciones"}}
	}
}

// missingBinary dice si el error es que el binario no existe: en ese
// caso el chequeo se omite sin avisar.
func missingBinary(err error) bool {
	return errors.Is(err, exec.ErrNotFound)
}

// primeraLinea devuelve la primera línea con contenido de un mensaje.
func primeraLinea(s string) string {
	for _, l := range strings.Split(s, "\n") {
		if l = strings.TrimSpace(l); l != "" {
			if len(l) > 140 {
				l = l[:140] + "…"
			}
			return l
		}
	}
	return "sin salida"
}

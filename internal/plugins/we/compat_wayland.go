package we

// Renderer de compatibilidad sobre una sesión Wayland headless. Xvfb deja al
// motor prácticamente congelado (3 frames únicos en 4 s); en un compositor
// wlroots con output HEADLESS-* el motor sí anima y grim captura el output
// directamente, sin pasar por X11.

import (
	"context"
	"encoding/json"
	"fmt"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"
)

// Métodos de captura que quedan anotados en el sidecar.
const (
	MethodWaylandGrim       = "wayland-grim"
	MethodWaylandWfRecorder = "wayland-wf-recorder"
	MethodXvfb              = "xvfb"
)

// headlessTarget es una sesión Wayland con un output virtual donde renderizar.
type headlessTarget struct {
	Display string
	Output  string
	Width   int
	Height  int
	// RuntimeDir es el XDG_RUNTIME_DIR de la sesión privada; va en el env de
	// cada comando, no en el global del proceso.
	RuntimeDir string
}

// renderInfo describe cómo salió el clip: método, output, frames y fps reales.
type renderInfo struct {
	Method string  `json:"method"`
	Output string  `json:"output,omitempty"`
	FPS    float64 `json:"fps"`
	Frames int     `json:"frames"`
}

// waylandEnv arma el entorno del motor y de las herramientas en la sesión
// headless: Wayland puro, sin DISPLAY heredado de la terminal.
func waylandEnv(display string) []string {
	return waylandEnvIn(display, "")
}

// waylandEnvIn es waylandEnv con el XDG_RUNTIME_DIR de una sesión privada: el
// compositor headless corre con el suyo y el proceso que convierte no puede
// cambiar el global (la sesión del usuario sigue en el original).
func waylandEnvIn(display, runtimeDir string) []string {
	drop := map[string]bool{"DISPLAY": true, "XDG_SESSION_TYPE": true}
	if runtimeDir != "" {
		drop["XDG_RUNTIME_DIR"] = true
	}
	env := make([]string, 0, len(os.Environ())+3)
	for _, kv := range os.Environ() {
		if k, _, ok := strings.Cut(kv, "="); ok && drop[k] {
			continue
		}
		env = append(env, kv)
	}
	if runtimeDir != "" {
		env = append(env, "XDG_RUNTIME_DIR="+runtimeDir)
	}
	return append(env, "WAYLAND_DISPLAY="+display, "XDG_SESSION_TYPE=wayland")
}

// waylandCandidates lista los sockets donde buscar un output headless.
// wayland-0 es la sesión del usuario y nunca se toca.
func waylandCandidates() []string {
	if d := strings.TrimSpace(os.Getenv("WE_COMPAT_WAYLAND")); d != "" {
		return []string{d}
	}
	out := make([]string, 0, 6)
	for n := 1; n <= 6; n++ {
		out = append(out, "wayland-"+strconv.Itoa(n))
	}
	return out
}

// wlrOutput es la fila de `wlr-randr --json` que necesitamos.
type wlrOutput struct {
	Name    string `json:"name"`
	Enabled bool   `json:"enabled"`
	Modes   []struct {
		Width   int  `json:"width"`
		Height  int  `json:"height"`
		Current bool `json:"current"`
	} `json:"modes"`
}

// headlessOutputs filtra los outputs virtuales (HEADLESS-*) habilitados y les
// cuelga el modo actual. Es pura: se testea sin compositor.
func headlessOutputs(raw []byte) ([]headlessTarget, error) {
	var outs []wlrOutput
	if err := json.Unmarshal(raw, &outs); err != nil {
		return nil, fmt.Errorf("leer wlr-randr --json: %w", err)
	}
	res := make([]headlessTarget, 0, len(outs))
	for _, o := range outs {
		if !o.Enabled || !strings.HasPrefix(o.Name, "HEADLESS-") {
			continue
		}
		t := headlessTarget{Output: o.Name, Width: CompatWidth, Height: CompatHeight}
		for _, m := range o.Modes {
			if m.Current {
				t.Width, t.Height = m.Width, m.Height
			}
		}
		res = append(res, t)
	}
	return res, nil
}

// probeOutputs corre `wlr-randr --json` contra una sesión y devuelve sus
// outputs headless.
func probeOutputs(ctx context.Context, wlr, display string) []headlessTarget {
	return probeOutputsIn(ctx, wlr, display, "")
}

// probeOutputsIn es probeOutputs con el runtime de una sesión privada.
func probeOutputsIn(ctx context.Context, wlr, display, runtimeDir string) []headlessTarget {
	cctx, cancel := context.WithTimeout(ctx, 3*time.Second)
	defer cancel()
	cmd := exec.CommandContext(cctx, wlr, "--json")
	cmd.Env = waylandEnvIn(display, runtimeDir)
	out, err := cmd.Output()
	if err != nil {
		return nil
	}
	targets, err := headlessOutputs(out)
	if err != nil {
		return nil
	}
	return targets
}

// pickHeadless busca la primera sesión con un output HEADLESS-*. Devuelve
// ok=false sin compositor, sin wlr-randr o sin socket: ahí manda Xvfb.
func pickHeadless(ctx context.Context) (headlessTarget, bool) {
	wlr, err := exec.LookPath("wlr-randr")
	if err != nil {
		return headlessTarget{}, false
	}
	runtimeDir := strings.TrimSpace(os.Getenv("XDG_RUNTIME_DIR"))
	if runtimeDir == "" {
		return headlessTarget{}, false
	}
	for _, display := range waylandCandidates() {
		if _, err := os.Stat(filepath.Join(runtimeDir, display)); err != nil {
			continue
		}
		targets := probeOutputs(ctx, wlr, display)
		if len(targets) == 0 {
			continue
		}
		// Preferimos el output que ya está en 1080p; si no, el primero.
		t := targets[0]
		for _, c := range targets {
			if c.Width == CompatWidth && c.Height == CompatHeight {
				t = c
				break
			}
		}
		t.Display = display
		forceMode(ctx, wlr, &t)
		return t, true
	}
	return headlessTarget{}, false
}

// forceMode intenta 1920x1080 con wlr-randr --custom-mode; si el compositor no
// lo acepta se queda con el modo que reportó.
func forceMode(ctx context.Context, wlr string, t *headlessTarget) {
	if t.Width == CompatWidth && t.Height == CompatHeight {
		return
	}
	cctx, cancel := context.WithTimeout(ctx, 4*time.Second)
	defer cancel()
	modo := fmt.Sprintf("%dx%d", CompatWidth, CompatHeight)
	cmd := exec.CommandContext(cctx, wlr, "--output", t.Output, "--custom-mode", modo)
	cmd.Env = waylandEnvIn(t.Display, t.RuntimeDir)
	if err := cmd.Run(); err != nil {
		return
	}
	for _, o := range probeOutputs(ctx, wlr, t.Display) {
		if o.Output == t.Output {
			t.Width, t.Height = o.Width, o.Height
			return
		}
	}
}

// compatWaylandEngineArgs arma el argv del motor sobre un output Wayland.
func compatWaylandEngineArgs(id, output string) []string {
	return compatEngineArgsOn(id, output)
}

// grimArgs arma el argv de grim: captura ese output. PPM evita el costo del
// PNG y sube los frames por segundo del bucle.
func grimArgs(output, path string) []string {
	return []string{"-t", "ppm", "-o", output, path}
}

// wfRecorderArgs arma el argv de wf-recorder, que graba el output en MP4.
func wfRecorderArgs(output, path string, fps int) []string {
	return []string{"-o", output, "-r", strconv.Itoa(fps), "-f", path}
}

// pngLumaArgs decodifica un PNG a gris chico para medir si el motor pintó.
func pngLumaArgs(png string) []string {
	return []string{
		"-v", "error",
		"-i", png,
		"-vf", "scale=96:54,format=gray",
		"-f", "rawvideo",
		"-",
	}
}

// assembleArgs ensambla los PNG en CFR 30. El -framerate real conserva la
// duración y -r 30 deja el MP4 en el mismo contrato que el resto del módulo.
func assembleArgs(fps float64, width, height int, pattern, out string) []string {
	args := []string{
		"-y", "-nostdin",
		"-framerate", strconv.FormatFloat(fps, 'f', 3, 64),
		"-i", pattern,
	}
	// El clip se publica en 1080p: si la captura fue menor, se escala.
	if width != CompatWidth || height != CompatHeight {
		args = append(args, "-vf", fmt.Sprintf("scale=%d:%d", CompatWidth, CompatHeight))
	}
	return append(args,
		"-c:v", "libx264",
		"-preset", "medium",
		"-crf", "18",
		"-pix_fmt", "yuv420p",
		"-r", strconv.Itoa(CompatFPS),
		"-movflags", "+faststart",
		"-f", "mp4",
		out,
	)
}

// waitRenderGrim espera a que el output tenga contenido: un cuadro negro es el
// motor todavía compilando el contexto. Igual que en Xvfb, al vencer el plazo
// se graba para no bloquear una escena oscura legítima.
func waitRenderGrim(ctx context.Context, grimPath string, t headlessTarget, id string, pid int) error {
	deadline := time.Now().Add(compatRenderTimeout)
	probe := filepath.Join(os.TempDir(), fmt.Sprintf("we-compat-probe-%d.ppm", os.Getpid()))
	defer os.Remove(probe)
	for time.Now().Before(deadline) {
		if pid > 0 && !pidAlive(pid) {
			return fmt.Errorf("%s murió al arrancar: %s", EngineBin, lastLogLineFor(id, "engine"))
		}
		cctx, cancel := context.WithTimeout(ctx, 3*time.Second)
		cmd := exec.CommandContext(cctx, grimPath, grimArgs(t.Output, probe)...)
		cmd.Env = waylandEnvIn(t.Display, t.RuntimeDir)
		err := runGuarded(cmd)
		cancel()
		if err == nil {
			luma, lerr := pngLuma(ctx, probe)
			if lerr == nil && luma >= compatLumaMin {
				return nil
			}
		}
		time.Sleep(300 * time.Millisecond)
	}
	return nil
}

// pngLuma mide el gris promedio de un PNG con ffmpeg.
func pngLuma(ctx context.Context, png string) (float64, error) {
	ffmpeg, err := Locate()
	if err != nil {
		return 0, err
	}
	cctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	out, err := runCapture(cctx, ffmpeg.Path, pngLumaArgs(png)...)
	if err != nil {
		return 0, err
	}
	return lumaMedia(out), nil
}

// captureGrimLoop captura el output en bucle hasta cubrir duration. Devuelve
// los frames escritos y el fps real medido con el reloj, no con lo pedido.
func captureGrimLoop(ctx context.Context, grimPath string, t headlessTarget, dir string, duration int) (int, float64, error) {
	start := time.Now()
	limite := time.Duration(duration) * time.Second
	frames := 0
	for time.Since(start) < limite {
		frame := filepath.Join(dir, fmt.Sprintf("frame-%05d.ppm", frames+1))
		if err := runGrim(ctx, grimPath, t, frame); err != nil {
			return frames, 0, fmt.Errorf("capturar frame %d: %w", frames+1, err)
		}
		frames++
	}
	elapsed := time.Since(start).Seconds()
	if frames == 0 || elapsed <= 0 {
		return frames, 0, fmt.Errorf("grim no capturó ningún frame")
	}
	return frames, float64(frames) / elapsed, nil
}

// runGrim captura un frame con un plazo corto: un grim colgado no puede
// comerse la conversión entera.
func runGrim(ctx context.Context, grimPath string, t headlessTarget, path string) error {
	cctx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	cmd := exec.CommandContext(cctx, grimPath, grimArgs(t.Output, path)...)
	cmd.Env = waylandEnvIn(t.Display, t.RuntimeDir)
	return runGuarded(cmd)
}

// captureWfRecorder graba el output con wf-recorder y corta con SIGINT, que es
// como cierra el MP4. Sólo se usa si el binario existe.
func captureWfRecorder(ctx context.Context, bin string, t headlessTarget, out string, duration int) error {
	cmd := exec.Command(bin, wfRecorderArgs(t.Output, out, CompatFPS)...)
	cmd.Env = waylandEnvIn(t.Display, t.RuntimeDir)
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	proc, err := startGuarded(cmd)
	if err != nil {
		return fmt.Errorf("lanzar wf-recorder: %w", err)
	}
	defer proc.stop()
	select {
	case <-time.After(time.Duration(duration) * time.Second):
	case <-ctx.Done():
		return ctx.Err()
	}
	// SIGINT hace que wf-recorder finalice el MP4; stop manda TERM/KILL.
	_ = syscall.Kill(-proc.pid(), syscall.SIGINT)
	_ = proc.wait()
	return nil
}

// fpsRedondeado redondea el fps real al entero que guarda el sidecar.
func fpsRedondeado(fps float64) int {
	if fps <= 0 {
		return CompatFPS
	}
	return int(math.Round(fps))
}

// privateHeadless levanta un compositor propio (umbriel) con el backend
// headless: el output sólo tiene el wallpaper, así el clip no arrastra las
// ventanas de la sesión del usuario. Devuelve el stop para bajarlo al salir.
func privateHeadless(ctx context.Context, id string) (headlessTarget, func(), bool) {
	nada := func() {}
	bin, err := exec.LookPath("umbriel")
	if err != nil {
		return headlessTarget{}, nada, false
	}
	rt, err := os.MkdirTemp("", "we-compat-rt-")
	if err != nil {
		return headlessTarget{}, nada, false
	}
	if err := os.Chmod(rt, 0o700); err != nil {
		os.RemoveAll(rt)
		return headlessTarget{}, nada, false
	}
	// Config mínima: sin el OSD de atajos, que se colaría en el clip.
	cfg := filepath.Join(rt, "umbriel.toml")
	minima := []byte("[general]\nshow_cheatsheet = false\n")
	if err := os.WriteFile(cfg, minima, 0o600); err != nil {
		os.RemoveAll(rt)
		return headlessTarget{}, nada, false
	}
	logf, err := os.Create(filepath.Join(rt, "compositor.log"))
	if err != nil {
		os.RemoveAll(rt)
		return headlessTarget{}, nada, false
	}
	cmd := exec.Command(bin, "-c", cfg)
	cmd.Env = append(os.Environ(), "XDG_RUNTIME_DIR="+rt, "WLR_BACKENDS=headless")
	cmd.Stdout = logf
	cmd.Stderr = logf
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	proc, err := startGuarded(cmd)
	if err != nil {
		logf.Close()
		os.RemoveAll(rt)
		return headlessTarget{}, nada, false
	}
	// El compositor es su propio grupo (setsid): el pidfile global lo
	// publica para que el reaper lo baje si este proceso muere.
	recordCompatGroup(proc.pid(), id)
	stop := func() {
		proc.stop()
		logf.Close()
		os.RemoveAll(rt)
	}
	// El compositor publica wayland-0 y el output HEADLESS-1 al arrancar.
	deadline := time.Now().Add(10 * time.Second)
	var target headlessTarget
	for time.Now().Before(deadline) {
		if _, err := os.Stat(filepath.Join(rt, "wayland-0")); err == nil {
			if ts := probeOutputsIn(ctx, mustWlr(), "wayland-0", rt); len(ts) > 0 {
				target = ts[0]
				target.Display = "wayland-0"
				target.RuntimeDir = rt
				break
			}
		}
		time.Sleep(150 * time.Millisecond)
	}
	if target.Output == "" {
		stop()
		return headlessTarget{}, nada, false
	}
	// 1080p nativo: con PPM la captura no es el cuello; el motor baja a ~5 fps
	// pero el clip conserva la resolución de la pantalla.
	if wlr := mustWlr(); wlr != "" {
		forceMode(ctx, wlr, &target)
	}
	return target, stop, true
}

// mustWlr es el wlr-randr del PATH o "" si no está.
func mustWlr() string {
	path, err := exec.LookPath("wlr-randr")
	if err != nil {
		return ""
	}
	return path
}

// renderWayland renderiza la escena en la sesión headless y publica el MP4 en
// tmp. Los frames van a un directorio temporal que se borra al salir.
func renderWayland(ctx context.Context, item Item, t headlessTarget, duration int, tmp, ffmpegPath, enginePath string) (renderInfo, error) {
	info := renderInfo{Method: MethodWaylandGrim, Output: t.Output}
	framesDir, err := os.MkdirTemp("", "we-compat-frames-")
	if err != nil {
		return info, fmt.Errorf("crear el directorio de frames: %w", err)
	}
	defer os.RemoveAll(framesDir)

	engineLog, err := compatLog(item.ID, "engine")
	if err != nil {
		return info, err
	}
	defer engineLog.Close()
	engine := exec.Command(enginePath, compatWaylandEngineArgs(item.ID, t.Output)...)
	engine.Env = waylandEnvIn(t.Display, t.RuntimeDir)
	engine.Stdout = engineLog
	engine.Stderr = engineLog
	engine.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	eproc, err := startGuarded(engine)
	if err != nil {
		return info, fmt.Errorf("lanzar %s en %s: %w", EngineBin, t.Display, err)
	}
	defer eproc.stop()
	recordCompatGroup(eproc.pid(), item.ID)

	grimPath, err := exec.LookPath("grim")
	if err != nil {
		return info, fmt.Errorf("no encontré grim en el PATH: %w", err)
	}
	if err := waitRenderGrim(ctx, grimPath, t, item.ID, eproc.pid()); err != nil {
		return info, err
	}

	// wf-recorder graba directo si existe; si no, grim en bucle + ffmpeg.
	if wf, err := exec.LookPath("wf-recorder"); err == nil {
		if err := captureWfRecorder(ctx, wf, t, tmp, duration); err == nil {
			info.Method = MethodWaylandWfRecorder
			info.FPS = CompatFPS
			info.Frames = duration * CompatFPS
			return info, nil
		}
	}
	frames, fps, err := captureGrimLoop(ctx, grimPath, t, framesDir, duration)
	if err != nil {
		return info, err
	}
	if frames < 2 {
		return info, fmt.Errorf("grim sólo capturó %d frame(s): el engine no anima", frames)
	}
	// El motor se corta antes del ensamblado: nadie sigue dibujando.
	eproc.stop()
	pattern := filepath.Join(framesDir, "frame-%05d.ppm")
	// La duración del clip la manda la captura real, no el reloj del ensamblado.
	if err := RunGuarded(ctx, ffmpegPath, assembleArgs(fps, t.Width, t.Height, pattern, tmp)...); err != nil {
		return info, err
	}
	info.FPS = fps
	info.Frames = frames
	return info, nil
}

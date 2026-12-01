package we

// Integración real de la conversión: Xvfb + motor + ffmpeg. Se saltea si falta
// alguna herramienta, el workshop o la escena de prueba; no usa el estado del
// usuario (todo va a un TempDir).

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
)

func TestConvertIntegracion(t *testing.T) {
	if testing.Short() {
		t.Skip("integración: -short")
	}
	for _, bin := range []string{"Xvfb", EngineBin, "ffmpeg", "ffprobe"} {
		if _, err := exec.LookPath(bin); err != nil {
			t.Skipf("falta %s en el PATH", bin)
		}
	}
	root, err := DefaultRoot()
	if err != nil {
		t.Skipf("sin workshop: %v", err)
	}
	items, err := Scan(root)
	if err != nil {
		t.Skipf("scan: %v", err)
	}
	item, err := Find(items, "3619810336")
	if err != nil {
		t.Skipf("la escena de prueba no está: %v", err)
	}

	dir := t.TempDir()
	t.Setenv("WE_COMPAT_DIR", filepath.Join(dir, "videos"))
	t.Setenv("WE_COMPAT_INDEX", filepath.Join(dir, "compat", "compat.json"))
	t.Setenv("WE_STATE_DIR", filepath.Join(dir, "state"))

	antes := procesosVivos()

	res, err := Convert(context.Background(), item, ConvertOptions{Duration: 2})
	if err != nil {
		t.Fatalf("Convert: %v", err)
	}
	if res.Skipped {
		t.Fatal("la primera conversión no puede venir de caché")
	}
	if len(res.Video) == 0 {
		t.Fatal("sin ruta de MP4")
	}
	st, err := os.Stat(res.Video)
	if err != nil {
		t.Fatalf("el MP4 no existe: %v", err)
	}
	if st.Size() < 10_000 {
		t.Errorf("MP4 de %d bytes: demasiado chico", st.Size())
	}
	meta, err := Probe(context.Background(), res.Video)
	if err != nil {
		t.Fatalf("ffprobe: %v", err)
	}
	if meta.Width != CompatWidth || meta.Height != CompatHeight {
		t.Errorf("resolución = %dx%d, quería %dx%d", meta.Width, meta.Height, CompatWidth, CompatHeight)
	}
	if meta.Duration < 1.5 || meta.Duration > 3.5 {
		t.Errorf("duración = %.2f s, quería ~2", meta.Duration)
	}
	if meta.Codec != "h264" {
		t.Errorf("codec = %q", meta.Codec)
	}
	if sc, err := LoadCompatSidecar(item.ID); err != nil || sc.Source.Size == 0 || sc.Duration <= 0 {
		t.Errorf("sidecar = %+v, %v", sc, err)
	}
	if got := CompatFor(item.ID); got.State == CompatUnknown || got.Video != res.Video {
		t.Errorf("índice = %+v", got)
	}

	// Un segundo ensure no reconvierte.
	res2, err := Convert(context.Background(), item, ConvertOptions{Duration: 2})
	if err != nil {
		t.Fatalf("segunda conversión: %v", err)
	}
	if !res2.Skipped || res2.Video != res.Video {
		t.Errorf("segunda conversión = %+v, quería skipped", res2)
	}

	for pid := range procesosVivos() {
		if antes[pid] {
			continue
		}
		if args := procCmdline(pid); cmdlineHasBinary(args, "Xvfb") || cmdlineHasBinary(args, EngineBin) {
			t.Errorf("quedó vivo el pid %d: %v", pid, args)
		}
	}
}

// procesosVivos es el conjunto de pids de /proc en este momento.
func procesosVivos() map[int]bool {
	out := map[int]bool{}
	for _, pid := range procScan() {
		out[pid] = true
	}
	return out
}

package docker

import (
	"context"
	"errors"
	"testing"
)

// motorDePrueba devuelve un lookup que dice que todos los binarios existen.
func conBinariosDisponibles(t *testing.T) {
	t.Helper()
	anterior := lookupPath
	lookupPath = func(string) (string, error) { return "/usr/bin/motor", nil }
	t.Cleanup(func() { lookupPath = anterior })
}

func TestDetectVeLosDosMotores(t *testing.T) {
	conBinariosDisponibles(t)
	run := nuevoFake().
		con("docker version --format {{json .}}", `{"Client":{"Version":"29.10.1"},"Server":{"Version":"29.10.1"}}`).
		con("podman version --format {{json .}}", `{"Client":{"Version":"6.2.1"}}`)

	estados := Detect(context.Background(), run.run)
	if len(estados) != 2 {
		t.Fatalf("esperaba 2 motores, obtuve %d", len(estados))
	}
	if estados[0].Name != "docker" || estados[1].Name != "podman" {
		t.Errorf("orden inesperado: %+v", estados)
	}
	if !estados[0].Available || estados[0].Version != "29.10.1" {
		t.Errorf("docker mal: %+v", estados[0])
	}
	// Podman puede no tener servidor: vale la versión del cliente.
	if !estados[1].Available || estados[1].Version != "6.2.1" {
		t.Errorf("podman mal: %+v", estados[1])
	}
}

func TestDetectMotorAusenteNoEsError(t *testing.T) {
	anterior := lookupPath
	lookupPath = func(string) (string, error) { return "", errors.New("no está") }
	t.Cleanup(func() { lookupPath = anterior })

	estados := Detect(context.Background(), nil)
	for _, estado := range estados {
		if estado.Available {
			t.Errorf("%s no debería estar disponible: %+v", estado.Name, estado)
		}
		if estado.Version != "" {
			t.Errorf("%s no debería tener versión: %+v", estado.Name, estado)
		}
	}
}

func TestEstadoDeSinRunnerSoloMiraElPath(t *testing.T) {
	conBinariosDisponibles(t)
	estado := EstadoDe(context.Background(), nil, Podman)
	if !estado.Available || estado.Version != "" {
		t.Errorf("estado = %+v, quería disponible y sin versión", estado)
	}
}

func TestVersionDePrefiereElServidor(t *testing.T) {
	casos := []struct {
		nombre string
		texto  string
		quiere string
	}{
		{"servidor", `{"Client":{"Version":"1"},"Server":{"Version":"2"}}`, "2"},
		{"solo cliente", `{"Client":{"Version":"1"}}`, "1"},
		{"ruido antes", `warning\n{"Server":{"Version":"3"}}`, "3"},
		{"basura", "no es json", ""},
	}
	for _, caso := range casos {
		if got := versionDe(caso.texto); got != caso.quiere {
			t.Errorf("%s: versionDe = %q, quería %q", caso.nombre, got, caso.quiere)
		}
	}
}

func TestCollectEngineEtiquetaCadaRecurso(t *testing.T) {
	run := nuevoFake().
		con("ps -a --no-trunc --format {{json .}}", filaPS+"\n").
		con("images --format {{json .}}", `{"ID":"sha256:abc","Repository":"nginx","Tag":"latest","Size":"10MB","CreatedAt":"2024-01-01","Dangling":false}`+"\n").
		con("volume ls --format {{json .}}", `{"Name":"datos","Driver":"local","Mountpoint":"/var/lib/docker/volumes/datos/_data"}`+"\n").
		con("network ls --format {{json .}}", `{"ID":"net1","Name":"bridge","Driver":"bridge","Scope":"local"}`+"\n")

	snap := CollectEngine(context.Background(), run.run, true, Podman)
	if snap.Engine != "podman" {
		t.Errorf("Engine = %q, quería podman", snap.Engine)
	}
	if len(snap.Containers) != 1 || snap.Containers[0].Engine != "podman" {
		t.Errorf("contenedor sin motor: %+v", snap.Containers)
	}
	if len(snap.Images) != 1 || snap.Images[0].Engine != "podman" {
		t.Errorf("imagen sin motor: %+v", snap.Images)
	}
	if len(snap.Volumes) != 1 || snap.Volumes[0].Engine != "podman" {
		t.Errorf("volumen sin motor: %+v", snap.Volumes)
	}
	if len(snap.Networks) != 1 || snap.Networks[0].Engine != "podman" {
		t.Errorf("red sin motor: %+v", snap.Networks)
	}
	if snap.Engines == nil {
		t.Error("Engines no puede ser nil: el plugin hace #payload.engines")
	}
}

func TestMergeSnapshotsConservaElMotor(t *testing.T) {
	uno := Snapshot{
		Engine:     "docker",
		Containers: []Container{{Name: "web", Engine: "docker"}},
		Running:    1,
	}
	dos := Snapshot{
		Engine:     "podman",
		Containers: []Container{{Name: "db", Engine: "podman"}},
		Stopped:    1,
	}
	merged := MergeSnapshots([]Snapshot{uno, dos})
	if merged.Engine != "all" {
		t.Errorf("Engine = %q, quería all", merged.Engine)
	}
	if len(merged.Containers) != 2 {
		t.Fatalf("esperaba 2 contenedores, obtuve %d", len(merged.Containers))
	}
	if merged.Containers[0].Engine != "docker" || merged.Containers[1].Engine != "podman" {
		t.Errorf("se perdió el motor: %+v", merged.Containers)
	}
	if merged.Running != 1 || merged.Stopped != 1 {
		t.Errorf("contadores mal: %+v", merged)
	}
}

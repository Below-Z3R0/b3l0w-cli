package docker

import (
	"context"
	"testing"
)

func TestDiskUsageCorreElDfUnaSolaVez(t *testing.T) {
	salida := `{"Type":"Images","TotalCount":"9","Active":"5","Size":"20.49GB","Reclaimable":"2.154GB (10%)"}` + "\n"
	f := nuevoFake().con("system df --format {{json .}}", salida)
	filas, total, err := DiskUsage(context.Background(), f.run)
	if err != nil {
		t.Fatalf("DiskUsage: %v", err)
	}
	if len(filas) != 1 {
		t.Fatalf("filas = %+v", filas)
	}
	pedidos := f.pedidos()
	if len(pedidos) != 1 {
		t.Errorf("df tiene que correr una sola vez, corrió %d: %v", len(pedidos), pedidos)
	}
	if total != "2.154GB" {
		t.Errorf("total = %q, quería 2.154GB", total)
	}
}

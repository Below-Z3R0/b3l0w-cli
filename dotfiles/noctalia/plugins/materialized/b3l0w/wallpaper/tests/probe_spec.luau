-- Spec de la medición de GPU: umbral, veredicto, fases y cola, con fixtures.
local total = 0
local fallos = 0

local function ok(cond, nombre, detalle)
	total = total + 1
	if cond then
		return
	end
	fallos = fallos + 1
	print(string.format("  FALLO %s %s", nombre, detalle or ""))
end

local function eq(a, b, nombre)
	ok(a == b, nombre, "esperado=" .. tostring(b) .. " obtenido=" .. tostring(a))
end

-- Umbral
eq(probe.threshold(90), 90, "threshold válido")
eq(probe.threshold(nil), 85, "threshold por defecto")
eq(probe.threshold("200"), 100, "threshold techo 100")
eq(probe.threshold(0), 1, "threshold piso 1")
eq(probe.threshold(0 / 0), 85, "threshold descarta NaN")
eq(probe.threshold(85.7), 85, "threshold trunca")

-- Duraciones
eq(probe.warmup(nil), 3000, "warmup por defecto")
eq(probe.sample(1000), 1000, "sample válido")
eq(probe.sample(-5), 4000, "sample negativo cae al default")

-- Veredicto: 100 - idle, comparado contra el umbral
eq(probe.verdict({ busy_pct = 90, idle_pct = 10 }, 85), "heavy", "90% busy es pesado")
eq(probe.verdict({ busy_pct = 50, idle_pct = 50 }, 85), "ok", "50% busy es liviano")
eq(probe.verdict({ busy_pct = 85 }, 85), "heavy", "el umbral es inclusivo")
eq(probe.verdict({ busy_pct = 100 }, 100), "heavy", "100 contra 100")
eq(probe.verdict(nil, 85), "ok", "sin perfil no bloquea")
eq(probe.verdict({}, 85), "ok", "perfil sin busy no bloquea")
ok(probe.heavy({ busy_pct = 99 }, 90) == true, "heavy atajo")
ok(probe.heavy({ busy_pct = 10 }, 90) == false, "heavy atajo falso")

-- Fases
eq(probe.step("warmup", 0, 3000, 4000), "wait", "warmup al inicio")
eq(probe.step("warmup", 3000, 3000, 4000), "sample", "warmup vencido pasa a medir")
eq(probe.step("warmup", 2999, 3000, 4000), "wait", "warmup casi vencido")
eq(probe.step("sample", 4000, 3000, 4000), "finish", "muestra completa cierra")
eq(probe.step("sample", 3999, 3000, 4000), "wait", "muestra a medias espera")
eq(probe.step("idle", 99999, 3000, 4000), "wait", "idle no avanza")
eq(probe.step(nil, 99999, 3000, 4000), "wait", "fase inválida no avanza")

-- Cola de probe_all
local cola = probe.queue(
	{ { id = "a" }, { id = "b" }, { id = "c" }, { id = "" }, {} },
	{ b = { reason = "gpu" } },
	{ c = { busy_pct = 10 } }
)
eq(#cola, 1, "queue saltea bloqueados y medidos")
eq(cola[1], "a", "queue conserva el pendiente")
eq(#probe.queue(nil, nil, nil), 0, "queue sin items")
eq(#probe.queue({ { id = "x" } }, nil, nil), 1, "queue sin estado mide todo")

print(string.format("  %d/%d checks OK", total - fallos, total))
if fallos > 0 then
	error(string.format("%d fallos", fallos))
end

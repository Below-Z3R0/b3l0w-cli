-- Spec del ciclo: orden, índices y vencimiento, sin host ni procesos.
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

-- Ids
local ids = cycle.sanitize_ids({ "a", "", "b", "a", 5, "c" })
eq(#ids, 3, "sanitize_ids deduplica y filtra")
eq(ids[2], "b", "sanitize_ids conserva el orden")
eq(#cycle.sanitize_ids(nil), 0, "sanitize_ids nil -> vacío")
eq(#cycle.sanitize_ids("a"), 0, "sanitize_ids no-tabla -> vacío")

-- Orden y minutos
eq(cycle.order("random"), "random", "order random")
eq(cycle.order("secuencial"), "sequential", "order inválido -> sequential")
eq(cycle.minutes(5), 5, "minutes válido")
eq(cycle.minutes(0), 1, "minutes piso 1")
eq(cycle.minutes(99999), 1440, "minutes techo 1440")
eq(cycle.minutes("abc", 20), 20, "minutes usa fallback")
eq(cycle.minutes(0 / 0, 20), 20, "minutes descarta NaN")
eq(cycle.minutes(7.9), 7, "minutes trunca")
eq(cycle.interval_ms(5), 300000, "interval_ms 5 min")

-- Siguiente: secuencial da la vuelta
local lista = { "a", "b", "c" }
local id, index = cycle.next(lista, 0, "sequential")
eq(id, "a", "next arranca en el primero")
eq(index, 1, "next índice 1")
id, index = cycle.next(lista, 3, "sequential")
eq(id, "a", "next da la vuelta")
eq(index, 1, "next vuelve al índice 1")
id, index = cycle.next(lista, 1, "sequential")
eq(id, "b", "next avanza")
eq(index, 2, "next índice 2")

-- Aleatorio: rng inyectado, no cambia el índice
id, index = cycle.next(lista, 2, "random", function(n)
	eq(n, 3, "random pide el largo")
	return 2
end)
eq(id, "b", "next random elige por rng")
eq(index, 2, "next random conserva el índice")
id = cycle.next(lista, 0, "random", function() return 99 end)
eq(id, "c", "next random recorta rng fuera de rango")
id = cycle.next(lista, 0, "random", function() return 0 end)
eq(id, "a", "next random recorta rng 0")

local empty_id, empty_index = cycle.next({}, 5, "sequential")
eq(empty_id, nil, "next sin ids")
eq(empty_index, 0, "next sin ids devuelve índice 0")

-- Vencimiento
ok(cycle.due(10, 10) == true, "due en el instante exacto")
ok(cycle.due(10, 11) == false, "due antes del turno")
ok(cycle.due(10, 0) == true, "due con nextAt inicial")

-- Bloque publicado en wes_status
local st = cycle.status({ active = true, minutes = 3, order = "random", ids = { "a", "b" } })
eq(st.active, true, "status activo")
eq(st.minutes, 3, "status minutos")
eq(st.order, "random", "status orden")
eq(st.count, 2, "status cuenta ids")
local vacio = cycle.status(nil)
eq(vacio.active, false, "status sin ciclo")
eq(vacio.count, 0, "status sin ids")
eq(vacio.minutes, cycle.DEFAULT_MINUTES, "status minutos por defecto")

print(string.format("  %d/%d checks OK", total - fallos, total))
if fallos > 0 then
	error(string.format("%d fallos", fallos))
end

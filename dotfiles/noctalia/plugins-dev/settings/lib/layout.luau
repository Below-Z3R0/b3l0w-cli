--!strict
-- Helpers de layout. El host mide; aca solo se piden relaciones.
-- Todos los numeros salen de `tokens`: la vista no repite medidas.

local tokens = require("./tokens.luau")

local M = {}

local L = tokens.layout

-- Banner global del trial (B6): el shell lo dibuja entre la cabecera y el
-- cuerpo. Su alto (y el gap que agrega) se descuenta del cuerpo aca, para
-- que ninguna pagina tenga que saber que el banner existe.
local banner = { active = false }

function M.merge(a: any, b: any): any
	local out: any = {}
	for _, source in ipairs({ a or {}, b or {} }) do
		if type(source) == "table" then
			for key, value in pairs(source) do out[key] = value end
		end
	end
	return out
end

function M.innerW(): number
	return L.panelW - L.pad * 2
end

function M.innerH(): number
	return L.panelH - L.pad * 2
end

-- El shell avisa si el banner del trial esta visible antes de armar el
-- cuerpo: el cuerpo pierde su alto (y un gap) mientras esta.
function M.setBanner(active: boolean): ()
	banner.active = active == true
end

function M.bannerVisible(): boolean
	return banner.active
end

-- Alto del cuerpo: area interna menos header, footer y los dos gaps (mas el
-- banner del trial cuando esta visible).
function M.bodyH(): number
	local height = M.innerH() - L.headerH - L.footerH - L.gap * 2
	if banner.active then height = height - L.bannerH - L.gap end
	return height
end

function M.cardW(): number
	return math.floor((M.innerW() - L.gap * (L.columns - 1)) / L.columns)
end

function M.cardH(): number
	return math.floor((M.bodyH() - L.gap * (L.rows - 1)) / L.rows)
end

-- Pagina de Umbriel: contenido a la derecha de la barra lateral.
function M.umbrielContentW(): number
	return M.innerW() - tokens.umbriel.sidebarW - L.gap
end

-- Ancho de la clave: lo que queda después del control, el badge y el reset.
-- Reservar el badge aunque la fila no lo dibuje mantiene las columnas alineadas.
function M.umbrielKeyW(): number
	local U = tokens.umbriel
	return M.umbrielContentW() - U.rowPadH * 2 - U.controlW - U.badgeW - U.resetW - U.colGap * 3
end

-- Alto de la lista: el cuerpo menos la fila de filtros y el paginador.
function M.umbrielListH(errorH: number?): number
	local U = tokens.umbriel
	local used = U.filterH + U.pagerH
	if errorH ~= nil and errorH > 0 then used += errorH + L.gap end
	return M.bodyH() - used - L.gap * 2
end

-- Filas por página: la lista se pagina en vez de scrollear. El host no reparte
-- anchos entre los hijos de un `ui.scroll` (clipa las columnas fijas), así que
-- una página fija da columnas alineadas y un alto determinista.
function M.umbrielRowsPerPage(errorH: number?): number
	local stride = tokens.umbriel.rowH + tokens.umbriel.colGap
	local count = math.floor((M.umbrielListH(errorH) + tokens.umbriel.colGap) / stride)
	if count < 1 then count = 1 end
	return count
end

-- Ancho y alto del formulario del editor de estructuras. Las tres columnas
-- caben en el area interna del panel (sin la sidebar de B2).
function M.structureFormW(): number
	local S = tokens.structure
	return M.innerW() - S.rootsW - S.itemW - S.gap * 2
end

-- Ancho de la etiqueta de un campo: el resto de la fila después del control.
function M.structureFieldLabelW(): number
	local S = tokens.structure
	return M.structureFormW() - S.controlW - S.padH * 2 - S.gap
end

-- Alto de la lista de items: el cuerpo menos agregar, borrar y sus gaps.
function M.structureListH(): number
	local S = tokens.structure
	return M.bodyH() - S.addH - S.deleteH - S.gap * 2
end

-- Alto del scroll del formulario, descontando la fila de nombre de los mapas.
-- El banner del trial (B6) es del shell: su alto ya esta descontado de
-- `bodyH()`, asi que aca no se resta de nuevo.
function M.structureFormH(hasName: boolean?): number
	local S = tokens.structure
	local height = M.bodyH()
	if hasName then height -= S.nameH + S.gap end
	return height
end

-- ── Keybinds (B4) ──────────────────────────────────────────────────────────

-- Dos columnas: lista agrupada y formulario. El alto descuenta la fila de
-- pestañas y los botones de agregar/borrar de la columna de la lista.
function M.keybindsListW(): number
	return tokens.keybinds.listW
end

function M.keybindsFormW(): number
	local K = tokens.keybinds
	return M.innerW() - K.listW - K.gap
end

-- Alto del scroll de la lista: cuerpo menos pestañas y los dos botones.
function M.keybindsListH(): number
	local K = tokens.keybinds
	return M.bodyH() - K.tabsH - K.gap - K.headH - K.gap - K.buttonH - K.gap - K.buttonH - K.gap
end

-- Alto del formulario: el mismo que la lista, con el banner del conflicto
-- descontado cuando esta visible.
function M.keybindsFormH(hasBanner: boolean?): number
	local K = tokens.keybinds
	local height = M.bodyH() - K.tabsH - K.gap
	if hasBanner then height -= K.bannerH + K.gap end
	return height
end

-- ── Presets (B5) ──────────────────────────────────────────────────────────

-- Ancho de la columna de detalle: lo que queda del area interna despues de la
-- lista y su gap.
function M.presetsDetailW(): number
	local P = tokens.presets
	return M.innerW() - P.listW - P.gap
end

-- Alto del scroll de la lista: el cuerpo menos su encabezado.
function M.presetsListH(): number
	local P = tokens.presets
	return M.bodyH() - P.headH - P.gap
end

-- Alto del diff: el cuerpo menos la cabecera de acciones, la fila de confirmacion
-- (cuando esta visible), la caja de nombre y el resumen.
function M.presetsDiffH(hasConfirm: boolean?, hasName: boolean?): number
	local P = tokens.presets
	local height = M.bodyH() - P.metaH - P.gap - P.buttonH - P.gap - P.metaH - P.gap
	if hasConfirm then height -= P.confirmH + P.gap end
	if hasName then height -= P.fieldH + P.gap end
	if height < P.diffRowH * 3 then height = P.diffRowH * 3 end
	return height
end

-- ── Backups (B6) ──────────────────────────────────────────────────────────

-- Ancho del detalle: lo que queda del area interna despues de la lista.
function M.backupsDetailW(): number
	local B = tokens.backups
	return M.innerW() - B.listW - B.gap
end

-- Alto del scroll de la lista: el cuerpo menos su encabezado.
function M.backupsListH(): number
	local B = tokens.backups
	return M.bodyH() - B.headH - B.gap
end

-- Alto del scroll de archivos y targets del detalle. Se descuenta el peor
-- caso (confirmacion y resultado visibles) para que la columna nunca se
-- pase del cuerpo.
function M.backupsFilesH(): number
	local B = tokens.backups
	return M.bodyH() - B.metaH - B.gap - B.buttonH - B.gap - B.confirmH - B.gap - B.resultH - B.gap
end

-- ── Huecos de Noctalia (P1) ────────────────────────────────────────────────

-- La pagina es una sola columna con scroll: no hay ancho de detalle.
function M.noctaliaBodyW(): number
	return M.innerW()
end

-- ── Red (P2) ──────────────────────────────────────────────────────────────

-- Alto del scroll de la lista (redes o dispositivos): el cuerpo menos la
-- fila de acciones. Cuando esta el bloque de la contrasena, se descuenta
-- tambien (el bloque va arriba de la lista).
function M.networkListH(hasPassword: boolean?): number
	local N = tokens.network
	local height = M.bodyH() - N.actionH - L.gap
	if hasPassword == true then height = height - N.passwordCardH - L.gap end
	if height < N.rowH * 3 then height = N.rowH * 3 end
	return height
end

-- ── Audio (P3) ────────────────────────────────────────────────────────────

-- ── Tienda (016) ──────────────────────────────────────────────────────────

-- Ancho del detalle: lo que queda del area interna despues de la lista.
function M.storeDetailW(): number
	local T = tokens.store
	return M.innerW() - T.listW - T.gap
end

-- Alto del scroll de la lista: cuerpo menos pestanas, buscador y encabezado.
function M.storeListH(): number
	local T = tokens.store
	return M.bodyH() - T.tabsH - T.gap - T.searchH - T.gap - T.headH - T.gap
end

-- ── Actualizaciones (016) ─────────────────────────────────────────────────

-- Alto del scroll de la ventana de actualizaciones: cuerpo menos cabecera,
-- acciones y la fila de confirmacion del cambio de canal.
function M.updatesListH(): number
	local U = tokens.updates
	return M.bodyH() - U.headH - U.gap - U.buttonH - U.gap - U.confirmH - U.gap
end

-- Raiz del panel flotante: declara el area INTERNA del modo. El host ya
-- inseta la superficie, asi que la raiz no lleva `fill` ni `padding`.
function M.page(props: any, children: { any }): any
	return ui.column(M.merge({
		width = M.innerW(),
		height = M.innerH(),
		gap = L.gap,
		align = "stretch",
	}, props), children)
end

return M

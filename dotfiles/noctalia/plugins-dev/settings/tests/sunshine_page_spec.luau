--!nocheck
-- Spec de la pagina de Sunshine (P7): la tarjeta abre la pagina, render de
-- servicio/version/config/apps en solo lectura, manager web, iniciar/detener
-- y terminal, estados de carga/error, Escape y ausencia de credenciales.

local ok = 0
local fallas = 0

local function check(nombre, cond, detalle)
	if cond then
		ok += 1
		return
	end
	fallas += 1
	print("FALLA: " .. nombre .. (detalle ~= nil and (" — " .. tostring(detalle)) or ""))
end

local function walk(node, visit)
	if type(node) ~= "table" then return end
	visit(node)
	for _, child in ipairs(node.children or {}) do
		walk(child, visit)
	end
end

local function nodesWhere(pred)
	local out = {}
	walk(captured.tree, function(node)
		if pred(node) then table.insert(out, node) end
	end)
	return out
end

local function nodeByKey(key)
	return nodesWhere(function(node) return node.props and node.props.key == key end)[1]
end

local function hasText(text)
	return #nodesWhere(function(node) return node.props and node.props.text == text end) > 0
end

local function hasTextContaining(fragment)
	return #nodesWhere(function(node)
		local text = node.props and node.props.text
		return type(text) == "string" and string.find(text, fragment, 1, true) ~= nil
	end) > 0
end

local function lastRequest()
	local out = nil
	for _, item in ipairs(sent) do
		if item.key == keys.request then out = item.value end
	end
	return out
end

local ACTIVE = {
	status = "ready",
	data = {
		serviceState = "active",
		version = "2026.1127.15710",
		conf = {
			capture = "wlr",
			encoder = "vaapi",
			output_name = "eDP-1",
			sunshine_name = "parrallel-cachyos",
		},
		apps = {
			env = { { name = "PATH", value = "$(PATH):$(HOME)/.local/bin" } },
			apps = {
				{ name = "Desktop", command = "", image = "desktop.png" },
				{ name = "Steam Big Picture", command = "setsid steam steam://open/bigpicture", image = "steam.png" },
			},
			envCount = 1,
			appCount = 2,
		},
	},
	updatedAt = 0,
}

values[keys.snapshot] = { backend = { available = true, version = "0.1.0" }, updatedAt = 0 }
values[keys.sunshine] = ACTIVE
screen.open({}, "float")
check("la home dibuja la grilla", hasText("home.card.kitty.title"))

-- ── 1. la tarjeta abre la pagina y pide el estado ──────────────────────────

local card = nodeByKey("card:sunshine")
check("la home tiene la tarjeta de Sunshine", card ~= nil)
local antes = #sent
if card ~= nil then
	card.props.onClick()
	check("la tarjeta abre la pagina", hasText("sunshine.title"))
	check("abrir Sunshine pide el estado al service", #sent == antes + 1, #sent - antes)
	local pedido = lastRequest()
	check("el pedido es sunshine", pedido ~= nil and pedido.action == "sunshine", pedido and pedido.action)
	check("el pedido de lectura no lleva op", pedido ~= nil and pedido.op == nil)
	check("el pedido de lectura no pide terminal", pedido ~= nil and pedido.terminal == nil)
end

-- Servicio, version.
check("el servicio activo se ve", hasText("sunshine.service.active"))
check("la version se ve", hasText("2026.1127.15710"))

-- Config editable (P8d-1): selects/toggles/inputs por CONF_SCHEMA.
check("el aviso de edicion se ve", hasText("sunshine.config.editable"))
local captureSel = nodeByKey("sun:conf-select:capture")
check("capture es un select con wlr", captureSel ~= nil and captureSel.props.options ~= nil)
if captureSel ~= nil then
	local found = false
	for _, option in ipairs(captureSel.props.options or {}) do if option == "wlr" then found = true end end
	check("capture ofrece wlr", found)
	check("capture marca el valor actual", captureSel.props.selectedIndex == 0, captureSel.props.selectedIndex)
end
local encoderSel = nodeByKey("sun:conf-select:encoder")
check("encoder es un select con vaapi", encoderSel ~= nil)
if encoderSel ~= nil then
	local found = false
	for _, option in ipairs(encoderSel.props.options or {}) do if option == "vaapi" then found = true end end
	check("encoder ofrece vaapi", found)
end
local outputInput = nodeByKey("sun:conf-input:output_name")
check("output_name es input con eDP-1", outputInput ~= nil and outputInput.props.value == "eDP-1", outputInput and outputInput.props.value)
local nameInput = nodeByKey("sun:conf-input:sunshine_name")
check("sunshine_name es input con el valor", nameInput ~= nil and nameInput.props.value == "parrallel-cachyos", nameInput and nameInput.props.value)
check("muestra el toggle de upnp", nodeByKey("sun:conf-toggle:upnp") ~= nil)
check("muestra el input de port", nodeByKey("sun:conf-input:port") ~= nil)
check("muestra el input de audio_sink", nodeByKey("sun:conf-input:audio_sink") ~= nil)
check("muestra el input de locale", nodeByKey("sun:conf-input:locale") ~= nil)
check("no expone credentials_file", nodeByKey("sun:conf:credentials_file") == nil and nodeByKey("sun:conf-input:credentials_file") == nil)
check("no expone pkey", nodeByKey("sun:conf:pkey") == nil)
check("no expone cert", nodeByKey("sun:conf:cert") == nil)
check("no expone file_state", nodeByKey("sun:conf:file_state") == nil)
check("no expone log_path", nodeByKey("sun:conf:log_path") == nil)

-- Apps.
check("la app Desktop se ve", hasText("Desktop"))
check("la app Steam se ve", hasText("Steam Big Picture"))
check("el comando de la app se ve", hasTextContaining("steam://open/bigpicture"))
check("la app sin comando dice sin comando", hasText("sunshine.apps.noCommand"))
check("la lista de apps tiene paginador", nodeByKey("sun:apps:pager") ~= nil)

-- Manager web.
local openBtn = nodeByKey("sun:open")
check("hay boton de manager web", openBtn ~= nil)
if openBtn ~= nil then
	antes = #sent
	openBtn.props.onClick()
	check("abrir manager publica un pedido", #sent == antes + 1, #sent - antes)
	local pedido = lastRequest()
	check("el pedido es sunshine-open", pedido ~= nil and pedido.action == "sunshine-open", pedido and pedido.action)
	check("el pedido de manager no lleva url", pedido ~= nil and pedido.url == nil)
end
check("la URL del manager se muestra", hasText("sunshine.manager.url"))

-- ── 2. activo: Detener y terminal ──────────────────────────────────────────

local stopBtn = nodeByKey("sun:stop")
check("activo ofrece detener", stopBtn ~= nil)
if stopBtn ~= nil then
	antes = #sent
	stopBtn.props.onClick()
	check("detener pide confirmacion", #sent == antes, #sent - antes)
	check("aparece la confirmacion de detener", nodeByKey("sun:confirm-yes") ~= nil)
	local yes = nodeByKey("sun:confirm-yes")
	if yes ~= nil then
		yes.props.onClick()
		local pedido = lastRequest()
		check("confirmar detener publica sunshine op=stop", pedido ~= nil and pedido.action == "sunshine" and pedido.op == "stop", pedido and pedido.op)
	end
end
local restartBtn = nodeByKey("sun:restart")
check("activo ofrece reiniciar", restartBtn ~= nil)
if restartBtn ~= nil then
	antes = #sent
	restartBtn.props.onClick()
	check("reiniciar pide confirmacion", #sent == antes, #sent - antes)
	check("aparece la confirmacion de reiniciar", hasText("sunshine.confirm.restart"))
	local cancelBtn = nodeByKey("sun:confirm-no")
	if cancelBtn ~= nil then
		cancelBtn.props.onClick()
		check("cancelar cierra la confirmacion", nodeByKey("sun:confirm-yes") == nil)
	end
	restartBtn = nodeByKey("sun:restart")
	if restartBtn ~= nil then
		restartBtn.props.onClick()
		local yes = nodeByKey("sun:confirm-yes")
		if yes ~= nil then
			yes.props.onClick()
			local pedido = lastRequest()
			check("confirmar reiniciar publica sunshine op=restart", pedido ~= nil and pedido.action == "sunshine" and pedido.op == "restart", pedido and pedido.op)
		end
	end
end
local termBtn = nodeByKey("sun:terminal")
check("hay boton de terminal", termBtn ~= nil)
if termBtn ~= nil then
	termBtn.props.onClick()
	local pedido = lastRequest()
	check("terminal publica sunshine terminal op=start", pedido ~= nil and pedido.action == "sunshine" and pedido.terminal == true and pedido.op == "start", pedido and pedido.action)
end

-- ── 3. inactivo: Iniciar ───────────────────────────────────────────────────

local INACTIVE = {
	status = "ready",
	data = {
		serviceState = "inactive",
		version = "2026.1127.15710",
		conf = ACTIVE.data.conf,
		apps = ACTIVE.data.apps,
	},
	updatedAt = 1,
}
fire(keys.sunshine, INACTIVE)
check("el servicio inactivo se ve", hasText("sunshine.service.inactive"))
local startBtn = nodeByKey("sun:start")
check("inactivo ofrece iniciar", startBtn ~= nil)
if startBtn ~= nil then
	startBtn.props.onClick()
	local pedido = lastRequest()
	check("iniciar publica sunshine op=start", pedido ~= nil and pedido.action == "sunshine" and pedido.op == "start", pedido and pedido.op)
end
check("inactivo ya no ofrece detener", nodeByKey("sun:stop") == nil)

-- ── 3b. P8d-1: editar conf, backup visible, acceso https ───────────────────

local WITH_BACKUP = {
	status = "ready",
	data = {
		serviceState = "active",
		version = "2026.1127.15710",
		conf = {
			capture = "wlr", encoder = "vaapi", output_name = "eDP-1",
			sunshine_name = "parrallel-cachyos", port = "47989", upnp = "enabled",
		},
		apps = ACTIVE.data.apps,
		lastBackup = "/home/tester/.local/state/b3l0w/settings/backups/sunshine.conf.123",
	},
	updatedAt = 5,
}
fire(keys.sunshine, WITH_BACKUP)
local bkLabel = nodeByKey("sun:conf-backup")
check("muestra el ultimo backup", bkLabel ~= nil and string.find(tostring(bkLabel.props.tooltip), "sunshine.conf.123", 1, true) ~= nil, bkLabel and bkLabel.props.tooltip)
check("el label de backup usa su clave i18n", hasText("sunshine.config.backup"))
local sel = nodeByKey("sun:conf-select:encoder")
if sel ~= nil then
	sel.props.onChange(6, "software")
	local pedido = lastRequest()
	check("cambiar encoder publica sunshine-conf-set", pedido ~= nil and pedido.action == "sunshine-conf-set" and pedido.key == "encoder" and pedido.value == "software", pedido and pedido.action)
end
local upnpToggle = nodeByKey("sun:conf-toggle:upnp")
check("toggle upnp marcado por enabled", upnpToggle ~= nil and upnpToggle.props.checked == true)
if upnpToggle ~= nil then
	upnpToggle.props.onChange("false")
	local pedido = lastRequest()
	check("toggle upnp apagado manda disabled", pedido ~= nil and pedido.action == "sunshine-conf-set" and pedido.key == "upnp" and pedido.value == "disabled", pedido and pedido.value)
end
local portInput = nodeByKey("sun:conf-input:port")
check("input port existe con su valor", portInput ~= nil and portInput.props.value == "47989", portInput and portInput.props.value)
if portInput ~= nil then
	antes = #sent
	portInput.props.onSubmit("abc")
	check("port invalido no publica", #sent == antes, #sent - antes)
	portInput.props.onSubmit("47990")
	local pedido = lastRequest()
	check("port valido publica sunshine-conf-set", pedido ~= nil and pedido.action == "sunshine-conf-set" and pedido.key == "port" and pedido.value == "47990", pedido and pedido.value)
end
-- P8d-4: audio_sink (sink de PipeWire) validado por patron, locale abierto.
local sinkInput = nodeByKey("sun:conf-input:audio_sink")
check("input audio_sink existe", sinkInput ~= nil)
if sinkInput ~= nil then
	antes = #sent
	sinkInput.props.onSubmit("alsa output")
	check("audio_sink con espacio no publica", #sent == antes, #sent - antes)
	sinkInput.props.onSubmit("alsa_output.pci-0000_00_1f.3.analog-stereo")
	local pedido = lastRequest()
	check("audio_sink valido publica sunshine-conf-set", pedido ~= nil and pedido.action == "sunshine-conf-set" and pedido.key == "audio_sink" and pedido.value == "alsa_output.pci-0000_00_1f.3.analog-stereo", pedido and pedido.value)
end
local localeInput = nodeByKey("sun:conf-input:locale")
check("input locale existe", localeInput ~= nil)
if localeInput ~= nil then
	antes = #sent
	localeInput.props.onSubmit("es AR")
	check("locale invalido no publica", #sent == antes, #sent - antes)
	localeInput.props.onSubmit("es-AR")
	local pedido = lastRequest()
	check("locale valido publica sunshine-conf-set", pedido ~= nil and pedido.action == "sunshine-conf-set" and pedido.key == "locale" and pedido.value == "es-AR", pedido and pedido.value)
end
check("hay aviso de certificado self-signed", hasText("sunshine.access.selfSigned"))
check("hay aviso de pairing", hasText("sunshine.access.pairing"))

-- ── 3c. P8d-2: CRUD de apps (formulario, validacion, borrar) y logs ────────

check("hay boton Agregar aplicacion", nodeByKey("sun:app-add") ~= nil)
check("cada app tiene Editar/Eliminar", nodeByKey("sun:app-edit:1") ~= nil and nodeByKey("sun:app-delete:1") ~= nil)
check("muestra el ultimo backup de apps", nodeByKey("sun:apps-backup") ~= nil)

local addBtn = nodeByKey("sun:app-add")
if addBtn ~= nil then
	addBtn.props.onClick()
	check("Agregar abre el formulario", nodeByKey("sun:app-form") ~= nil)
	check("el formulario tiene campo name", nodeByKey("sun:app-input:name") ~= nil)
	check("el formulario tiene detached multilinea", nodeByKey("sun:app-input:detachedText") ~= nil and nodeByKey("sun:app-input:detachedText").props.multiline == true)
	check("el formulario tiene prep do/undo", nodeByKey("sun:app-prep-do:1") ~= nil and nodeByKey("sun:app-prep-undo:1") ~= nil)
	check("el formulario tiene toggles", nodeByKey("sun:app-toggle:auto-detach") ~= nil and nodeByKey("sun:app-toggle:wait-all") ~= nil)
	antes = #sent
	local saveBtn = nodeByKey("sun:app-save")
	if saveBtn ~= nil then
		saveBtn.props.onClick()
		check("guardar con name vacio no publica", #sent == antes, #sent - antes)
		check("se ve el error por campo", nodeByKey("sun:app-err:name") ~= nil)
		check("el error de name usa i18n", hasText("sunshine.apps.error.required"))
	end
	local nameInput = nodeByKey("sun:app-input:name")
	if nameInput ~= nil then nameInput.props.onChange("Nueva") end
	local cmdInput = nodeByKey("sun:app-input:cmd")
	if cmdInput ~= nil then cmdInput.props.onChange("firefox") end
	saveBtn = nodeByKey("sun:app-save")
	if saveBtn ~= nil then saveBtn.props.onClick() end
	local pedido = lastRequest()
	check("guardar app valida publica sunshine-app-add", pedido ~= nil and pedido.action == "sunshine-app-add", pedido and pedido.action)
	check("el pedido lleva name y cmd", pedido ~= nil and type(pedido.app) == "table" and pedido.app.name == "Nueva" and pedido.app.cmd == "firefox")
	check("guardar cierra el formulario", nodeByKey("sun:app-form") == nil)
end

-- Nombre duplicado: error local, sin publicar.
local addBtn2 = nodeByKey("sun:app-add")
if addBtn2 ~= nil then
	addBtn2.props.onClick()
	local nameInput = nodeByKey("sun:app-input:name")
	if nameInput ~= nil then nameInput.props.onChange("Desktop") end
	antes = #sent
	local saveBtn = nodeByKey("sun:app-save")
	if saveBtn ~= nil then saveBtn.props.onClick() end
	check("nombre duplicado no publica", #sent == antes, #sent - antes)
	check("nombre duplicado muestra error duplicate", nodeByKey("sun:app-err:name") ~= nil and hasText("sunshine.apps.error.duplicate"))
	local cancelBtn = nodeByKey("sun:app-cancel")
	if cancelBtn ~= nil then cancelBtn.props.onClick() end
	check("cancelar cierra el formulario", nodeByKey("sun:app-form") == nil)
end

-- Editar: precarga el borrador y publica sunshine-app-save con indice.
local editBtn = nodeByKey("sun:app-edit:2")
if editBtn ~= nil then
	editBtn.props.onClick()
	check("Editar abre el formulario", nodeByKey("sun:app-form") ~= nil)
	local nameInput = nodeByKey("sun:app-input:name")
	check("Editar precarga el nombre", nameInput ~= nil and nameInput.props.value == "Steam Big Picture", nameInput and nameInput.props.value)
	local saveBtn = nodeByKey("sun:app-save")
	if saveBtn ~= nil then saveBtn.props.onClick() end
	local pedido = lastRequest()
	check("Editar publica sunshine-app-save", pedido ~= nil and pedido.action == "sunshine-app-save" and pedido.index == 2, pedido and pedido.action)
	check("Editar manda la app editada", pedido ~= nil and type(pedido.app) == "table" and pedido.app.name == "Steam Big Picture")
end

-- Eliminar: confirmacion y publicacion.
local delBtn = nodeByKey("sun:app-delete:1")
if delBtn ~= nil then
	antes = #sent
	delBtn.props.onClick()
	check("Eliminar pide confirmacion", #sent == antes and nodeByKey("sun:app-delete-confirm") ~= nil)
	local cancelDel = nodeByKey("sun:app-delete-no")
	if cancelDel ~= nil then cancelDel.props.onClick() end
	check("cancelar borrado cierra la confirmacion", nodeByKey("sun:app-delete-confirm") == nil)
	delBtn = nodeByKey("sun:app-delete:1")
	if delBtn ~= nil then delBtn.props.onClick() end
	local yesBtn = nodeByKey("sun:app-delete-yes")
	if yesBtn ~= nil then yesBtn.props.onClick() end
	local pedido = lastRequest()
	check("confirmar borrado publica sunshine-app-delete", pedido ~= nil and pedido.action == "sunshine-app-delete" and pedido.index == 1, pedido and pedido.action)
end

-- Logs: seccion, lineas, pager y refrescar.
local WITH_LOGS = {
	status = "ready",
	data = {
		serviceState = "active",
		version = "2026.1127.15710",
		conf = WITH_BACKUP.data.conf,
		apps = ACTIVE.data.apps,
		lastBackup = WITH_BACKUP.data.lastBackup,
		logs = { lines = { "linea uno", "linea dos" }, total = 120, shown = 2, requested = 50 },
	},
	updatedAt = 6,
}
fire(keys.sunshine, WITH_LOGS)
check("se ve la seccion de logs", hasText("sunshine.logs.title"))
check("se ven las lineas de log", hasText("linea uno") and hasText("linea dos"))
check("logs muestra conteo", hasText("sunshine.logs.count"))
check("logs tiene pager", nodeByKey("sun:logs:pager") ~= nil)
local logsBtn = nodeByKey("sun:logs-refresh")
check("hay boton Refrescar logs", logsBtn ~= nil)
if logsBtn ~= nil then
	logsBtn.props.onClick()
	local pedido = lastRequest()
	check("Refrescar logs publica sunshine-logs", pedido ~= nil and pedido.action == "sunshine-logs" and pedido.lines == 50, pedido and pedido.action)
end

-- ── 4. navegacion: Escape vuelve a la home ─────────────────────────────────

screen.onKey("Escape", true)
check("Escape vuelve a la home", hasText("home.card.kitty.title"))

-- ── 5. estados de carga y error ────────────────────────────────────────────

screen.close()
values[keys.sunshine] = { status = "loading" }
screen.open({}, "float")
local card2 = nodeByKey("card:sunshine")
if card2 ~= nil then card2.props.onClick() end
check("sin estado la pagina dice que carga", hasText("sunshine.loading"))

values[keys.sunshine] = { status = "error", message = "boom" }
fire(keys.sunshine, values[keys.sunshine])
check("un error se ve en la pagina", hasText("sunshine.error.title"))
check("el error trae detalle", hasText("boom"))

-- ── 6. sin credenciales y sin comandos en los pedidos ──────────────────────

check("la pagina no muestra credenciales", not hasTextContaining("credential") and not hasTextContaining("password"))
for _, item in ipairs(sent) do
	if item.key == keys.request then
		local value = item.value
		check("el pedido de Sunshine no lleva argv", value.argv == nil)
		check("el pedido de Sunshine no lleva comando", value.command == nil and value.cmd == nil)
		check("el pedido de Sunshine no lleva sudo", value.sudo == nil)
	end
end

print(string.format("TOTAL: %d ok, %d fallas", ok, fallas))
if fallas > 0 then
	error(string.format("%d checks fallaron", fallas))
end

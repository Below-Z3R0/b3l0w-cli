--!strict
-- Ocultamiento de secretos en variables de entorno.
--
-- Vive aparte de `lib/screen.luau` porque los dos paneles (compacto y
-- desktop) muestran las mismas variables: la lista de palabras y el
-- enmascarado tienen que ser UNO solo, o el compacto oculta lo que el
-- desktop imprime crudo.
--
-- La bandera de "revelar" vive en el estado compartido
-- (`b3l0w_containers_reveal`): los dos paneles coinciden en si el usuario
-- está mirando los valores en claro.

local M = {}

-- La clave del estado compartido: los dos paneles la usan.
M.REVEAL_KEY = "b3l0w_containers_reveal"

-- Por substring alcanza con las que no aparecen en palabras normales; las
-- cortas (PASS, KEY, AUTH) se comparan por segmento para no ocultar AUTHOR.
local SECRETOS_SUB = { "PASSWORD", "PASSWD", "TOKEN", "SECRET", "APIKEY", "API_KEY", "PRIVATE", "CREDENTIAL", "PASSWORT" }
local SECRETOS_SEG = { "PASS", "KEY", "AUTH", "PWD", "SECRETS" }

-- La bandera tiene caché local: `noctalia.state.get` devuelve el valor
-- ANTERIOR en el mismo instante en que se publica el nuevo (el watcher
-- entrega el nuevo, el `get` todavía el viejo), así que leer del estado
-- después de un toggle mostraría el estado viejo.
local CACHE: boolean? = nil

-- ¿La variable parece un secreto? Se mira sólo la clave (lo que está
-- antes del `=`), nunca el valor.
function M.esSecreto(variable: string): boolean
	local clave = string.upper(string.match(variable, "^([^=]+)=") or "")
	for _, palabra in ipairs(SECRETOS_SUB) do
		if string.find(clave, palabra, 1, true) ~= nil then
			return true
		end
	end
	for segmento in string.gmatch(clave, "[^_]+") do
		for _, palabra in ipairs(SECRETOS_SEG) do
			if segmento == palabra then
				return true
			end
		end
	end
	return false
end

-- La variable con el valor tapado: la clave se ve, el valor no.
function M.enmascarar(variable: string): string
	local clave, valor = string.match(variable, "^([^=]+)=(.*)$")
	if clave == nil then
		return variable
	end
	if valor == "" then
		return clave .. "="
	end
	return clave .. "=" .. string.rep("•", math.min(12, #valor))
end

-- ¿El usuario está revelando los secretos?
function M.reveal(): boolean
	if CACHE == nil then
		CACHE = noctalia.state.get(M.REVEAL_KEY) == true
	end
	return CACHE == true
end

-- Prende o apaga el reveal (compartido por los dos paneles).
function M.setReveal(valor: boolean): ()
	CACHE = valor == true
	noctalia.state.set(M.REVEAL_KEY, CACHE)
end

-- Sincroniza la caché con el valor que publica el otro panel.
function M.sync(valor: any): ()
	CACHE = valor == true
end

return M

-- Tiempo y texto: ISO 8601, relativo, local y elipsis.

local format = mod_format

local passed, failed = 0, 0

local function check(label: string, ok: boolean, detail: any)
	if ok then
		passed += 1
		print("ok   " .. label)
	else
		failed += 1
		print("FAIL " .. label .. (detail ~= nil and ("  -> " .. tostring(detail)) or ""))
	end
end

check("ISO inválido devuelve nil", format.parse_iso("nope") == nil)
check("ISO sin zona usa os.time", type(format.parse_iso("2024-03-10T12:00:00")) == "number")

local zulu = format.parse_iso("2024-03-10T12:00:00Z")
local plus2 = format.parse_iso("2024-03-10T12:00:00+02:00")
check("offset +02:00 resta dos horas", zulu ~= nil and plus2 ~= nil and zulu - plus2 == 7200, (zulu or 0) - (plus2 or 0))
check("las fracciones no cambian el epoch", format.parse_iso("2024-03-10T12:00:00.123Z") == zulu)
check("sin datos no hay días", format.days_since("") == 0)

local old = os.date("!%Y-%m-%dT%H:%M:%SZ", os.time() - 10 * 86400)
check("días desde una fecha vieja", format.days_since(old) >= 9, format.days_since(old))

check("texto vacío no se formatea", format.display_time("", "relative") == "")
check("modo iso devuelve el valor", format.display_time("2024-03-10T12:00:00Z", "iso") == "2024-03-10T12:00:00Z")
check("modo local usa el host", format.display_time("2024-03-10T12:00:00Z", "local") == "00:00")
check("modo relativo cuenta días", string.find(format.display_time(old, "relative"), "time.days", 1, true) ~= nil, format.display_time(old, "relative"))

check("elipsis corta no toca el texto", format.ellipsis("abc", 5) == "abc")
check("elipsis recorta a la medida", format.ellipsis("abcdefgh", 5) == "abcd…", format.ellipsis("abcdefgh", 5))

print("")
print(tostring(passed) .. " ok, " .. tostring(failed) .. " fallidos")
if failed > 0 then
	error(tostring(failed) .. " checks fallidos")
end

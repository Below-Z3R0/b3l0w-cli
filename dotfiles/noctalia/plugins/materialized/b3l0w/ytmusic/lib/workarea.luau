--!strict
-- El área de trabajo: la pantalla donde vive el panel.
--
-- El host ya da el área útil (la barra no se resta: el shell mide su panel
-- sobre el área que le corresponde), así que acá sólo se consulta la salida
-- enfocada. Si el host no expone salidas (API vieja, headless) se cae a
-- 1920x1080 y el resultado queda marcado como inventado.

local M = {}

M.FALLBACK_W = 1920
M.FALLBACK_H = 1080

-- { w, h, x, y } de la salida enfocada. `fallback` marca el valor inventado.
function M.work(): { w: number, h: number, x: number, y: number, fallback: boolean }
	local outputs: any = nil
	local ok = pcall(function()
		outputs = noctalia.outputs()
	end)
	if ok and type(outputs) == "table" then
		local focused: any = nil
		for _, output in ipairs(outputs) do
			if type(output) == "table" and output.focused == true then
				focused = output
				break
			end
		end
		if focused == nil and #outputs > 0 then
			focused = outputs[1]
		end
		if type(focused) == "table" then
			local w = tonumber(focused.width)
			local h = tonumber(focused.height)
			if w ~= nil and h ~= nil and w > 0 and h > 0 then
				return {
					w = w,
					h = h,
					x = tonumber(focused.x) or 0,
					y = tonumber(focused.y) or 0,
					fallback = false,
				}
			end
		end
	end
	return { w = M.FALLBACK_W, h = M.FALLBACK_H, x = 0, y = 0, fallback = true }
end

return M

-- Preludio del spec del service: host de Noctalia mínimo y observable.
-- Va ANTES de los módulos porque service.luau ejecuta su arranque al cargarse.
-- El spec puede leer/mutar estas tablas globales después del arranque.

NOCT_CONFIG = {}
NOCT_PUB = {}
NOCT_LOGS = {}
NOCT_ERRORS = {}
NOCT_NOTIFIES = {}
NOCT_CMDS = {}
NOCT_CALLBACKS = {}
NOCT_DECODES = {}
NOCT_WATCH_KEY = nil
NOCT_WATCH_CB = nil

noctalia = {
	getConfig = function(key: string): any
		return NOCT_CONFIG[key]
	end,
	log = function(line: string): ()
		NOCT_LOGS[#NOCT_LOGS + 1] = tostring(line)
	end,
	publish = function(key: string, value: any): ()
		NOCT_PUB[key] = value
	end,
	notify = function(_titulo: string, msg: string): ()
		NOCT_NOTIFIES[#NOCT_NOTIFIES + 1] = tostring(msg)
	end,
	notifyError = function(_titulo: string, msg: string): ()
		NOCT_ERRORS[#NOCT_ERRORS + 1] = tostring(msg)
	end,
	commandExists = function(_bin: string): boolean
		return true
	end,
	pluginDataDir = function(): string
		return "/tmp/kanban-test"
	end,
	readFile = function(_path: string): any
		return nil
	end,
	writeFile = function(_path: string, _contenido: string): boolean
		return true
	end,
	runAsync = function(cmd: any, cb: any): boolean
		NOCT_CMDS[#NOCT_CMDS + 1] = cmd
		NOCT_CALLBACKS[#NOCT_CALLBACKS + 1] = cb
		return true
	end,
	tr = function(key: string): string
		return key
	end,
	setUpdateInterval = function(_ms: number): () end,
	json = {
		decode = function(texto: string): any
			if NOCT_DECODES[texto] ~= nil then
				return NOCT_DECODES[texto]
			end
			error("json roto: " .. tostring(texto))
		end,
		encode = function(_value: any): string
			return "{}"
		end,
	},
	state = {
		set = function(key: string, value: any): ()
			NOCT_PUB[key] = value
		end,
		watch = function(key: string, cb: any): ()
			NOCT_WATCH_KEY = key
			NOCT_WATCH_CB = cb
		end,
	},
}

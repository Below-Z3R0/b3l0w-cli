package settingscli

const usage = `b3l0w settings — backend del panel de ajustes (Umbriel + Noctalia)

uso: b3l0w settings <comando> [opciones]

  doctor                          versiones, schema y directorio de estado
  umbriel schema [--refresh]      schema de Umbriel (cacheado por revisión)
  umbriel get <key>               valor, tipo, default y archivo de origen
  umbriel snapshot                todos los escalares efectivos en una corrida
  umbriel set <key> <json>        escribe un valor (--file=<dominio> lo fuerza)
  umbriel unset <key>             borra la clave del archivo de dominio
  umbriel validate                valida la config de Umbriel
  umbriel init                    crea b3l0w/*.toml y sus includes
  noctalia get <key>              lee un valor por IPC
  noctalia set <key> <json>       escribe un valor por IPC
  noctalia export [--sanitized]   exporta settings.toml (--json lo parsea)
  preset list | show <id>         presets shipped y del usuario
  preset apply <id>               aplica (--keep-overrides conserva cambios)
  preset save <name>              guarda una copia saneada del state actual
  preset delete <id>              borra un preset de usuario
  backup list | restore <id>      backups de la config (restore hace pre-backup)
  trial get                       trial persistido (null si no hay)
  trial set <json>                persiste el trial (id, kind, target, previous)
  trial clear                     borra el trial persistido
  catalog apps|plugins|services|system   catálogo de la tienda (JSON de b3l0w)
  catalog install <tipo> <nombre>   instala un item (apps|plugins|services; --yes confirma)
  catalog uninstall <tipo> <nombre> desinstala un item (apps|plugins|services; --yes confirma)
  update check|status|doctor      actualizaciones, estado y diagnóstico (JSON)
  update channel [stable|edge]    lee o cambia el canal del escritorio

Todo sale como JSON por stdout; los diagnósticos van a stderr.
Exit: 0 ok, 1 uso/IO, 2 validación/conflicto.

Overrides para tests: B3L0W_SETTINGS_HOME, B3L0W_SETTINGS_UMBRIEL_DIR,
B3L0W_SETTINGS_NOCTALIA_STATE, B3L0W_SETTINGS_NOCTALIA_BIN,
B3L0W_SETTINGS_UMBRIEL_BIN, B3L0W_SETTINGS_PRESETS_DIR.
`

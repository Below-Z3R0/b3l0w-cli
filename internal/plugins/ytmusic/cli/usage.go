package ytmusiccli

const usage = `b3l0w ytmusic — YouTube Music real (innertube + mpv)

uso: b3l0w ytmusic <comando> [opciones]

  home [--continuation TOK]        recomendaciones de la página de inicio
  charts [--country XX]            ranking (Top / Trending)
  search <texto>                   canciones (filtro songs)
  radio <videoId>                  abre una radio de automix (crea sesión)
  next --session ID                avanza la cola; pide más si se acabó
  prev --session ID                vuelve una canción
  queue --session ID               la cola completa
  shuffle --session ID             mezcla la cola traída (deja la actual)
  play <videoId>                   reproduce (mpv detachado)
  pause | resume | stop            control de reproducción
  seek <segundos>                  salto en la pista actual
  status                           qué suena, posición y duración

Opciones comunes:
  --json             salida JSON (la que usa el plugin)
  --data-dir DIR     datos del plugin (sesiones, socket de mpv, portadas)
  --thumbs DIR       baja las portadas a ese directorio (ui.image no lee URLs)
  --limit N          cuántas portadas bajar (default 24)

Cualquier fallo de red o de forma del JSON sale como {"error": "..."} con exit 1:
el panel muestra ese texto en vez de una lista vacía.
`

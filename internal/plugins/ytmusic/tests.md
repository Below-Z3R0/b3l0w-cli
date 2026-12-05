# Tests de `internal/plugins/ytmusic`

21 archivos de test: 17 en el paquete `ytmusic` y 4 en `ytmusic/cli`.

```bash
go test ./internal/plugins/ytmusic/...
go test ./internal/plugins/ytmusic/... -cover
```

**Ninguna prueba sale a la red.** Las URLs de innertube son constantes del
paquete, así que lo que se intercepta es el **transporte HTTP**: un
`httptest.Server` local con un `RoundTripper` que reescribe el host. Para mpv
hay un **socket unix falso** que habla el protocolo IPC. Para `yt-dlp` hay un
**binario falso en el PATH**.

| Archivo | Qué cubre |
|---|---|
| `fakeserver_test.go` | La infra: servidor innertube falso (reescribe el host), fixtures de respuesta (`songRenderer`, `panelSong`, `radioPayload`, `shelfPayload`, `cardPayload`) y helpers de payload |
| `model_test.go` | `DataDir` (flag explícito, `NOCTALIA_STATE_HOME`, state local), `EnsureDir`, la escritura atómica de `writeJSON`, `readJSON` con archivo vacío / roto / inexistente y `songDedup` |
| `parse_test.go` | El parseo de innertube sobre fixtures reales: `songsFromRenderers`, `continuationOf`, `playlistCards`, `feedFrom`, `durationToSeconds`, `splitMeta` |
| `parse_edge_test.go` | Los helpers de JSON y los feeders en los casos raros (payloads vacíos, formas inesperadas, `asMap`/`asSlice`/`asString`/`asInt`/`textOf`) |
| `home_search_test.go` | El fallback de home a la primera playlist y la búsqueda con el filtro de canciones |
| `charts_test.go` | El ranking de charts: preferencia Top 100 > Top 50 > Top > Trending, los +10 "songs" y los +5 "global", y el chart vacío como error |
| `radio_test.go` | La máquina de estados de la sesión: crear, deduplicar, `next` (pide más, siembra otra radio cuando se agota), `prev`, `shuffle`, `enqueue`, `queue` y el cursor fuera de rango |
| `durations_test.go` | `clockOf`, `durationToSeconds` con entradas raras, `videoSeconds` contra el endpoint `player` y `EnrichDurations` (sólo pide las que faltan, respeta el límite, con límite cero no hace nada, ignora los errores del player, respeta el contexto cancelado) |
| `thumbs_test.go` | La descarga de portadas: baja y deja la ruta local, respeta el límite, cachea por `videoId`, un 404 deja la canción sin portada, un cuerpo chico es error, sin URL o sin directorio no hace nada |
| `client_test.go` | El sobre de innertube: los headers del cliente WEB_REMIX, `playabilityError`, los 4xx/5xx, un cuerpo que no es JSON, una respuesta vacía, `short` y `snippet` |
| `player_test.go` | `parseSeconds`, `shellQuote` (incluido un `videoId` con comilla simple), `Status` sin player, `Stop` sin player y `alive` con un PID inválido |
| `player_ipc_test.go` | El IPC de mpv contra el socket falso: `ipcCommand` (descarta eventos, propaga el error), `ipcNumber`, `ipcBool`, y `Status` con EOF, `starting`, pausa y `Seek` |
| `player_stop_test.go` | `Stop` mata el grupo entero y limpia el estado y el socket |
| `fixes_test.go` | Los hallazgos Y1–Y5 (CRÍTICOS y ALTOS) |
| `resto_test.go` | Los hallazgos Y6–Y14, Y18 y Y20 (MEDIO y BAJO) |
| `coverage_test.go` | Y19: la cobertura que declara el README es la real |
| `cli/root_test.go` | El parseo de flags del CLI (banderas en cualquier posición, `--x=y`, `--x y`), `flags.value`, `flags.number`, el reloj y el despacho de comandos |
| `cli/resto_test.go` | Los hallazgos Y14–Y17 del CLI |
| `cli/app_test.go` | El `App` con buffers: sin argumentos (el uso en `out`), comando desconocido (el aviso en `err`), `status --json` (el JSON en `out`, `err` vacío) y un error con `--json` (el JSON del error en `out` y el texto en `err`) |
| `tester_edge_test.go` | Los 22 tests hostiles del tester adversarial del bloque A: números que desbordan, `HOME` ausente, JSON truncado o `null`, sesiones y `player.json` malformados, la carrera del `.part` de las portadas, el `yt-dlp` roto y el reintento con el contexto ya cancelado |
| `cli/tester_edge_test.go` | Los 30 tests hostiles del CLI: el `App` con un writer que falla, el estado corrupto por el dispatcher, la cola local (`next`/`prev`/`shuffle`/`queue`) sin red, las banderas sin valor, los argumentos imposibles y las rutas legibles |

## Tests por contrato

### Y1–Y5 (CRÍTICOS y ALTOS, ola del 2026-11-19)

| Test | Contrato que fija |
|---|---|
| `TestStopNoMataUnPIDQueNoEsNuestro` | `Stop` sólo manda señal si el `startTime` del `player.json` coincide con el del proceso vivo |
| `TestNoSeBorraElArchivoQueDiceElSocket` | Ni `stop` ni `status` borran el path que trae el campo `socket` del JSON |
| `TestFindRendererEsDeterminista` | El mismo payload da siempre el mismo token de continuación |
| `TestElRebaseNoTruncaLaColaEnDisco` | Si el guardado final del rebase falla, la cola vieja queda entera en disco |
| `TestWriteJSONConcurrenteNoPierdeEscrituras` | Dos escritores concurrentes del mismo archivo no fallan ni pierden escrituras |

### Y6–Y20 (MEDIO y BAJO, ola del 2026-11-20)

| Test | Contrato que fija |
|---|---|
| `TestPlayCortaElYTDLPColgado` | `Play` tiene timeout: un `yt-dlp` colgado se corta y el comando devuelve error |
| `TestResolveMetadataRespetaElContextoVencido` | `resolveMetadata` respeta el contexto y no se queda esperando |
| `TestPlayMataElProcesoSiNoGuardaElEstado` | Si el estado no se puede guardar, `Play` mata el proceso del reproductor: no queda huérfano |
| `TestEnsureDirAjustaLosPermisosDeUnDirectorioExistente` | `EnsureDir` deja el directorio en `0700` aunque ya existiera en `0755` |
| `TestThumbsNoEscribeFueraDelDirectorio` | Un `videoId` con `../` no saca la escritura del directorio de portadas |
| `TestThumbsConVideoIDHostilNoPideLaPortada` | Un `videoId` con `/` ni siquiera dispara la petición |
| `TestSessionPathNoSaleDeSessions` | `sessionPath` nunca devuelve una ruta fuera de `sessions/` |
| `TestLoadSessionRechazaUnIDConTraversal` | Un id de sesión con `../` no lee ningún JSON de fuera |
| `TestSaveSessionRechazaUnIDConTraversal` | Un id de sesión con `../` no escribe ninguna sesión fuera |
| `TestBestThumbUsaUnaPortadaGrandeSiNoHayChica` | Si la página sólo trae portadas de más de 400 px, la fila tiene portada |
| `TestBestThumbPrefiereLaChicaSiHayUnaChica` | La red de seguridad no reemplaza la preferencia por la portada chica |
| `TestDurationToSecondsNoDesborda` | Una duración enorme da `0`: nunca un segundo negativo ni un overflow |
| `TestDurationToSecondsSigueParseandoLoNormal` | El techo no rompe los casos buenos ("3:45" → 225, "1:02:03" → 3723) |
| `TestStatusConEstadoCorruptoEsErrorYLimpiaElArchivo` | Un `player.json` corrupto es un error (no "parado") y el archivo roto se limpia |
| `TestStatusSinPlayerDevuelveParadoSinError` | Sin `player.json`, `Status` dice "parado" con `exit 0` |
| `TestThumbsConLimiteNoPositivoNoBajaNinguna` | `limit <= 0` en `Thumbs` no baja ninguna portada |
| `TestEnrichDurationsConLimiteNoPositivoNoConsultaNinguno` | `limit <= 0` en `EnrichDurations` no consulta el player: los dos significan lo mismo |
| `TestElLimiteNegativoCaeAlDefault` | El CLI no deja pasar un `--limit` negativo: cae al default |
| `TestElRelojDelCLILlevaHoras` | El reloj del CLI lleva horas: 3.723 s se muestran como "1:02:03" |
| `TestSeekConUnArgumentoQueNoEsNumeroFalla` | `seek abc` falla con un error legible, en vez de saltar a 0 |
| `TestSeekConUnArgumentoParcialmenteNumeroTambiénFalla` | `seek 12abc` también falla (antes se aceptaba como 12) |
| `TestSeekSinArgumentoNoFallaPorElNumero` | `seek` sin argumento no es un error de parseo |
| `TestElComandoPlayNoTieneCodigoMuerto` | El comando `play` no tiene la rama muerta `song.Title = ""` |
| `TestElComandoPlayNoRellenaElTituloConElVideoId` | `play` sin `--title` deja el título vacío (lo resuelve `Play` con yt-dlp) |
| `TestElReintentoNoEsperaDespuesDelUltimoIntento` | La espera de 400 ms cae entre intentos: después del último no espera |
| `TestElREADMEDeclaraLaCoberturaReal` | La cobertura que declara el README es la real, medida en un subproceso |
| `TestElREADMEDistingueLosDosPaquetes` | El README dice la cobertura de cada paquete por separado, no una cifra ambigua |
| `TestElPlayerCompilaFueraDeUnix` | El paquete compila para `windows` y `darwin`: lo de Unix va con build tag |

### Contratos que ya existían y siguen fijados

| Test | Contrato que fija |
|---|---|
| `TestElSocketSeDerivaDelDataDir` | El socket se deriva del `dataDir`, nunca del JSON |
| `TestElEstadoDelPlayerSePuedeLeerYEscribir` | El `player.json` conserva el `startTime` de Y1 |
| `TestElGrupoDelPlayerSeMataEntero` | El mecanismo de grupo (que Y20 movió de archivo) sigue matando el grupo entero |
| `TestStatusInformaElFinDeLaPista` | EOF es la señal de "pasa a la siguiente" y llega antes de que muera el proceso |
| `TestStatusInformaQueEstaArrancando` | Sin `time-pos` se informa `starting` con la duración de catálogo |
| `TestPauseAlternaElEstado` | Pausar no es detener |
| `TestSeekAceptaPosicionesNegativas` | Un salto negativo se clava en 0 |

## Lo que no se testea

- `Play` y `resolveMetadata` contra el `yt-dlp` y el `mpv` **reales**: los
  tests los cubren con dobles en el PATH, no contra YouTube de verdad.
- El contrato real de innertube (los `params` por país, el prefijo `RDAMVM`,
  los shards): los fixtures son recortes de respuestas reales.
- El lado Noctalia que llama a este binario: qué hace el panel cuando el
  comando devuelve `{"error": ...}` con exit 1.

## Tester adversarial (bloque A)

52 tests nuevos en dos archivos, escritos para romper el paquete y su CLI con
entradas hostiles. Los dobles son los existentes: el servidor innertube falso
(`newFakeInnertube`), el `yt-dlp` falso en el PATH (`fakeYTDLP`), el socket
unix falso (`fakeMPV`) y los buffers de `cli/app_test.go` (`appDePrueba`). No
sale un solo paquete a la red.

```bash
go test ./internal/plugins/ytmusic/... -run 'TestTester' -count=1
```

**52 tests: los 52 verdes.** Doce de ellos encontraron un bug (estaban rojos
con la producción sin arreglar); los otros 40 nunca encontraron uno. Los doce
bugs están cerrados y con su commit en la tabla T1–T12 de `bugs.md`.

| Archivo | Qué expone |
|---|---|
| `tester_edge_test.go` | 22 tests hostiles del paquete `ytmusic`: números que desbordan, `HOME` ausente, JSON truncado o `null`, sesiones y `player.json` malformados, la carrera del `.part` de las portadas, el `yt-dlp` roto y el reintento con el contexto ya cancelado |
| `cli/tester_edge_test.go` | 30 tests hostiles del CLI: el `App` con un writer que falla, el estado corrupto por el dispatcher, la cola local (`next`/`prev`/`shuffle`/`queue`) sin red, las banderas sin valor, los argumentos imposibles y las rutas legibles |

### Tests verdes (sin bug detectado)

| Test | Qué ataca | Resultado |
|---|---|---|
| `TestTesterElJSONDeSalidaSeRompeConUnWriterQueFalla` | `emit` con un `out` que no acepta escritura | Sale con 1 y avisa por stderr: el JSON roto no se traga |
| `TestTesterElErrorJSONNoSePierdeSiElWriterFalla` | `fail` con el `out` roto | El texto de stderr sigue saliendo con exit 1 |
| `TestTesterElEstadoCorruptoSaleConErrorYNoConParado` | `player.json` truncado por el CLI | Exit 1, JSON con el error y archivo roto limpio |
| `TestTesterElEstadoVacioSaleConError` | `player.json` de 0 bytes | Exit 1 con el JSON del error |
| `TestTesterNextAvanzaLaColaLocalSinRed` | `next` con una sesión escrita a mano | Cursor 1, `queueLength` 3 y la canción correcta, sin red |
| `TestTesterPrevRetrocedeLaColaLocal` | `prev` con cursor 2 | Vuelve a la canción 1 |
| `TestTesterPrevEnLaPrimeraCancionFalla` | `prev` con cursor 0 | Exit 1 con un mensaje legible |
| `TestTesterShuffleDejaLaActualPrimero` | `shuffle` | La actual queda primera y el cursor en 0 |
| `TestTesterShuffleEnUnaColaDeUnaSolaNoRevienta` | `shuffle` con una sola canción | No reventa ni deja la lista vacía |
| `TestTesterQueueDevuelveLaColaCompleta` | `queue` | Devuelve los items y el cursor |
| `TestTesterLaSesionConTraversalSeRechazaPorElCLI` | `--session ../../etc/passwd` | Exit 1: no lee ningún JSON de fuera |
| `TestTesterLaSesionInexistenteFalla` | `--session` de una sesión que no existe | Exit 1, no una cola vacía con exit 0 |
| `TestTesterUnFlagDesconocidoSeIgnoraEnSilencio` | `--limti 5` (typo) | Se ignora en silencio y el límite queda en 24 (riesgo documentado) |
| `TestTesterLosGuionesHostilesNoRevientan` | `--`, `---json`, `--json=false`, `--limit=12abc` | Ninguno rompe el parseo; `--json=false` no activa el JSON |
| `TestTesterElValorRepetidoGanaElUltimo` | `--limit 5 --limit 7` | Gana el último |
| `TestTesterPlaySinVideoIdFalla` | `play` sin id | Exit 1 con "videoId" |
| `TestTesterPlayConVideoVacioFalla` | `--video=` vacío | Exit 1: no arranca un player con id vacío |
| `TestTesterRadioSinVideoIdFalla` | `radio` sin semilla | Exit 1 |
| `TestTesterSeekConUnNumeroGiganteFalla` | `seek 99999999999999999999` | Exit 1: no es un número de segundos |
| `TestTesterSeekConUnNumeroNegativoNoEsUnErrorDeParseo` | `seek -5` | El negativo es legal: el error es del player, no del número |
| `TestTesterLaSalidaHumanaDeNextMuestraElCursor` | `next` sin `--json` | "2/3" y el título de la canción |
| `TestTesterLaSalidaHumanaDeQueueMuestraLaCola` | `queue` sin `--json` | "2 canciones" y "actual 2" |
| `TestTesterLaSalidaHumanaDeStatusDiceParado` | `status` sin `--json` y sin player | "parado" con exit 0 |
| `TestTesterStopLimpiaElEstadoRotoYSaleConCero` | `stop` con `player.json` roto | Exit 0 y el archivo roto se limpia |
| `TestTesterPauseSinPlayerFalla` | `pause` sin `player.json` | Exit 1 con motivo en stderr |
| `TestTesterResumeSinPlayerFalla` | `resume` sin `player.json` | Exit 1 con motivo en stderr |
| `TestTesterComandoDesconocidoNoEscribeEnOutComoJSON` | comando inválido con `--json` | El aviso va a stderr; stdout no es JSON |
| `TestTesterLasBanderasDeAyudaSalenConCero` | `help`, `-h`, `--help` | Las tres salen con 0 y la ayuda |
| `TestTesterLoadSessionConUnJSONNuloNoSeComeLaSesion` | sesión con `null` | Error por el cursor fuera de rango, no una sesión vacía |
| `TestTesterReadJSONConUnDirectorioEsError` | `readJSON` sobre un directorio | Error, no una struct vacía |
| `TestTesterElClienteConUnCuerpoQueNoEsUnObjetoEsError` | innertube devuelve `[1,2,3]` | Error, no un feed vacío con exit 0 |
| `TestTesterRadioConUnIDDeSesionInvalidoNoGuardaNada` | `radio` con un id de sesión con traversal | Error y nada escrito fuera de `sessions/` |
| `TestTesterSessionIDValidoEnElLimite` | ids de 64 y 65 caracteres, espacios, `..`, `ñ` | El límite de 64 es exacto y los hostiles se rechazan |
| `TestTesterSafeThumbNameEnElLimiteDeLongitud` | ids de 64 y 65 caracteres, `/`, `.`, `ñ` | El límite de 64 es exacto y los hostiles se rechazan |
| `TestTesterDurationToSecondsConMuchasPartesNoRevienta` | duración con 5001 segmentos | 0 (supera el techo), sin desbordar la pila |
| `TestTesterFindRendererConUnaClaveQueNoEsMapaNoRevienta` | la clave buscada es un string, una lista, un número o `null` | Ninguno revienta el recorrido |
| `TestTesterTextOfConRunsQueNoSonMapasNoRevienta` | `runs` con entradas que no son mapas | "" sin reventar |
| `TestTesterWriteJSONEnUnDirectorioInexistenteFalla` | `writeJSON` en un directorio que no existe | Error, no un archivo perdido |
| `TestTesterEnsureDirConUnArchivoEnMedioFalla` | un archivo en el camino de `EnsureDir` | Error, no un directorio mal formado |
| `TestTesterStatusConUnPlayerJSONVacioNoDiceQueEstaReproduciendo` | `player.json` de 0 bytes | Error (el archivo vacío ya se detectaba) |

### Los 12 tests que encontraron un bug (cerrados)

| Test | Qué ataca | Causa |
|---|---|---|
| `TestTesterParseSecondsConUnInfinitoNoDaNegativo` | `parseSeconds("inf")`, `"+Inf"`, `"-inf"`, `"NaN"`, `"1e999"` | `player.go:74-80`: `strconv.ParseFloat` acepta `inf` y `NaN`, y el `int(...)` desborda a `-9223372036854775808`. No hay techo como en `durationToSeconds` (Y12). La duración negativa viaja al panel |
| `TestTesterAsIntConUnFloatEnormeNoSeConvierteEnNegativo` | `asInt(1e30)`, `asInt(1e19)`, `asInt(MaxFloat64)` | `parse_json.go:36-47`: `int(typed)` sobre un `float64` fuera de rango es indefinido en Go y da el entero mínimo |
| `TestTesterUnaPortadaDeAnchoEnormeNoDesaparece` | `bestThumb` con un `width` de 1e30 | Consecuencia del anterior: el width negativo no entra como "chica" (`<= 400`) ni como fallback (`> 400`), así que la fila sale sin imagen |
| `TestTesterDataDirSinHomeNoDevuelveCadenaVacia` | `DataDir("")` sin `HOME` ni `NOCTALIA_STATE_HOME` | `store.go:13-26`: si `os.UserHomeDir()` falla, `DataDir` devuelve `""` y todas las rutas quedan relativas al directorio de trabajo |
| `TestTesterLoadSessionConUnDataDirVacioNoLeeElDirectorioDeTrabajo` | `LoadSession("", "")` con un `current.json` plantado en el CWD | Consecuencia del anterior: la sesión se lee del directorio de trabajo del proceso, no de un directorio de datos |
| `TestTesterStatusConUnPlayerJSONNuloNoDiceQueEstaReproduciendo` | `player.json` con el contenido `null` | `store.go:98-107`: `json.Unmarshal("null", &state)` no falla y deja la struct en cero, así que un estado sin contenido se lee como "parado" con exit 0. El archivo vacío sí es error: la asimetría es el bug |
| `TestTesterThumbsConDosDescargasDelMismoVideoIDNoPierdeLaPortada` | dos descargas del mismo `videoId` al mismo directorio | `thumbs.go:118`: el temporal es fijo (`<id>.jpg.part`), así que las dos descargas se lo disputan y una queda sin portada. `bugs.md` lo tenía como "riesgo teórico"; aquí se reproduce 3 de 3 rondas |
| `TestTesterPlayConUnYTDLPQueFallaTieneQueFallar` | `yt-dlp` que sale con error | `player.go:109-124`: el error de `resolveMetadata` se traga salvo que el contexto se haya vencido; `Play` sigue y devuelve un estado sin error |
| `TestTesterPlaySinYTDLPEnElPATHTieneQueFallar` | `yt-dlp` ausente del PATH | La misma fuga: sin el binario, `Play` no falla |
| `TestTesterElClienteConUnContextoCanceladoNoEsperaElReintento` | contexto ya cancelado | `client.go:116-120`: el error de red se mete en `lastErr` y se llama `waitBeforeRetry` igual: 400 ms de espera para un reintento que no puede pasar |
| `TestTesterUnFlagSinValorSeConvierteEnBandera` | `--data-dir` sin valor | `cli/flags.go:38-44`: un flag con valor que no lo tiene se guarda como bandera, así que `f.value("data-dir","")` devuelve `""` y `DataDir("")` cae al state dir real del usuario |
| `TestTesterNextConPlayYUnReproductorRotoFalla` | `next --play` sin `yt-dlp` ni `mpv` | `cli/radio.go:64-76` más el mismo bug de `Play`: el comando sale con 0 y el panel cree que la pista nueva está sonando |

### Efecto colateral en `coverage_test.go`

`TestElREADMEDeclaraLaCoberturaReal` (Y19) quedó **rojo** mientras estos tests
estaban rojos: mide la cobertura en un subproceso (`go test -cover ./...`), así
que (a) el subproceso fallaba mientras hubo un test rojo y (b) la cobertura real
ya no era la que declaraba el README.

| Paquete | README declaraba | Real con los 12 arreglos | README ahora |
|---|---|---|---|
| `ytmusic` | 87,9 % | 88,1 % | 88,1 % |
| `ytmusic/cli` | 49,0 % | 77,9 % | 77,9 % |

Los dos números del README quedaron actualizados con las cifras medidas DESPUÉS
de los arreglos (la tolerancia del test es de 0,6). La cobertura bajó respecto
de la del tester (89,3 % y 78,6 %) porque los arreglos agregaron ramas nuevas
—la defensa de rango, el error de arranque del reproductor— que ningún test
recorre todavía: son las líneas que quedan sin cubrir.

### Qué quedó sin cubrir

- `runFeed` del CLI (53,6 %): `home`, `charts` y `search` hits la red real
  (innertube), así que del camino feliz sólo se cubre el error.
- `runRadio` del CLI (25,0 %) y `runPlay` (23,5 %): el camino feliz necesita
  innertube o un `mpv` real; con los dobles se cubre sólo el fallo.
- El `yt-dlp` y el `mpv` **reales**: los dobles no reproducen el formato real
  de la metadata ni el handshake del socket.
- El contrato real de innertube (los `params` por país, `RDAMVM`, los shards).

## Cierre del tester adversarial (bloque A)

Los 12 tests que encontraron un bug, con el arreglo y su commit:

| Test | Arreglo | Commit |
|---|---|---|
| `TestTesterParseSecondsConUnInfinitoNoDaNegativo` | `parseSeconds` descarta lo no finito y aplica el techo de `maxDurationSeconds` | `35e1389` |
| `TestTesterAsIntConUnFloatEnormeNoSeConvierteEnNegativo` | `asInt` devuelve 0 para NaN, Inf y lo que no entra en el rango del `int` | `d2e1087` |
| `TestTesterUnaPortadaDeAnchoEnormeNoDesaparece` | Con el anterior, el ancho sale 0 y la portada no se pierde | `d2e1087` |
| `TestTesterDataDirSinHomeNoDevuelveCadenaVacia` | `DataDir` prioriza `NOCTALIA_STATE_HOME` y, sin HOME, cae al temporal del sistema | `fa4fbdc` |
| `TestTesterLoadSessionConUnDataDirVacioNoLeeElDirectorioDeTrabajo` | `LoadSession` falla con un `dataDir` vacío | `7aa561d` |
| `TestTesterStatusConUnPlayerJSONNuloNoDiceQueEstaReproduciendo` | `readJSON` rechaza el contenido vacío o nulo | `2f9ff9d` |
| `TestTesterThumbsConDosDescargasDelMismoVideoIDNoPierdeLaPortada` | `downloadThumb` usa un temporal único por descarga | `d8f3e99` |
| `TestTesterPlayConUnYTDLPQueFallaTieneQueFallar` | `Play` propaga el error de la metadata si el contexto no se venció | `0165acd` |
| `TestTesterPlaySinYTDLPEnElPATHTieneQueFallar` | El mismo hueco, sin binario en el PATH | `0165acd` |
| `TestTesterNextConPlayYUnReproductorRotoFalla` | `Play` falla si el socket no aparece y el proceso ya no está vivo | `0165acd` |
| `TestTesterElClienteConUnContextoCanceladoNoEsperaElReintento` | El cliente devuelve el error del contexto sin esperar el reintento | `d84e3f9` |
| `TestTesterUnFlagSinValorSeConvierteEnBandera` | Un flag sin valor es un error de uso: exit 1 con "falta el valor de --<flag>" | `a8f4251` |

El test propio del arreglo de las banderas (el del tester sólo miraba el
parser) está en `cli/root_test.go`: `TestUnFlagSinValorFallaConExitUno`.



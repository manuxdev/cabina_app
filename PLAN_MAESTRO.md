# GameHUD — Plan maestro

Overlay + control de hardware + launcher para gaming en Mac (Apple Silicon).
Documento único que consolida visión, estado, roadmap y fases.

**Documentación técnica**, con lo comprobado sobre la máquina real:

- [docs/ARQUITECTURA.md](docs/ARQUITECTURA.md) — targets, capas, flujo y decisiones.
- [docs/DECISIONES_UI.md](docs/DECISIONES_UI.md) — por qué la interfaz es como es.
- [docs/METAL_HUD.md](docs/METAL_HUD.md) — de dónde sale el FPS y todas sus trampas.
- [docs/PLATAFORMA.md](docs/PLATAFORMA.md) — detección de juegos: Steam, CrossOver, bottles.
- [docs/CARATULAS.md](docs/CARATULAS.md) — carátulas y metadatos, y el emparejamiento.
- [docs/RENDIMIENTO.md](docs/RENDIMIENTO.md) — coste de CPU de la propia app.

---

## 1. Visión

Convertir GameHUD en la herramienta que hoy le falta al gaming en Mac: un **overlay
de rendimiento** (tipo RivaTuner/MangoHUD), **control real de ventilador** por curva,
y una **biblioteca-lanzador** que detecta y arranca los juegos (nativos, Steam y
CrossOver) — todo integrado, con datos que Apple no expone de forma cómoda.

Público: jugadores de Mac (Apple Silicon), incluidos los que usan CrossOver / Game
Porting Toolkit.

---

## 2. Estado actual (construido)

- **Overlay** flotante, arrastrable, siempre encima (nivel shielding), visible sobre
  juegos en fullscreen no-exclusivo; se muestra/oculta por transparencia para
  re-aparecer al re-entrar a un juego. Personalizable: widgets, orientación, escala,
  opacidad, modo compacto y sparkline de frametime.
- **Métricas reales**: CPU%, GPU% (IOAccelerator), RAM, temp CPU/GPU (SMC), rpm de
  ventilador, vatios (IOReport `PSTR`). Lectura vía cliente SMC propio (buffer de 80
  bytes) + readers portados de Stats. Con historial por serie para las gráficas.
- **Curva de ventilador gráfica** (puntos arrastrables) con **control real** en Apple
  Silicon (desbloqueo `Ftst`/modo directo), vía daemon root `gamehud-fand`.
- **Anti-oscilación**: suavizado EMA + banda muerta + re-aseguro periódico.
- **Auto-mostrar en juegos**: detección por pantalla completa + pico de GPU.
- **Metal HUD de Apple** (FPS): toggle global.
- **FPS real**: `FPSEngine` sobre el stream `metal-HUD:` — frametime por frame,
  media, 1 % low, 0.1 % low, frametime máximo y stutters (> 2× media).
- **Benchmark**: grabación de corridas con corte por duración, descarte del arranque,
  histórico persistido, comparación de dos corridas y exportación CSV.
- **Biblioteca de juegos** (V1): detección de nativos, Steam (incl. volúmenes
  externos) y CrossOver (incl. Steam dentro de bottle), lanzamiento por tipo y
  añadido manual.
- **Perfiles por juego**: curva, overlay, Metal HUD y captura automática al lanzar,
  con alertas propias de memoria y temperatura.
- **Ventana principal** (macOS Tahoe): barra lateral + 7 pantallas (Juegos, Panel,
  Rendimiento, Benchmark, Ventiladores, Perfiles, Overlay y HUD), con tema claro/
  oscuro, 5 acentos y 4 fondos.
- **Barra de menú**: popover SwiftUI con vistazo en vivo, controles rápidos, modo de
  ventilador y Boost; el título cambia a FPS al detectar juego.
- **Empaquetado**: `.app` firma ad-hoc + instalación del daemon como LaunchDaemon
  desde la app (diálogo de admin nativo).

Arquitectura de targets: `GameHUDCore` (librería: SMC, curva, config), `GameHUD`
(GUI), `gamehud-fand` (daemon root).

---

## 3. Hallazgos técnicos clave

- **FPS real capturable**: el Metal HUD vuelca por frame al system log
  (`metal-HUD: primerFrame, fallos, memoriaMB, present, gpu, ...` en ms; una línea
  por segundo). El formato está confirmado por el tech talk 110339 de Apple y es
  exactamente el que parsea `MetalHUDLog`.

  **Cómo se activa de verdad** (investigado el 25-07-2026 en macOS 26.5.2, porque
  nada llegaba):
  - Mostrar el HUD: `defaults write -g MetalForceHudEnabled -bool YES`.
  - Volcar por frame: **`defaults write -g MetalHudLoggingEnabled -bool YES`**.
    El código usaba `MetalForceHudLogging`, que **no existe**; por eso no llegó
    nunca un frame. La clave real se obtuvo capturando la consulta que hace el
    propio runtime: `com.apple.defaults · "found no value for key
    MetalHudLoggingEnabled ... (Domain: <bundle-id>)"`.
  - Claves que consulta el runtime de Metal: `MetalForceHudEnabled`,
    `MetalHudLoggingEnabled`, `MTL_HUD_CONFIG`, `MetalForceCaptureEnabled`,
    `UseMetalTelemetry`, `MetalPerformancePerFrameSignpostsEnabled`.
  - Por entorno: la doc de Apple se contradice consigo misma
    (`MTL_HUD_LOG_ENABLED` en "Customizing the Metal Performance HUD" frente a
    `MTL_HUD_LOGGING_ENABLED` en el tech talk). Se ponen las dos.
  - **Es de proceso**: solo lo reciben los juegos lanzados DESPUÉS de activarlo.
    Por eso GameHUD inyecta el entorno al lanzar desde la biblioteca, y usa
    `launchctl setenv` para los que se lancen por fuera (Steam, Dock).

  **CONFIRMADO FUNCIONANDO** con I Am Fish (CrossOver) el 25-07-2026. El formato
  real NO es el del tech talk; el propio subsistema publica este `formatString`:

      metal-HUD: %zu,%.2f,%.2f%s
      metal-HUD: 10764,2068.16,2891.51<private>

  → nº de frame, memoria del proceso (MB), memoria del dispositivo (MB) y, en el
  `%s`, los tiempos por frame. Subsistema `com.apple.metal.hud`, categoría
  `Logging`, ~2 mensajes por segundo. Filtrar por subsistema, no por CONTAINS.

  **El `%s` lo redacta el logging unificado** (`<private>`). De ahí que haya dos
  niveles de dato:
  - *Siempre*: FPS medio y memoria, por diferencia de nº de frame entre mensajes.
    Verificado contra el juego real: 1932 frames / 19,3 s = **100,0 fps**, estable,
    con 2068 MB de proceso y 2889 MB de GPU.
  - *Solo desredactando el subsistema*: los frametimes por frame, y con ellos
    1 % low, 0.1 % low, frametime máximo y stutters.

  **Ojo con la desredacción**: en macOS 26 `log config --mode` ya **no admite**
  `private_data` (sus modos válidos son `level`, `persist`, `stream`, `signpost-*`
  y `oversize-enabled`; comprobado con `log config --help`). La vía que sigue
  funcionando es un **perfil de configuración** con el payload
  `com.apple.system.logging` y `Enable-Private-Data`, acotado a
  `com.apple.metal.hud`. La app lo genera y lo abre; lo aprueba el usuario en
  Ajustes del Sistema y puede quitarlo cuando quiera.

  Alternativa por explorar si se quiere evitar el root:
  `MetalPerformancePerFrameSignpostsEnabled` (signposts por frame vía `os_signpost`).
- **Memoria unificada (M-series)**: CPU y GPU comparten la misma RAM física; el
  footprint del juego crece por leaks de la capa de traducción (por eso hay que
  reiniciar). Podemos leer el footprint del proceso y **avisar por umbral**.
- **Descubrimiento de juegos**: Steam expone sus librerías (incl. volúmenes externos)
  vía `libraryfolders.vdf` + `appmanifest_*.acf`; los nativos por
  `LSApplicationCategoryType`; CrossOver por sus bottles y accesos directos `.app`.

---

## 4. Roadmap por temas

### Tema 1 — FPS real y benchmark (buque insignia)
Captura del log del Metal HUD → FPS/frametime en nuestro HUD (también CrossOver),
gráfica de frametime, media / **1% low** / 0.1% low / min/max, y **modo captura/
benchmark**: grabar corrida, resumen de sesión, exportar CSV/reporte e imagen, comparar
corridas (estilo CapFrameX).

### Tema 2 — Inteligencia por juego
Perfiles por juego (curva, layout, métricas, auto-Metal-HUD) aplicados solos al
detectar el juego; **monitor de memoria del juego con alerta** por umbral; detección
de throttling + timeline térmico.

### Tema 3 — Ventilador y térmica en profundidad
Log de sesión (temp/GPU/vatios/rpm) con gráfica temporal; alertas de sobrecalentamiento
/ throttling; varios ventiladores / curvas por sensor (Intel); compartir/importar
curvas y layouts como archivos.

### Tema 4 — UX, pulido y atractivo público
HUD personalizable (widgets, disposición, opacidad, tamaño, temas); mini-monitor en
barra de menú; localización ES/EN; onboarding, icono, notificaciones.

### Tema 5 — Integraciones / experimental
Modo overlay para streaming/OBS + display de teclas; tracker de batería/consumo en
MacBook; integración con el Game Overlay de macOS 26 y MetalFX; tarjeta de resultados
de benchmark para compartir.

---

## 5. Biblioteca de juegos (launcher)

GameHUD como launcher + monitor. No se empaquetan binarios; se **indexan rutas** y se
lanzan.

### Detección por fuente

| Fuente | Cómo | Badge |
|---|---|---|
| Nativo Mac | `/Applications`, `~/Applications`; `LSApplicationCategoryType` = games | Mac |
| Steam (Mac) | `libraryfolders.vdf` + `appmanifest_*.acf` (incl. volúmenes externos) | Steam·Mac |
| CrossOver | bottles `~/Library/Application Support/CrossOver/Bottles/*` + accesos `/Applications/CrossOver/*.app` | CrossOver |
| Steam en CrossOver | `steamapps` dentro del `drive_c` del bottle | Steam·CrossOver |
| Manual | el usuario añade cualquier `.app`/`.exe`/binario (emuladores, no detectados) | según elija |

### Setup real de referencia (del usuario)
Nativos: `TotallyAccurateBattleSimulator.app`, `Astris.app`. Emulador (manual):
`Ryujinx Canary.app`. CrossOver: `IAmFish.app`, `steam cross.app`. Steam externo:
`Metro Exodus` (Steam-Mac, `/Volumes/Mac/Games/SteamLibrary`) y `Devil May Cry 5`
(Steam-CrossOver, `/Volumes/Mac/Games/Steam`).

### Metadatos / carátula
Steam (por appid) → `appdetails` sin key. Resto → RAWG (key gratis) por nombre, con
**confirmación/edición manual** (el match de `.exe` es difuso). Caché local. Arte
opcional de mayor calidad: SteamGridDB.

### Lanzamiento por tipo — dificultad
Nativo (.app) y Steam-Mac (`steam://run/appid`): directo. CrossOver (accesos `.app`):
abrir el acceso. **Steam-en-CrossOver** (juego concreto): caso difícil — enrutar
`steam://run/appid` al Steam del bottle vía CrossOver; fallback: abrir ese Steam.

### Fases
- V1: descubrir + clasificar + lanzar + agregar manual (offline, icono real de la app).
- V2: carátulas/metadatos (Steam + RAWG) + caché + edición de coincidencias.
- V3: integración (perfil por juego, auto-Metal-HUD, saltar a benchmark al lanzar).

---

## 6. Barra de menú (popover)

Cambiar el `NSMenu` plano por un **`NSPopover` con SwiftUI**: la barra muestra una
métrica en vivo (configurable; **cambia a FPS al detectar juego**), y al clic se abre
un mini-panel:

- **Vistazo**: CPU, GPU, temp CPU/GPU, RAM, ventilador (actual→objetivo), vatios, FPS,
  con sparkline de temp/GPU del último minuto.
- **Controles rápidos**: mostrar/ocultar HUD; control de ventilador on/off; **selector
  de modo** (Auto / Curva / Silencioso / Turbo); botón **Boost** (ventilador al máximo
  unos minutos con retorno automático); Metal HUD on/off; capturar/benchmark FPS;
  auto-mostrar en juegos.
- **Estado y salud**: juego detectado, aviso de throttling, memoria del juego alta,
  estado del servicio del daemon.
- **Sesión**: pico de temp, rpm máx, FPS medio, botón reiniciar sesión.
- **Alertas**: lista de avisos activos.
- **Navegación**: Editar curva, Biblioteca de juegos, Ajustes; Acerca de / Salir.

Prioridad: vistazo en vivo + controles rápidos + modo de ventilador/Boost primero.

---

## 7. Fuera de alcance (honestidad técnica)

- **Cap de FPS externo, overclock y undervolt**: no posibles en Apple Silicon
  (hardware bloqueado).
- **Overlay sobre pantalla completa exclusiva**: macOS no lo permite a apps externas;
  requiere que el juego esté en ventana sin bordes. Para FPS ahí, el Metal HUD de Apple.
- **Liberar memoria de otro proceso**: no se puede; solo monitorear y avisar. Reiniciar
  el juego es la única vía real ante leaks de la traducción.
- **Control de fans en Apple Silicon**: funciona con el truco `Ftst`; algún modelo
  podría no cederlo (fallback: queda en automático).
- **Sandbox/App Store**: la detección de juegos y el SMC requieren NO-sandbox
  (distribución directa).

---

## 8. Plan por fases (estado)

1. **Fase A — Diferenciador**: ✅ **cerrada**. FPS y memoria reales verificados
   contra un juego (ver §3); benchmark con grabación, comparación y CSV. Las cifras
   que exigen tiempo por frame (1 % low, 0.1 % low, stutters, frametime máximo)
   **no se pueden medir** porque macOS las redacta: se descartó pedir al usuario un
   perfil de configuración y en su lugar se miden media, mínimo, máximo y caídas.
   El camino por frame sigue implementado por si algún día llegan sin redactar.
2. **Fase B — Barra de menú (popover)**: ✅ vistazo en vivo, controles rápidos,
   modo de ventilador y atajos. El título va en columnas de dos líneas.
3. **Fase C — Biblioteca de juegos**: **V1 ✅** (discovery + launcher + manual +
   detección de qué está corriendo). Verificado contra el setup real: nativos,
   Steam en volumen externo y Steam-en-bottle (DMC5, It Takes Two).
   **V2 ✅**: carátulas y metadatos desde Steam **sin claves de API**, caché en
   disco y confirmación manual de coincidencias dudosas. Verificado contra la
   biblioteca real: 4 de 8 con carátula automática, 3 sin resultados (emulador,
   utilidad, indie) y 1 correctamente marcado «por confirmar» en vez de aplicar
   una coincidencia falsa. RAWG queda descartado: Steam cubre el caso sin clave.
4. **Fase D — Inteligencia por juego**: ✅ **cerrada**. Perfiles por juego aplicados
   al detectar el proceso, monitor de memoria con umbral, detección de throttling,
   timeline térmica y contabilización automática de sesiones, horas y throttling.
5. **Fase E — Público**: HUD personalizable + temas/acentos/fondos ✅.
   **Pendiente**: icono propio (hoy no hay `CFBundleIconFile`), localización ES/EN
   (todo está en español fijo) y onboarding.
6. **Fase F — Experimental**: ⬜ pendiente (streaming/OBS, MetalFX, batería,
   tarjeta de resultados como imagen — hoy se exporta CSV y resumen de texto).

### Hallazgos de campo (Fase C)

- CrossOver permite **reubicar la carpeta de bottles**; la ruta real está en
  `BottleDir` de `com.codeweavers.CrossOver`, no en la ruta por defecto.
- El Steam de un bottle puede vivir en una **unidad mapeada** (`dosdevices/g:` →
  `/Volumes/…`) en vez de dentro del `drive_c`. Hay que recorrer los `dosdevices`.
- El bottle del acceso directo `.app` está en `CXHelperAppBottleName`.
- Algunos emuladores (Ryujinx) **sí** declaran `LSApplicationCategoryType` de juegos,
  al contrario de lo que suponía el plan.

---

## 9. Riesgos y mitigaciones

- **Fiabilidad del log del Metal HUD**: se materializó, y a lo grande. La clave de
  activación estaba mal, el formato no era el documentado y los datos por frame
  vienen redactados. Mitigación ya en el código: diagnóstico integrado
  («Diagnosticar fuente») y la interfaz distingue *no disponible* de *cero*.
- **Match de nombres CrossOver**: siempre imperfecto → confirmación manual + caché.
- **Lanzar Steam-en-CrossOver**: si el enrutado por CLI falla, fallback a abrir el
  Steam del bottle. Implementado y avisado en la ficha del juego.
- **No poder compilar/firmar en CI ajeno**: el build y las pruebas corren en el Mac del
  usuario; iterar con sondas y diagnósticos.
- **Cambios de macOS** (Game Overlay, Metal HUD, SMC en nuevos chips): aislar en
  módulos y verificar por versión.

---

## 10. Lecciones aprendidas

Estas nos costaron sesiones enteras. Merecen estar en el plan, no solo en el código.

1. **Validar la fuente de datos antes de construir encima.** El análisis de FPS
   (lows, stutters, benchmark) se construyó entero sobre una activación que no
   funcionaba. El propio plan avisaba de «validar con sonda antes de cablear UI»
   y se saltó ese paso.
2. **La documentación de Apple no basta.** Sobre el Metal HUD, dos páginas suyas
   se contradicen en el nombre de una variable, y el formato del mensaje que
   describe su tech talk no es el que emite el sistema.
3. **Preguntarle al sistema es más fiable que leer.** La clave correcta salió de
   capturar las consultas fallidas del propio runtime en el log
   (`found no value for key …`), no de la documentación.
4. **Comprobar la sintaxis antes de pedir una contraseña.** `log config --mode
   private_data:on` ya no existe en macOS 26; ejecutarlo habría gastado un diálogo
   de administrador para nada.
5. **No validar subsistemas con apps de juguete.** Una app Metal mínima nunca
   enganchó el HUD; un juego real funcionó a la primera.
6. **Verificar que el juego está de verdad renderizando.** Una tanda entera de
   pruebas dio cero porque el juego se había caído y solo quedaba
   `UnityCrashHandler64.exe`.
7. **Una herramienta de medición que consume CPU falsea lo que mide.** Ver
   [docs/RENDIMIENTO.md](docs/RENDIMIENTO.md).
8. **Un componente instalado se queda viejo en silencio.** El daemon de junio
   ignoraba los modos de ventilador sin decir nada: parecía un bug de la curva y
   era una copia anticuada. Todo lo que se instale aparte necesita versión y aviso.
9. **Comprobar la sintaxis antes de pedir una contraseña.** `log config --mode
   private_data:on` ya no existe en macOS 26; se habría gastado un diálogo de
   administrador para nada.
10. **Cuidado con lo que la interfaz no puede hacer pero deja tocar.** Sliders que
    no se movían, puntos de curva arrastrables que no se aplicaban, un selector de
    FPS que parecía inerte porque el título no cambiaba: todos parecían fallos
    graves y eran detalles de presentación. Ver
    [docs/DECISIONES_UI.md](docs/DECISIONES_UI.md).

# Arquitectura

Cómo está montado GameHUD: los tres targets, las capas dentro de la app y por
dónde circulan los datos.

---

## 1. Targets

```
GameHUDCore ──► librería compartida (sin AppKit)
     ▲   ▲       SMC, curva de ventilador, config en disco
     │   │
  GameHUD  gamehud-fand
   (GUI)    (daemon root)
```

| Target | Qué es | Por qué separado |
|---|---|---|
| **GameHUDCore** | SMC, `FanCurve`, `FanConfig`, `ControlState`, `ControlParams` | Lo comparten la GUI y el daemon; sin dependencias de interfaz |
| **GameHUD** | La app (overlay, ventana, barra de menú). Se distribuye como **Cabina.app** | Corre como el usuario |
| **gamehud-fand** | Aplica la curva escribiendo en el SMC | Escribir en el SMC exige root |

**Se comunican por archivos**, no por IPC: la GUI escribe y el daemon lee en
`~/Library/Application Support/GameHUD/`. Es lo más simple que funciona y
sobrevive a que cualquiera de los dos se reinicie.

| Archivo | Contenido |
|---|---|
| `fan_curve.json` | Curva del usuario (puntos temp → rpm) |
| `control_enabled` | Interruptor maestro (existe = activo) |
| `control_mode.json` | Modo: `curve` / `quiet` / `turbo` / `boost` |
| `control_params.json` | Anti-oscilación (suavizado, banda muerta) |
| `library.json` | Biblioteca de juegos indexada |
| `profiles.json` | Perfiles por juego |
| `benchmarks/*.json` | Corridas guardadas |

---

## 2. Capas de la app

```
                    ┌──────────────┐
                    │   AppModel   │  estado compartido
                    └──────┬───────┘
        ┌──────────────────┼──────────────────┐
        ▼                  ▼                  ▼
  MetricsEngine       FPSEngine          GameLibrary
   (SMC, GPU,       (metal-HUD log)    (escaneo, lanzar)
    RAM, vatios)          │                  │
        │                 │                  ▼
        │                 │            ProfileStore
        ▼                 ▼                  │
   ┌─────────────────────────────────────────┴────┐
   │  RootView · OverlayView · MenuBarView        │
   └──────────────────────────────────────────────┘
```

`AppModel` es el único sitio que conoce todas las piezas a la vez. Reemite los
`objectWillChange` de los sub-modelos para que SwiftUI observe un solo objeto.

### Motores

| Archivo | Responsabilidad |
|---|---|
| `MetricsEngine.swift` | Sondeo periódico del SMC/GPU/RAM. Publica series históricas (240 muestras) para las gráficas, picos de sesión y detección de throttling |
| `FPSEngine.swift` | Convierte el chorro del Metal HUD en cifras. Ventana móvil, estadísticas y grabación de corridas |
| `MetalHUDLog.swift` | Lee y parsea `log stream`. Ver [METAL_HUD.md](METAL_HUD.md) |
| `GameLibrary.swift` | Índice persistente + lanzamiento por tipo |
| `GameScanner.swift` | Descubrimiento en disco. Ver [PLATAFORMA.md](PLATAFORMA.md) |
| `RunningGames.swift` | Qué juegos corren ahora mismo |
| `ProfileStore.swift` | Perfiles por juego |
| `BenchStore.swift` | Corridas guardadas y exportación CSV |

### Interfaz

Todo SwiftUI, con un sistema de diseño propio portado del mockup
`GameHUD con estilo macOS Tahoe/GameHUD.dc.html`.

| Archivo | Contenido |
|---|---|
| `UI/Theme.swift` | Tokens: paleta (oklch convertido a sRGB), radios, tipografías |
| `UI/Components.swift` | `Card`, `Pill`, `GHSwitch`, `GHSegmented`, `GHButton`, `IconButton`, `Sparkline`, `NoticeBox`, `ScaleToFit` |
| `UI/RootView.swift` | Barra lateral + barra de herramientas + conmutador de pantallas |
| `UI/*Screen.swift` | Las siete pantallas |
| `OverlayView.swift` | El HUD en juego |
| `MenuBarView.swift` | Popover de la barra de menú |

Las vistas leen `Theme` del entorno; cambiar tema o acento repinta todo sin tocar
las pantallas.

---

## 3. Flujo: de un juego a una cifra en pantalla

```
Usuario pulsa Jugar
   └─► GameLibrary.launch()
         ├─ inyecta MTL_HUD_* en el entorno del proceso
         └─ lanza según tipo (.app / steam:// / CLI de CrossOver)

RunningGamesWatcher detecta el proceso (cada 6 s + notificaciones)
   └─► AppModel.applyProfile()
         ├─ modo de ventilador  ─► FanConfig ─► daemon ─► SMC
         ├─ overlay y Metal HUD
         └─ captura automática (reintenta hasta 2 min)

FPSEngine.start()
   └─► MetalHUDLog ─► log stream ─► parseo ─► ingest()
         ├─ FPS por diferencia de nº de frame   (siempre)
         └─ frametimes por frame                (si no van redactados)
               └─► FrameStats ─► Panel / Rendimiento / Benchmark

Al cerrarse el juego
   └─► tiempo jugado + sesión anotada en el perfil
```

---

## 4. Decisiones y por qué

**Archivos en vez de IPC entre GUI y daemon.** Un `XPCService` obligaría a
gestionar reconexiones y firma; un JSON en disco lo lee el daemon en su ciclo de
~2 s y ya. Coste: hasta 2 s de latencia al cambiar la curva, irrelevante para algo
térmico.

**`AppModel` reemite los cambios de todos los sub-modelos.** Simplifica las vistas
a costa de repintar de más. Se mitigó limitando la frecuencia de las
actualizaciones caras (ver [RENDIMIENTO.md](RENDIMIENTO.md)).

**Sistema de diseño propio en vez de controles del sistema.** El mockup pide un
aspecto concreto (superficies translúcidas apiladas, bordes de medio píxel, cifras
monoespaciadas) que los controles nativos no dan. Coste: mantener `Components.swift`.

**Iconos dibujados a mano en la navegación.** Los SF Symbols cambian entre
versiones de macOS; los de la barra lateral son `Path`. En barras de herramientas
sí se usan SF Symbols, donde un cambio de estilo no rompe nada.

**El escalado del overlay multiplica tamaños reales, no `scaleEffect`.**
`scaleEffect` escala el dibujo pero no el layout, así que al 150 % el contenido se
salía de la ventana del panel. Multiplicando fuentes y márgenes el layout crece de
verdad.

**El panel del overlay usa `contentViewController`, no `contentView`.** Con
`contentView` la ventana se queda en su tamaño inicial y recorta el HUD; solo
asignando un `NSHostingController` a `contentViewController` AppKit redimensiona la
ventana según lo que pide SwiftUI. Y el `styleMask` hay que darlo **al construir**
la ventana: cambiarlo después a `.borderless` invalida ese dimensionado
automático y el HUD sale apretado. Verificado midiendo la ventana: al 70 % da
403×31 y al 150 % da 857×66 — ratio 2,13 frente al 2,14 teórico.

**El overlay se muestra según el proceso del juego, no por heurísticos.** La
biblioteca conoce los ejecutables, así que sabe con exactitud cuándo empieza y
acaba una partida. El viejo criterio de «pantalla completa + GPU alta» se degradó a
respaldo para juegos no indexados: se equivoca con cualquier app a pantalla
completa que use la GPU, así que informa pero no manda.

**La ventana principal usa `hosting.sizingOptions = []`.** El `NSHostingView`
publica el tamaño ideal de SwiftUI como restricción de autolayout y, anclado a los
cuatro lados, **agrandaba la ventana** al entrar en pantallas con mucho contenido.
Medido: la misma ventana pasaba de 1060×973 a 1222×993 según la pestaña. Con la
opción vacía manda la ventana y cada pantalla se ocupa de caber; por eso **las
siete pantallas tienen `ScrollView`**.

**El daemon lleva versión (`DaemonVersion`).** Se instala como LaunchDaemon y se
queda ahí: cuando la app aprendió funciones nuevas, la copia instalada seguía
siendo la vieja y las ignoraba **en silencio**. Pasó de verdad — los modos
Silencio/Máximo/Boost no hicieron nada durante semanas con un daemon de junio.
El binario responde a `--version` (antes del control de root, para poder
preguntárselo sin privilegios) y la app ofrece actualizarlo. **Sube la versión
cuando el daemon empiece a leer algo nuevo del directorio compartido.**

**Los slider que escriben en un almacén guardan al soltar, no en cada paso.**
`AppModel` reemite los cambios de sus sub-modelos, así que escribir en cada paso
reconstruía el árbol entero y **cortaba el gesto de arrastre**: el slider parecía
roto. Ver los umbrales de alerta en `ProfilesScreen`.

**IDs de juego con FNV-1a sobre la ruta.** `String.hashValue` de Swift lleva
semilla por proceso: usarlo habría cambiado los IDs en cada arranque y duplicado
la biblioteca entera.

---

## 5. Compilar y empaquetar

```bash
swift build                  # depuración
bash packaging/build.sh      # release + Cabina.app firmada ad-hoc
```

`build.sh` mete `gamehud-fand` dentro de `Contents/Resources/`, para que la app
pueda instalarlo como LaunchDaemon desde la propia interfaz.

El control de ventilador necesita el daemon instalado: se hace desde
**Ventiladores › Instalar…**, que pide contraseña de administrador una vez
(`osascript … with administrator privileges`, ver `DaemonInstaller.swift`).

---

## 6. Fuera de alcance (comprobado, no supuesto)

- **Cap de FPS, overclock y undervolt**: imposibles en Apple Silicon.
- **Overlay sobre pantalla completa exclusiva**: macOS no lo permite a apps
  externas. Para FPS ahí está el HUD de Apple.
- **Liberar memoria de otro proceso**: no se puede; solo monitorizar y avisar.
- **Sandbox / App Store**: el SMC y el escaneo de juegos lo impiden.

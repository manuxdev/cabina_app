# El Metal Performance HUD como fuente de FPS

Todo lo averiguado sobre cómo leer FPS y frametime de un juego ajeno en macOS sin
inyectarle código. Es el corazón del proyecto y también donde más veces nos hemos
equivocado, así que aquí queda cada dato con su evidencia y cómo reproducirlo.

**Entorno de las pruebas**: macOS 26.5.2 (build 25F84), Apple Silicon, julio 2026.
Juego de referencia: *I Am Fish* bajo CrossOver.

---

## 1. Resumen ejecutivo

El Metal HUD de Apple publica estadísticas en el system log. Leyéndolas se obtiene,
**sin inyección y también bajo CrossOver/GPTK**:

| Dato | ¿Disponible? |
|---|---|
| FPS medio real | ✅ siempre |
| Frametime medio | ✅ siempre |
| Memoria del proceso | ✅ siempre |
| Memoria de GPU | ✅ siempre |
| Nº de frame | ✅ siempre |
| Frametime por frame | ⚠️ redactado por defecto |
| 1 % low, 0.1 % low, stutters, frametime máx | ⚠️ dependen del anterior |

Lo redactado se desbloquea con un perfil de configuración (§6).

---

## 2. Activación: qué funciona y qué no

Hay **dos cosas distintas** y confundirlas nos costó varias sesiones:

1. **Mostrar el HUD en pantalla** → clave de `defaults`.
2. **Volcar las estadísticas al log** → otra clave de `defaults` distinta.

```bash
# 1. HUD visible dentro del juego
defaults write -g MetalForceHudEnabled -bool YES

# 2. Volcado al system log   ← la que faltaba
defaults write -g MetalHudLoggingEnabled -bool YES
```

### ⚠️ El error que teníamos

El código escribía **`MetalForceHudLogging`**. **Esa clave no existe.** No la lee
nadie, así que el volcado nunca se activó y las pantallas de Rendimiento y
Benchmark estuvieron vacías desde el primer día.

### Cómo se encontró el nombre correcto

No está en la documentación de Apple (que además se contradice, §3). Se obtuvo
haciendo que el propio sistema lo dijera: el runtime de Metal registra sus
consultas fallidas a `defaults`. Con una app Metal cualquiera arrancando:

```bash
log stream --style ndjson --level debug --process <NombreDeLaApp>
```

y sale, literalmente:

```
com.apple.defaults · found no value for key MetalHudLoggingEnabled
in CFPrefsSearchListSource<0x102e98ee0> (Domain: test.mini.metal, ...)
```

**Esta técnica es reutilizable**: para descubrir qué claves consulta cualquier
framework de Apple, arráncalo y filtra el log por su proceso buscando
`found no value for key`.

### Claves que consulta el runtime de Metal

Lista completa capturada con el método de arriba:

| Clave | Para qué |
|---|---|
| `MetalForceHudEnabled` | Muestra el HUD |
| `MetalHudLoggingEnabled` | **Vuelca al system log** |
| `MetalPerformancePerFrameSignpostsEnabled` | Signposts por frame (sin explorar, §8) |
| `MTL_HUD_CONFIG` | Configuración del HUD |
| `MetalForceCaptureEnabled` | Captura de frames (depuración) |
| `UseMetalTelemetry` | Telemetría |

---

## 3. Variables de entorno

Existen además variables de entorno, y aquí **la documentación de Apple se
contradice consigo misma**:

- «Customizing the Metal Performance HUD» dice **`MTL_HUD_LOG_ENABLED`**.
- El tech talk 110339 dice **`MTL_HUD_LOGGING_ENABLED`**.

No hemos podido determinar cuál es la buena, así que la app **pone las dos**. Es
gratis y evita apostar.

### Catálogo completo (de la documentación de Apple)

| Variable | Efecto |
|---|---|
| `MTL_HUD_ENABLED=1` | Muestra el HUD |
| `MTL_HUD_LOGGING_ENABLED=1` / `MTL_HUD_LOG_ENABLED=1` | Volcado por frame |
| `MTL_HUD_ELEMENTS` | Métricas visibles, separadas por comas |
| `MTL_HUD_OPACITY` | Opacidad `[0.0, 1.0]` |
| `MTL_HUD_SCALE` | Tamaño como fracción del ancho (por defecto `0.2`) |
| `MTL_HUD_ALIGNMENT` | `topleft`…`bottomright` |
| `MTL_HUD_POSITION_X/Y` | Posición absoluta; anula `ALIGNMENT` |
| `MTL_HUD_CONFIG_FILE` | Archivo de configuración |
| `MTL_HUD_REPORT_URL` | Ruta donde escribir informes de rendimiento |
| `MTL_HUD_LOG_SHADER_ENABLED=1` | Log de compilación de shaders |
| `MTL_HUD_INSIGHTS_ENABLED=1` | Perspectivas de rendimiento |
| `MTL_HUD_SHOW_METRICS_RANGE=1` | Rango de los últimos 1200 frames |
| `MTL_HUD_DISABLE_MENU_BAR=1` | Oculta el ítem de menú del HUD |

Valores de `MTL_HUD_ELEMENTS`: `device`, `rosetta`, `layersize`, `layerscale`,
`memory`, `fps`, `frameinterval`, `gputime`, `thermal`, `frameintervalgraph`,
`presentdelay`, `frameintervalhistogram`, `metalcpu`, `gputimeline`, `shaders`,
`framenumber`, `disk`, `fpsgraph`, `toplabeledcommandbuffers`,
`toplabeledencoders`.

### Las variables son POR PROCESO

Esto tiene consecuencias de diseño importantes: **solo las reciben los juegos que
arrancan después** de ponerlas, y hay que metérselas en su entorno.

- Juegos lanzados desde GameHUD → `NSWorkspace.OpenConfiguration.environment`
  (o el `environment` del `Process` para la CLI de CrossOver).
- Juegos lanzados por fuera (Steam, Dock) → `launchctl asuser <uid> launchctl setenv`.

Verificado que `open --env VAR=valor` sí las propaga:

```bash
open --env MTL_HUD_ENABLED=1 --env GHTEST=marca ./Mini.app
ps eww -p $(pgrep -n Mini) | tr ' ' '\n' | grep -E "MTL_|GHTEST"
# MTL_HUD_ENABLED=1
# GHTEST=marca
```

### ⚠️ CrossOver sanea el entorno

Comprobado sobre el proceso vivo de *I Am Fish*:

| Proceso | ¿tiene `MTL_HUD_*`? |
|---|---|
| `IAmFish.app/Contents/MacOS/Menu Helper` (el acceso directo) | **sí** |
| `winewrapper.exe` | **no** |

CrossOver hereda las variables en su lanzador pero arranca wine con un entorno
limpio. **Para juegos bajo CrossOver, la vía del entorno no sirve**; hay que
usar la clave de `defaults`, que es global y sí les llega.

Curiosamente el proceso que renderiza acaba siendo `Menu Helper` (llegó al 90 %
de CPU durante el juego), y ese sí tiene las variables.

---

## 4. El formato real del mensaje

**No es el que dice el tech talk.** El propio subsistema publica su `formatString`,
y es la fuente de verdad:

```
formatString : 'metal-HUD: %zu,%.2f,%.2f%s'
eventMessage : 'metal-HUD: 10764,2068.16,2891.51<private>'
subsystem    : com.apple.metal.hud
category     : Logging
```

| Campo | Tipo | Significado |
|---|---|---|
| 1 | `%zu` | Número de frame (creciente) |
| 2 | `%.2f` | Memoria del proceso, en **MB** |
| 3 | `%.2f` | Memoria del dispositivo (GPU), en **MB** |
| 4 | `%s` | Tiempos por frame — **redactado** |

El tech talk describía `frame, fallos, memoria, [present, gpu]…`, que es distinto.
Un parser escrito contra esa descripción lee mal los campos aunque los datos
lleguen.

**Cadencia**: ~2 mensajes por segundo (unos 0,45 s entre ellos), no uno por segundo.

### Cómo capturarlo

Filtrar **por subsistema**, mucho más barato que un `CONTAINS` sobre todo el log:

```bash
log stream --style ndjson --level debug \
    --predicate 'subsystem == "com.apple.metal.hud"'
```

`--level debug` es imprescindible: sin él no aparecen.

---

## 5. FPS sin los datos por frame

Como el campo `%s` viene redactado pero el **número de frame** no, el FPS real se
calcula por diferencias entre mensajes consecutivos:

```
fps = (frame₂ − frame₁) / (t₂ − t₁)
```

Verificado contra *I Am Fish*:

```
  20 frames en 0.200s ->  100.1 fps | proceso 2068 MB | GPU 2892 MB
  45 frames en 0.450s ->  100.0 fps | proceso 2068 MB | GPU 2889 MB
  44 frames en 0.440s ->  100.0 fps | proceso 2068 MB | GPU 2889 MB
GLOBAL: 1932 frames / 19.3 s = 100.0 fps
```

Es un dato **exacto**, no una estimación: son frames reales contra tiempo real.
Lo único que no se puede derivar de aquí son las cifras que necesitan la
distribución de frames individuales (lows, stutters, frametime máximo).

---

## 6. Desredactar los tiempos por frame

### ❌ `log config` ya no vale

En macOS 26 `log config --mode` **no admite** `private_data`. Sus modos válidos,
según `log config --help`:

```
level, persist, stream, signpost-persisted, signpost-enabled,
signpost-backtrace-enabled, oversize-enabled
```

Cualquier guía que diga `sudo log config --mode private_data:on` está obsoleta.

### ⚖️ Decisión de producto: no desredactamos

Se implementó y se descartó. La única vía viable es un perfil de configuración, y
pedirle a alguien que apruebe un perfil en Ajustes del Sistema para ver cuatro
cifras es demasiada fricción para una app de usuario; además da mala sensación.

**En su lugar se miden cifras honestas con lo que sí llega** (~2 lecturas/s):
media, mínimo, máximo y **caídas** (porcentaje de lecturas por debajo del 80 % de
la media). No es un 1 % low —eso exige frame a frame— y por eso no se llama así.

El camino por frame **sigue implementado**: si algún día los datos llegan sin
redactar, `FrameStats.hasPerFrameDetail` lo detecta y la interfaz cambia sola a
1 % low, 0.1 % low, frametime máximo y stutters.

Para referencia, el perfil que haría falta lleva el payload
`com.apple.system.logging`, acotado al subsistema del HUD:

```xml
<key>PayloadType</key><string>com.apple.system.logging</string>
<key>Subsystems</key>
<dict>
    <key>com.apple.metal.hud</key>
    <dict>
        <key>DEFAULT-OPTIONS</key>
        <dict>
            <key>Enable-Private-Data</key><true/>
        </dict>
    </dict>
</dict>
```

Lo genera `PrivateLogAccess.swift` y lo abre; macOS pide la aprobación del usuario
en Ajustes del Sistema. Es reversible desde ahí mismo.

**No hace falta reiniciar el juego**: la redacción se decide al emitir cada
mensaje, así que los siguientes ya llegan completos. La app solo reengancha el
lector (`FPSEngine.reassessRedaction()`).

**Pendiente de confirmar**: que macOS 26 siga honrando este payload. El plist está
validado con `plutil`, pero instalarlo exige aprobación del usuario y no se ha
podido verificar de punta a punta.

---

## 7. Anomalía sin resolver

Una app Metal mínima propia (MTKView presentando drawables a 60 fps) **nunca
consiguió que el HUD se enganchara**, ni siquiera con todo bien puesto:

- Binario suelto y empaquetado como `.app`.
- Firmada ad-hoc, con `LSApplicationCategoryType = public.app-category.games`.
- Lanzada directamente y vía LaunchServices con `open --env`.
- Con `MTL_HUD_ENABLED`, ambas variantes de la de logging y las claves de defaults.
- Probado también `CAMetalLayer.developerHUDProperties = ["mode": "default",
  "logging": "default"]`, que es la API oficial.

Cero mensajes en 25 s. En cambio con un juego real funciona a la primera.

Hipótesis sin comprobar: el HUD podría exigir presentación a pantalla completa,
cierto volumen de trabajo de GPU, o Game Mode activo. **Consecuencia práctica: no
sirve validar este subsistema con apps de juguete; hay que usar un juego real.**

`MTL_HUD_REPORT_URL` tampoco generó nunca el archivo de informe en esas pruebas,
probablemente por lo mismo.

---

## 8. Vía alternativa sin explorar

`MetalPerformancePerFrameSignpostsEnabled` aparece entre las claves que consulta
el runtime, y `log config --mode` **sí** admite `signpost-enabled:on` para un
subsistema. Sería una fuente estructurada vía `os_signpost`, con estos posibles
puntos a favor:

- No haría falta perfil de configuración (los signposts no se redactan igual).
- Datos estructurados en vez de parsear texto.

Merece una sesión si el perfil de configuración no funciona.

---

## 9. Diagnóstico incluido en la app

`HUDDiagnostics.swift` + el botón **«Diagnosticar fuente»** en Rendimiento escuchan
20 s y muestran en crudo lo que emita el sistema. Existe precisamente porque la
documentación no es fiable y el formato solo se confirma con un juego delante.

## 10. Checklist para depurar «no llegan datos»

1. **¿El juego está renderizando de verdad?** Si el proceso está al 0 % de CPU o
   solo queda `UnityCrashHandler64.exe`, se cayó. Fue la causa de una tanda entera
   de pruebas fallidas.
2. `defaults read -g | grep -i hud` → deben estar `MetalForceHudEnabled` y
   `MetalHudLoggingEnabled`.
3. ¿El juego arrancó **después** de activarlo? Si no, reinícialo.
4. `log stream --level debug --predicate 'subsystem == "com.apple.metal.hud"'`
   a mano. Si aquí no sale nada, el problema no es de la app.
5. Si sale con `<private>`, falta el perfil de configuración (§6).

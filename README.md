# Cabina

> El proyecto y los identificadores internos siguen diciendo `GameHUD`
> (módulo de Swift, bundle id, carpeta de datos, servicio de ventilador).
> Es deliberado: cambiarlos borraría los ajustes y obligaría a reinstalar el
> servicio. **Cabina** es el nombre de cara al usuario.

Overlay de rendimiento, control de ventilador y biblioteca de juegos para Mac con
Apple Silicon. Lo que le falta al gaming en macOS, incluido lo que se juega bajo
CrossOver / Game Porting Toolkit.

---

## Qué hace

**Monitor en juego.** Overlay flotante, arrastrable y siempre encima, con FPS,
frametime, GPU, CPU, temperatura, consumo, ventilador y memoria del juego.
Personalizable: widgets, orientación, escala, opacidad y modo compacto.

**FPS real, también bajo CrossOver.** Lee las estadísticas que el Metal HUD de
Apple publica en el system log, sin inyectar código en el juego. Ver
[docs/METAL_HUD.md](docs/METAL_HUD.md).

**Benchmark.** Graba corridas con corte por duración y descarte del arranque,
guarda el histórico, compara dos corridas en la misma escala y exporta CSV.

**Control de ventilador de verdad.** Curva por puntos arrastrables aplicada por un
daemon root que escribe en el SMC, con anti-oscilación. Modos Auto / Silencio /
Mi curva / Máximo, y curvas propias guardadas con nombre.

**Biblioteca de juegos.** Detecta juegos nativos, de Steam (incluidos volúmenes
externos) y de CrossOver (incluido Steam dentro de un bottle), y los lanza. Sabe
cuáles están corriendo ahora mismo. Baja **carátulas y fichas de Steam** sola, sin
necesitar ninguna clave de API.

**Perfiles por juego.** Curva, overlay, Metal HUD y captura automática al detectar
el juego, con alertas propias de memoria y temperatura.

**Barra de menú.** Métricas en vivo en el título y un popover con vistazo,
controles rápidos y modo de ventilador.

---

## Requisitos

- macOS 13 o superior (probado a fondo en macOS 26.5.2, Apple Silicon).
- Toolchain de Swift (`xcode-select --install` o Xcode).
- **Sin sandbox**: leer el SMC y escanear juegos lo impiden. Distribución directa,
  no App Store.
- El hotkey global puede pedir permiso de *Accesibilidad* la primera vez.

---

## Compilar

```bash
swift build                  # depuración
swift run                    # ejecutar sin empaquetar

bash packaging/build.sh      # release + Cabina.app firmada ad-hoc
open Cabina.app
```

Para «Abrir al iniciar sesión», muévela a `/Applications`.

---

## Puesta en marcha

### Control de ventilador

Necesita un servicio root que escriba en el SMC. Se instala desde
**Ventiladores › Instalar…**; pide contraseña de administrador una vez. El binario
viaja dentro del `.app`. Al desinstalarlo, el ventilador vuelve al control
automático de macOS.

### Captura de FPS

1. Activa la captura en **Rendimiento** (o marca «Iniciar captura al lanzar» en el
   perfil del juego).
2. **Lanza el juego desde la pestaña Juegos.** El volcado del Metal HUD se activa
   por variables de entorno y por una clave global, y **solo lo reciben los juegos
   que arrancan después**. Un juego ya abierto hay que reiniciarlo.
3. FPS medio, frametime y memoria aparecen solos.

macOS entrega el FPS y la memoria, pero **oculta el tiempo de cada frame**. Por eso
se miden media, mínimo, máximo y **caídas** (porcentaje de lecturas por debajo del
80 % de la media) en vez del 1 % low, que necesitaría frame a frame. Se llaman por
lo que son: nada de etiquetar como «1 % low» algo que no lo es.

Si tras un rato no llega nada, en **Rendimiento** aparece una tarjeta con un botón
**Diagnosticar** que enseña en crudo lo que emite el sistema.

### Atajos globales

Funcionan dentro del juego. Configurables en **Overlay y HUD** y en el popover de
la barra de menú.

| Atajo | Acción |
|---|---|
| ⌥⌘H | Mostrar/ocultar el overlay |
| ⌥⌘R | Capturar una corrida (con 5 s de cuenta atrás) |

También hay un botón de grabar en el propio overlay.

### Si el ventilador no responde

Si al elegir un modo no cambia nada, es que el servicio instalado es de una versión
anterior y no entiende esa opción: la ignora sin avisar. La app lo detecta y ofrece
**Actualizar servicio** en Ventiladores.

---

## Referencia térmica (Apple Silicon)

Para entender qué curva tiene sentido:

| Estado | Temperatura | Notas |
|---|---|---|
| Reposo / ligero | ~35–42 °C | ventilador ~1000 rpm |
| Carga normal | ~50–70 °C | trabajo, navegación pesada |
| Juego / pesado | ~75–90 °C | es normal que suba aquí |
| Throttling | ~95–100 °C | macOS baja la frecuencia |

macOS mantiene el ventilador a ~1000 rpm casi hasta los 100 °C: prioriza el
silencio. La curva recomendada de Cabina es **más proactiva** — silenciosa hasta
55 °C, rampa entre 65 y 85 °C y máximo a 90 °C — para defender el límite de los
95 °C sin tener el ventilador a tope todo el rato.

---

## Límites (comprobados, no supuestos)

- **Cap de FPS externo, overclock y undervolt**: imposibles en Apple Silicon.
- **Overlay sobre pantalla completa exclusiva**: macOS no lo permite a apps
  externas. Juega en ventana sin bordes; para FPS ahí está el HUD de Apple.
- **Liberar la memoria de otro proceso**: no se puede. Solo monitorizar y avisar;
  ante una fuga de la capa de traducción, reiniciar el juego es la única vía.
- **Control de ventilador en Apple Silicon**: funciona con el truco `Ftst`; algún
  modelo podría no cederlo y quedarse en automático.
- **Matching de nombres de juegos de CrossOver**: imperfecto por naturaleza,
  necesita confirmación manual.

Nota sobre la temperatura: no hay una clave SMC universal de «temperatura de CPU»
en las M-series. Se prueban varias claves candidatas y se promedian las plausibles
(`Sources/GameHUDCore/SMC.swift`).

---

## Documentación

| Documento | Contenido |
|---|---|
| [PLAN_MAESTRO.md](PLAN_MAESTRO.md) | Visión, estado por fases y roadmap |
| [docs/ARQUITECTURA.md](docs/ARQUITECTURA.md) | Targets, capas, flujo de datos y decisiones |
| [docs/METAL_HUD.md](docs/METAL_HUD.md) | Cómo se obtiene el FPS. Claves, formato real y trampas |
| [docs/DECISIONES_UI.md](docs/DECISIONES_UI.md) | Por qué la interfaz es como es, y qué bug resolvió cada decisión |
| [docs/PLATAFORMA.md](docs/PLATAFORMA.md) | Detección de juegos: Steam, CrossOver, bottles |
| [docs/CARATULAS.md](docs/CARATULAS.md) | Carátulas y metadatos de Steam, y por qué el emparejamiento pregunta |
| [docs/RENDIMIENTO.md](docs/RENDIMIENTO.md) | Problemas de CPU de la propia app y sus arreglos |
| [GAMES_LIBRARY_PLAN.md](GAMES_LIBRARY_PLAN.md) | Plan de la biblioteca de juegos |

**Si vas a tocar la captura de FPS, lee [docs/METAL_HUD.md](docs/METAL_HUD.md)
antes.** La documentación de Apple sobre esto se contradice a sí misma y el
formato del mensaje no es el que describe su propio tech talk; ahí está lo que se
comprobó de verdad contra un juego.

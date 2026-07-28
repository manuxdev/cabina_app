# Decisiones de interfaz

Por qué la interfaz es como es. Casi todo esto salió de usar la app y encontrar
que algo no se entendía o no se podía hacer; queda anotado para no deshacerlo sin
saber qué problema resolvía.

---

## 1. Las cifras dicen lo que son

**Nada de etiquetar como «1 % low» algo que no lo es.** macOS oculta el tiempo de
cada frame (ver [METAL_HUD.md](METAL_HUD.md)), así que con lo que sí llega —unas
2 lecturas por segundo— se miden:

| Cifra | Qué es |
|---|---|
| Media | Frames reales contra tiempo real. **Exacta**, no estimada |
| Mínimo / Máximo | Peor y mejor lectura de la sesión |
| Caídas | % de lecturas por debajo del 80 % de la media |

Cuando los tiempos por frame **sí** están disponibles, `FrameStats.hasPerFrameDetail`
lo detecta y la interfaz cambia sola a 1 % low, 0.1 % low, frametime máximo y
stutters. El código de ambos caminos está vivo.

**Se descartó desredactar el log.** Requería que el usuario aprobara un perfil de
configuración en Ajustes del Sistema: demasiada fricción para cuatro cifras, y da
mala sensación en una app de usuario.

## 2. Las gráficas llevan valores en todos los niveles

Una sparkline sin escala es una línea que no dice nada. `ChartAxis` pinta la
rejilla **con el valor de cada nivel** y marca el valor actual; opcionalmente, el
máximo. Las etiquetas van a la derecha y la rejilla se corta antes para no
cruzarlas.

Las tarjetas de porcentaje usan rango fijo 0–100 y la de temperatura 30–100: con
autoescala, un pico de nada parecía un pico enorme.

Un error que hubo: la gráfica de frametime tenía las etiquetas **fijas** en
«33 / 16.7 / 8.3 ms» mientras la escala era dinámica. Mentían.

## 3. El ventilador, en porcentaje sobre el máximo

En el overlay y en la barra de menú el ventilador se muestra en **% de 0 al
máximo**, con una barra en el overlay. Dos motivos:

- «3000 rpm» no dice nada si no sabes el máximo de tu Mac.
- Medirlo sobre el rango **mín-máx** daba 0-2 % con el ventilador en su mínimo
  (que ya son ~1000 rpm y se oyen): parecía parado cuando no lo está.

El rpm exacto se mantiene dentro de la app, donde hay sitio.

## 4. Modos de ventilador: se comparan con cifras

«Auto» y «Silencio» sonaban a lo mismo. Ahora, bajo el selector, se muestra **qué
rpm pediría cada modo a la temperatura actual**; Auto pone «macOS» en vez de un
número, que es exactamente la diferencia: en Auto GameHUD no toca nada.

- El editor **solo es editable en «Mi curva»**. En Auto manda macOS y en los
  presets la curva es fija; antes se podían arrastrar puntos que no se aplicaban.
- En Auto se dibuja la **curva real de macOS**, deducida agrupando las lecturas de
  la sesión en tramos de 5 °C (`MetricsEngine.observedCurve`). No es una curva
  inventada: es lo que hace esta máquina.
- «Balance» se renombró a **«Mi curva»**, que es lo que de verdad hace.
- Había **dos** juegos de botones con nombres repetidos y significados distintos
  (el selector de modo y unos presets que reescribían la curva). Quedó uno.

### El boost se retiró

El botón «Boost 5 min al máximo» era demasiado fácil de pulsar para lo que hace.
Se quitó de la app; `ControlMode.boost` sigue en el núcleo y en el daemon por
compatibilidad, y al arrancar se **deshace cualquier estado de boost guardado**
para que nadie se quede con el ventilador a tope sin poder pararlo.

## 5. El overlay

- **Solo aparece con un juego en marcha**, detectado por proceso. Fuera del juego
  estorba.
- **Sin bordes ni sombra**: solo el fondo translúcido, que sí hace falta para leer
  las cifras sobre cualquier escena.
- La **escala multiplica tamaños reales** (fuentes, márgenes, radios), no
  `scaleEffect`: ese escala el dibujo pero no el layout, y al 150 % el contenido se
  salía de la ventana del panel.
- El panel usa `contentViewController`, no `contentView`, y el `styleMask` se fija
  **al construir** la ventana. Con cualquiera de las dos cosas mal, el HUD se
  recorta o sale apretado. Verificado midiendo: 70 % → 403×31, 150 % → 857×66,
  ratio 2,13 frente al 2,14 teórico.
- Lleva **botón de grabar** con cuenta atrás de 5 s, para volver al juego antes de
  que empiece a medir.
- La **gráfica es un widget más**, no un interruptor aparte.

## 6. La barra de menú se dibuja, no se escribe

El título de un `NSStatusItem` es una sola línea, así que las columnas de dos
líneas (etiqueta pequeña arriba, cifra grande abajo) se generan como **imagen**
marcada `isTemplate`: macOS la tiñe sola y se adapta a barra clara u oscura.

**Se apila por línea base y altura de mayúsculas, no por el rectángulo del texto**:
ese incluye interlineado y las dos líneas se solapaban 3 px dentro de los 22 de la
barra.

Temperatura y vatios van sin etiqueta —el `°` y la `W` se explican solos— y a una
línea centrada.

## 7. Reiniciar lo que se acumula

Todo lo que guarda historial tiene forma de reiniciarse, porque una medición mala
contamina la media para siempre:

- Historial de un perfil de juego (sin tocar sus ajustes).
- Todas las corridas de benchmark.
- La sesión en curso (picos y series) desde la línea térmica del Panel.

## 8. Herramientas de depuración, solo cuando hacen falta

El panel fijo «Origen de datos» era de depuración y en uso normal estorbaba. El
diagnóstico se conserva, pero aparece **solo tras 45 s escuchando sin recibir un
frame**, junto a la explicación de por qué el juego debe lanzarse *después* de
encender la captura.

## 9. Detalles que costaron un bug

- **«Descartar arranque»** llega hasta 120 s: un juego tarda en estabilizarse y
  esos frames iniciales (compilando shaders) hunden la media.
- **«Calidad usada»** en el benchmark es un campo que escribe el usuario para
  saber qué compara con qué. Crece hacia abajo (`axis: .vertical`) y cada corrida
  es una tarjeta con borde, porque en filas planas no se veía qué campo era de cuál.
- La gráfica de comparación va en **FPS**, no en ms: es lo que se compara de un
  vistazo. Los datos se siguen guardando como frametimes.
- El **título de la gráfica de Rendimiento** sigue al selector. Estando fijo en
  «Frametime», cambiar a FPS parecía no hacer nada.

# Rendimiento de la propia app

Una herramienta de monitorización que se come la CPU falsea lo que mide. Aquí
quedan los problemas encontrados, su causa y el arreglo, para no repetirlos.

Medir siempre con `top`, no con `ps aux`: el `%CPU` de `ps aux` es una media
acumulada desde que arrancó el proceso, así que un escaneo inicial pesado
contamina la cifra durante minutos.

```bash
top -l 2 -pid $(pgrep -f "GameHUD.app/Contents/MacOS") -stats cpu | tail -1
```

---

## 1. Estadísticas recalculadas 10 veces por segundo

**Síntoma**: 103 % de CPU con un juego corriendo.

**Causa**: `FPSEngine.publish()` corría a 10 Hz y en cada pasada construía
`FrameStats` sobre la ventana completa, que **ordena hasta 5000 frametimes**. Diez
ordenaciones de 5000 elementos por segundo, más la decimación de la serie.

**Arreglo**: recalcular como mucho 2 veces por segundo y solo si han llegado datos
nuevos. El temporizador sigue a 10 Hz para que el contador de grabación vaya fino,
pero lo caro va limitado.

**Resultado**: 103 % → 4,8 %.

---

## 2. Búsqueda de procesos con locale

**Síntoma**: subida de ~0,9 % a ~10 % en reposo al añadir la detección de juegos.

**Causa**: `localizedCaseInsensitiveContains` es consciente del locale y por tanto
caro. Se ejecutaba sobre varios cientos de líneas de `ps` × nº de juegos, cada 4 s.

**Arreglo**: pasar los nombres a minúsculas una sola vez y comparar bytes con una
búsqueda simple; sondeo de 4 s a 6 s.

**Resultado**: 0,0 % en reposo según `top`.

---

## 3. Procesos `log stream` huérfanos

**Síntoma**: varios `/usr/bin/log stream` vivos consumiendo CPU sin app dueña.

**Causa**: `log stream` es un proceso **hijo**. `Process.terminate()` se llama al
cerrar bien, pero un `kill -9` o un crash lo dejan huérfano para siempre.

**Arreglo**: `MetalHUDLog.reapOrphans()` hace `pkill -f` con el predicado exacto
antes de lanzar el suyo. Cualquier proceso que lance hijos de larga vida debería
hacer lo mismo.

---

## 4. Filtrar el log por subsistema

Un `--predicate 'eventMessage CONTAINS "metal-HUD"'` obliga al sistema a evaluar
cada mensaje de cada proceso. Filtrar por `subsystem == "com.apple.metal.hud"` es
mucho más barato y además evita falsos positivos.

Se conserva un `CONTAINS` amplio **solo** en `HUDDiagnostics`, donde el objetivo
es justamente ver qué hay, y limitado a 20 segundos.

---

## 5. Cosas que sí pueden costar y son aceptables

| Operación | Coste | Por qué se acepta |
|---|---|---|
| Escaneo de biblioteca | segundos | Manual o al primer arranque; en hilo de fondo |
| Tamaño en disco de un juego | segundos | Bajo demanda al abrir la ficha; en hilo de fondo |
| Sondeo de métricas | 1/s configurable | Es el trabajo de la app |
| `ps` para juegos wine | cada 6 s | No hay notificación para procesos no-app |

---

## 6. Intervalo de refresco

Por defecto **0,5 s**, ajustable entre 0,2 y 3 s. El suelo de 0,2 s es deliberado:
por debajo, las lecturas del SMC cuestan más de lo que aportan, porque los sensores
físicos no cambian tan rápido.

Medido con `top` a 0,5 s y forzando el mínimo de 0,2 s: **0,0 % en ambos casos**.
El coste real está en el parseo del log del Metal HUD y en el escaneo de procesos,
no en el sondeo de sensores.

Al refrescar más rápido, el mismo número de muestras cubre menos tiempo: el
historial subió de 240 a 480 muestras para que la línea térmica siga siendo útil
(4 min a 0,5 s). Son ~23 KB.

---

## 7. Reglas para el futuro

1. **Nada caro en un temporizador rápido.** Separar «refrescar el contador» de
   «recalcular estadísticas».
2. **Ordenar es caro.** Cualquier `FrameStats` sobre miles de elementos va limitado
   por tiempo, no por evento.
3. **Los hijos hay que barrerlos al arrancar**, no solo al salir bien.
4. **Nada de comparaciones con locale en bucles calientes.**
5. **Medir con `top`.** `ps aux` miente sobre el estado actual.

# GameHUD — Pestaña "Juegos" (biblioteca + launcher)

> **Estado: V1 implementada y verificada** contra una instalación real.
> Varias suposiciones de este documento resultaron falsas al probarlas (la ruta de
> los bottles es configurable, el Steam de un bottle puede vivir fuera del bottle,
> los emuladores sí declaran categoría *games*).
> **Lo que es cierto está en [docs/PLATAFORMA.md](docs/PLATAFORMA.md)**; este
> documento se conserva como el plan original y su intención de producto.

Convierte GameHUD en launcher + monitor: detecta los juegos instalados, los
clasifica por tipo, los enriquece con carátula/metadatos y los lanza — encadenando
con el HUD, los perfiles por juego y el Metal HUD.

Nota: no se empaquetan binarios de juegos dentro de la app; se **indexan rutas** y se
lanzan (como Steam/Heroic).

## Detección por fuente (y clasificación de tipo)

| Fuente | Cómo se detecta | Badge |
|---|---|---|
| Nativo Mac | `/Applications`, `~/Applications`; `LSApplicationCategoryType` = *games* | Mac |
| Steam (Mac) | `~/Library/Application Support/Steam/steamapps/appmanifest_*.acf` (appid + nombre) + `libraryfolders.vdf` | Steam·Mac |
| CrossOver | `~/Library/Application Support/CrossOver/Bottles/*/drive_c/**.exe` + accesos `~/Applications/CrossOver/*.app` | CrossOver |
| Steam en CrossOver | `steamapps` dentro del `drive_c` de un bottle | Steam·CrossOver |
| (opcional) Whisky/otros wine | bottles equivalentes | Wine |

## Metadatos y carátula

- **Juegos Steam** (tenemos appid): Steam `appdetails` (sin key) → nombre + `header`/
  cover. Fiable.
- **Resto** (nativo, `.exe`): buscar por nombre en **RAWG** (key gratis, 20k/mes) →
  carátula, año, género. Alternativa de arte: **SteamGridDB** (key gratis).
- **Matching difuso**: limpiar el nombre (`tlou-ii-l.exe` → "tlou ii" → buscar). Como
  no siempre acierta, cada juego permite **confirmar/editar** la coincidencia manual.
- **Caché local** de resultados (evitar llamadas repetidas y funcionar offline).

## Lanzar

- Nativo: `NSWorkspace.openApplication`.
- Steam: `open steam://run/<appid>`.
- CrossOver: abrir el acceso directo `.app` del bottle (robusto entre versiones).
- Al lanzar: marcar juego activo → auto-mostrar HUD + perfil por juego + Metal HUD.

## UI

Ventana principal nueva (hoy solo hay overlay + menú): grilla de biblioteca con
carátula, nombre, badge de tipo y botón *Jugar*. Filtro por tipo, búsqueda, y ficha
por juego (editar coincidencia, asignar perfil de ventilador/HUD, activar Metal HUD).

## Setup real de referencia (ejemplos del usuario)

- Nativos en `/Applications`: `TotallyAccurateBattleSimulator.app`, `Astris.app`
  → categoría *games*, lanzan directo.
- `Ryujinx Canary.app` (emulador): NO declara *games* → entra por **agregar manual**
  o lista de emuladores conocidos.
- CrossOver en `/Applications/CrossOver/`: `IAmFish.app`, `steam cross.app`
  (accesos directos del bottle) → badge CrossOver.
- Steam **en volumen externo**: Steam nativo con librería en
  `/Volumes/Mac/Games/SteamLibrary` (`Metro Exodus/MetroExodus.app`), y Steam de
  bottle con librería en `/Volumes/Mac/Games/Steam` (`Devil May Cry 5/DevilMayCry5.exe`).
  Se descubren leyendo el `libraryfolders.vdf` de cada Steam (apunta al volumen).

## Agregar manualmente

Botón "Agregar juego/ejecutable": elegir un `.app`, `.exe` o binario y añadirlo a la
biblioteca con su tipo, icono y (opcional) coincidencia de metadatos. Cubre
emuladores, juegos no detectados y lanzadores personalizados.

## Lanzamiento por tipo — dificultad

- Nativo (.app) y Steam-Mac (`steam://run/appid`): directo. ✓
- CrossOver (accesos `.app`): abrir el acceso directo. ✓
- Steam-en-CrossOver (juego concreto, p.ej. DMC5): **el caso difícil** — enrutar
  `steam://run/appid` al Steam del bottle vía CrossOver CLI; fallback: abrir el Steam
  del bottle y que el usuario elija. ⚠

## Fases sugeridas

- **V1 — Discovery + launcher (offline, sin API):** ✅ **hecha**. Detecta y lista
  juegos con su tipo, icono real y botón Jugar; añadido manual; detección de qué
  juegos están corriendo, con «Activo» y contabilización del tiempo jugado.
- **V2 — Enriquecimiento:** ✅ **hecha**. Carátulas y metadatos de Steam sin
  claves de API, caché en disco y confirmación manual de lo dudoso.
  **RAWG no hizo falta**: la búsqueda de la tienda de Steam resuelve nombre →
  appid y el CDN sirve el arte. Ver [docs/CARATULAS.md](docs/CARATULAS.md).
- **V3 — Integración:** ✅ **hecha**. Perfil por juego (ventilador, overlay, HUD),
  auto-Metal-HUD y captura automática al lanzar, todo aplicado al detectar el
  proceso aunque el juego se lance por fuera.

## Límites / honestidad

- El matching por nombre para CrossOver es imperfecto → hace falta confirmación manual.
- Requiere no estar en sandbox (ok en distribución directa; la App Store lo impediría).
- Detección de CrossOver depende de su estructura de bottles (estable, pero puede
  variar por versión); el lanzamiento vía acceso directo `.app` es lo más robusto.
- API de metadatos: límites de rate + key gratis (RAWG/SteamGridDB) → se cachea.

# Detección de juegos: cómo es la realidad

Lo aprendido escaneando una instalación real. Casi todo esto contradice lo que
suponía el plan original, así que queda anotado con su evidencia.

**Setup de referencia**: macOS 26.5.2, Apple Silicon, CrossOver 24, Steam nativo y
Steam dentro de un bottle, con librerías en un volumen externo.

---

## 1. Juegos nativos

Se buscan `.app` en `/Applications` y `~/Applications` cuyo `Info.plist` declare:

```
LSApplicationCategoryType = public.app-category.games
```

### ⚠️ Los emuladores sí se declaran juegos

El plan asumía que *Ryujinx* no declararía la categoría y tendría que añadirse a
mano. **Falso**: la declara y aparece en el escaneo automático. No se puede usar
"no declara categoría" como criterio para distinguir emuladores.

---

## 2. Steam

Dos archivos, ambos en formato VDF (`"clave"  "valor"`, uno por línea):

| Archivo | Para qué |
|---|---|
| `steamapps/libraryfolders.vdf` | Rutas de todas las librerías, **incluidos volúmenes externos** |
| `steamapps/appmanifest_<appid>.acf` | `appid`, `name`, `installdir`, `SizeOnDisk` |

Raíz del Steam nativo: `~/Library/Application Support/Steam`.

Hay que **filtrar los pseudo-juegos** de Steam, que tienen su propio appmanifest:
`Steamworks Common Redistributables`, runtimes de Linux, Proton.

El tamaño en disco sale gratis del manifiesto (`SizeOnDisk`), sin recorrer
carpetas. Para el resto de orígenes hay que calcularlo recorriendo, que es caro:
se hace bajo demanda al abrir la ficha del juego.

---

## 3. CrossOver

Aquí es donde más falla lo que uno da por hecho.

### ⚠️ La carpeta de bottles es configurable

El plan asumía `~/Library/Application Support/CrossOver/Bottles`. En la máquina de
referencia estaba en `/Volumes/Mac/Games/bottles`. La ruta real está en las
preferencias de CrossOver:

```bash
defaults read com.codeweavers.CrossOver BottleDir
# /Volumes/Mac/Games/bottles
```

Buscar solo en la ruta por defecto **no encuentra nada** en una instalación así.

### ⚠️ El Steam del bottle puede estar fuera del bottle

Aún peor: dentro de un bottle, Steam no tiene por qué vivir en `drive_c`. Puede
estar en una **unidad mapeada**. Los mapeos son enlaces simbólicos en
`<bottle>/dosdevices/`:

```
c: -> ../drive_c
g: -> /Volumes/Mac/Games       ← aquí estaba Steam
y: -> /Users/manu
z: -> /
```

Así que hay que recorrer también los `dosdevices` buscando `*/steamapps`,
saltándose `z:` (la raíz del sistema, recorrerla no tiene sentido).

**Sin esto, *Devil May Cry 5* no aparecía.** Con esto, se detectan él y
*It Takes Two*, ambos con su appid correcto.

### El bottle de un acceso directo

Los accesos `.app` que crea CrossOver guardan su bottle en el `Info.plist`, bajo
**`CXHelperAppBottleName`** (no `CXBottleName`, que es lo que probamos primero):

```bash
plutil -p "~/Applications/CrossOver/steam cross.app/Contents/Info.plist" | grep Bottle
# "CXHelperAppBottleName" => "Steam"
```

### El proceso que renderiza

Contraintuitivo: el que consume GPU y CPU es **`Menu Helper`**, el propio acceso
directo `.app`, no `winewrapper.exe`. Durante una partida llegó al 90 % de CPU
mientras `winewrapper.exe` estaba al 0 %.

Importa porque `Menu Helper` **sí hereda** las variables de entorno y
`winewrapper.exe` no (ver [METAL_HUD.md](METAL_HUD.md) §3).

### Detectar que un juego se ha caído

Si en la lista de procesos queda `UnityCrashHandler64.exe` y ningún `.exe` del
juego, el juego se cayó y lo que sigue abierto es el armazón de wine. Nos costó
una tanda entera de pruebas fallidas creyendo que el juego estaba corriendo.

---

## 4. Lanzamiento por tipo

| Origen | Cómo | Fiabilidad |
|---|---|---|
| Nativo `.app` | `NSWorkspace.openApplication` | ✅ |
| Steam·Mac | `open steam://run/<appid>` | ✅ |
| CrossOver | abrir el acceso directo `.app` | ✅ |
| Steam·CrossOver | CLI de CrossOver con `steam://rungameid/<appid>` | ⚠️ con plan B |
| Manual | según la extensión | ✅ |

El caso difícil es un juego concreto del Steam de un bottle:

```
/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/bin/wine \
    --bottle <bottle> --cx-app start.exe steam://rungameid/<appid>
```

Si falla, se abre el Steam del bottle y elige el usuario. La ficha del juego avisa
de esto por adelantado en vez de fallar en silencio.

---

## 5. Detectar qué juegos están corriendo

Dos caminos, porque no todos los juegos son apps de macOS:

- **Apps nativas**: `NSWorkspace.runningApplications`, comparando la ruta del
  bundle. Avisa al abrir y al cerrar sin sondear.
- **Juegos wine**: no son apps de macOS, así que hay que mirar la línea de comandos
  con `ps -Axo pid=,command=` y buscar el nombre del ejecutable. Sondeo cada 6 s.

Detalle de rendimiento: comparar con `localizedCaseInsensitiveContains` sobre
cientos de procesos costaba CPU medible. Se pasó a comparación de bytes en
minúsculas (ver [RENDIMIENTO.md](RENDIMIENTO.md)).

---

## 6. Resultado sobre el setup de referencia

```
8 juegos | crossover: 3, mac: 2, steamCrossover: 2, steamMac: 1

crossover       IAmFish                bottle=iamfish
crossover       NHSE.WinForms          bottle=botella
crossover       steam cross            bottle=Steam
mac             Astris
mac             Ryujinx Canary                          ← emulador, categoría games
steamCrossover  Devil May Cry 5        appid 601150     ← unidad mapeada g:
steamCrossover  It Takes Two           appid 1426210
steamMac        Metro Exodus           appid 412020     ← volumen externo
```

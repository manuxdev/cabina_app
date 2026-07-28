# Carátulas y metadatos

De dónde salen las portadas y las fichas de los juegos, y por qué el
emparejamiento es como es.

**Sin claves de API.** El plan original contaba con RAWG y SteamGridDB (ambos
piden registro). No hicieron falta: la tienda de Steam expone búsqueda y ficha, y
su CDN sirve el arte, todo público.

---

## 1. Los tres endpoints

Verificados a mano antes de escribir una línea de código:

| Para qué | URL |
|---|---|
| Arte | `cdn.cloudflare.steamstatic.com/steam/apps/<appid>/library_600x900.jpg` |
| Buscar por nombre | `store.steampowered.com/api/storesearch/?term=<texto>&l=spanish&cc=ES` |
| Ficha | `store.steampowered.com/api/appdetails?appids=<appid>&l=spanish` |

Del arte se prueban tres archivos en orden: `library_600x900.jpg` (vertical, la que
da aspecto de biblioteca), `header.jpg` y `capsule_616x353.jpg`. El CDN devuelve la
de 600×900 escalada a 300×450, que sobra para la rejilla.

De la ficha se saca **año** (del texto `"7 MAR 2019"` se extrae el grupo de cuatro
dígitos) y **género** (los dos primeros, ya traducidos por el parámetro `l=spanish`).

## 2. Dos caminos según lo que sepamos

**Con appid** (juegos de Steam, nativos o dentro de un bottle): va directo al CDN.
Es exacto, no hay nada que adivinar.

**Sin appid** (nativos, `.exe` de CrossOver, añadidos a mano): hay que buscar por
nombre, y ahí se falla.

### El appid del arte va aparte

`Game.artAppID` es un campo distinto de `Game.appID`. El segundo decide **cómo se
lanza** el juego (`steam://run/<id>`), así que un emparejamiento de carátula jamás
debe tocarlo: bastaría un match equivocado para que «Jugar» abriera otro juego.

## 3. Cuándo se aplica solo y cuándo se pregunta

Los nombres se normalizan (minúsculas, sin acentos, solo alfanuméricos) y se
aceptan sin preguntar si:

- coinciden exactamente tras normalizar — `"IAmFish"` → `"iamfish"` = `"I Am Fish"`; o
- uno contiene al otro **y** la relación de longitudes supera 0,6.

Ese segundo requisito existe por un caso real: el acceso directo **«steam cross»**
emparejaba con **«CROSS†CHANNEL: Steam Edition»**. Contiene «cross», pero le sobra
media cadena, así que se queda en sugerencia.

Lo que no llega a esa vara **no se aplica**: se guarda en `pendingMatches` y la
ficha del juego ofrece la lista para que el usuario elija. Una coincidencia elegida
a mano queda marcada (`matchConfirmed`) y ya no se vuelve a tocar sola.

## 4. Resultado sobre la biblioteca real

```
Devil May Cry 5     2019   Acción                   Automática   (appid conocido)
IAmFish             2021   Aventura · Simuladores   Automática   (por nombre)
It Takes Two        2021   Acción · Aventura        Automática
Metro Exodus        2020   Acción                   Automática
Astris               —      —          Sin resultados en Steam   (indie)
NHSE.WinForms        —      —          Sin resultados en Steam   (utilidad)
Ryujinx Canary       —      —          Sin resultados en Steam   (emulador)
steam cross          —      —        Coincidencia por confirmar  ← el caso peligroso
```

4 aciertos automáticos, 3 sin resultado (correcto: no son juegos de Steam) y 1
frenado a tiempo. Ninguna carátula equivocada.

## 5. Cuándo se busca

- **Solo, tras escanear** y al arrancar, para los juegos que **nunca se han
  intentado** (`matchNote == nil`). Así un emulador que no está en Steam no vuelve
  a preguntar en cada escaneo.
- **A mano**, con el botón de la barra de herramientas de Juegos, que reintenta
  todo lo que siga sin carátula.
- **Por juego**, desde su ficha («Buscar de nuevo»), que fuerza incluso si ya tenía.

Las peticiones van de una en una con 0,7 s de pausa: son servidores ajenos.

## 6. Caché

Las imágenes se guardan en
`~/Library/Application Support/GameHUD/covers/<id del juego>.jpg` y se leen a
memoria una sola vez (`CoverCache`), porque SwiftUI repinta a menudo y leer el
archivo en cada pasada se nota.

Funciona sin red una vez descargadas. Borrar la carátula desde la ficha limpia
también el archivo y la entrada de la caché.

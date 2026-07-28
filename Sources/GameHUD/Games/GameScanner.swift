//
//  GameScanner.swift
//  Descubrimiento de juegos instalados. Todo es lectura de disco: no se toca ni
//  se copia nada. Cuatro fuentes:
//
//   1. Nativos: `.app` con LSApplicationCategoryType de juegos.
//   2. Steam nativo: `libraryfolders.vdf` → `appmanifest_*.acf` (incluye volúmenes
//      externos, que es donde el usuario tiene la librería grande).
//   3. CrossOver: accesos directos `.app` que crea para cada bottle.
//   4. Steam dentro de un bottle: los `steamapps` del `drive_c`.
//

import Foundation
import AppKit

enum GameScanner {

    /// Escaneo completo. Pesado (recorre discos): llamar fuera del hilo principal.
    static func scanAll() -> [Game] {
        var found: [String: Game] = [:]   // por ruta, para deduplicar
        for g in scanNativeApps() + scanSteam() + scanCrossOver() {
            // El primero que gana es el de fuente más específica (orden de arriba).
            if found[g.path] == nil { found[g.path] = g }
        }
        return Array(found.values).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    // MARK: - 1. Apps nativas

    private static var appFolders: [String] {
        [
            "/Applications",
            (NSHomeDirectory() as NSString).appendingPathComponent("Applications")
        ]
    }

    static func scanNativeApps() -> [Game] {
        let fm = FileManager.default
        var out: [Game] = []
        for folder in appFolders {
            guard let entries = try? fm.contentsOfDirectory(atPath: folder) else { continue }
            for entry in entries where entry.hasSuffix(".app") {
                let path = (folder as NSString).appendingPathComponent(entry)
                guard isGameApp(path) else { continue }
                out.append(makeGame(path: path, source: .mac))
            }
        }
        return out
    }

    /// ¿El `.app` se declara juego? `LSApplicationCategoryType` es la única señal
    /// fiable; los emuladores no la declaran y entran por "agregar manual".
    static func isGameApp(_ appPath: String) -> Bool {
        let plist = (appPath as NSString).appendingPathComponent("Contents/Info.plist")
        guard let info = NSDictionary(contentsOfFile: plist),
              let category = info["LSApplicationCategoryType"] as? String else { return false }
        return category.lowercased().contains("games")
    }

    private static func makeGame(path: String, source: GameSource,
                                 appID: String? = nil, bottle: String? = nil,
                                 shortcut: String? = nil, size: Int64? = nil,
                                 name: String? = nil) -> Game {
        let base = (path as NSString).lastPathComponent
        let clean = name ?? (base as NSString).deletingPathExtension
        return Game(id: Game.makeID(path), name: clean, source: source, path: path,
                    appID: appID, bottle: bottle, shortcut: shortcut, sizeBytes: size)
    }

    // MARK: - 2. Steam nativo

    static func scanSteam() -> [Game] {
        let steamRoot = (NSHomeDirectory() as NSString)
            .appendingPathComponent("Library/Application Support/Steam")
        return scanSteamRoot(steamRoot, source: .steamMac, bottle: nil)
    }

    /// Recorre todas las librerías declaradas por una instalación de Steam.
    static func scanSteamRoot(_ root: String, source: GameSource, bottle: String?) -> [Game] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root) else { return [] }

        var libraries: [String] = [(root as NSString).appendingPathComponent("steamapps")]
        let vdf = (root as NSString).appendingPathComponent("steamapps/libraryfolders.vdf")
        for extra in parseLibraryFolders(vdf) {
            let p = (extra as NSString).appendingPathComponent("steamapps")
            if !libraries.contains(p) { libraries.append(p) }
        }

        var out: [Game] = []
        for lib in libraries {
            guard let entries = try? fm.contentsOfDirectory(atPath: lib) else { continue }
            for entry in entries where entry.hasPrefix("appmanifest_") && entry.hasSuffix(".acf") {
                let manifest = (lib as NSString).appendingPathComponent(entry)
                guard let app = parseAppManifest(manifest) else { continue }
                // Steam usa appids "de sistema" para runtimes/redistribuibles.
                guard !isSteamRuntime(app.name) else { continue }

                let dir = (lib as NSString).appendingPathComponent("common/\(app.installDir)")
                guard fm.fileExists(atPath: dir) else { continue }
                let exe = findExecutable(in: dir, preferWindows: source == .steamCrossover)

                out.append(Game(id: Game.makeID(exe ?? dir), name: app.name, source: source,
                                path: exe ?? dir, appID: app.appID, bottle: bottle,
                                shortcut: nil, sizeBytes: app.size))
            }
        }
        return out
    }

    /// `libraryfolders.vdf` → rutas de librería (incluye volúmenes externos).
    static func parseLibraryFolders(_ path: String) -> [String] {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        var out: [String] = []
        for line in text.split(separator: "\n") {
            let kv = vdfPair(String(line))
            if kv?.key == "path", let v = kv?.value { out.append(v) }
        }
        return out
    }

    struct SteamApp { var appID: String; var name: String; var installDir: String; var size: Int64? }

    static func parseAppManifest(_ path: String) -> SteamApp? {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        var appID = "", name = "", dir = ""
        var size: Int64? = nil
        for line in text.split(separator: "\n") {
            guard let kv = vdfPair(String(line)) else { continue }
            switch kv.key {
            case "appid": appID = kv.value
            case "name": name = kv.value
            case "installdir": dir = kv.value
            case "SizeOnDisk": size = Int64(kv.value)
            default: break
            }
        }
        guard !appID.isEmpty, !dir.isEmpty else { return nil }
        return SteamApp(appID: appID, name: name.isEmpty ? dir : name, installDir: dir, size: size)
    }

    /// Una línea VDF es `"clave"<tabs>"valor"`.
    private static func vdfPair(_ line: String) -> (key: String, value: String)? {
        let parts = line.split(separator: "\"", omittingEmptySubsequences: true).map(String.init)
        let trimmed = parts.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard trimmed.count >= 2 else { return nil }
        return (trimmed[0], trimmed[1])
    }

    private static func isSteamRuntime(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.contains("steamworks") || n.contains("redistributable")
            || n.contains("steam linux runtime") || n.contains("proton")
    }

    /// Ejecutable "principal" dentro de la carpeta de un juego.
    /// En Mac es el único `.app`; en un bottle, el `.exe` mayor de la raíz.
    static func findExecutable(in dir: String, preferWindows: Bool) -> String? {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: dir) else { return nil }

        if !preferWindows, let app = entries.first(where: { $0.hasSuffix(".app") }) {
            return (dir as NSString).appendingPathComponent(app)
        }

        // .exe de la raíz, el más grande (los pequeños suelen ser instaladores
        // de redistribuibles o lanzadores auxiliares).
        var best: (path: String, size: Int64)? = nil
        for entry in entries where entry.lowercased().hasSuffix(".exe") {
            let p = (dir as NSString).appendingPathComponent(entry)
            let attrs = try? fm.attributesOfItem(atPath: p)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            if best == nil || size > best!.size { best = (p, size) }
        }
        if let best { return best.path }

        // Sin .exe en la raíz: mirar un nivel más (bin/, x64/…).
        for entry in entries {
            let sub = (dir as NSString).appendingPathComponent(entry)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: sub, isDirectory: &isDir), isDir.boolValue else { continue }
            if let deeper = findExecutable(in: sub, preferWindows: preferWindows) { return deeper }
        }
        return nil
    }

    // MARK: - 3 y 4. CrossOver

    /// CrossOver permite mover la carpeta de bottles (mucha gente la pone en un
    /// disco externo); la ruta real está en sus preferencias.
    static var crossOverBottlesDir: String {
        let fallback = (NSHomeDirectory() as NSString)
            .appendingPathComponent("Library/Application Support/CrossOver/Bottles")
        guard let prefs = UserDefaults(suiteName: "com.codeweavers.CrossOver"),
              let dir = prefs.string(forKey: "BottleDir"),
              FileManager.default.fileExists(atPath: dir) else { return fallback }
        return dir
    }

    static var crossOverShortcutDirs: [String] {
        ["/Applications/CrossOver",
         (NSHomeDirectory() as NSString).appendingPathComponent("Applications/CrossOver")]
    }

    static func scanCrossOver() -> [Game] {
        var out: [Game] = []
        let fm = FileManager.default

        // Accesos directos `.app` que CrossOver crea por juego: es lo que lanzamos.
        var shortcutsByName: [String: String] = [:]
        for dir in crossOverShortcutDirs {
            guard let entries = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for entry in entries where entry.hasSuffix(".app") {
                let path = (dir as NSString).appendingPathComponent(entry)
                let name = (entry as NSString).deletingPathExtension
                shortcutsByName[name.lowercased()] = path
                out.append(Game(id: Game.makeID(path), name: name, source: .crossover,
                                path: path, appID: nil, bottle: bottleName(ofShortcut: path),
                                shortcut: path, sizeBytes: nil))
            }
        }

        // Steam instalado en cada bottle: sus juegos son entradas propias.
        guard let bottles = try? fm.contentsOfDirectory(atPath: crossOverBottlesDir) else { return out }
        let steamShortcut = shortcutsByName.first { $0.key.contains("steam") }?.value
        var seenRoots = Set<String>()

        for bottle in bottles {
            let bottlePath = (crossOverBottlesDir as NSString).appendingPathComponent(bottle)
            guard fm.fileExists(atPath: (bottlePath as NSString).appendingPathComponent("drive_c")) else { continue }
            for root in steamRoots(inBottle: bottlePath) where !seenRoots.contains(root) {
                seenRoots.insert(root)
                for var game in scanSteamRoot(root, source: .steamCrossover, bottle: bottle) {
                    // El acceso directo del Steam del bottle es el plan B al lanzar.
                    game.shortcut = steamShortcut
                    out.append(game)
                }
            }
        }
        return out
    }

    /// Instalaciones de Steam accesibles desde un bottle. Además del `drive_c`,
    /// se miran las unidades mapeadas de `dosdevices`: es habitual instalar Steam
    /// en un disco externo montado como G: en lugar de dentro del bottle.
    private static func steamRoots(inBottle bottle: String) -> [String] {
        let fm = FileManager.default
        var bases = [(bottle as NSString).appendingPathComponent("drive_c")]

        let dosdevices = (bottle as NSString).appendingPathComponent("dosdevices")
        for entry in (try? fm.contentsOfDirectory(atPath: dosdevices)) ?? [] {
            // Solo letras de unidad (`g:`), no los dispositivos crudos (`g::`).
            guard entry.hasSuffix(":"), !entry.hasSuffix("::") else { continue }
            let link = (dosdevices as NSString).appendingPathComponent(entry)
            guard let target = try? fm.destinationOfSymbolicLink(atPath: link) else { continue }
            let resolved = target.hasPrefix("/")
                ? target
                : (dosdevices as NSString).appendingPathComponent(target)
            let clean = (resolved as NSString).standardizingPath
            // `z:` apunta a la raíz del sistema: recorrerla no tiene sentido.
            guard clean != "/", clean != NSHomeDirectory() else { continue }
            bases.append(clean)
        }

        let subpaths = ["Steam", "Program Files (x86)/Steam", "Program Files/Steam", ""]
        var roots: [String] = []
        for base in bases {
            for sub in subpaths {
                let root = sub.isEmpty ? base : (base as NSString).appendingPathComponent(sub)
                if fm.fileExists(atPath: (root as NSString).appendingPathComponent("steamapps")) {
                    roots.append(root)
                }
            }
        }
        return roots
    }

    /// El acceso directo guarda el bottle en su Info.plist (clave de CrossOver).
    private static func bottleName(ofShortcut appPath: String) -> String? {
        let plist = (appPath as NSString).appendingPathComponent("Contents/Info.plist")
        guard let info = NSDictionary(contentsOfFile: plist) else { return nil }
        return (info["CXHelperAppBottleName"] as? String)
            ?? (info["CXBottleName"] as? String)
    }

    // MARK: - Tamaño en disco (caro: solo bajo demanda)

    static func directorySize(_ path: String) -> Int64? {
        let url = URL(fileURLWithPath: path)
        guard let e = FileManager.default.enumerator(at: url,
                        includingPropertiesForKeys: [.totalFileAllocatedSizeKey],
                        options: [.skipsHiddenFiles]) else { return nil }
        var total: Int64 = 0
        for case let f as URL in e {
            let v = try? f.resourceValues(forKeys: [.totalFileAllocatedSizeKey])
            total += Int64(v?.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}

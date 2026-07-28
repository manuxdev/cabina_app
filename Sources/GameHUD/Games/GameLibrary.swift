//
//  GameLibrary.swift
//  Índice persistente de juegos + lanzamiento. El escaneo se funde con lo que ya
//  había para no perder lo añadido a mano ni las horas jugadas.
//

import Foundation
import AppKit
import Combine
import GameHUDCore

final class GameLibrary: ObservableObject {
    static let shared = GameLibrary()

    @Published private(set) var games: [Game] = []
    @Published private(set) var scanning = false
    @Published private(set) var lastScan: Date?
    /// Juegos corriendo ahora mismo → su pid. Lo mantiene RunningGamesWatcher.
    @Published private(set) var runningIDs: [String: pid_t] = [:]
    /// Se avisa al detectar que un juego arranca (aunque no se lanzara desde aquí).
    var onGameStarted: ((Game) -> Void)?
    /// Se avisa cuando un juego termina, con los segundos que duró la partida.
    var onGameFinished: ((Game, TimeInterval) -> Void)?

    private var storeURL: URL {
        URL(fileURLWithPath: FanConfig.appSupportDir()).appendingPathComponent("library.json")
    }
    private lazy var watcher = RunningGamesWatcher { [weak self] in self?.games ?? [] }
    /// Cuándo empezó cada partida en curso, para contabilizar el tiempo jugado.
    private var startedAt: [String: Date] = [:]

    private init() {
        load()
        if games.isEmpty { scan() } else { fetchAllMissingArtwork(onlyUntried: true) }
        watcher.onChange = { [weak self] in self?.updateRunning($0) }
        watcher.start()
    }

    /// Juego en primer plano de los que están corriendo (para el HUD y el título).
    var running: Game? {
        games.first { runningIDs[$0.id] != nil }
    }

    func isRunning(_ game: Game) -> Bool { runningIDs[game.id] != nil }

    /// Reconcilia el conjunto de juegos activos: arranca cronómetros para los
    /// nuevos y contabiliza el tiempo de los que acaban de cerrarse.
    private func updateRunning(_ found: [String: pid_t]) {
        let before = Set(runningIDs.keys)
        let now = Set(found.keys)

        for id in now.subtracting(before) {
            startedAt[id] = Date()
            if let game = games.first(where: { $0.id == id }) { onGameStarted?(game) }
        }

        for id in before.subtracting(now) {
            guard let game = games.first(where: { $0.id == id }) else {
                startedAt.removeValue(forKey: id); continue
            }
            let seconds = startedAt[id].map { Date().timeIntervalSince($0) } ?? 0
            startedAt.removeValue(forKey: id)
            if seconds > 30 {   // ignorar arranques fallidos
                var g = game
                g.playSeconds += seconds
                g.lastPlayed = Date()
                update(g)
            }
            onGameFinished?(game, seconds)
        }

        runningIDs = found
    }

    /// Trae al frente un juego que ya está corriendo.
    func activate(_ game: Game) {
        guard let pid = runningIDs[game.id] else { return }
        NSRunningApplication(processIdentifier: pid)?
            .activate(options: [.activateAllWindows])
    }

    // MARK: - Persistencia

    private func load() {
        guard let data = try? Data(contentsOf: storeURL),
              let decoded = try? JSONDecoder().decode([Game].self, from: data) else { return }
        games = decoded
        lastScan = (try? FileManager.default.attributesOfItem(atPath: storeURL.path)[.modificationDate]) as? Date
    }

    private func save() {
        try? FileManager.default.createDirectory(atPath: FanConfig.appSupportDir(),
                                                 withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(games) else { return }
        try? data.write(to: storeURL, options: .atomic)
    }

    // MARK: - Escaneo

    func scan() {
        guard !scanning else { return }
        scanning = true
        DispatchQueue.global(qos: .userInitiated).async {
            let found = GameScanner.scanAll()
            DispatchQueue.main.async { self.merge(found) }
        }
    }

    /// Funde el resultado del escaneo conservando el estado del usuario y
    /// descartando lo que ya no existe (salvo lo añadido a mano).
    private func merge(_ found: [Game]) {
        var byID = Dictionary(uniqueKeysWithValues: games.map { ($0.id, $0) })

        for var g in found {
            if let old = byID[g.id] {
                g.lastPlayed = old.lastPlayed
                g.playSeconds = old.playSeconds
                g.hidden = old.hidden
                g.year = old.year ?? g.year
                g.genre = old.genre ?? g.genre
                g.coverPath = old.coverPath ?? g.coverPath
                g.matchNote = old.matchNote ?? g.matchNote
                // El nombre editado a mano manda sobre el detectado.
                if old.addedManually { g.name = old.name }
                g.addedManually = old.addedManually
            }
            byID[g.id] = g
        }

        let foundIDs = Set(found.map(\.id))
        for (id, g) in byID where !foundIDs.contains(id) && !g.addedManually {
            // Detectado antes, ya no: se cayó el volumen externo o se desinstaló.
            if !g.exists { byID.removeValue(forKey: id) }
        }

        games = byID.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        scanning = false
        lastScan = Date()
        save()
        // Las carátulas se buscan solas para los juegos nuevos: el usuario no
        // tiene por qué acordarse de pulsar un botón para algo evidente.
        fetchAllMissingArtwork(onlyUntried: true)
    }

    // MARK: - Edición

    func add(path: String, source: GameSource, name: String? = nil) {
        let base = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        var g = Game(id: Game.makeID(path), name: name ?? base, source: source, path: path)
        g.addedManually = true
        if games.contains(where: { $0.id == g.id }) { return }
        games.append(g)
        games.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        save()
    }

    /// Panel para añadir un `.app`, `.exe` o binario suelto (emuladores, etc.).
    func addManually() {
        let panel = NSOpenPanel()
        panel.title = "Agregar juego o ejecutable"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // Lo añadido a mano se marca "Manual": es lo honesto, no sabemos de dónde
        // sale (emulador, lanzador propio, juego suelto). El usuario puede editarlo.
        add(path: url.path, source: .manual)
    }

    func update(_ game: Game) {
        guard let i = games.firstIndex(where: { $0.id == game.id }) else { return }
        games[i] = game
        save()
    }

    func remove(_ game: Game) {
        games.removeAll { $0.id == game.id }
        save()
    }

    /// Calcula el tamaño en disco en segundo plano (es caro: recorre carpetas).
    func computeSize(_ game: Game) {
        guard game.sizeBytes == nil else { return }
        let dir = (game.path as NSString).deletingLastPathComponent
        let target = game.path.hasSuffix(".app") ? game.path : dir
        DispatchQueue.global(qos: .utility).async {
            guard let size = GameScanner.directorySize(target) else { return }
            DispatchQueue.main.async {
                guard var g = self.games.first(where: { $0.id == game.id }) else { return }
                g.sizeBytes = size
                self.update(g)
            }
        }
    }

    // MARK: - Carátulas y metadatos

    /// Juegos a los que se les está buscando arte ahora mismo.
    @Published private(set) var fetchingArt: Set<String> = []
    /// Coincidencias dudosas que esperan que el usuario confirme.
    @Published private(set) var pendingMatches: [String: [SteamMatch]] = [:]

    private var coversDir: String {
        (FanConfig.appSupportDir() as NSString).appendingPathComponent("covers")
    }

    private func coverPath(for game: Game) -> String {
        (coversDir as NSString).appendingPathComponent("\(game.id).jpg")
    }

    /// Busca carátula y ficha de un juego.
    ///
    /// Si ya conocemos el appid (juegos de Steam) va directo y es fiable. Si no,
    /// se busca por nombre y **solo se aplica solo cuando la coincidencia es
    /// clara**; si es dudosa se guarda como sugerencia para que el usuario elija,
    /// porque emparejar por nombre falla (ver GameArtwork).
    func fetchArtwork(for game: Game, force: Bool = false) {
        guard !fetchingArt.contains(game.id) else { return }
        if !force, game.coverPath != nil { return }
        if !force, game.matchConfirmed { return }

        fetchingArt.insert(game.id)
        Task { @MainActor in
            defer { fetchingArt.remove(game.id) }

            var appID = game.artAppID ?? game.appID
            if appID == nil {
                let matches = await GameArtwork.search(game.name)
                if let best = matches.first, best.confident {
                    appID = best.appID
                } else {
                    // Dudoso: no se toca nada, se deja a elección del usuario.
                    pendingMatches[game.id] = matches
                    if var g = self.games.first(where: { $0.id == game.id }) {
                        g.matchNote = matches.isEmpty ? "Sin resultados en Steam"
                                                      : "Coincidencia por confirmar"
                        self.update(g)
                    }
                    return
                }
            }
            guard let appID else { return }
            await self.apply(appID: appID, to: game.id, confirmed: false)
        }
    }

    /// Aplica una coincidencia concreta: descarga arte y ficha.
    @MainActor
    func apply(appID: String, to gameID: String, confirmed: Bool) async {
        guard let game = games.first(where: { $0.id == gameID }) else { return }
        fetchingArt.insert(gameID)
        defer { fetchingArt.remove(gameID) }

        let path = coverPath(for: game)
        CoverCache.shared.forget(path)
        let saved = await GameArtwork.downloadCover(appID: appID, to: path)
        let details = await GameArtwork.details(appID: appID)

        guard var g = games.first(where: { $0.id == gameID }) else { return }
        g.artAppID = appID
        g.coverPath = saved
        g.year = details.year ?? g.year
        g.genre = details.genre ?? g.genre
        g.matchConfirmed = confirmed
        g.matchNote = saved == nil ? "Sin carátula en Steam" : (confirmed ? "Confirmada" : "Automática")
        update(g)
        pendingMatches.removeValue(forKey: gameID)
    }

    /// El usuario elige una coincidencia de la lista de sugerencias.
    func confirmMatch(_ match: SteamMatch, for game: Game) {
        Task { @MainActor in await apply(appID: match.appID, to: game.id, confirmed: true) }
    }

    /// Quita la carátula y los metadatos de un juego.
    func clearArtwork(for game: Game) {
        var g = game
        if let path = g.coverPath {
            CoverCache.shared.forget(path)
            try? FileManager.default.removeItem(atPath: path)
        }
        g.coverPath = nil; g.artAppID = nil; g.year = nil
        g.genre = nil; g.matchNote = nil; g.matchConfirmed = false
        update(g)
        pendingMatches.removeValue(forKey: g.id)
    }

    /// Busca arte para todo lo que no tenga, de uno en uno y con una pausa:
    /// son servidores ajenos y no hay prisa.
    ///
    /// `onlyUntried` salta los que ya se intentaron (tienen nota de resultado):
    /// así el barrido automático no machaca Steam en cada escaneo preguntando una
    /// y otra vez por un emulador que nunca va a estar ahí.
    func fetchAllMissingArtwork(onlyUntried: Bool = false) {
        let pending = games.filter {
            $0.coverPath == nil && !$0.matchConfirmed
                && (!onlyUntried || $0.matchNote == nil)
        }
        guard !pending.isEmpty else { return }
        Task { @MainActor in
            for game in pending {
                fetchArtwork(for: game)
                try? await Task.sleep(nanoseconds: 700_000_000)
            }
        }
    }

    // MARK: - Lanzar

    @discardableResult
    func launch(_ game: Game) -> String? {
        var g = game
        g.lastPlayed = Date()
        update(g)

        switch game.source {
        case .mac, .manual, .crossover, .wine:
            return open(path: game.shortcut ?? game.path)

        case .steamMac:
            guard let appID = game.appID else { return open(path: game.path) }
            NSWorkspace.shared.open(URL(string: "steam://run/\(appID)")!)
            return nil

        case .steamCrossover:
            return launchSteamInBottle(game)
        }
    }

    /// Entorno con el que se lanzan los juegos: activa el volcado por frame del
    /// Metal HUD, que es una variable de entorno y por tanto solo se puede poner
    /// en el momento del lanzamiento.
    private var launchEnvironment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        for (k, v) in MetalHUD.launchEnvironment { env[k] = v }
        return env
    }

    private func open(path: String) -> String? {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path) else {
            return "No se encuentra \(path)"
        }
        if path.hasSuffix(".app") {
            let config = NSWorkspace.OpenConfiguration()
            config.environment = launchEnvironment
            NSWorkspace.shared.openApplication(at: url, configuration: config)
            return nil
        }
        NSWorkspace.shared.open(url)
        return nil
    }

    /// El caso difícil: un juego concreto del Steam de un bottle. Intentamos
    /// enrutar `steam://run/<appid>` por la CLI de CrossOver; si no, abrimos el
    /// Steam del bottle y que el usuario elija (es el fallback documentado).
    private func launchSteamInBottle(_ game: Game) -> String? {
        guard let appID = game.appID, let bottle = game.bottle else {
            if let shortcut = game.shortcut { return open(path: shortcut) }
            return "Sin appid ni acceso directo del bottle: no hay por dónde lanzarlo."
        }
        let cli = "/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/bin/wine"
        if FileManager.default.isExecutableFile(atPath: cli) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: cli)
            p.environment = launchEnvironment
            p.arguments = ["--bottle", bottle, "--cx-app", "start.exe",
                           "steam://rungameid/\(appID)"]
            do {
                try p.run()
                return nil
            } catch {
                NSLog("CrossOver CLI falló: \(error)")
            }
        }
        if let shortcut = game.shortcut {
            _ = open(path: shortcut)
            return "No se pudo enrutar el appid; se abrió el Steam del bottle."
        }
        return "No se pudo lanzar: falta la CLI de CrossOver y el acceso directo del bottle."
    }

    func revealInFinder(_ game: Game) {
        NSWorkspace.shared.selectFile(game.path, inFileViewerRootedAtPath: "")
    }
}

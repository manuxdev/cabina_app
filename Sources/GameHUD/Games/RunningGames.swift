//
//  RunningGames.swift
//  Sabe qué juegos de la biblioteca están corriendo ahora mismo.
//
//  Dos caminos, porque no todos los juegos son apps de macOS:
//   - Apps nativas (.app): NSWorkspace las lista con su bundle, y avisa al abrir
//     y al cerrar sin sondear.
//   - Juegos bajo CrossOver/wine: no son apps de macOS, así que hay que mirar la
//     línea de comandos de los procesos y buscar su ejecutable.
//

import Foundation
import AppKit
import Combine

final class RunningGamesWatcher {
    /// Se avisa con el conjunto completo de juegos activos cada vez que cambia.
    var onChange: (([String: pid_t]) -> Void)?

    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var current: [String: pid_t] = [:]
    private var gamesProvider: () -> [Game]

    init(gamesProvider: @escaping () -> [Game]) {
        self.gamesProvider = gamesProvider
    }

    func start() {
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.evaluate()
            })
        }
        // Los procesos wine no generan notificaciones: hay que sondearlos.
        timer = Timer.scheduledTimer(withTimeInterval: 6.0, repeats: true) { [weak self] _ in
            self?.evaluate()
        }
        evaluate()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        for o in observers { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        observers.removeAll()
    }

    deinit { stop() }

    // MARK: - Evaluación

    private func evaluate() {
        let games = gamesProvider()
        guard !games.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async {
            let found = self.detect(games)
            DispatchQueue.main.async {
                guard found != self.current else { return }
                self.current = found
                self.onChange?(found)
            }
        }
    }

    private func detect(_ games: [Game]) -> [String: pid_t] {
        var out: [String: pid_t] = [:]

        // 1. Apps de macOS en ejecución, por ruta del bundle.
        let running = NSWorkspace.shared.runningApplications
        var bundlePaths: [String: pid_t] = [:]
        for app in running {
            guard let path = app.bundleURL?.path else { continue }
            bundlePaths[path] = app.processIdentifier
        }
        for game in games {
            for candidate in [game.path, game.shortcut].compactMap({ $0 })
            where candidate.hasSuffix(".app") {
                if let pid = bundlePaths[candidate] { out[game.id] = pid; break }
            }
        }

        // 2. Procesos sueltos (wine/CrossOver): buscar el ejecutable en el comando.
        // Se comparan bytes en minúsculas, no cadenas con locale: esto recorre
        // cientos de procesos y la búsqueda localizada costaba CPU medible.
        let needles: [(id: String, exe: [UInt8])] = games
            .filter { !$0.path.hasSuffix(".app") && out[$0.id] == nil }
            .compactMap { game in
                let exe = (game.path as NSString).lastPathComponent.lowercased()
                return exe.isEmpty ? nil : (game.id, Array(exe.utf8))
            }
        guard !needles.isEmpty else { return out }

        for line in processList() {
            guard let space = line.firstIndex(of: " ") else { continue }
            let pid = pid_t(line[line.startIndex..<space]) ?? 0
            let command = Array(line[line.index(after: space)...].lowercased().utf8)
            for n in needles where out[n.id] == nil {
                // El nombre del ejecutable aparece en el argumento que wine recibe.
                if contains(command, n.exe) { out[n.id] = pid }
            }
        }
        return out
    }

    private func contains(_ haystack: [UInt8], _ needle: [UInt8]) -> Bool {
        guard needle.count <= haystack.count, let first = needle.first else { return false }
        let limit = haystack.count - needle.count
        var i = 0
        while i <= limit {
            if haystack[i] == first {
                var j = 1
                while j < needle.count, haystack[i + j] == needle[j] { j += 1 }
                if j == needle.count { return true }
            }
            i += 1
        }
        return false
    }

    /// `ps` es la vía fiable para ver la línea de comandos de procesos ajenos
    /// (las APIs de proc_info exigen permisos que no tenemos sin sandbox roto).
    private func processList() -> [String] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-Axo", "pid=,command="]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do { try p.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard let text = String(data: data, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
    }
}

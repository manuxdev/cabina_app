//
//  GameWatcher.swift
//  Heurístico de respaldo: detecta un juego a PANTALLA COMPLETA con GPU alta que
//  no está en la biblioteca. Sirve para no dejar fuera lo no indexado.
//
//  No decide sobre el overlay: solo informa. La vía principal es la detección por
//  proceso de GameLibrary, que es exacta porque conocemos los ejecutables; este
//  heurístico se equivoca con facilidad (cualquier app a pantalla completa que
//  use la GPU) y por eso no manda.
//

import AppKit

final class GameWatcher {
    /// Cambia cuando aparece o desaparece un juego "ajeno" (no indexado).
    var onForeignGameChange: ((Bool) -> Void)?
    var gpuProvider: (() -> Double?)?
    /// Los juegos de la biblioteca ya los detecta GameLibrary: aquí se ignoran.
    var isKnownGame: ((pid_t) -> Bool)?

    private let gpuThreshold: Double = 20   // % de GPU para considerar "juego"
    private var observer: NSObjectProtocol?
    private var timer: Timer?
    private var lastState: Bool? = nil
    private var gpuHistory: [Double] = []   // últimas muestras (la GPU oscila/cae a 0)

    func start() {
        let nc = NSWorkspace.shared.notificationCenter
        observer = nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                  object: nil, queue: .main) { [weak self] _ in
            self?.evaluate()
        }
        // Sondeo periódico: el fullscreen y la GPU pueden tardar tras lanzar el juego.
        timer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.evaluate()
        }
        evaluate()
    }

    /// Re-evalúa de inmediato (al cambiar ajustes).
    func evaluateFrontmost() { evaluate() }

    private func evaluate() {
        // Pico de GPU de las últimas ~10 s (la lectura instantánea cae a 0 a ratos).
        let gpuNow = gpuProvider?() ?? 0
        gpuHistory.append(gpuNow)
        if gpuHistory.count > 5 { gpuHistory.removeFirst() }
        let gpuPeak = gpuHistory.max() ?? 0

        guard let isGame = isFrontmostGame(gpuPeak: gpuPeak) else { return } // nil = nuestra app

        if isGame != lastState {
            lastState = isGame
            onForeignGameChange?(isGame)
        }
    }

    /// nil si el frente es nuestra propia app (no cambiar el estado).
    private func isFrontmostGame(gpuPeak: Double) -> Bool? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return false }
        if app.bundleIdentifier == Bundle.main.bundleIdentifier { return nil }

        // Si ya lo conoce la biblioteca, que lo gestione ella (es más fiable).
        if isKnownGame?(app.processIdentifier) == true { return false }

        // Override manual: si está en la lista, cuenta como juego.
        if let id = app.bundleIdentifier, AppSettings.shared.gameBundleIDs.contains(id) {
            return true
        }

        // Automático: pantalla completa + pico de GPU alto.
        return isFrontmostFullscreen(pid: app.processIdentifier) && gpuPeak >= gpuThreshold
    }

    /// ¿Alguna ventana de este proceso cubre (casi) una pantalla entera?
    /// Tolerante: cuenta si cubre ≥ 95 % del ancho y alto de alguna pantalla.
    private func isFrontmostFullscreen(pid: pid_t) -> Bool {
        let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let infos = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }
        let screenSizes = NSScreen.screens.map { $0.frame.size }

        for info in infos {
            guard let owner = info[kCGWindowOwnerPID as String] as? pid_t, owner == pid else { continue }
            guard let b = info[kCGWindowBounds as String] as? [String: Any],
                  let w = b["Width"] as? Double, let h = b["Height"] as? Double else { continue }
            for s in screenSizes where s.width > 0 && s.height > 0 {
                if w >= Double(s.width) * 0.95, h >= Double(s.height) * 0.95 {
                    return true
                }
            }
        }
        return false
    }

    deinit {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        timer?.invalidate()
    }
}

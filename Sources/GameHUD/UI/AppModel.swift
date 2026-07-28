//
//  AppModel.swift
//  Estado compartido por la ventana principal, el popover y el overlay.
//  Es el único sitio que conoce a la vez las métricas, el FPS, la biblioteca y
//  los perfiles; las vistas se limitan a leerlo.
//

import SwiftUI
import Combine
import GameHUDCore

enum Screen: String, CaseIterable, Identifiable {
    case library, panel, perf, bench, fan, profiles, hud
    var id: String { rawValue }

    var title: String {
        switch self {
        case .library: return "Juegos"
        case .panel: return "Panel"
        case .perf: return "Rendimiento"
        case .bench: return "Benchmark"
        case .fan: return "Ventiladores"
        case .profiles: return "Perfiles de juego"
        case .hud: return "Overlay y HUD"
        }
    }
}

final class AppModel: ObservableObject {
    let metrics: MetricsEngine
    let fps = FPSEngine()
    let library = GameLibrary.shared
    let profiles = ProfileStore.shared
    let bench = BenchStore.shared
    let curves = CurveLibrary.shared
    let appearance = Appearance.shared

    @Published var screen: Screen = .panel
    @Published var overlayVisible = true
    @Published var daemonInstalled = DaemonInstaller.isInstalled
    /// El daemon instalado no entiende todo lo que esta app le pide.
    @Published var daemonNeedsUpdate = DaemonInstaller.needsUpdate
    @Published var fanMode: FanMode = .auto
    /// Sube cada vez que la curva cambia desde fuera del editor (presets, importar,
    /// cambio de modo): el editor la recarga al verlo.
    @Published var curveRevision = 0
    /// Aviso puntual mostrado en la barra superior (lanzamiento fallido, etc.).
    @Published var notice: String?

    /// Un juego a pantalla completa con GPU alta que NO está en la biblioteca.
    /// Complementa a la detección por proceso para no dejar fuera lo no indexado.
    @Published var foreignGameActive = false

    // Acciones que solo el AppDelegate puede cumplir (tocan AppKit).
    var toggleOverlayAction: (() -> Void)?
    var setOverlayVisibleAction: ((Bool) -> Void)?
    var installDaemonAction: (() -> Void)?
    var quitAction: (() -> Void)?

    private var bag = Set<AnyCancellable>()

    init(metrics: MetricsEngine) {
        self.metrics = metrics
        fanMode = FanMode.current
        clearStaleBoost()
        fps.tempProvider = { [weak self] in self?.metrics.temp }
        fps.gameNameProvider = { [weak self] in self?.activeGameName }
        fps.onRunFinished = { [weak self] run in
            DispatchQueue.main.async {
                self?.screen = .bench
                if AppSettings.shared.benchAutoCSV { BenchStore.shared.exportCSV(run) }
            }
        }

        // Un juego detectado (lanzado desde aquí o no) aplica su perfil solo, y al
        // cerrarse deja su sesión anotada en el historial del perfil.
        library.onGameStarted = { [weak self] game in
            self?.applyProfile(for: game)
            self?.syncOverlayWithGameState()
        }
        library.onGameFinished = { [weak self] game, seconds in
            guard let self else { return }
            self.syncOverlayWithGameState()
            guard seconds > 30 else { return }
            if self.fps.recording { self.fps.finishRecording() }
            self.profiles.record(gameID: game.id, seconds: seconds,
                                 avgFPS: self.fps.live.avgFPS,
                                 throttlePercent: self.sessionThrottlePercent)
        }

        // Republicar los cambios de los sub-modelos: SwiftUI observa AppModel.
        for pub in [metrics.objectWillChange.eraseToAnyPublisher(),
                    fps.objectWillChange.eraseToAnyPublisher(),
                    library.objectWillChange.eraseToAnyPublisher(),
                    profiles.objectWillChange.eraseToAnyPublisher(),
                    bench.objectWillChange.eraseToAnyPublisher(),
                    curves.objectWillChange.eraseToAnyPublisher(),
                    appearance.objectWillChange.eraseToAnyPublisher()] {
            pub.receive(on: RunLoop.main)
                .sink { [weak self] in self?.objectWillChange.send() }
                .store(in: &bag)
        }
    }

    var theme: Theme { appearance.theme }

    /// Porcentaje de la sesión con throttling detectado, según la línea de tiempo.
    var sessionThrottlePercent: Double {
        let total = metrics.tempHistory.count
        guard total > 0 else { return 0 }
        let throttled = metrics.throttleSpans.reduce(0) { $0 + $1.count }
        return Double(throttled) / Double(total) * 100
    }

    /// Nombre a mostrar del juego activo: el proceso que está presentando frames,
    /// o el último lanzado desde la biblioteca.
    var activeGameName: String? {
        if let g = library.running { return g.name }
        if fps.receiving, !fps.process.isEmpty { return fps.process }
        return nil
    }

    var activeGame: Game? { library.running }

    /// ¿Hay algún juego en marcha? La vía principal es la detección por proceso de
    /// la biblioteca, que es exacta porque conocemos los ejecutables; el heurístico
    /// de pantalla completa + GPU solo cubre lo que no está indexado.
    var gameIsRunning: Bool {
        !library.runningIDs.isEmpty || foreignGameActive
    }

    /// Aplica la regla «overlay solo con un juego en marcha».
    func syncOverlayWithGameState() {
        guard AppSettings.shared.overlayOnlyInGame else { return }
        setOverlayVisibleAction?(gameIsRunning)
    }

    /// Al desactivar la regla, el overlay vuelve a ser siempre visible.
    func overlayRuleChanged() {
        if AppSettings.shared.overlayOnlyInGame {
            syncOverlayWithGameState()
        } else {
            setOverlayVisibleAction?(true)
        }
    }

    /// Texto de estado del pie de la barra lateral.
    var statusText: String {
        if !daemonInstalled { return "Servicio no instalado" }
        if metrics.throttling { return "Throttling térmico" }
        if fps.recording { return "Grabando corrida" }
        if fps.receiving { return "Capturando FPS" }
        return "Todo en orden"
    }

    var statusNote: String {
        if !daemonInstalled {
            return "El control de ventilador necesita el servicio root. Instálalo desde Ventiladores."
        }
        if metrics.throttling {
            return "El consumo cae con la temperatura alta. Sube la curva o baja los ajustes."
        }
        if fps.recording {
            return "Corrida en curso: \(Fmt.duration(fps.recordingElapsed))"
        }
        if fps.receiving { return "Leyendo metal-HUD de \(fps.process)" }
        return "Ventilador en \(fanMode.label.lowercased()) · sesión \(Fmt.duration(Date().timeIntervalSince(metrics.sessionStart)))"
    }

    var statusColor: Color {
        if !daemonInstalled { return theme.warn }
        if metrics.throttling { return theme.bad }
        return theme.good
    }

    // MARK: - Acciones

    func setFanMode(_ mode: FanMode) {
        fanMode = mode
        mode.apply()
        // Silencio y Máximo usan su propio preset: la curva mostrada cambia.
        curveRevision += 1
    }

    /// Curva que el daemon está aplicando de verdad con el modo actual.
    func effectiveCurve(min lo: Double, max hi: Double) -> FanCurve {
        switch fanMode {
        case .quiet: return .quiet(min: lo, max: hi)
        case .turbo: return .turbo(min: lo, max: hi)
        case .auto, .curve:
            return FanConfig.readCurve() ?? .recommended(min: lo, max: hi)
        }
    }

    /// Solo se edita la curva propia. En Auto manda macOS y en los presets la
    /// curva es fija, así que en esos casos el editor es de solo lectura.
    var curveIsEditable: Bool { fanMode == .curve }

    /// El boost (ventilador al máximo durante unos minutos) se retiró: era un
    /// botón demasiado fácil de pulsar para lo que hace. Si quedó un estado de
    /// boost guardado de una versión anterior, se deshace al arrancar para que
    /// nadie se quede con el ventilador a tope sin forma de pararlo desde la app.
    private func clearStaleBoost() {
        guard FanConfig.readControlState().mode == .boost else { return }
        FanConfig.writeControlState(ControlState(mode: .curve))
        fanMode = FanMode.current
    }

    func launch(_ game: Game) {
        if let error = library.launch(game) {
            notice = error
        } else {
            notice = nil
        }
        // El perfil se aplica aquí y también al detectar el proceso; applyProfile
        // descarta la repetición.
        applyProfile(for: game)
    }

    /// Aplica el perfil del juego: curva, overlay, Metal HUD y captura.
    /// Se llama tanto al lanzar desde la biblioteca como al detectar el proceso,
    /// así que se ignora la repetición inmediata para no aplicarlo dos veces.
    func applyProfile(for game: Game) {
        if let last = lastProfileApplied, last.id == game.id,
           Date().timeIntervalSince(last.at) < 30 { return }
        lastProfileApplied = (game.id, Date())

        let p = profiles.profile(for: game.id)
        guard p.enabled else { return }
        setFanMode(p.fanMode)
        if p.enableMetalHUD { MetalHUD.setEnabled(true) }
        if p.showOverlay, !overlayVisible { toggleOverlayAction?() }
        if p.startCapture { beginCaptureWhenReady() }
    }

    private var lastProfileApplied: (id: String, at: Date)?
    private var captureWaitTimer: Timer?

    /// Un juego tarda en cargar: en vez de mirar una sola vez a los 10 s, se
    /// espera a que lleguen frames y se graba en cuanto aparecen.
    private func beginCaptureWhenReady() {
        fps.start()
        captureWaitTimer?.invalidate()
        let deadline = Date().addingTimeInterval(120)
        captureWaitTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            if self.fps.recording { timer.invalidate(); return }
            if self.fps.receiving {
                self.fps.startRecording()
                timer.invalidate()
            } else if Date() > deadline {
                self.notice = "La captura no recibió frames del juego."
                timer.invalidate()
            }
        }
    }

    func refreshDaemonState() {
        daemonInstalled = DaemonInstaller.isInstalled
        daemonNeedsUpdate = DaemonInstaller.needsUpdate
    }
}

//
//  FPSEngine.swift
//  Convierte el chorro de frametimes del Metal HUD en las cifras que la app enseña:
//  FPS instantáneo, media, 1 % low, 0.1 % low, frametime máximo y stutters.
//
//  El log entrega ráfagas de frames muy seguidas; acumulamos en la cola del lector y
//  publicamos a ~10 Hz para no saturar SwiftUI.
//

import Foundation
import Combine

/// Estadísticas de un conjunto de frames. Criterio (estilo CapFrameX):
///  - 1 % low  = FPS medio del 1 % de frames más lentos.
///  - stutter  = frame que tarda más del doble que la media.
struct FrameStats: Equatable, Codable {
    var frames: Int = 0
    var avgFPS: Double = 0
    var low1: Double = 0
    var low01: Double = 0
    var ftAvgMs: Double = 0
    var ftMaxMs: Double = 0
    var stutters: Int = 0

    // Cifras que se pueden calcular SIN los tiempos por frame, a partir de las
    // lecturas del HUD (~2/s). Opcionales para no romper las corridas guardadas
    // antes de existir (una propiedad opcional que falta decodifica como nil).
    /// Peor y mejor lectura de FPS de la sesión o corrida.
    var minFPS: Double?
    var maxFPS: Double?
    /// Porcentaje de lecturas por debajo del 80 % de la media: caídas notables.
    var dipPercent: Double?

    static let empty = FrameStats()
    var isEmpty: Bool { frames == 0 }

    /// Las cifras que exigen tiempo por frame solo existen si el sistema no los
    /// redactó. `ftMaxMs` es el testigo: sin datos por frame se queda en 0.
    var hasPerFrameDetail: Bool { ftMaxMs > 0 }

    init() {}

    /// Estadísticas cuando el sistema redacta los tiempos por frame. El FPS medio
    /// sale de contar frames reales contra tiempo real, así que es exacto; lo que
    /// no se puede calcular (lows, frametime máximo, stutters) se queda en cero
    /// para que la interfaz lo muestre como no disponible en vez de inventarlo.
    init(totalFrames: Int, duration: TimeInterval, samples: [Double]) {
        guard totalFrames > 0, duration > 0 else { return }
        frames = totalFrames
        avgFPS = Double(totalFrames) / duration
        ftAvgMs = avgFPS > 0 ? 1000 / avgFPS : 0

        let valid = samples.filter { $0 > 0 }
        guard !valid.isEmpty else { return }
        minFPS = valid.min()
        maxFPS = valid.max()
        // "Caída" = lectura por debajo del 80 % de la media. No es un 1 % low
        // (haría falta frame a frame), pero sí dice si el ritmo se rompe.
        let threshold = avgFPS * 0.8
        let dips = valid.reduce(0) { $0 + ($1 < threshold ? 1 : 0) }
        dipPercent = Double(dips) / Double(valid.count) * 100
    }

    init(frametimesMs ft: [Double]) {
        guard !ft.isEmpty else { return }
        frames = ft.count
        let total = ft.reduce(0, +)
        ftAvgMs = total / Double(frames)
        avgFPS = ftAvgMs > 0 ? 1000 / ftAvgMs : 0

        let sorted = ft.sorted()                     // ascendente: los lentos al final
        ftMaxMs = sorted[sorted.count - 1]
        low1 = Self.lowAvg(sorted, fraction: 0.01)
        low01 = Self.lowAvg(sorted, fraction: 0.001)

        let stutterLimit = ftAvgMs * 2
        stutters = ft.reduce(0) { $0 + ($1 > stutterLimit ? 1 : 0) }
    }

    /// FPS medio del `fraction` de frames más lentos (mínimo 1 frame).
    private static func lowAvg(_ sortedAsc: [Double], fraction: Double) -> Double {
        let n = Swift.max(1, Int(Double(sortedAsc.count) * fraction))
        let slowest = sortedAsc.suffix(n)
        let avg = slowest.reduce(0, +) / Double(n)
        return avg > 0 ? 1000 / avg : 0
    }
}

final class FPSEngine: ObservableObject {
    // Estado en vivo
    @Published private(set) var fps: Double = 0            // suavizado, para el HUD
    @Published private(set) var frametimeMs: Double = 0
    @Published private(set) var memoryMB: Double = 0
    /// Memoria asignada en la GPU que reporta el HUD.
    @Published private(set) var deviceMemoryMB: Double = 0
    /// Primera lectura de memoria del proceso actual: la referencia para medir
    /// el crecimiento (las fugas de la capa de traducción no bajan nunca).
    @Published private(set) var memoryBaselineMB: Double = 0
    @Published private(set) var process: String = ""
    @Published private(set) var pid: Int = 0
    @Published private(set) var active = false             // el stream está corriendo
    @Published private(set) var receiving = false          // además llegan frames
    @Published private(set) var live: FrameStats = .empty  // ventana móvil reciente
    @Published private(set) var series: [Double] = []      // frametimes para la gráfica
    @Published private(set) var totalFrames: Int = 0

    // Grabación (benchmark)
    @Published private(set) var recording = false
    @Published private(set) var recordingElapsed: TimeInterval = 0
    @Published private(set) var recordingStats: FrameStats = .empty

    /// Temperatura máxima observada durante la grabación (la aporta MetricsEngine).
    var tempProvider: (() -> Double?)?
    /// Nombre del juego activo, para etiquetar la corrida.
    var gameNameProvider: (() -> String?)?
    /// Se avisa al terminar una grabación para que la UI salte al benchmark.
    var onRunFinished: ((BenchRun) -> Void)?

    private let log = MetalHUDLog()
    private let lock = NSLock()
    private var pending: [Double] = []            // frames aún no publicados
    private var window: [Double] = []             // ventana móvil (últimos N frames)
    private var recBuffer: [Double] = []          // frames de la corrida en curso
    private var recStart: Date?
    private var recMaxTemp: Double = 0
    private var recGame: String = "Sesión"
    private var lastFrameAt: Date?
    private var pubTimer: Timer?
    private var smoothedFPS: Double = 0
    /// Último (número de frame, instante) para calcular el FPS por diferencia.
    private var lastCounter: (frame: Int, at: Date)?
    /// FPS medido por mensaje, para la gráfica cuando no hay datos por frame.
    private var counterSeries: [Double] = []
    /// (frames, segundos) de los últimos ~60 s, para la media en vivo.
    private var counterWindow: [(frames: Int, seconds: Double)] = []
    /// Acumulado de la corrida en curso cuando no hay datos por frame.
    private var recCounterFrames = 0
    private var recCounterSeconds: TimeInterval = 0
    private var recCounterSeries: [Double] = []

    private let windowLimit = 5000                // ~80 s a 60 fps
    private let seriesPoints = 240                // resolución de la gráfica en vivo

    // MARK: - Ciclo de vida

    /// Segundos escuchando sin recibir un solo frame (para avisar con criterio).
    var secondsWithoutFrames: TimeInterval? {
        guard active, lastFrameAt == nil, let since = startedAt else { return nil }
        return Date().timeIntervalSince(since)
    }
    private var startedAt: Date?

    func start() {
        guard !active else { return }
        MetalHUD.setEnabled(true)
        // Dos vías, porque Apple documenta ambas y ninguna es redundante:
        //  - clave de defaults `MetalHudLoggingEnabled` (global);
        //  - variables de entorno, que solo se pueden inyectar al lanzar el juego
        //    (desde la biblioteca) o a nivel de sesión con `launchctl setenv`.
        // En los dos casos solo afecta a lo que arranque DESPUÉS.
        MetalHUD.setLoggingEnabled(true)
        MetalHUD.setGlobalLogging(true)
        startedAt = Date()

        log.onSample = { [weak self] s in self?.ingest(s) }
        log.start(pid: nil)
        active = true

        pubTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            self?.publish()
        }
    }

    func stop() {
        log.stop()
        pubTimer?.invalidate(); pubTimer = nil
        active = false
        receiving = false
        if recording { _ = finishRecording() }
    }

    func toggle() { active ? stop() : start() }


    // MARK: - Entrada de datos (cola del lector de log)

    private func ingest(_ s: FPSSample) {
        lock.lock()
        // Si el campo por frame llega redactado, `frametimesMs` viene vacío y el
        // FPS sale del incremento del número de frame entre mensajes.
        pending.append(contentsOf: s.frametimesMs)
        if recording { recBuffer.append(contentsOf: s.frametimesMs) }
        lock.unlock()

        DispatchQueue.main.async {
            self.applyCounters(s)
        }
    }

    /// FPS medio real a partir de (Δframes / Δtiempo) entre dos mensajes del HUD.
    /// Funciona aunque los tiempos por frame estén redactados.
    private func applyCounters(_ s: FPSSample) {
        if pid != s.pid {
            // Proceso nuevo: reiniciar referencias.
            memoryBaselineMB = s.memoryMB
            lastCounter = nil
            smoothedFPS = 0
        } else if s.memoryMB > 0, memoryBaselineMB == 0 {
            memoryBaselineMB = s.memoryMB
        }
        pid = s.pid
        process = s.process
        memoryMB = s.memoryMB
        deviceMemoryMB = s.deviceMemoryMB

        if let last = lastCounter {
            let frames = Double(s.frameNumber - last.frame)
            let seconds = s.timestamp.timeIntervalSince(last.at)
            // Descartar saltos absurdos (reinicio del contador, mensajes fuera de orden).
            if frames > 0, seconds > 0.05, seconds < 10 {
                let measured = frames / seconds
                smoothedFPS = smoothedFPS == 0 ? measured : smoothedFPS * 0.6 + measured * 0.4
                fps = smoothedFPS
                frametimeMs = smoothedFPS > 0 ? 1000 / smoothedFPS : 0
                totalFrames += Int(frames)
                counterSeries.append(measured)
                if counterSeries.count > seriesPoints {
                    counterSeries.removeFirst(counterSeries.count - seriesPoints)
                }
                // Ventana móvil para la media en vivo (últimos ~60 s).
                counterWindow.append((Int(frames), seconds))
                var span = counterWindow.reduce(0) { $0 + $1.seconds }
                while span > 60, counterWindow.count > 1 {
                    span -= counterWindow.removeFirst().seconds
                }
                // Acumulado de la corrida en curso.
                if recording {
                    recCounterFrames += Int(frames)
                    recCounterSeconds += seconds
                    recCounterSeries.append(measured)
                }
            }
        }
        lastCounter = (s.frameNumber, s.timestamp)
        lastFrameAt = Date()
    }

    // MARK: - Publicación a la UI (main, 10 Hz)

    private func publish() {
        lock.lock()
        let batch = pending
        pending.removeAll(keepingCapacity: true)
        if !batch.isEmpty {
            window.append(contentsOf: batch)
            if window.count > windowLimit { window.removeFirst(window.count - windowLimit) }
        }
        let win = window
        let recCount = recBuffer.count
        let hasPerFrame = !win.isEmpty
        lock.unlock()

        // Recalcular estadísticas es caro (ordena hasta 5000 frametimes), así que
        // se hace 2 veces por segundo y solo si han llegado datos nuevos.
        let now = Date()
        let due = now.timeIntervalSince(lastStatsAt) >= 0.5
        if !batch.isEmpty, due {
            lastStatsAt = now
            live = FrameStats(frametimesMs: win)
            series = Self.decimate(win, to: seriesPoints)
        } else if !hasPerFrame, due, !counterSeries.isEmpty {
            // Sin datos por frame: la media SÍ se puede calcular (frames reales
            // contra tiempo real) y la gráfica usa el frametime medio de cada
            // mensaje. Menos resolución, pero cifras reales.
            lastStatsAt = now
            let frames = counterWindow.reduce(0) { $0 + $1.frames }
            let seconds = counterWindow.reduce(0) { $0 + $1.seconds }
            live = FrameStats(totalFrames: frames, duration: seconds, samples: counterSeries)
            series = counterSeries.map { $0 > 0 ? 1000 / $0 : 0 }
        }

        // "Recibiendo" decae si el juego deja de presentar frames.
        let fresh = lastFrameAt.map { now.timeIntervalSince($0) < 3 } ?? false
        if receiving != fresh { receiving = fresh }
        if !fresh, fps != 0 { fps = 0 }

        if recording, let start = recStart {
            recordingElapsed = now.timeIntervalSince(start)
            if let t = tempProvider?() { recMaxTemp = max(recMaxTemp, t) }
            if due {
                if recCount > 0 {
                    lock.lock(); let snapshot = recBuffer; lock.unlock()
                    recordingStats = FrameStats(frametimesMs: snapshot)
                } else if recCounterFrames > 0 {
                    recordingStats = FrameStats(totalFrames: recCounterFrames,
                                                duration: recCounterSeconds,
                                                samples: recCounterSeries)
                }
            }
            // Corte automático al llegar a la duración objetivo.
            let target = AppSettings.shared.benchDuration
            if target > 0, recordingElapsed >= target { _ = finishRecording() }
        }
    }

    private var lastStatsAt = Date.distantPast

    /// Reduce una serie larga a `n` puntos quedándose con el frametime MÁXIMO de
    /// cada tramo: así los picos (stutters) no desaparecen al decimar.
    static func decimate(_ values: [Double], to n: Int) -> [Double] {
        guard values.count > n, n > 0 else { return values }
        let bucket = Double(values.count) / Double(n)
        return (0..<n).map { i in
            let lo = Int(Double(i) * bucket)
            let hi = Swift.min(values.count, Swift.max(lo + 1, Int(Double(i + 1) * bucket)))
            return values[lo..<hi].max() ?? 0
        }
    }

    // MARK: - Grabación

    /// Segundos que faltan para que empiece la grabación (0 = no hay cuenta atrás).
    @Published private(set) var countdown: Int = 0
    private var countdownTimer: Timer?

    /// Cuenta atrás antes de grabar, para dar tiempo a volver al juego y
    /// colocarse donde se quiera medir.
    func startRecordingAfterCountdown(seconds: Int = 5) {
        guard !recording, countdown == 0 else { return }
        if !active { start() }
        countdown = seconds
        countdownTimer?.invalidate()
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            self.countdown -= 1
            if self.countdown <= 0 {
                timer.invalidate()
                self.countdown = 0
                self.startRecording()
            }
        }
    }

    func cancelCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        countdown = 0
    }

    func startRecording() {
        guard !recording else { return }
        cancelCountdown()
        if !active { start() }
        lock.lock(); recBuffer.removeAll(); lock.unlock()
        recCounterFrames = 0
        recCounterSeconds = 0
        recCounterSeries.removeAll()
        recStart = Date()
        recMaxTemp = tempProvider?() ?? 0
        recGame = gameNameProvider?() ?? (process.isEmpty ? "Sesión" : process)
        recordingStats = .empty
        recordingElapsed = 0
        recording = true
    }

    @discardableResult
    func finishRecording() -> BenchRun? {
        guard recording, let start = recStart else { return nil }
        recording = false
        lock.lock(); var frames = recBuffer; recBuffer.removeAll(); lock.unlock()
        let duration = Date().timeIntervalSince(start)
        recStart = nil

        // Descartar el arranque: los primeros segundos incluyen carga de shaders.
        let warmup = AppSettings.shared.benchWarmup
        if warmup > 0, duration > warmup, !frames.isEmpty {
            let drop = Int(Double(frames.count) * (warmup / duration))
            if drop < frames.count { frames.removeFirst(drop) }
        }

        // Dos caminos según lo que el sistema nos haya dejado ver. Antes solo
        // existía el primero, así que con los tiempos por frame redactados no se
        // guardaba NUNCA una corrida y Benchmark quedaba siempre vacío.
        let stats: FrameStats
        let series: [Double]
        if frames.count > 10 {
            stats = FrameStats(frametimesMs: frames)
            series = Self.decimate(frames, to: 600)
        } else if recCounterFrames > 0, recCounterSeconds > 1 {
            stats = FrameStats(totalFrames: recCounterFrames,
                               duration: recCounterSeconds, samples: recCounterSeries)
            series = recCounterSeries.map { $0 > 0 ? 1000 / $0 : 0 }
        } else {
            return nil   // ni un dato: no se inventa una corrida vacía
        }

        let run = BenchRun(id: UUID(), game: recGame, date: start, preset: "—",
                           duration: duration, stats: stats, maxTemp: recMaxTemp,
                           series: series)
        BenchStore.shared.add(run)
        onRunFinished?(run)
        return run
    }

    func toggleRecording() { recording ? finishRecording().map { _ in } ?? () : startRecording() }
}

//
//  MetricsEngine.swift
//  Publica métricas reales a la vista. Fase 1: CPU% + temperatura (SMC).
//  En fase 2 se añaden GPU/RAM/vatios reusando los readers de Stats.
//

import Foundation
import Combine
import GameHUDCore

final class MetricsEngine: ObservableObject {
    @Published var cpuUsage: Double = 0       // 0–100
    @Published var gpuUsage: Double? = nil    // 0–100
    @Published var cpuTemp: Double? = nil     // °C
    @Published var gpuTemp: Double? = nil     // °C
    @Published var ramUsedGB: Double = 0
    @Published var ramTotalGB: Double = 0
    @Published var ramPercent: Double = 0
    @Published var fanRPM: Double? = nil      // ventilador principal
    @Published var watts: Double? = nil       // potencia total
    @Published var targetRPM: Double? = nil   // rpm objetivo según la curva

    // Historial para las gráficas (una muestra por tick, ~últimos 4 min a 1 s).
    @Published private(set) var cpuHistory: [Double] = []
    @Published private(set) var gpuHistory: [Double] = []
    @Published private(set) var tempHistory: [Double] = []
    @Published private(set) var fanHistory: [Double] = []
    @Published private(set) var wattsHistory: [Double] = []
    /// Tramos (índice inicio, índice fin) en los que se detectó throttling.
    @Published private(set) var throttleSpans: [ClosedRange<Int>] = []
    // Al refrescar más rápido, el mismo número de muestras cubre menos tiempo:
    // se amplía para que la línea térmica siga mostrando una ventana útil
    // (4 min a 0,5 s). Son ~23 KB en total.
    private let historyLimit = 480

    // Resumen de la sesión en curso
    @Published private(set) var sessionStart = Date()
    @Published private(set) var peakTemp: Double = 0
    @Published private(set) var peakRPM: Double = 0
    @Published private(set) var peakWatts: Double = 0

    /// Velocidad del ventilador en % sobre el máximo, contando desde 0 rpm.
    ///
    /// Medirlo sobre el rango mín-máx daba 0-2 % con el ventilador en su mínimo
    /// (que ya son ~1000 rpm y se oyen): parecía parado cuando no lo está.
    var fanPercent: Double? {
        guard let rpm = fanRPM, fanMax > 0 else { return nil }
        return Swift.min(Swift.max(rpm / fanMax * 100, 0), 100)
    }

    /// Temperatura actual relevante = la mayor entre CPU y GPU.
    var temp: Double? {
        let t = Swift.max(cpuTemp ?? 0, gpuTemp ?? 0)
        return t > 0 ? t : nil
    }

    /// Throttling probable: caliente de verdad y con el consumo cayendo.
    var throttling: Bool {
        guard let t = temp, t >= 95 else { return false }
        guard wattsHistory.count >= 6 else { return false }
        let recent = wattsHistory.suffix(3).reduce(0, +) / 3
        let before = wattsHistory.suffix(6).prefix(3).reduce(0, +) / 3
        return before > 0 && recent < before * 0.85
    }

    /// Curva que macOS está aplicando de verdad, deducida de lo medido en esta
    /// sesión: se agrupan las lecturas por tramos de temperatura y se promedia el
    /// rpm de cada tramo. No es una curva inventada: es el comportamiento
    /// observado en esta máquina.
    func observedCurve(bucket: Double = 5) -> [FanCurvePoint] {
        guard tempHistory.count == fanHistory.count, tempHistory.count > 4 else { return [] }
        var sums: [Int: (total: Double, count: Int)] = [:]
        for (temp, rpm) in zip(tempHistory, fanHistory) where temp > 0 && rpm > 0 {
            let key = Int((temp / bucket).rounded(.down))
            let prev = sums[key] ?? (0, 0)
            sums[key] = (prev.total + rpm, prev.count + 1)
        }
        return sums.keys.sorted().map { key in
            let entry = sums[key]!
            return FanCurvePoint(temp: (Double(key) + 0.5) * bucket,
                                 rpm: entry.total / Double(entry.count))
        }
    }

    func resetSession() {
        sessionStart = Date()
        peakTemp = 0; peakRPM = 0; peakWatts = 0
        cpuHistory = []; gpuHistory = []; tempHistory = []
        fanHistory = []; wattsHistory = []; throttleSpans = []
    }

    // Límites del ventilador (con fallback razonable si el SMC no los expone).
    private(set) var fanMin: Double = 1000
    private(set) var fanMax: Double = 5000

    // Umbral de calor a partir del cual el aviso del ventilador es relevante.
    let hotTemp: Double = 80

    // Curva editada gráficamente (archivo compartido que también lee el daemon).
    var fanCurve: FanCurve { FanConfig.readCurve() ?? .recommended(min: fanMin, max: fanMax) }

    private var smoothedTemp: Double = 0   // EMA para el objetivo mostrado
    private var timer: Timer?
    private let cpu = CPUUsageReader()
    private let gpu = GPUReader()
    private let ram = RAMReader()
    private let smc = SMC()

    func start() {
        smc.open()
        if let lim = smc.fanLimits() {
            fanMin = lim.min
            fanMax = lim.max
        }
        startTimer()
        tick()
    }

    private func startTimer() {
        timer?.invalidate()
        // Suelo de 0,2 s: por debajo, las lecturas del SMC empiezan a costar más
        // de lo que aportan (los sensores no cambian tan rápido).
        let interval = max(0.2, AppSettings.shared.refreshInterval)
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.tick()
        }
    }

    /// Reinicia el temporizador (al cambiar el intervalo en Ajustes).
    func restartTimer() { startTimer() }

    func stop() {
        timer?.invalidate()
        timer = nil
        smc.close()
    }

    private func tick() {
        let cpuU = cpu.usage()
        let gpuU = gpu.usage()
        let temps = smc.temperatures()
        let fans = smc.fanRPMs()
        let w = smc.power()
        let r = ram.usage()

        DispatchQueue.main.async {
            self.cpuUsage = cpuU
            self.gpuUsage = gpuU
            self.cpuTemp = temps.cpu
            self.gpuTemp = temps.gpu
            self.fanRPM = fans.first
            self.watts = w
            self.ramUsedGB = r.usedGB
            self.ramTotalGB = r.totalGB
            self.ramPercent = r.percent

            // rpm objetivo según la curva, con la temperatura más alta (CPU/GPU),
            // suavizada igual que en el daemon para que el HUD no parpadee.
            let temp = Swift.max(self.cpuTemp ?? 0, self.gpuTemp ?? 0)
            if temp > 0 {
                let a = FanConfig.readParams().alpha
                self.smoothedTemp = self.smoothedTemp == 0
                    ? temp
                    : a * temp + (1 - a) * self.smoothedTemp
                self.targetRPM = self.fanCurve.rpm(forTemp: self.smoothedTemp,
                                                   min: self.fanMin, max: self.fanMax)
            } else {
                self.targetRPM = nil
            }

            self.appendHistory()
        }
    }

    /// Añade una muestra a cada serie y actualiza los picos de la sesión.
    private func appendHistory() {
        func push(_ arr: inout [Double], _ v: Double) {
            arr.append(v)
            if arr.count > historyLimit { arr.removeFirst(arr.count - historyLimit) }
        }
        push(&cpuHistory, cpuUsage)
        push(&gpuHistory, gpuUsage ?? 0)
        push(&tempHistory, temp ?? 0)
        push(&fanHistory, fanRPM ?? 0)
        push(&wattsHistory, watts ?? 0)

        peakTemp = Swift.max(peakTemp, temp ?? 0)
        peakRPM = Swift.max(peakRPM, fanRPM ?? 0)
        peakWatts = Swift.max(peakWatts, watts ?? 0)

        // Marcar el tramo de throttling para pintarlo en la línea de tiempo.
        let i = tempHistory.count - 1
        if throttling {
            if var last = throttleSpans.last, last.upperBound >= i - 1 {
                last = last.lowerBound...i
                throttleSpans[throttleSpans.count - 1] = last
            } else {
                throttleSpans.append(i...i)
            }
        }
        // Desplazar los tramos cuando el historial recorta por delante.
        if cpuHistory.count == historyLimit, !throttleSpans.isEmpty {
            throttleSpans = throttleSpans.compactMap { r in
                let lo = r.lowerBound - 1, hi = r.upperBound - 1
                return hi < 0 ? nil : Swift.max(0, lo)...hi
            }
        }
    }
}

// MARK: - CPU usage (host_processor_info), funciona en Intel y Apple Silicon.

final class CPUUsageReader {
    private var previous: [UInt32]? = nil

    func usage() -> Double {
        var count = mach_msg_type_number_t(0)
        var info: processor_info_array_t? = nil
        var cpuCount = natural_t(0)

        let result = host_processor_info(mach_host_self(),
                                         PROCESSOR_CPU_LOAD_INFO,
                                         &cpuCount, &info, &count)
        guard result == KERN_SUCCESS, let info else { return 0 }
        defer {
            vm_deallocate(mach_task_self_,
                          vm_address_t(bitPattern: info),
                          vm_size_t(count) * vm_size_t(MemoryLayout<integer_t>.stride))
        }

        let states = Int(CPU_STATE_MAX)
        var ticks = [UInt32](repeating: 0, count: Int(cpuCount) * states)
        for i in 0..<Int(cpuCount) * states {
            ticks[i] = UInt32(bitPattern: info[i])
        }

        guard let prev = previous else {
            previous = ticks
            return 0
        }
        previous = ticks

        var totalUsed = 0.0
        var totalAll = 0.0
        for c in 0..<Int(cpuCount) {
            let base = c * states
            let user = Double(ticks[base + Int(CPU_STATE_USER)] &- prev[base + Int(CPU_STATE_USER)])
            let sys  = Double(ticks[base + Int(CPU_STATE_SYSTEM)] &- prev[base + Int(CPU_STATE_SYSTEM)])
            let nice = Double(ticks[base + Int(CPU_STATE_NICE)] &- prev[base + Int(CPU_STATE_NICE)])
            let idle = Double(ticks[base + Int(CPU_STATE_IDLE)] &- prev[base + Int(CPU_STATE_IDLE)])
            let used = user + sys + nice
            totalUsed += used
            totalAll += used + idle
        }
        guard totalAll > 0 else { return 0 }
        return (totalUsed / totalAll) * 100.0
    }
}

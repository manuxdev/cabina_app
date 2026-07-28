//
//  Benchmark.swift
//  Corridas de benchmark: modelo, almacén en disco y exportación CSV.
//
//  Cada corrida guarda las estadísticas y una versión decimada de la serie de
//  frametimes (600 puntos) para poder compararlas sin cargar millones de frames.
//

import Foundation
import Combine
import AppKit
import GameHUDCore

struct BenchRun: Codable, Identifiable, Equatable {
    let id: UUID
    var game: String
    var date: Date
    /// Ajustes gráficos de la corrida; lo escribe el usuario (no es detectable).
    var preset: String
    var duration: TimeInterval
    var stats: FrameStats
    var maxTemp: Double
    /// Frametimes en ms, decimados para la gráfica de comparación.
    var series: [Double]

    var dateText: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "d MMM · HH:mm"
        return f.string(from: date)
    }
}

final class BenchStore: ObservableObject {
    static let shared = BenchStore()

    @Published private(set) var runs: [BenchRun] = []
    /// Corridas marcadas para comparar en la gráfica (máximo 2).
    @Published var compare: [UUID] = []

    private var dir: URL {
        URL(fileURLWithPath: FanConfig.appSupportDir()).appendingPathComponent("benchmarks")
    }

    private init() { load() }

    func load() {
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        let decoded = files
            .filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(BenchRun.self, from: Data(contentsOf: $0)) }
        runs = decoded.sorted { $0.date > $1.date }
        compare = Array(runs.prefix(2).map(\.id))
    }

    func add(_ run: BenchRun) {
        runs.insert(run, at: 0)
        save(run)
        compare = Array(([run.id] + compare.filter { $0 != run.id }).prefix(2))
    }

    func update(_ run: BenchRun) {
        guard let i = runs.firstIndex(where: { $0.id == run.id }) else { return }
        runs[i] = run
        save(run)
    }

    /// Tira todas las corridas guardadas (empezar de cero tras pruebas malas).
    func deleteAll() {
        for run in runs { try? FileManager.default.removeItem(at: url(for: run)) }
        runs = []
        compare = []
    }

    func delete(_ run: BenchRun) {
        runs.removeAll { $0.id == run.id }
        compare.removeAll { $0 == run.id }
        try? FileManager.default.removeItem(at: url(for: run))
    }

    /// Marca/desmarca una corrida para la comparación (se mantienen las 2 últimas).
    func toggleCompare(_ id: UUID) {
        if compare.contains(id) {
            compare.removeAll { $0 == id }
        } else {
            compare = Array(([id] + compare).prefix(2))
        }
    }

    func run(_ id: UUID?) -> BenchRun? {
        guard let id else { return nil }
        return runs.first { $0.id == id }
    }

    private func url(for run: BenchRun) -> URL {
        dir.appendingPathComponent("\(run.id.uuidString).json")
    }

    private func save(_ run: BenchRun) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(run) else { return }
        try? data.write(to: url(for: run), options: .atomic)
    }

    // MARK: - Exportar

    /// CSV con una fila por punto de la serie, más una cabecera de resumen.
    func csv(for run: BenchRun) -> String {
        var out = "# GameHUD benchmark\n"
        out += "# juego,\(run.game)\n# fecha,\(ISO8601DateFormatter().string(from: run.date))\n"
        out += "# ajustes,\(run.preset)\n# duracion_s,\(String(format: "%.1f", run.duration))\n"
        out += "# frames,\(run.stats.frames)\n"
        out += "# fps_medio,\(String(format: "%.2f", run.stats.avgFPS))\n"
        out += "# fps_1pct_low,\(String(format: "%.2f", run.stats.low1))\n"
        out += "# fps_0.1pct_low,\(String(format: "%.2f", run.stats.low01))\n"
        out += "# frametime_max_ms,\(String(format: "%.2f", run.stats.ftMaxMs))\n"
        out += "# stutters,\(run.stats.stutters)\n"
        out += "# temp_max_c,\(String(format: "%.1f", run.maxTemp))\n"
        out += "punto,frametime_ms,fps\n"
        for (i, ft) in run.series.enumerated() {
            out += "\(i),\(String(format: "%.3f", ft)),\(String(format: "%.2f", ft > 0 ? 1000 / ft : 0))\n"
        }
        return out
    }

    /// Guarda el CSV con un panel de guardado; devuelve la URL elegida.
    @discardableResult
    func exportCSV(_ run: BenchRun) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(run.game.replacingOccurrences(of: "/", with: "-")).csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        try? csv(for: run).write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

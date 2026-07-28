//
//  CurveLibrary.swift
//  Curvas de ventilador guardadas con nombre, para tener varias y alternar.
//
//  No cambia el contrato con el daemon: aplicar una curva guardada es escribirla
//  en `fan_curve.json`, que es lo único que el daemon lee. La biblioteca vive
//  aparte, en `curves.json`.
//

import Foundation
import Combine
import GameHUDCore

struct SavedCurve: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var points: [FanCurvePoint]

    var curve: FanCurve { FanCurve(points: points) }
}

final class CurveLibrary: ObservableObject {
    static let shared = CurveLibrary()

    @Published private(set) var curves: [SavedCurve] = []
    /// Curva aplicada ahora mismo, si coincide con alguna guardada.
    @Published private(set) var activeID: UUID?

    private var url: URL {
        URL(fileURLWithPath: FanConfig.appSupportDir()).appendingPathComponent("curves.json")
    }

    private init() {
        if let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([SavedCurve].self, from: data) {
            curves = decoded
        }
        matchActive()
    }

    // MARK: - Edición

    /// Guarda la curva que está aplicada ahora con un nombre nuevo.
    @discardableResult
    func saveCurrent(as name: String, min lo: Double, max hi: Double) -> SavedCurve {
        let current = FanConfig.readCurve() ?? .recommended(min: lo, max: hi)
        let saved = SavedCurve(name: uniqueName(name), points: current.points)
        curves.append(saved)
        persist()
        activeID = saved.id
        return saved
    }

    /// Sobrescribe una curva guardada con lo que hay aplicado ahora.
    func update(_ id: UUID, min lo: Double, max hi: Double) {
        guard let i = curves.firstIndex(where: { $0.id == id }) else { return }
        let current = FanConfig.readCurve() ?? .recommended(min: lo, max: hi)
        curves[i].points = current.points
        persist()
        activeID = id
    }

    func rename(_ id: UUID, to name: String) {
        guard let i = curves.firstIndex(where: { $0.id == id }) else { return }
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        curves[i].name = clean
        persist()
    }

    func delete(_ id: UUID) {
        curves.removeAll { $0.id == id }
        if activeID == id { activeID = nil }
        persist()
    }

    /// Aplica una curva guardada: la escribe donde la lee el daemon.
    func apply(_ id: UUID) {
        guard let saved = curves.first(where: { $0.id == id }) else { return }
        FanConfig.writeCurve(saved.curve)
        activeID = id
    }

    /// Marca como activa la guardada que coincida con la curva aplicada.
    func matchActive() {
        guard let current = FanConfig.readCurve() else { activeID = nil; return }
        activeID = curves.first { $0.points == current.points }?.id
    }

    /// Un nombre libre: "Juegos", "Juegos 2"…
    private func uniqueName(_ base: String) -> String {
        let clean = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = clean.isEmpty ? "Curva" : clean
        guard curves.contains(where: { $0.name == name }) else { return name }
        var n = 2
        while curves.contains(where: { $0.name == "\(name) \(n)" }) { n += 1 }
        return "\(name) \(n)"
    }

    private func persist() {
        try? FileManager.default.createDirectory(atPath: FanConfig.appSupportDir(),
                                                 withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(curves) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

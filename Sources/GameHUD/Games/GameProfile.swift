//
//  GameProfile.swift
//  Perfil por juego: lo que se aplica solo al detectar (o lanzar) ese juego.
//

import Foundation
import Combine
import GameHUDCore

struct GameProfile: Codable, Equatable, Identifiable {
    var gameID: String
    var id: String { gameID }

    var enabled = true
    /// Al iniciar el juego…
    var enableMetalHUD = true
    var showOverlay = true
    var startCapture = false
    var fanMode: FanMode = .curve

    // Alertas propias del juego (si no, se usan las globales)
    var memAlertGB: Double? = nil
    var tempAlertC: Double? = nil

    // Historial acumulado
    var sessions: Int = 0
    var seconds: TimeInterval = 0
    var avgFPS: Double = 0
    var throttlePercent: Double = 0

    init(gameID: String) { self.gameID = gameID }
}

/// Modo de ventilador que un perfil puede pedir. Se traduce a ControlState.
enum FanMode: String, Codable, CaseIterable, Identifiable {
    case auto, quiet, curve, turbo
    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: return "Auto"
        case .quiet: return "Silencio"
        case .curve: return "Mi curva"
        case .turbo: return "Máximo"
        }
    }

    /// Qué hace cada modo, para no confundirlos con los presets de la curva.
    var explanation: String {
        switch self {
        case .auto:
            return "GameHUD NO toca el ventilador: manda macOS, que prioriza el silencio y aguanta a ~1000 rpm casi hasta los 100 °C."
        case .quiet:
            return "GameHUD sí manda, con una curva conservadora: más silenciosa que las otras, pero empuja antes que macOS al acercarse al límite."
        case .curve:
            return "GameHUD manda con la curva que has dibujado arriba."
        case .turbo:
            return "GameHUD manda con una curva agresiva: sube pronto para evitar el throttling, a cambio de ruido."
        }
    }

    /// Curva que este modo aplicaría, para poder comparar modos con cifras.
    /// `nil` en Auto, que no aplica ninguna (decide macOS).
    func curve(min lo: Double, max hi: Double) -> FanCurve? {
        switch self {
        case .auto:  return nil
        case .quiet: return .quiet(min: lo, max: hi)
        case .turbo: return .turbo(min: lo, max: hi)
        case .curve: return FanConfig.readCurve() ?? .recommended(min: lo, max: hi)
        }
    }

    /// Aplica el modo al archivo compartido que lee el daemon.
    func apply() {
        switch self {
        case .auto:
            FanConfig.setControlEnabled(false)
        case .quiet:
            FanConfig.setControlEnabled(true)
            FanConfig.writeControlState(ControlState(mode: .quiet))
        case .curve:
            FanConfig.setControlEnabled(true)
            FanConfig.writeControlState(ControlState(mode: .curve))
        case .turbo:
            FanConfig.setControlEnabled(true)
            FanConfig.writeControlState(ControlState(mode: .turbo))
        }
    }

    /// Lee el estado actual del daemon y lo traduce a este enum.
    static var current: FanMode {
        guard FanConfig.isControlEnabled() else { return .auto }
        switch FanConfig.readControlState().mode {
        case .quiet: return .quiet
        case .turbo: return .turbo
        case .curve, .boost: return .curve
        }
    }
}

final class ProfileStore: ObservableObject {
    static let shared = ProfileStore()

    @Published private(set) var profiles: [String: GameProfile] = [:]

    private var url: URL {
        URL(fileURLWithPath: FanConfig.appSupportDir()).appendingPathComponent("profiles.json")
    }

    private init() {
        if let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([String: GameProfile].self, from: data) {
            profiles = decoded
        }
    }

    /// Perfil del juego; si no existe se crea uno por defecto (sin guardarlo aún).
    func profile(for gameID: String) -> GameProfile {
        profiles[gameID] ?? GameProfile(gameID: gameID)
    }

    func save(_ p: GameProfile) {
        profiles[p.gameID] = p
        persist()
    }

    /// Borra el historial acumulado sin tocar los ajustes del perfil. Sirve para
    /// tirar corridas malas (un juego que se colgó, una medición sin sentido) que
    /// dejarían una media falsa para siempre.
    func resetHistory(_ gameID: String) {
        var p = profile(for: gameID)
        p.sessions = 0
        p.seconds = 0
        p.avgFPS = 0
        p.throttlePercent = 0
        save(p)
    }

    func delete(_ gameID: String) {
        profiles.removeValue(forKey: gameID)
        persist()
    }

    /// Suma una sesión terminada al historial del perfil.
    func record(gameID: String, seconds: TimeInterval, avgFPS: Double, throttlePercent: Double) {
        var p = profile(for: gameID)
        let prevWeight = Double(p.sessions)
        p.sessions += 1
        p.seconds += seconds
        p.avgFPS = avgFPS > 0
            ? (p.avgFPS * prevWeight + avgFPS) / Double(p.sessions)
            : p.avgFPS
        p.throttlePercent = (p.throttlePercent * prevWeight + throttlePercent) / Double(p.sessions)
        save(p)
    }

    private func persist() {
        try? FileManager.default.createDirectory(atPath: FanConfig.appSupportDir(),
                                                 withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(profiles) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

//
//  ControlMode.swift  (GameHUDCore)
//  Modo de control del ventilador (cuando el control maestro está activado).
//  Se guarda aparte para NO tocar la curva del usuario.
//

import Foundation

public enum ControlMode: String, Codable {
    case curve   // usa la curva del usuario
    case quiet   // preset silencioso
    case turbo   // preset agresivo
    case boost   // ventilador al máximo hasta boostUntil, luego vuelve a curve
}

public struct ControlState: Codable, Equatable {
    public var mode: ControlMode
    public var boostUntil: Double   // epoch (segundos); 0 = sin boost

    public init(mode: ControlMode = .curve, boostUntil: Double = 0) {
        self.mode = mode
        self.boostUntil = boostUntil
    }

    public static let defaults = ControlState()
}

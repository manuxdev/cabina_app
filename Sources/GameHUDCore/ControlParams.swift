//
//  ControlParams.swift  (GameHUDCore)
//  Parámetros anti-oscilación del control de ventilador. Los edita la GUI y los
//  lee el daemon root.
//

import Foundation

public struct ControlParams: Codable, Equatable {
    /// Peso del valor nuevo en la media móvil de temperatura (0–1; menor = más suave).
    public var alpha: Double
    /// Cambio mínimo de rpm para reescribir (evita micro-ajustes).
    public var deadbandRPM: Double
    /// Reasegurar el control cada N ciclos aunque no cambie el objetivo.
    public var forceEvery: Int

    public init(alpha: Double = 0.25, deadbandRPM: Double = 120, forceEvery: Int = 15) {
        self.alpha = alpha
        self.deadbandRPM = deadbandRPM
        self.forceEvery = forceEvery
    }

    public static let defaults = ControlParams()
}

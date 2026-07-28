//
//  FanCurve.swift  (GameHUDCore)
//  Curva de ventilador como puntos (temp °C → rpm) con interpolación lineal.
//  Reemplaza a la fórmula de texto: se edita gráficamente.
//

import Foundation

public struct FanCurvePoint: Codable, Equatable {
    public var temp: Double
    public var rpm: Double
    public init(temp: Double, rpm: Double) { self.temp = temp; self.rpm = rpm }
}

public struct FanCurve: Codable, Equatable {
    public private(set) var points: [FanCurvePoint]

    public init(points: [FanCurvePoint]) {
        self.points = points.sorted { $0.temp < $1.temp }
    }

    public mutating func setPoints(_ p: [FanCurvePoint]) {
        points = p.sorted { $0.temp < $1.temp }
    }

    /// rpm objetivo para una temperatura, interpolando y limitando a [lo, hi].
    public func rpm(forTemp t: Double, min lo: Double, max hi: Double) -> Double {
        guard let first = points.first, let last = points.last else { return lo }
        let raw: Double
        if t <= first.temp {
            raw = first.rpm
        } else if t >= last.temp {
            raw = last.rpm
        } else {
            var result = last.rpm
            for i in 0..<(points.count - 1) {
                let a = points[i], b = points[i + 1]
                if t >= a.temp, t <= b.temp, b.temp > a.temp {
                    let f = (t - a.temp) / (b.temp - a.temp)
                    result = a.rpm + f * (b.rpm - a.rpm)
                    break
                }
            }
            raw = result
        }
        return Swift.min(hi, Swift.max(lo, raw))
    }

    /// Preset silencioso: se mantiene bajo más tiempo, solo empuja cerca del límite.
    public static func quiet(min lo: Double, max hi: Double) -> FanCurve {
        let r = hi - lo
        return FanCurve(points: [
            FanCurvePoint(temp: 50, rpm: lo),
            FanCurvePoint(temp: 72, rpm: lo + r * 0.15),
            FanCurvePoint(temp: 85, rpm: lo + r * 0.50),
            FanCurvePoint(temp: 93, rpm: hi)
        ])
    }

    /// Preset turbo: rampa temprano y llega al máximo antes (más ruido, más frío).
    public static func turbo(min lo: Double, max hi: Double) -> FanCurve {
        let r = hi - lo
        return FanCurve(points: [
            FanCurvePoint(temp: 40, rpm: lo + r * 0.15),
            FanCurvePoint(temp: 52, rpm: lo + r * 0.45),
            FanCurvePoint(temp: 65, rpm: lo + r * 0.80),
            FanCurvePoint(temp: 75, rpm: hi)
        ])
    }

    /// Curva recomendada por defecto, informada por los rangos térmicos reales de
    /// Apple Silicon (reposo ~40 °C, carga 50-70 °C, juego 75-90 °C, throttle ~95-100 °C):
    ///
    ///  - Silenciosa hasta ~55 °C (reposo/uso ligero, como hace macOS).
    ///  - Rampa progresiva en la zona de carga (65-85 °C) sin ir al máximo.
    ///  - Máximo recién a los 90 °C, para empujar fuerte ANTES de los 95 °C y
    ///    evitar el throttling, sin tener el ventilador a tope todo el rato.
    public static func recommended(min lo: Double, max hi: Double) -> FanCurve {
        let range = hi - lo
        return FanCurve(points: [
            FanCurvePoint(temp: 40, rpm: lo),
            FanCurvePoint(temp: 55, rpm: lo),
            FanCurvePoint(temp: 65, rpm: lo + range * 0.25),
            FanCurvePoint(temp: 75, rpm: lo + range * 0.55),
            FanCurvePoint(temp: 85, rpm: lo + range * 0.85),
            FanCurvePoint(temp: 90, rpm: hi)
        ])
    }
}

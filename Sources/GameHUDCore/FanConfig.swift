//
//  FanConfig.swift  (GameHUDCore)
//  Config compartida entre la GUI (escribe) y el daemon root (lee).
//
//  Archivos en ~/Library/Application Support/GameHUD/. Cuando el daemon corre con
//  sudo, resolvemos la home del usuario real vía SUDO_USER para que ambos apunten
//  al mismo sitio.
//

import Foundation

public enum FanConfig {
    public static let defaultFormula =
        "clamp(minRPM, maxRPM, minRPM + (temp - 45) / 40 * (maxRPM - minRPM))"

    /// Para LaunchDaemon (sin SUDO_USER): el daemon puede fijar el dir explícito.
    public static var overrideDir: String? = nil

    public static func appSupportDir() -> String {
        if let override = overrideDir { return override }
        let base: String
        if let sudoUser = ProcessInfo.processInfo.environment["SUDO_USER"], !sudoUser.isEmpty {
            base = "/Users/\(sudoUser)"
        } else {
            base = NSHomeDirectory()
        }
        return (base as NSString).appendingPathComponent("Library/Application Support/GameHUD")
    }

    public static var formulaPath: String {
        (appSupportDir() as NSString).appendingPathComponent("fan_formula.txt")
    }

    public static var enabledPath: String {
        (appSupportDir() as NSString).appendingPathComponent("control_enabled")
    }

    public static var curvePath: String {
        (appSupportDir() as NSString).appendingPathComponent("fan_curve.json")
    }

    public static var paramsPath: String {
        (appSupportDir() as NSString).appendingPathComponent("control_params.json")
    }

    private static func ensureDir() {
        try? FileManager.default.createDirectory(atPath: appSupportDir(),
                                                 withIntermediateDirectories: true)
    }

    // MARK: - Fórmula

    public static func readFormula() -> String {
        guard let s = try? String(contentsOfFile: formulaPath, encoding: .utf8) else {
            return defaultFormula
        }
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? defaultFormula : trimmed
    }

    public static func writeFormula(_ s: String) {
        ensureDir()
        try? s.write(toFile: formulaPath, atomically: true, encoding: .utf8)
    }

    public static func resetFormula() {
        writeFormula(defaultFormula)
    }

    // MARK: - Curva (editada gráficamente)

    public static func readCurve() -> FanCurve? {
        guard let data = FileManager.default.contents(atPath: curvePath) else { return nil }
        return try? JSONDecoder().decode(FanCurve.self, from: data)
    }

    public static func writeCurve(_ curve: FanCurve) {
        ensureDir()
        guard let data = try? JSONEncoder().encode(curve) else { return }
        try? data.write(to: URL(fileURLWithPath: curvePath), options: .atomic)
    }

    // MARK: - Parámetros de control (anti-oscilación), compartidos con el daemon

    public static func readParams() -> ControlParams {
        guard let data = FileManager.default.contents(atPath: paramsPath),
              let p = try? JSONDecoder().decode(ControlParams.self, from: data) else {
            return .defaults
        }
        return p
    }

    public static func writeParams(_ p: ControlParams) {
        ensureDir()
        guard let data = try? JSONEncoder().encode(p) else { return }
        try? data.write(to: URL(fileURLWithPath: paramsPath), options: .atomic)
    }

    // MARK: - Modo de control (curve/quiet/turbo/boost)

    public static var modePath: String {
        (appSupportDir() as NSString).appendingPathComponent("control_mode.json")
    }

    public static func readControlState() -> ControlState {
        guard let data = FileManager.default.contents(atPath: modePath),
              let s = try? JSONDecoder().decode(ControlState.self, from: data) else {
            return .defaults
        }
        return s
    }

    public static func writeControlState(_ s: ControlState) {
        ensureDir()
        guard let data = try? JSONEncoder().encode(s) else { return }
        try? data.write(to: URL(fileURLWithPath: modePath), options: .atomic)
    }

    // MARK: - Interruptor de control (lo respeta el daemon)

    public static func isControlEnabled() -> Bool {
        FileManager.default.fileExists(atPath: enabledPath)
    }

    public static func setControlEnabled(_ on: Bool) {
        ensureDir()
        if on {
            try? "1".write(toFile: enabledPath, atomically: true, encoding: .utf8)
        } else {
            try? FileManager.default.removeItem(atPath: enabledPath)
        }
    }
}

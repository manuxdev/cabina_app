//
//  Theme.swift
//  Tokens de diseño de la app, portados del mockup `GameHUD.dc.html`
//  (estilo macOS Tahoe: superficies translúcidas apiladas, bordes de .5 px,
//  tipografía de sistema para texto y monoespaciada para cifras).
//
//  Los valores oklch del mockup están convertidos a sRGB aquí.
//

import SwiftUI

// MARK: - Acento y fondo (elegibles por el usuario en "Overlay y HUD")

enum Accent: String, CaseIterable, Identifiable, Codable {
    case blue, violet, green, amber, pink
    var id: String { rawValue }

    var label: String {
        switch self {
        case .blue: return "Azul"
        case .violet: return "Violeta"
        case .green: return "Verde"
        case .amber: return "Ámbar"
        case .pink: return "Rosa"
        }
    }

    /// Color sólido (botón primario, trazo de puntos de la curva).
    var base: Color {
        switch self {
        case .blue:   return Color(red: 0.214, green: 0.471, blue: 0.843)
        case .violet: return Color(red: 0.541, green: 0.374, blue: 0.790)
        case .green:  return Color(red: 0.000, green: 0.585, blue: 0.328)
        case .amber:  return Color(red: 0.706, green: 0.392, blue: 0.000)
        case .pink:   return Color(red: 0.771, green: 0.284, blue: 0.408)
        }
    }

    /// Variante clara: texto sobre fondo oscuro, líneas de gráfica, cifras grandes.
    var light: Color {
        switch self {
        case .blue:   return Color(red: 0.451, green: 0.766, blue: 1.000)
        case .violet: return Color(red: 0.788, green: 0.663, blue: 1.000)
        case .green:  return Color(red: 0.415, green: 0.847, blue: 0.586)
        case .amber:  return Color(red: 0.960, green: 0.681, blue: 0.293)
        case .pink:   return Color(red: 1.000, green: 0.588, blue: 0.636)
        }
    }
}

enum Wallpaper: String, CaseIterable, Identifiable, Codable {
    case aurora, graphite, nebula, mint
    var id: String { rawValue }

    var label: String {
        switch self {
        case .aurora: return "Aurora"
        case .graphite: return "Grafito"
        case .nebula: return "Nebulosa"
        case .mint: return "Menta"
        }
    }

    /// Tinte de la ventana (se pinta sobre el material translúcido del sistema).
    var tint: [Color] {
        switch self {
        case .aurora:
            return [Color(red: 0.137, green: 0.196, blue: 0.290),
                    Color(red: 0.227, green: 0.169, blue: 0.302),
                    Color(red: 0.071, green: 0.188, blue: 0.216)]
        case .graphite:
            return [Color(red: 0.106, green: 0.114, blue: 0.133),
                    Color(red: 0.075, green: 0.082, blue: 0.098),
                    Color(red: 0.062, green: 0.066, blue: 0.078)]
        case .nebula:
            return [Color(red: 0.290, green: 0.133, blue: 0.275),
                    Color(red: 0.165, green: 0.114, blue: 0.322),
                    Color(red: 0.078, green: 0.059, blue: 0.110)]
        case .mint:
            return [Color(red: 0.071, green: 0.247, blue: 0.235),
                    Color(red: 0.086, green: 0.196, blue: 0.290),
                    Color(red: 0.043, green: 0.086, blue: 0.098)]
        }
    }
}

// MARK: - Tokens

/// Paleta y medidas. `Theme.current` se recalcula cuando cambian tema/acento.
struct Theme {
    var dark: Bool
    var accent: Accent

    // Texto
    var tx: Color { dark ? .white : Color(red: 0.086, green: 0.094, blue: 0.118) }
    var txDim: Color { dark ? Color.white.opacity(0.50) : Color.black.opacity(0.48) }
    var grid: Color { dark ? Color.white.opacity(0.10) : Color.black.opacity(0.09) }

    // Superficies apiladas (p1 = la más sutil, p3 = la más marcada)
    var p1: Color { dark ? Color.white.opacity(0.050) : Color.white.opacity(0.66) }
    var p1b: Color { dark ? Color.white.opacity(0.065) : Color.white.opacity(0.85) }
    var p2: Color { dark ? Color.white.opacity(0.075) : Color.white.opacity(0.92) }
    var p2b: Color { dark ? Color.white.opacity(0.090) : Color.black.opacity(0.055) }
    var p3: Color { dark ? Color.white.opacity(0.170) : Color.black.opacity(0.110) }
    /// Hueco (campos de búsqueda, bloques de log): se hunde en vez de sobresalir.
    var sunk: Color { dark ? Color.black.opacity(0.28) : Color.black.opacity(0.055) }
    var bd: Color { dark ? Color.white.opacity(0.11) : Color.black.opacity(0.10) }

    // Fondo de la ventana / popover, por encima del material del sistema
    var win: Color { dark ? Color(red: 0.071, green: 0.078, blue: 0.106).opacity(0.62)
                          : Color(red: 0.980, green: 0.980, blue: 0.992).opacity(0.72) }
    var pop: Color { dark ? Color(red: 0.078, green: 0.086, blue: 0.114).opacity(0.72)
                          : Color(red: 0.988, green: 0.988, blue: 1.000).opacity(0.80) }

    // Acento
    var ac: Color { accent.base }
    var acL: Color { accent.light }

    // Semánticos (fijos: significan estado, no marca)
    let good = Color(red: 0.350, green: 0.828, blue: 0.550)
    let goodDot = Color(red: 0.111, green: 0.629, blue: 0.270)
    let warn = Color(red: 1.000, green: 0.656, blue: 0.277)
    let bad = Color(red: 0.970, green: 0.361, blue: 0.379)
    let rec = Color(red: 0.786, green: 0.180, blue: 0.232)

    // Radios del mockup
    static let rWindow: CGFloat = 26
    static let rCard: CGFloat = 18
    static let rTile: CGFloat = 16
    static let rInner: CGFloat = 12
    static let rControl: CGFloat = 11
    static let rSmall: CGFloat = 9
    static let hairline: CGFloat = 0.5

    // MARK: Fuentes

    /// Cifras: monoespaciada tabular, como en el mockup.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .monospaced).monospacedDigit()
    }

    /// Etiqueta de sección: mayúsculas, pequeña, con tracking.
    static let sectionLabel = Font.system(size: 10.5, weight: .semibold)
}

// MARK: - Acceso desde las vistas

/// Preferencias visuales persistidas; las vistas observan este objeto y leen
/// `theme` para pintarse.
final class Appearance: ObservableObject {
    static let shared = Appearance()
    private let d = UserDefaults.standard

    @Published var dark: Bool { didSet { d.set(dark, forKey: "ui.dark") } }
    @Published var accent: Accent { didSet { d.set(accent.rawValue, forKey: "ui.accent") } }
    @Published var wallpaper: Wallpaper { didSet { d.set(wallpaper.rawValue, forKey: "ui.wall") } }

    var theme: Theme { Theme(dark: dark, accent: accent) }

    private init() {
        dark = d.object(forKey: "ui.dark") as? Bool ?? true
        accent = Accent(rawValue: d.string(forKey: "ui.accent") ?? "") ?? .blue
        wallpaper = Wallpaper(rawValue: d.string(forKey: "ui.wall") ?? "") ?? .aurora
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme(dark: true, accent: .blue)
}

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

//
//  GameModel.swift
//  Modelo de la biblioteca: un juego indexado (nunca se copia el binario, solo
//  se guarda la ruta) y su origen.
//

import Foundation
import AppKit

enum GameSource: String, Codable, CaseIterable, Identifiable {
    case mac            // .app nativo
    case steamMac       // instalado por Steam nativo
    case crossover      // acceso directo .app de un bottle
    case steamCrossover // juego de Steam dentro de un bottle
    case wine           // otros wrappers wine (Whisky, Kegworks…)
    case manual         // añadido a mano por el usuario

    var id: String { rawValue }

    var label: String {
        switch self {
        case .mac: return "Mac"
        case .steamMac: return "Steam · Mac"
        case .crossover: return "CrossOver"
        case .steamCrossover: return "Steam · CrossOver"
        case .wine: return "Wine"
        case .manual: return "Manual"
        }
    }

    /// Tinte del badge, igual que en el mockup.
    var tint: NSColor {
        switch self {
        case .mac:            return NSColor(srgbRed: 0.254, green: 0.542, blue: 0.819, alpha: 1)
        case .steamMac:       return NSColor(srgbRed: 0.230, green: 0.508, blue: 0.688, alpha: 1)
        case .crossover:      return NSColor(srgbRed: 0.776, green: 0.356, blue: 0.296, alpha: 1)
        case .steamCrossover: return NSColor(srgbRed: 0.620, green: 0.359, blue: 0.679, alpha: 1)
        case .wine:           return NSColor(srgbRed: 0.207, green: 0.527, blue: 0.376, alpha: 1)
        case .manual:         return NSColor(srgbRed: 0.385, green: 0.413, blue: 0.458, alpha: 1)
        }
    }
}

struct Game: Codable, Identifiable, Equatable, Hashable {
    var id: String                  // estable: derivado de la ruta
    var name: String
    var source: GameSource
    /// Ruta del ejecutable o del `.app` que se lanza.
    var path: String
    /// AppID de Steam, si lo tenemos (permite `steam://run/<id>`).
    var appID: String?
    /// Bottle de CrossOver al que pertenece (para enrutar el lanzamiento).
    var bottle: String?
    /// Acceso directo `.app` del bottle: el camino de lanzamiento más robusto.
    var shortcut: String?
    var sizeBytes: Int64?

    // Uso
    var lastPlayed: Date?
    var playSeconds: TimeInterval = 0
    var addedManually = false
    /// Marca de vista/oculto en la biblioteca.
    var hidden = false

    // Metadatos de Steam
    var year: String?
    var genre: String?
    var coverPath: String?
    var matchNote: String?
    /// AppID usado SOLO para carátula y ficha. Separado de `appID` a propósito:
    /// ese decide cómo se lanza el juego y no debe cambiarlo un emparejamiento.
    var artAppID: String?
    /// El usuario aceptó (o eligió) la coincidencia: no se vuelve a tocar sola.
    var matchConfirmed = false

    /// Carátula ya descargada, si sigue en disco.
    var cover: NSImage? {
        guard let coverPath, FileManager.default.fileExists(atPath: coverPath) else { return nil }
        return CoverCache.shared.image(at: coverPath)
    }

    /// ID estable entre lanzamientos: FNV-1a de la ruta. (`hashValue` de Swift
    /// lleva semilla por proceso y rompería la persistencia.)
    static func makeID(_ path: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in path.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        let base = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let slug = base.replacingOccurrences(of: " ", with: "-").lowercased()
        return String(format: "%016llx", hash) + "-" + slug
    }

    var subtitle: String {
        [year, genre].compactMap { $0 }.joined(separator: " · ")
    }

    var lastPlayedText: String {
        guard let lastPlayed else { return "—" }
        let days = Calendar.current.dateComponents([.day], from: lastPlayed, to: Date()).day ?? 0
        switch days {
        case 0: return "hoy"
        case 1: return "ayer"
        case 2...30: return "\(days) d"
        default:
            let f = DateFormatter()
            f.locale = Locale(identifier: "es_ES")
            f.dateFormat = "d MMM"
            return f.string(from: lastPlayed)
        }
    }

    var playedText: String {
        playSeconds < 60 ? "—" : Fmt.duration(playSeconds)
    }

    var exists: Bool { FileManager.default.fileExists(atPath: path) }

    /// Icono real de la app / del acceso directo del bottle.
    var icon: NSImage? {
        let p = shortcut ?? path
        guard FileManager.default.fileExists(atPath: p) else { return nil }
        return NSWorkspace.shared.icon(forFile: p)
    }

    /// Steam dentro de un bottle es el caso frágil: se avisa en la ficha.
    var launchIsRisky: Bool { source == .steamCrossover }
}

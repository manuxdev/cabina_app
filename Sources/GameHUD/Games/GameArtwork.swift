//
//  GameArtwork.swift
//  Carátulas y metadatos desde Steam. Sin claves de API: la tienda expone la
//  búsqueda y la ficha, y el CDN sirve el arte por appid.
//
//  Endpoints (verificados a mano antes de escribir esto):
//   - Arte:      cdn.cloudflare.steamstatic.com/steam/apps/<appid>/library_600x900.jpg
//   - Búsqueda:  store.steampowered.com/api/storesearch/?term=<texto>
//   - Ficha:     store.steampowered.com/api/appdetails?appids=<appid>
//
//  Sobre el emparejamiento por nombre: es imperfecto por naturaleza y se comprobó
//  con la biblioteca real. De 8 juegos, 4 acertaron solos, 3 no están en Steam
//  (un emulador, una utilidad y un indie) y uno emparejó MAL: el acceso directo
//  «steam cross» daba «CROSS†CHANNEL: Steam Edition». Por eso solo se aplica solo
//  cuando el nombre coincide de verdad; lo demás queda como sugerencia a confirmar.
//

import Foundation
import AppKit

struct SteamMatch: Identifiable, Equatable {
    let appID: String
    let name: String
    /// El nombre coincide lo bastante como para aplicarlo sin preguntar.
    let confident: Bool
    var id: String { appID }
}

enum GameArtwork {
    // MARK: - Normalización y confianza

    /// Deja el nombre en minúsculas y solo con letras y números, sin acentos:
    /// "I Am Fish" y "IAmFish" acaban siendo la misma cadena.
    static func normalize(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive],
                               locale: Locale(identifier: "en_US"))
        return String(folded.unicodeScalars.filter {
            CharacterSet.alphanumerics.contains($0)
        }).lowercased()
    }

    /// ¿Se parecen lo suficiente como para no preguntar al usuario?
    static func isConfident(query: String, candidate: String) -> Bool {
        let a = normalize(query), b = normalize(candidate)
        guard !a.isEmpty, !b.isEmpty else { return false }
        if a == b { return true }
        // Uno contenido en el otro vale solo si no le sobra media cadena:
        // así "steamcross" no se traga "crosschannelsteamedition".
        let ratio = Double(min(a.count, b.count)) / Double(max(a.count, b.count))
        return (a.contains(b) || b.contains(a)) && ratio > 0.6
    }

    // MARK: - Búsqueda

    static func search(_ term: String) async -> [SteamMatch] {
        let clean = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty,
              let encoded = clean.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://store.steampowered.com/api/storesearch/?term=\(encoded)&l=spanish&cc=ES")
        else { return [] }

        guard let data = try? await fetch(url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else { return [] }

        return items.compactMap { item in
            guard let name = item["name"] as? String else { return nil }
            let id = (item["id"] as? Int).map(String.init)
                ?? (item["id"] as? String)
            guard let appID = id else { return nil }
            return SteamMatch(appID: appID, name: name,
                              confident: isConfident(query: clean, candidate: name))
        }
    }

    // MARK: - Ficha

    struct Details { var year: String?; var genre: String? }

    static func details(appID: String) async -> Details {
        guard let url = URL(string: "https://store.steampowered.com/api/appdetails?appids=\(appID)&l=spanish")
        else { return Details() }
        guard let data = try? await fetch(url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entry = root[appID] as? [String: Any],
              let info = entry["data"] as? [String: Any] else { return Details() }

        // "7 MAR 2019" → "2019"; nos quedamos solo con el año.
        var year: String?
        if let date = (info["release_date"] as? [String: Any])?["date"] as? String {
            year = date.split(whereSeparator: { !$0.isNumber })
                .last(where: { $0.count == 4 }).map(String.init)
        }
        let genre = (info["genres"] as? [[String: Any]])?
            .compactMap { $0["description"] as? String }
            .prefix(2).joined(separator: " · ")

        return Details(year: year, genre: (genre?.isEmpty ?? true) ? nil : genre)
    }

    // MARK: - Arte

    /// Se prueban de la más vertical a la más apaisada: la de 600×900 es la que
    /// da aspecto de biblioteca de verdad.
    private static let artFiles = ["library_600x900.jpg", "header.jpg", "capsule_616x353.jpg"]

    /// Descarga la carátula y devuelve la ruta local donde quedó guardada.
    static func downloadCover(appID: String, to path: String) async -> String? {
        for file in artFiles {
            guard let url = URL(string: "https://cdn.cloudflare.steamstatic.com/steam/apps/\(appID)/\(file)"),
                  let data = try? await fetch(url), data.count > 2000,
                  NSImage(data: data) != nil else { continue }
            let dir = (path as NSString).deletingLastPathComponent
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            guard (try? data.write(to: URL(fileURLWithPath: path), options: .atomic)) != nil else { continue }
            return path
        }
        return nil
    }

    // MARK: - Red

    private static func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}

/// Carátulas ya leídas de disco, para no releer el archivo en cada repintado.
final class CoverCache {
    static let shared = CoverCache()
    private var images: [String: NSImage] = [:]
    private let lock = NSLock()

    func image(at path: String) -> NSImage? {
        lock.lock(); defer { lock.unlock() }
        if let cached = images[path] { return cached }
        guard let image = NSImage(contentsOfFile: path) else { return nil }
        images[path] = image
        return image
    }

    func forget(_ path: String) {
        lock.lock(); images.removeValue(forKey: path); lock.unlock()
    }
}

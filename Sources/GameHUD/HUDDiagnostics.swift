//
//  HUDDiagnostics.swift
//  Comprueba de verdad si el Metal HUD está volcando algo, y enseña lo que llega
//  en crudo. Existe porque la documentación de Apple se contradice a sí misma
//  sobre el nombre de la variable (`MTL_HUD_LOGGING_ENABLED` en el tech talk
//  110339, `MTL_HUD_LOG_ENABLED` en la doc de personalización) y porque el
//  formato solo se puede confirmar con un juego real delante.
//

import Foundation
import Combine

final class HUDDiagnostics: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var lines: [String] = []
    @Published private(set) var verdict: String?

    private var proc: Process?
    private var buffer = Data()
    private let queue = DispatchQueue(label: "gamehud.diag")

    /// Escucha `seconds` segundos cualquier mensaje que hable del HUD y guarda
    /// las líneas tal cual, sin interpretarlas.
    func run(seconds: TimeInterval = 20) {
        guard !running else { return }
        lines = []
        verdict = nil
        running = true

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        p.arguments = [
            "stream", "--style", "ndjson", "--level", "debug",
            "--predicate",
            #"eventMessage CONTAINS[c] "metal-HUD" OR eventMessage CONTAINS[c] "metalhud""#
        ]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()

        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard let self, !data.isEmpty else { return }
            self.queue.async { self.consume(data) }
        }

        do { try p.run() } catch {
            running = false
            verdict = "No se pudo ejecutar /usr/bin/log: \(error.localizedDescription)"
            return
        }
        proc = p

        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            self?.finish(after: seconds)
        }
    }

    func stop() { finish(after: 0) }

    private func finish(after seconds: TimeInterval) {
        guard running else { return }
        proc?.terminate()
        proc = nil
        running = false
        verdict = lines.isEmpty
            ? "Ni un mensaje en \(Int(seconds)) s. El volcado por frame no está llegando: comprueba que el juego se lanzó DESPUÉS de activar la captura."
            : "Recibidos \(lines.count) mensajes. La fuente funciona."
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let raw = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let text = String(data: raw, encoding: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
                  let message = obj["eventMessage"] as? String else { continue }
            let process = ((obj["processImagePath"] as? String) ?? "")
                .split(separator: "/").last.map(String.init) ?? "?"
            DispatchQueue.main.async {
                guard self.lines.count < 40 else { return }
                self.lines.append("[\(process)] \(message)")
            }
        }
    }
}

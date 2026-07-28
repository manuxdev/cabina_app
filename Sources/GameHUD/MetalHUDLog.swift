//
//  MetalHUDLog.swift
//  Lee el volcado del Metal HUD desde el system log.
//
//  Formato REAL, capturado de un juego corriendo (I Am Fish bajo CrossOver,
//  macOS 26.5.2). El `formatString` que publica el propio subsistema es:
//
//      metal-HUD: %zu,%.2f,%.2f%s
//      metal-HUD: 10764,2068.16,2891.51<private>
//
//  es decir: número de frame, memoria del proceso (MB), memoria del dispositivo
//  (MB) y, en el `%s`, los tiempos por frame. Ese último campo lo **redacta** el
//  logging unificado (`<private>`) salvo que se habiliten los datos privados para
//  el subsistema, lo que exige root.
//
//  Consecuencia práctica, y por eso esta clase entrega dos cosas distintas:
//   - SIEMPRE: FPS medio y memoria, calculados con el número de frame y la marca
//     de tiempo entre mensajes (llegan ~1/s). Son datos reales.
//   - SOLO con datos privados habilitados: los frametimes por frame, que son los
//     que permiten 1 % low, 0.1 % low y stutters.
//
//  Subsistema: `com.apple.metal.hud`, categoría `Logging`. Filtrar por subsistema
//  es mucho más barato que un CONTAINS sobre todo el log del sistema.
//

import Foundation

struct FPSSample {
    let pid: Int
    let process: String
    /// Número de frame que reporta el HUD (creciente).
    let frameNumber: Int
    /// Momento en que se emitió el mensaje.
    let timestamp: Date
    /// Memoria del proceso en MB.
    let memoryMB: Double
    /// Memoria asignada en el dispositivo (GPU) en MB.
    let deviceMemoryMB: Double
    /// Frametimes en ms. Vacío mientras el campo siga redactado.
    let frametimesMs: [Double]
}

final class MetalHUDLog {
    var onSample: ((FPSSample) -> Void)?

    private var proc: Process?
    private var buffer = Data()
    private let queue = DispatchQueue(label: "gamehud.metalhud.log")

    var isRunning: Bool { proc?.isRunning ?? false }

    /// Predicado del stream. Se usa también para reconocer procesos huérfanos.
    private static let subsystemPredicate = #"subsystem == "com.apple.metal.hud""#

    func start(pid: Int? = nil) {
        stop()
        Self.reapOrphans()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        var predicate = Self.subsystemPredicate
        if let pid { predicate += " AND processID == \(pid)" }
        p.arguments = ["stream", "--style", "ndjson", "--level", "debug",
                       "--predicate", predicate]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()

        out.fileHandleForReading.readabilityHandler = { [weak self] h in
            guard let self else { return }
            let data = h.availableData
            if data.isEmpty { return }
            self.queue.async {
                self.buffer.append(data)
                self.drainLines()
            }
        }
        do { try p.run(); proc = p }
        catch { NSLog("MetalHUDLog: no se pudo iniciar 'log stream': \(error)") }
    }

    func stop() {
        proc?.terminate()
        proc = nil
        queue.async { self.buffer.removeAll() }
    }

    /// `log stream` es un proceso hijo: si la app muere de golpe (crash, `kill`)
    /// sobrevive y sigue consumiendo CPU para siempre. Al arrancar se barren los
    /// que quedaron de instancias anteriores.
    private static func reapOrphans() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pkill")
        p.arguments = ["-f", "log stream .*\(subsystemPredicate)"]
        p.standardOutput = Pipe()
        p.standardError = Pipe()
        try? p.run()
        p.waitUntilExit()
    }

    // MARK: - Parseo

    private func drainLines() {
        while let nl = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer.subdata(in: buffer.startIndex..<nl)
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let line = String(data: lineData, encoding: .utf8), !line.isEmpty else { continue }
            handleLine(line)
        }
        if buffer.count > 1 << 20 { buffer.removeAll() }
    }

    private func handleLine(_ line: String) {
        guard let data = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let msg = obj["eventMessage"] as? String,
              msg.contains("metal-HUD") else { return }

        let pid = (obj["processID"] as? Int) ?? (obj["processID"] as? NSNumber)?.intValue ?? -1
        let path = (obj["processImagePath"] as? String) ?? ""
        let name = path.isEmpty ? "pid \(pid)" : (path as NSString).lastPathComponent
        let stamp = Self.parseTimestamp(obj["timestamp"] as? String) ?? Date()

        guard let sample = parse(msg, pid: pid, process: name, at: stamp) else { return }
        onSample?(sample)
    }

    /// "2026-07-25 21:00:55.486123-0400"
    private static let stampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSZ"
        return f
    }()

    private static func parseTimestamp(_ s: String?) -> Date? {
        guard let s else { return nil }
        return stampFormatter.date(from: s)
    }

    private func parse(_ msg: String, pid: Int, process: String, at stamp: Date) -> FPSSample? {
        guard let range = msg.range(of: "metal-HUD:") else { return nil }
        let body = msg[range.upperBound...].trimmingCharacters(in: .whitespaces)

        // El campo por frame va al final; puede llegar como "<private>"
        // (macOS lo redacta) o con los datos.
        let cleaned = body.replacingOccurrences(of: "<private>", with: "")

        let fields = cleaned.split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        guard fields.count >= 3, let frame = Int(fields[0]) else { return nil }

        let memoryMB = Double(fields[1]) ?? 0
        let deviceMB = Double(fields[2]) ?? 0

        // A partir del cuarto campo (si no está redactado) vienen los pares
        // (present interval, gpu time) por frame.
        var frametimes: [Double] = []
        if fields.count > 3 {
            var i = 3
            while i < fields.count {
                if let present = Double(fields[i]), present > 0 {
                    // Autodetectar unidad: segundos (~0.016) vs milisegundos (~16).
                    frametimes.append(present < 1 ? present * 1000 : present)
                }
                i += 2
            }
        }

        return FPSSample(pid: pid, process: process, frameNumber: frame, timestamp: stamp,
                         memoryMB: memoryMB, deviceMemoryMB: deviceMB,
                         frametimesMs: frametimes)
    }
}

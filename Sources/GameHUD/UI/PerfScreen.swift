//
//  PerfScreen.swift
//  Rendimiento: la gráfica grande de frametime por frame, las cifras del análisis
//  (media, lows, stutters) y el estado real de la fuente de datos.
//

import SwiftUI

struct PerfScreen: View {
    @ObservedObject var model: AppModel
    @Environment(\.theme) private var t

    private var f: FPSEngine { model.fps }
    private var m: MetricsEngine { model.metrics }

    /// Qué se dibuja en la gráfica grande.
    private enum Trace: String, CaseIterable { case frametime, fps }

    @State private var trace: Trace = .frametime
    @StateObject private var diag = HUDDiagnostics()

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                bigChart
                stats
                HStack(alignment: .top, spacing: 14) {
                    translationLayer
                    // La ayuda solo sale si lleva un rato escuchando en vano.
                    if let waiting = f.secondsWithoutFrames, waiting > 45 {
                        noFramesHelp.frame(width: 330)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.trailing, 2)
        }
    }

    // MARK: - Gráfica principal

    private var bigChart: some View {
        Card(raised: true, padding: 17) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    // El título sigue a lo elegido: dejarlo fijo en "Frametime"
                    // hacía parecer que el selector de FPS no hacía nada.
                    Text(trace == .frametime ? "Frametime por frame" : "FPS a lo largo del tiempo")
                        .font(.system(size: 13, weight: .semibold))
                    Text("stream Metal HUD · \(f.totalFrames) frames capturados")
                        .font(.system(size: 11)).foregroundColor(t.tx.opacity(0.5))
                    Spacer()
                    GHSegmented(selection: $trace, options: [
                        (.frametime, "Frametime"), (.fps, "FPS")
                    ], fill: false)
                }
                ZStack {
                    if f.series.isEmpty {
                        GridLines(count: 2)
                        emptyState
                    } else {
                        Sparkline(values: traceValues, color: t.acL)
                        ChartAxis(values: traceValues,
                                  unit: trace == .frametime ? " ms" : " fps",
                                  decimals: trace == .frametime ? 1 : 0,
                                  levels: 6, markPeak: true)
                    }
                }
                .frame(height: 224)
            }
        }
    }

    private var traceValues: [Double] {
        trace == .frametime ? f.series : f.series.map { $0 > 0 ? 1000 / $0 : 0 }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Text(f.active ? "Esperando frames del Metal HUD"
                          : "La captura de FPS está apagada")
                .font(.system(size: 12.5)).foregroundColor(t.tx.opacity(0.55))
            Text(f.active
                 ? "El volcado por frame se inyecta al arrancar el juego: lánzalo desde Juegos o reinícialo con la captura ya activa."
                 : "Enciéndela para leer el frametime real, también bajo CrossOver.")
                .font(.system(size: 11)).foregroundColor(t.tx.opacity(0.4))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            if !f.active {
                GHButton(title: "Activar captura", kind: .primary) { f.start() }
            }
        }
    }

    // MARK: - Cifras

    private var stats: some View {
        let s = f.recording ? f.recordingStats : f.live
        let cols = Array(repeating: GridItem(.flexible(), spacing: 12), count: 5)
        // Con tiempos por frame se enseñan las cifras finas; sin ellos, las que sí
        // se pueden medir de verdad. Nada de casillas vacías ni de ceros falsos.
        return LazyVGrid(columns: cols, spacing: 12) {
            statTile("MEDIA", s.avgFPS > 0 ? Fmt.int(s.avgFPS) : "—", "fps")
            if s.hasPerFrameDetail {
                statTile("1% LOW", Fmt.int(s.low1), "fps")
                statTile("0.1% LOW", Fmt.int(s.low01), "fps")
                statTile("FRAMETIME MÁX", Fmt.one(s.ftMaxMs), "ms")
                statTile("STUTTERS", "\(s.stutters)", "> 2× media",
                         color: s.stutters > 0 ? t.bad : nil)
            } else {
                statTile("MÍNIMO", s.minFPS.map(Fmt.int) ?? "—", "fps",
                         color: s.minFPS.map { $0 < s.avgFPS * 0.7 ? t.warn : nil } ?? nil)
                statTile("MÁXIMO", s.maxFPS.map(Fmt.int) ?? "—", "fps")
                statTile("FRAMETIME", s.ftAvgMs > 0 ? Fmt.one(s.ftAvgMs) : "—", "ms de media")
                statTile("CAÍDAS", s.dipPercent.map { "\(Fmt.int($0)) %" } ?? "—",
                         "lecturas bajo el 80 %",
                         color: (s.dipPercent ?? 0) > 5 ? t.bad : nil)
            }
        }
    }

    private func statTile(_ label: String, _ value: String, _ unit: String,
                          color: Color? = nil, dim: Bool = false) -> some View {
        Card(radius: Theme.rTile, padding: 15) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.system(size: 10.5)).tracking(0.4)
                    .foregroundColor(t.tx.opacity(dim ? 0.35 : 0.5))
                Text(value).font(Theme.mono(26))
                    .foregroundColor(color ?? t.tx.opacity(dim ? 0.35 : 1))
                Text(unit).font(.system(size: 9.5))
                    .foregroundColor(t.tx.opacity(0.4))
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Capa de traducción / memoria

    private var translationLayer: some View {
        let gb = f.memoryMB / 1024
        let alert = AppSettings.shared.memAlertGB
        return Card(padding: 17) {
            VStack(alignment: .leading, spacing: 11) {
                Text("Bajo capa de traducción").font(.system(size: 12.5, weight: .semibold))

                meter("Footprint del proceso", value: "\(Fmt.one(gb)) GB",
                      fraction: alert > 0 ? gb / (alert * 1.4) : 0, color: t.acL)
                meter("Crecimiento en la sesión", value: growthText,
                      fraction: Swift.min(memGrowthGB / 4, 1), color: t.warn,
                      valueColor: memGrowthGB > 1 ? t.warn : nil)
                meter("Frames fuera de objetivo", value: "\(Fmt.one(offTargetPercent)) %",
                      fraction: offTargetPercent / 100, color: t.tx.opacity(0.6))

                if memGrowthGB > 1 {
                    (Text("Aviso de fuga. ").font(.system(size: 11.5, weight: .semibold))
                     + Text("El footprint subió \(Fmt.one(memGrowthGB)) GB sin bajar. Se avisará en el HUD al llegar a \(Fmt.int(alert)) GB; reiniciar el juego es la única vía real.")
                        .font(.system(size: 11.5)))
                        .lineSpacing(2)
                        .padding(.horizontal, 13).padding(.vertical, 11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: Theme.rInner, style: .continuous)
                            .fill(t.bad.opacity(0.14))
                            .overlay(RoundedRectangle(cornerRadius: Theme.rInner, style: .continuous)
                                .strokeBorder(t.bad.opacity(0.35), lineWidth: Theme.hairline)))
                        .padding(.top, 3)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var growthText: String {
        memGrowthGB > 0 ? "+\(Fmt.one(memGrowthGB)) GB" : "—"
    }

    /// Cuánto ha crecido la memoria del juego desde que empezamos a verlo.
    private var memGrowthGB: Double {
        guard f.memoryMB > 0, f.memoryBaselineMB > 0 else { return 0 }
        return Swift.max(0, (f.memoryMB - f.memoryBaselineMB) / 1024)
    }

    /// Porcentaje de frames por encima de 2× la media (los que se notan).
    private var offTargetPercent: Double {
        let s = f.live
        guard s.frames > 0 else { return 0 }
        return Double(s.stutters) / Double(s.frames) * 100
    }

    private func meter(_ label: String, value: String, fraction: Double,
                       color: Color, valueColor: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(.system(size: 11.5)).foregroundColor(t.tx.opacity(0.65))
                Spacer()
                Text(value).font(Theme.mono(11.5, .medium)).foregroundColor(valueColor ?? t.tx)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(t.p2b)
                    Capsule().fill(color)
                        .frame(width: geo.size.width * Swift.min(Swift.max(fraction, 0), 1))
                }
            }
            .frame(height: 6)
        }
    }

    // MARK: - Problemas con la fuente
    //
    // El panel fijo de "Origen de datos" era una herramienta de depuración: en uso
    // normal solo estorbaba. El diagnóstico se queda, pero aparece únicamente
    // cuando de verdad hace falta: llevamos rato escuchando y no llega nada.

    private var noFramesHelp: some View {
        Card(padding: 17) {
            VStack(alignment: .leading, spacing: 10) {
                Text("No están llegando frames del juego")
                    .font(.system(size: 12.5, weight: .semibold)).foregroundColor(t.warn)
                Text("El volcado del Metal HUD se activa al arrancar el juego, así que solo lo reciben los que se lanzan DESPUÉS de encender la captura. Lánzalo desde la pestaña Juegos, o reinícialo.")
                    .font(.system(size: 11)).foregroundColor(t.tx.opacity(0.65))
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    GHButton(title: diag.running ? "Escuchando…" : "Diagnosticar (20 s)") {
                        if !diag.running { diag.run() }
                    }
                    GHButton(title: f.active ? "Parar captura" : "Iniciar captura",
                             kind: f.active ? .plain : .primary) { f.toggle() }
                }

                if let verdict = diag.verdict {
                    Text(verdict).font(.system(size: 10.5))
                        .foregroundColor(diag.lines.isEmpty ? t.warn : t.good)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !diag.lines.isEmpty {
                    ScrollView {
                        Text(diag.lines.joined(separator: "\n"))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundColor(t.txDim)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 110)
                }
            }
        }
    }
}

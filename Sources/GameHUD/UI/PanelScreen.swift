//
//  PanelScreen.swift
//  Vistazo en vivo: FPS grande con lows, frametime reciente, rejilla de métricas
//  y línea de tiempo térmica de la sesión con los tramos de throttling marcados.
//

import SwiftUI

struct PanelScreen: View {
    @ObservedObject var model: AppModel
    @Environment(\.theme) private var t

    private var m: MetricsEngine { model.metrics }
    private var f: FPSEngine { model.fps }

    var body: some View {
        // Con scroll: si la ventana es baja el panel se desplaza, en vez de
        // recortarse o de forzar a la ventana a crecer.
        ScrollView {
            VStack(spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    fpsCard.frame(width: 262)
                    frametimeCard
                }
                .fixedSize(horizontal: false, vertical: true)

                tiles
                thermalTimeline
            }
            .padding(.trailing, 2)
        }
    }

    // MARK: - FPS

    private var fpsCard: some View {
        Card(raised: true, padding: 17) {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel(text: "Frames por segundo")
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(f.receiving ? Fmt.int(f.fps) : "—")
                        .font(Theme.mono(62)).tracking(-2)
                        .foregroundColor(t.acL)
                    Text("fps").font(.system(size: 13)).foregroundColor(t.tx.opacity(0.5))
                }
                .padding(.top, 6)

                HStack(spacing: 8) {
                    if f.live.hasPerFrameDetail {
                        lowTile("1% LOW", f.live.low1)
                        lowTile("0.1% LOW", f.live.low01)
                    } else {
                        // Con los tiempos por frame redactados, lo que sí es real
                        // es la media y el frametime medio.
                        lowTile("MEDIA", f.live.avgFPS)
                        lowTile("FRAMETIME", f.live.ftAvgMs, unit: "ms")
                    }
                }
                .padding(.top, 14)

                Text(sourceNote)
                    .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.45))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)

                if !f.active {
                    GHButton(title: "Activar captura de FPS", kind: .primary, fill: true) {
                        f.start()
                    }
                    .padding(.top, 10)
                }
            }
        }
    }

    private var sourceNote: String {
        if !f.active { return "La captura está apagada. Se lee del stream metal-HUD: vía os_log." }
        if !f.receiving { return "Esperando frames. Lanza el juego desde Juegos o reinícialo." }
        return "Leído del stream metal-HUD: de \(f.process)"
    }

    private func lowTile(_ label: String, _ value: Double, unit: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 9.5)).tracking(0.4)
                .foregroundColor(t.tx.opacity(0.5))
            Text(value > 0 ? (unit == nil ? Fmt.int(value) : Fmt.one(value)) : "—")
                .font(Theme.mono(17))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Theme.rControl, style: .continuous).fill(t.p1b))
    }

    // MARK: - Frametime

    private var frametimeCard: some View {
        Card(raised: true, padding: 17) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    SectionLabel(text: "Frametime")
                    Text("\(Fmt.two(f.frametimeMs)) ms").font(Theme.mono(13))
                    Spacer()
                    Text("últimos \(f.series.count) puntos")
                        .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.45))
                }
                ZStack {
                    Sparkline(values: f.series, color: t.acL, range: frametimeRange)
                    ChartAxis(values: f.series, range: frametimeRange,
                              unit: " ms", decimals: 1, levels: 5, markPeak: true)
                }
                .frame(height: 150)
                // Referencias de FPS equivalentes al frametime, para leer la escala.
                HStack {
                    Text("30 fps = 33 ms")
                    Spacer()
                    Text("60 fps = 16.7 ms")
                    Spacer()
                    Text("120 fps = 8.3 ms")
                }
                .font(.system(size: 10)).foregroundColor(t.tx.opacity(0.4))
            }
        }
    }

    /// Escala fija en la zona útil (8–33 ms = 120–30 fps) salvo que haya picos
    /// peores, para que las etiquetas del eje digan la verdad.
    private var frametimeRange: ClosedRange<Double>? {
        guard let mx = f.series.max(), mx > 0 else { return nil }
        return 0...Swift.max(33.4, mx * 1.1)
    }

    // MARK: - Rejilla de métricas

    private var tiles: some View {
        let cols = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14),
                    GridItem(.flexible(), spacing: 14)]
        return LazyVGrid(columns: cols, spacing: 14) {
            MetricTile(title: "GPU", value: Fmt.int(m.gpuUsage), unit: "%",
                       series: m.gpuHistory, color: t.good, range: 0...100)
            MetricTile(title: "CPU", value: Fmt.int(m.cpuUsage), unit: "%",
                       series: m.cpuHistory, color: t.acL, range: 0...100)
            MetricTile(title: "Temperatura", value: Fmt.int(m.temp), unit: "°C",
                       series: m.tempHistory, color: t.warn, valueColor: tempColor,
                       range: 30...100)
            MetricTile(title: "Ventilador", value: Fmt.int(m.fanRPM), unit: "rpm",
                       series: m.fanHistory, color: t.txDim,
                       range: m.fanMin...m.fanMax)
            MetricTile(title: "Consumo", value: Fmt.int(m.watts), unit: "W",
                       series: m.wattsHistory, color: t.warn)
            memoryTile
        }
    }

    private var tempColor: Color {
        guard let temp = m.temp else { return t.tx }
        if temp >= AppSettings.shared.tempAlertC { return t.bad }
        if temp >= 80 { return t.warn }
        return t.tx
    }

    /// Memoria del juego: es la cifra que delata las fugas de la capa de traducción.
    private var memoryTile: some View {
        let gb = f.memoryMB / 1024
        let alert = AppSettings.shared.memAlertGB
        let scale = Swift.max(alert * 1.4, gb * 1.1, 1)
        return Card(radius: Theme.rTile, padding: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Memoria del juego").font(.system(size: 11, weight: .medium))
                        .foregroundColor(t.tx.opacity(0.55))
                    Spacer(minLength: 4)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(gb > 0 ? Fmt.one(gb) : "—").font(Theme.mono(22))
                            .foregroundColor(gb >= alert ? t.bad : t.tx)
                        Text("GB").font(.system(size: 11)).foregroundColor(t.tx.opacity(0.5))
                    }
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(t.p2b)
                        Capsule().fill(gb >= alert ? t.bad : t.acL)
                            .frame(width: geo.size.width * Swift.min(gb / scale, 1))
                        // Marca del umbral de aviso de fuga.
                        Capsule().fill(t.bad)
                            .frame(width: 2, height: 13)
                            .offset(x: geo.size.width * Swift.min(alert / scale, 1) - 1)
                    }
                }
                .frame(height: 7)
                .padding(.top, 14)

                Text("Alerta de fuga en \(Fmt.int(alert)) GB")
                    .font(.system(size: 10)).foregroundColor(t.tx.opacity(0.45))
                    .padding(.top, 6)
            }
        }
    }

    // MARK: - Línea de tiempo térmica

    private var thermalTimeline: some View {
        Card(padding: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    SectionLabel(text: "Línea de tiempo térmica de la sesión")
                    Spacer()
                    legend(color: t.warn, "Temp")
                    legend(color: t.bad, "Throttling")
                    IconButton(symbol: "arrow.counterclockwise",
                               help: "Reiniciar la sesión: historial y picos a cero") {
                        m.resetSession()
                    }
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        // Tramos de throttling detrás de la línea.
                        ForEach(Array(m.throttleSpans.enumerated()), id: \.offset) { _, span in
                            let n = Swift.max(m.tempHistory.count - 1, 1)
                            let x = geo.size.width * CGFloat(span.lowerBound) / CGFloat(n)
                            let w = geo.size.width * CGFloat(span.count) / CGFloat(n)
                            Rectangle().fill(t.bad.opacity(0.22))
                                .frame(width: Swift.max(w, 3))
                                .offset(x: x)
                        }
                        Sparkline(values: m.tempHistory, color: t.warn, range: 30...100)
                        ChartAxis(values: m.tempHistory, range: 30...100, unit: " °C",
                                  levels: 5, markPeak: true)
                    }
                }
                // Alto fijo: dentro del scroll, "todo el espacio disponible" no
                // significa nada y la gráfica quedaba sin altura definida.
                .frame(height: 150)
                HStack {
                    Text(timeLabel(ago: Double(m.tempHistory.count) * AppSettings.shared.refreshInterval))
                    Spacer()
                    Text("pico \(Fmt.int(m.peakTemp)) °C en la sesión")
                    Spacer()
                    Text("ahora")
                }
                .font(.system(size: 10)).foregroundColor(t.tx.opacity(0.4))
            }
        }
    }

    private func legend(color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 8, height: 8)
            Text(text)
        }
        .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.6))
    }

    private func timeLabel(ago seconds: Double) -> String {
        let date = Date().addingTimeInterval(-seconds)
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }
}

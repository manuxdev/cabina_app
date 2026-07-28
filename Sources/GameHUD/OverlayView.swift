//
//  OverlayView.swift
//  Contenido visual del HUD en juego. Lee los widgets, la orientación, la escala
//  y la opacidad de los ajustes; los valores vienen de las métricas y del FPS real.
//

import SwiftUI

struct OverlayView: View {
    @ObservedObject var metrics: MetricsEngine
    @ObservedObject var fps: FPSEngine
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var appearance = Appearance.shared

    private var t: Theme { appearance.theme }
    private var widgets: [HUDWidget] { HUDWidget.allCases.filter { settings.hudWidgets.contains($0) } }

    /// La escala multiplica tamaños reales (fuentes, espaciados, márgenes) en vez
    /// de usar `scaleEffect`: así el layout crece de verdad y la ventana del panel
    /// —y la vista previa— se ajustan al contenido en lugar de recortarlo.
    private var s: CGFloat { settings.hudScale / 100 }

    var body: some View {
        Group {
            if widgets.isEmpty {
                // Sin métricas no se pinta nada (evita una cápsula vacía flotando).
                Color.clear.frame(width: 1, height: 1)
            } else {
                content
            }
        }
    }

    private var content: some View {
        let radius = 10 * s
        return Group {
            if settings.hudOrientation == .horizontal {
                HStack(spacing: (settings.hudCompact ? 8 : 12) * s) {
                    ForEach(widgets) { entry($0, chartWidth: 90 * s) }
                    recordButton
                }
            } else {
                VStack(alignment: .leading, spacing: (settings.hudCompact ? 3 : 5) * s) {
                    ForEach(widgets) { entry($0, chartWidth: 96 * s) }
                    recordButton
                }
            }
        }
        .padding(.vertical, (settings.hudCompact ? 6 : 8) * s)
        .padding(.horizontal, (settings.hudCompact ? 9 : 12) * s)
        // Sin borde: solo el fondo translúcido, que hace falta para que las cifras
        // se lean sobre cualquier escena del juego.
        .background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color(red: 0.071, green: 0.078, blue: 0.102)
                    .opacity(settings.hudOpacity / 100))
        )
        .foregroundColor(.white)
        .fixedSize()
    }

    // MARK: - Un widget

    /// La gráfica es un widget más, así que se pinta desde la misma lista.
    @ViewBuilder
    private func entry(_ w: HUDWidget, chartWidth: CGFloat) -> some View {
        if w == .chart {
            sparkline.frame(width: chartWidth)
        } else {
            item(w)
        }
    }

    private func item(_ w: HUDWidget) -> some View {
        let size = (settings.hudCompact ? 11 : 12) * s
        return HStack(spacing: 6 * s) {
            if settings.hudLabelMode != .value {
                Text(w.short)
                    .font(.system(size: size - s, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.55))
                    .frame(width: settings.hudOrientation == .vertical ? 30 * s : nil,
                           alignment: .leading)
            }
            if settings.hudLabelMode != .label {
                Text(value(w))
                    .font(.system(size: size, weight: .semibold, design: .monospaced))
                    .foregroundColor(color(w))
                // El ventilador se lee mejor con una barra: el % dice a qué parte
                // de su rango está trabajando, que el rpm crudo no cuenta.
                if w == .fan, let pct = metrics.fanPercent {
                    fanBar(pct)
                }
            }
        }
    }

    private func fanBar(_ percent: Double) -> some View {
        let width = 34 * s
        return ZStack(alignment: .leading) {
            Capsule().fill(Color.white.opacity(0.18))
            Capsule().fill(fanColor)
                .frame(width: width * CGFloat(percent / 100))
        }
        .frame(width: width, height: 4 * s)
    }

    private func value(_ w: HUDWidget) -> String {
        switch w {
        case .fps: return fps.receiving ? Fmt.int(fps.fps) : "—"
        case .frametime: return fps.receiving ? "\(Fmt.one(fps.frametimeMs))ms" : "—"
        case .gpu: return metrics.gpuUsage.map { "\(Fmt.int($0))%" } ?? "—"
        case .cpu: return "\(Fmt.int(metrics.cpuUsage))%"
        case .temp: return metrics.temp.map { "\(Fmt.int($0))°" } ?? "—"
        case .ram:
            let gb = fps.memoryMB / 1024
            return gb > 0 ? "\(Fmt.one(gb))GB"
                          : String(format: "%.1f/%.0fGB", metrics.ramUsedGB, metrics.ramTotalGB)
        case .watts: return metrics.watts.map { "\(Fmt.one($0))W" } ?? "—"
        case .fan:
            // En % del rango del ventilador; el rpm exacto está en la app.
            return metrics.fanPercent.map { "\(Fmt.int($0))%" } ?? "—"
        case .chart:
            return ""   // se dibuja como gráfica, no como cifra
        }
    }

    private func color(_ w: HUDWidget) -> Color {
        switch w {
        case .fps, .frametime: return t.acL
        case .gpu: return load(metrics.gpuUsage ?? 0)
        case .cpu: return load(metrics.cpuUsage)
        case .temp:
            guard let temp = metrics.temp else { return .gray }
            if temp >= AppSettings.shared.tempAlertC { return t.bad }
            return temp >= 80 ? t.warn : t.good
        case .ram:
            let gb = fps.memoryMB / 1024
            return gb >= AppSettings.shared.memAlertGB ? t.bad : .white
        case .watts: return t.warn
        case .fan: return fanColor
        case .chart: return t.acL
        }
    }

    private func load(_ v: Double) -> Color {
        switch v {
        case ..<50: return t.good
        case 50..<85: return t.warn
        default: return t.bad
        }
    }

    /// Rojo solo cuando hace calor de verdad y el ventilador real va por debajo
    /// de lo que pide la curva. En reposo no molesta (macOS gestiona el rpm).
    private var fanColor: Color {
        if let temp = metrics.temp, temp >= metrics.hotTemp,
           let actual = metrics.fanRPM, let target = metrics.targetRPM,
           target > 0, actual < target * 0.85 {
            return t.bad
        }
        return .white
    }

    // MARK: - Extras

    private var sparkline: some View {
        Sparkline(values: fps.series, color: t.acL, fillOpacity: 0.30, lineWidth: 1.8)
            .frame(height: 26 * s)
            .padding(3 * s)
            .background(RoundedRectangle(cornerRadius: 7 * s, style: .continuous)
                .fill(Color.black.opacity(0.28)))
    }

    /// Botón de grabar dentro del propio HUD: parado enseña la duración
    /// configurada, luego una cuenta atrás para volver al juego, y al grabar el
    /// tiempo que lleva.
    private var recordButton: some View {
        HStack(spacing: 5 * s) {
            if fps.countdown > 0 {
                Text("\(fps.countdown)")
                    .font(.system(size: 11 * s, weight: .bold, design: .monospaced))
            } else {
                Circle()
                    .fill(fps.recording ? .white : Color(red: 0.97, green: 0.36, blue: 0.38))
                    .frame(width: 7 * s, height: 7 * s)
                Text(recordLabel)
                    .font(.system(size: 9.5 * s, weight: .semibold, design: .monospaced))
                    .tracking(0.4)
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, 8 * s).padding(.vertical, 4 * s)
        .background(RoundedRectangle(cornerRadius: 8 * s, style: .continuous)
            .fill(fps.recording ? t.rec : Color.white.opacity(0.12)))
        .contentShape(Rectangle())
        .onTapGesture {
            if fps.recording { fps.finishRecording() }
            else if fps.countdown > 0 { fps.cancelCountdown() }
            else { fps.startRecordingAfterCountdown() }
        }
        .help(fps.recording ? "Parar la captura" : "Capturar una corrida")
    }

    private var recordLabel: String {
        if fps.recording { return Fmt.duration(fps.recordingElapsed) }
        let target = settings.benchDuration
        return target > 0 ? "REC \(Fmt.int(target))s" : "REC"
    }
}

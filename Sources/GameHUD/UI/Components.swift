//
//  Components.swift
//  Piezas visuales compartidas por todas las pantallas: tarjetas, píldoras,
//  interruptores, segmentados y gráficas de área/línea. Todas leen `Theme` del
//  entorno para respetar tema y acento.
//

import SwiftUI

// MARK: - Superficies

/// Tarjeta estándar: superficie translúcida con borde de medio píxel.
struct Card<Content: View>: View {
    @Environment(\.theme) private var t
    var radius: CGFloat = Theme.rCard
    var raised = false          // degradado p2→p1 + luz superior (tarjeta destacada)
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
                ZStack {
                    if raised {
                        shape.fill(LinearGradient(colors: [t.p2, t.p1],
                                                  startPoint: .top, endPoint: .bottom))
                    } else {
                        shape.fill(t.p1)
                    }
                    shape.strokeBorder(t.bd, lineWidth: Theme.hairline)
                }
            }
    }
}

/// Título de sección en mayúsculas con tracking, como en el mockup.
struct SectionLabel: View {
    @Environment(\.theme) private var t
    let text: String
    var body: some View {
        Text(text.uppercased())
            .font(Theme.sectionLabel)
            .tracking(0.7)
            .foregroundColor(t.tx.opacity(0.5))
    }
}

/// Píldora informativa (badge de fuente, estado del daemon, etc.).
struct Pill: View {
    @Environment(\.theme) private var t
    let text: String
    var color: Color? = nil
    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(color == nil ? t.tx.opacity(0.85) : .white)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(color ?? t.p2b)
            )
    }
}

// MARK: - Controles

/// Interruptor al estilo del mockup (más plano que el `Toggle` del sistema).
struct GHSwitch: View {
    @Environment(\.theme) private var t
    @Binding var on: Bool
    var body: some View {
        Capsule()
            .fill(on ? t.ac : t.p3)
            .frame(width: 36, height: 21)
            .overlay(alignment: on ? .trailing : .leading) {
                Circle()
                    .fill(.white)
                    .frame(width: 17, height: 17)
                    .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    .padding(2)
            }
            .overlay(Capsule().strokeBorder(t.bd, lineWidth: Theme.hairline))
            .contentShape(Capsule())
            .onTapGesture { withAnimation(.spring(response: 0.22, dampingFraction: 0.8)) { on.toggle() } }
    }
}

/// Fila «etiqueta … control», el patrón dominante en los paneles laterales.
struct SettingRow<Control: View>: View {
    @Environment(\.theme) private var t
    let label: String
    @ViewBuilder var control: Control
    var body: some View {
        HStack {
            Text(label).font(.system(size: 11.5)).foregroundColor(t.tx.opacity(0.7))
            Spacer(minLength: 8)
            control
        }
    }
}

/// Segmentado propio: fondo hundido y pastilla elevada para el activo.
struct GHSegmented<T: Hashable>: View {
    @Environment(\.theme) private var t
    @Binding var selection: T
    let options: [(value: T, label: String)]
    var fill = true

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.value) { opt in
                let active = opt.value == selection
                Text(opt.label)
                    .font(.system(size: 11.5, weight: active ? .medium : .regular))
                    .foregroundColor(active ? t.tx : t.tx.opacity(0.6))
                    .frame(maxWidth: fill ? .infinity : nil)
                    .padding(.horizontal, fill ? 4 : 11).padding(.vertical, 5)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(t.p3)
                                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { selection = opt.value }
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: Theme.rControl, style: .continuous).fill(t.p1b))
    }
}

/// Botón de la app. `.primary` usa el acento; `.plain`, una superficie neutra.
struct GHButton: View {
    @Environment(\.theme) private var t
    enum Kind { case primary, plain }
    let title: String
    var kind: Kind = .plain
    var fill = false
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Text(title)
            .font(.system(size: 12.5, weight: kind == .primary ? .semibold : .regular))
            .foregroundColor(kind == .primary ? .white : t.tx)
            .frame(maxWidth: fill ? .infinity : nil)
            .padding(.horizontal, 13).padding(.vertical, 8)
            .background {
                let shape = RoundedRectangle(cornerRadius: Theme.rInner, style: .continuous)
                ZStack {
                    shape.fill(kind == .primary ? t.ac : t.p2b)
                    shape.strokeBorder(t.bd, lineWidth: Theme.hairline)
                    if hovering { shape.fill(Color.white.opacity(0.06)) }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
            .onHover { hovering = $0 }
    }
}

/// Botón cuadrado de solo icono, con tooltip (barras de herramientas).
struct IconButton: View {
    @Environment(\.theme) private var t
    let symbol: String
    let help: String
    var active = false
    var prominent = false
    var busy = false
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundColor(prominent ? .white : (active ? t.tx : t.tx.opacity(0.7)))
            .frame(width: 28, height: 26)
            .background {
                let shape = RoundedRectangle(cornerRadius: Theme.rSmall, style: .continuous)
                ZStack {
                    if prominent {
                        shape.fill(t.ac)
                    } else if active {
                        shape.fill(t.p3).shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                    } else if hovering {
                        shape.fill(t.p2b)
                    }
                }
            }
            .opacity(busy ? 0.5 : 1)
            .contentShape(Rectangle())
            .onTapGesture { if !busy { action() } }
            .onHover { hovering = $0 }
            .help(help)
    }
}

/// Grupo de botones de icono sobre fondo hundido (selector de vista).
struct IconGroup<Content: View>: View {
    @Environment(\.theme) private var t
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 3) {
            content
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: Theme.rControl, style: .continuous).fill(t.p1b))
    }
}

// MARK: - Gráficas

/// Serie normalizada a [0,1] dibujada como línea + área. Es la primitiva de
/// todas las gráficas de la app (sparklines, frametime, timeline térmica).
struct Sparkline: View {
    let values: [Double]
    var color: Color
    var fillOpacity: Double = 0.35
    var lineWidth: CGFloat = 1.6
    /// Rango fijo; si es nil se autoescala a los datos.
    var range: ClosedRange<Double>? = nil

    var body: some View {
        GeometryReader { geo in
            let pts = points(in: geo.size)
            ZStack {
                if pts.count > 1 {
                    area(pts, height: geo.size.height)
                        .fill(LinearGradient(colors: [color.opacity(fillOpacity), color.opacity(0)],
                                             startPoint: .top, endPoint: .bottom))
                    line(pts)
                        .stroke(color, style: StrokeStyle(lineWidth: lineWidth,
                                                          lineCap: .round, lineJoin: .round))
                }
            }
        }
    }

    private func points(in size: CGSize) -> [CGPoint] {
        guard values.count > 1 else { return [] }
        let lo: Double, hi: Double
        if let range {
            lo = range.lowerBound; hi = range.upperBound
        } else {
            let mn = values.min() ?? 0, mx = values.max() ?? 1
            // Un poco de aire arriba y abajo para que la línea no toque los bordes.
            let pad = Swift.max((mx - mn) * 0.12, 0.0001)
            lo = mn - pad; hi = mx + pad
        }
        let span = Swift.max(hi - lo, 0.0001)
        let dx = size.width / CGFloat(values.count - 1)
        return values.enumerated().map { i, v in
            let n = (Swift.min(Swift.max(v, lo), hi) - lo) / span
            return CGPoint(x: CGFloat(i) * dx, y: size.height * (1 - CGFloat(n)))
        }
    }

    private func line(_ pts: [CGPoint]) -> Path {
        var p = Path()
        p.addLines(pts)
        return p
    }

    private func area(_ pts: [CGPoint], height: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: pts[0].x, y: height))
        p.addLines(pts)
        p.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: height))
        p.closeSubpath()
        return p
    }
}

/// Eje de una gráfica: rejilla con el valor de CADA nivel, para poder leer
/// cualquier punto de la línea y no solo el pico. Marca además el valor actual
/// (último punto) y, si se pide, el máximo.
struct ChartAxis: View {
    @Environment(\.theme) private var t
    let values: [Double]
    /// Rango pintado; si es nil se deduce igual que en `Sparkline`.
    var range: ClosedRange<Double>? = nil
    var unit: String = ""
    var decimals: Int = 0
    /// Niveles de rejilla etiquetados (incluye techo y suelo).
    var levels: Int = 5
    /// Punto y cifra sobre el valor actual.
    var markCurrent = true
    /// Punto y cifra sobre el máximo de la serie.
    var markPeak = false

    private var bounds: (lo: Double, hi: Double)? {
        if let range { return (range.lowerBound, range.upperBound) }
        guard let mn = values.min(), let mx = values.max() else { return nil }
        let pad = Swift.max((mx - mn) * 0.12, 0.0001)
        return (mn - pad, mx + pad)
    }

    private func label(_ v: Double) -> String {
        String(format: "%.\(decimals)f%@", v, unit)
    }

    private func y(_ v: Double, _ b: (lo: Double, hi: Double), _ h: CGFloat) -> CGFloat {
        let span = Swift.max(b.hi - b.lo, 0.0001)
        let f = (Swift.min(Swift.max(v, b.lo), b.hi) - b.lo) / span
        return h * (1 - CGFloat(f))
    }

    var body: some View {
        GeometryReader { geo in
            if let b = bounds, values.count > 1 {
                ZStack(alignment: .topLeading) {
                    grid(b, geo.size)
                    if markPeak, let peak = values.max(), let i = values.firstIndex(of: peak) {
                        marker(peak, at: i, b, geo.size, strong: false)
                    }
                    if markCurrent, let last = values.last {
                        marker(last, at: values.count - 1, b, geo.size, strong: true)
                    }
                }
            }
        }
    }

    /// Rejilla punteada con su valor a la derecha, nivel por nivel.
    private func grid(_ b: (lo: Double, hi: Double), _ size: CGSize) -> some View {
        let n = Swift.max(levels - 1, 1)
        return ZStack(alignment: .topLeading) {
            ForEach(0...n, id: \.self) { i in
                let value = b.hi - (b.hi - b.lo) * Double(i) / Double(n)
                let yPos = size.height * CGFloat(i) / CGFloat(n)
                // La línea deja hueco a la derecha para que no cruce la etiqueta.
                Path { p in
                    p.move(to: CGPoint(x: 0, y: yPos))
                    p.addLine(to: CGPoint(x: Swift.max(size.width - 44, 0), y: yPos))
                }
                .stroke(t.grid, style: StrokeStyle(lineWidth: 1, dash: [3, 4]))

                Text(label(value))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundColor(t.tx.opacity(0.4))
                    .frame(width: 42, alignment: .trailing)
                    .offset(x: size.width - 42,
                            y: Swift.min(Swift.max(yPos - 6, 0), size.height - 12))
            }
        }
    }

    /// Punto con su cifra. `strong` = valor actual, más visible.
    private func marker(_ value: Double, at index: Int,
                        _ b: (lo: Double, hi: Double), _ size: CGSize,
                        strong: Bool) -> some View {
        let x = size.width * CGFloat(index) / CGFloat(Swift.max(values.count - 1, 1))
        let yPos = y(value, b, size.height)
        // Pegado al borde derecho, la etiqueta se dibuja a la izquierda del punto.
        let flip = x > size.width * 0.6
        return ZStack {
            Circle().fill(strong ? t.tx : t.tx.opacity(0.55))
                .frame(width: strong ? 5 : 4, height: strong ? 5 : 4)
            Text(label(value))
                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                .foregroundColor(strong ? t.tx : t.tx.opacity(0.6))
                .fixedSize()
                .padding(.horizontal, 3).padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 3).fill(t.sunk.opacity(0.9)))
                .offset(x: flip ? -30 : 30)
        }
        .position(x: x, y: Swift.min(Swift.max(yPos, 7), size.height - 7))
    }
}

/// Líneas de referencia horizontales punteadas del fondo de las gráficas.
struct GridLines: View {
    @Environment(\.theme) private var t
    var count = 2
    var body: some View {
        GeometryReader { geo in
            Path { p in
                for i in 1...count {
                    let y = geo.size.height * CGFloat(i) / CGFloat(count + 1)
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: geo.size.width, y: y))
                }
            }
            .stroke(t.grid, style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
        }
    }
}

/// Tarjeta compacta «métrica + sparkline» de la rejilla del Panel.
struct MetricTile: View {
    @Environment(\.theme) private var t
    let title: String
    let value: String
    let unit: String
    let series: [Double]
    var color: Color
    var valueColor: Color? = nil
    /// Rango fijo de la gráfica (p. ej. 0…100 en porcentajes).
    var range: ClosedRange<Double>? = nil
    var decimals: Int = 0

    var body: some View {
        Card(radius: Theme.rTile, padding: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.system(size: 11, weight: .medium))
                        .foregroundColor(t.tx.opacity(0.55))
                    Spacer(minLength: 4)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(value).font(Theme.mono(22))
                            .foregroundColor(valueColor ?? t.tx)
                        Text(unit).font(.system(size: 11)).foregroundColor(t.tx.opacity(0.5))
                    }
                }
                ZStack {
                    Sparkline(values: series, color: color, range: range)
                    // El eje convierte la línea en algo legible. Con 44 px de alto
                    // solo caben tres niveles.
                    ChartAxis(values: series, range: range, decimals: decimals,
                              levels: 3, markCurrent: false)
                }
                .frame(height: 44)
            }
        }
    }
}

/// Aviso destacado cuando algo no se puede hacer y conviene explicar por qué.
struct NoticeBox: View {
    @Environment(\.theme) private var t
    let title: String
    let body_: String
    var tone: Tone = .warn

    enum Tone { case warn, bad, info }

    private var color: Color {
        switch tone {
        case .warn: return t.warn
        case .bad: return t.bad
        case .info: return t.acL
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundColor(color)
            Text(body_).font(.system(size: 11)).lineSpacing(2)
                .foregroundColor(t.tx.opacity(0.7))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 13).padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: Theme.rInner, style: .continuous)
            .fill(color.opacity(0.13))
            .overlay(RoundedRectangle(cornerRadius: Theme.rInner, style: .continuous)
                .strokeBorder(color.opacity(0.33), lineWidth: Theme.hairline)))
    }
}

// MARK: - Utilidades de formato

enum Fmt {
    static func int(_ v: Double?) -> String { v.map { String(format: "%.0f", $0) } ?? "—" }
    static func one(_ v: Double?) -> String { v.map { String(format: "%.1f", $0) } ?? "—" }
    static func two(_ v: Double?) -> String { v.map { String(format: "%.2f", $0) } ?? "—" }

    /// Duración legible: 45 s, 2:31, 1 h 12 min.
    static func duration(_ s: TimeInterval) -> String {
        if s < 60 { return String(format: "%.0f s", s) }
        if s < 3600 { return String(format: "%d:%02d", Int(s) / 60, Int(s) % 60) }
        return String(format: "%d h %d min", Int(s) / 3600, (Int(s) % 3600) / 60)
    }

    static func bytes(_ b: Int64) -> String {
        let f = ByteCountFormatter()
        f.allowedUnits = [.useGB, .useMB]
        f.countStyle = .file
        return f.string(fromByteCount: b)
    }
}

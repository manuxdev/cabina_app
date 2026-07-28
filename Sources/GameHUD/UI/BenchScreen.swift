//
//  BenchScreen.swift
//  Benchmark: comparar dos corridas, listado del histórico, tarjeta de resultados
//  y ajustes de captura.
//

import SwiftUI
import AppKit

struct BenchScreen: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.theme) private var t

    private var store: BenchStore { model.bench }

    /// Corrida de la tarjeta de resultados: la primera marcada, o la más reciente.
    private var featured: BenchRun? {
        store.run(store.compare.first) ?? store.runs.first
    }

    /// La columna de "lows" cambia de nombre según lo que se pueda medir.
    private var lowsColumnTitle: String {
        store.runs.contains { $0.stats.hasPerFrameDetail } ? "1% low" : "Mínimo"
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 14) {
                if let waiting = model.fps.secondsWithoutFrames, waiting > 45 {
                    NoticeBox(title: "Sin frames: no hay nada que grabar todavía",
                              body_: "Lanza el juego desde la pestaña Juegos (ahí se le inyecta el volcado del Metal HUD) o reinícialo con la captura ya activa.",
                              tone: .warn)
                }
                comparison
                runList
            }
            // Con scroll propio: la tarjeta de resultados y los ajustes de captura
            // juntos pueden pasar del alto de la ventana.
            ScrollView {
                VStack(spacing: 14) {
                    resultCard
                    captureSettings
                }
                .padding(.trailing, 2)
            }
            .frame(width: 328)
        }
    }

    // MARK: - Comparación

    private var comparison: some View {
        let a = store.run(store.compare.first)
        let b = store.compare.count > 1 ? store.run(store.compare[1]) : nil
        return Card(raised: true, padding: 17) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Text("Comparar corridas").font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    if let a { legend(color: t.acL, "\(a.game) · \(a.dateText)") }
                    if let b { legend(color: t.txDim, "\(b.game) · \(b.dateText)") }
                }
                ZStack {
                    if a == nil { GridLines(count: 2) }
                    if let b {
                        Sparkline(values: fpsSeries(b), color: t.txDim, fillOpacity: 0.10,
                                  lineWidth: 1.4, range: sharedRange(a, b))
                    }
                    if let a {
                        Sparkline(values: fpsSeries(a), color: t.acL, range: sharedRange(a, b))
                        ChartAxis(values: fpsSeries(a), range: sharedRange(a, b),
                                  unit: " fps", levels: 5,
                                  markCurrent: false, markPeak: true)
                    }
                    if a == nil {
                        Text("Aún no hay corridas. Pulsa «Capturar» en la barra superior mientras juegas.")
                            .font(.system(size: 12)).foregroundColor(t.tx.opacity(0.45))
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(height: 214)
                Text("FPS a lo largo de la corrida · más alto es mejor")
                    .font(.system(size: 10)).foregroundColor(t.tx.opacity(0.4))
            }
        }
    }

    /// La serie se guarda como frametimes; se muestra en FPS, que es lo que la
    /// gente compara de un vistazo.
    private func fpsSeries(_ run: BenchRun) -> [Double] {
        run.series.map { $0 > 0 ? 1000 / $0 : 0 }
    }

    /// Misma escala en las dos series: comparar con ejes distintos engaña.
    private func sharedRange(_ a: BenchRun?, _ b: BenchRun?) -> ClosedRange<Double>? {
        let all = (a.map(fpsSeries) ?? []) + (b.map(fpsSeries) ?? [])
        guard let mx = all.max(), mx > 0 else { return nil }
        return 0...mx * 1.08
    }

    private func legend(color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Rectangle().fill(color).frame(width: 14, height: 2)
            Text(text).lineLimit(1)
        }
        .font(.system(size: 11)).foregroundColor(t.tx.opacity(0.75))
    }

    // MARK: - Histórico

    private var runList: some View {
        Card(padding: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    header("Corrida", width: nil)
                    if !store.runs.isEmpty {
                        IconButton(symbol: "trash", help: "Borrar todas las corridas") {
                            store.deleteAll()
                        }
                    }
                    header("Media", width: 62)
                    header(lowsColumnTitle, width: 62)
                    header("Temp máx", width: 74)
                    header("Duración", width: 74)
                }
                // 26 = margen del scroll (12) + relleno de la tarjeta (14), para
                // que las columnas de la cabecera caigan sobre las de las filas.
                .padding(.horizontal, 26).padding(.top, 12).padding(.bottom, 8)

                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(store.runs) { run in
                            runRow(run)
                        }
                    }
                    .padding(.horizontal, 12).padding(.bottom, 12)
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func header(_ text: String, width: CGFloat?) -> some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .semibold)).tracking(0.5)
            .foregroundColor(t.tx.opacity(0.45))
            .frame(width: width, alignment: width == nil ? .leading : .trailing)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
    }

    /// Dos líneas: arriba la corrida y sus cifras, abajo el campo de calidad con
    /// su etiqueta y todo el ancho. Metido en una columna estrecha no se leía.
    private func runRow(_ run: BenchRun) -> some View {
        let selected = store.compare.contains(run.id)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(run.game).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                    Text(run.dateText).font(.system(size: 10.5))
                        .foregroundColor(t.tx.opacity(0.45))
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(Fmt.int(run.stats.avgFPS)).font(Theme.mono(13))
                    .frame(width: 62, alignment: .trailing)
                // Con datos por frame, 1 % low; sin ellos, el mínimo medido.
                Text(run.stats.hasPerFrameDetail
                     ? Fmt.int(run.stats.low1)
                     : (run.stats.minFPS.map(Fmt.int) ?? "—"))
                    .font(Theme.mono(13))
                    .foregroundColor(t.tx.opacity(0.85))
                    .frame(width: 62, alignment: .trailing)
                Text("\(Fmt.int(run.maxTemp))°").font(Theme.mono(12.5, .medium))
                    .foregroundColor(t.tx.opacity(0.7)).frame(width: 74, alignment: .trailing)
                Text(Fmt.duration(run.duration)).font(.system(size: 11.5))
                    .foregroundColor(t.tx.opacity(0.55)).frame(width: 74, alignment: .trailing)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Calidad usada")
                    .font(.system(size: 10, weight: .semibold)).tracking(0.4)
                    .foregroundColor(t.tx.opacity(0.45))
                // `axis: .vertical` lo hace crecer hacia abajo al escribir, para
                // notas de varias líneas (resolución, preset, mods…).
                TextField("p. ej. 1080p Alta · sombras medias",
                          text: presetBinding(run), axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...5)
                    .font(.system(size: 11.5))
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(t.sunk)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(t.bd, lineWidth: Theme.hairline)))
            }
        }
        // Cada corrida es una tarjeta con su borde: así se ve de un golpe qué
        // campo de calidad pertenece a qué corrida.
        .padding(14)
        .background {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            ZStack {
                shape.fill(selected ? t.p2b : t.p1b)
                shape.strokeBorder(selected ? t.acL.opacity(0.7) : t.bd,
                                   lineWidth: selected ? 1.5 : Theme.hairline)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { store.toggleCompare(run.id) }
        .contextMenu {
            Button("Exportar CSV…") { store.exportCSV(run) }
            Button("Eliminar", role: .destructive) { store.delete(run) }
        }
    }

    private func presetBinding(_ run: BenchRun) -> Binding<String> {
        Binding(
            get: { run.preset == "—" ? "" : run.preset },
            set: { new in
                var r = run
                r.preset = new.isEmpty ? "—" : new
                store.update(r)
            }
        )
    }

    // MARK: - Tarjeta de resultados

    private var resultCard: some View {
        Card(radius: Theme.rCard, padding: 18) {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel(text: "Tarjeta de resultados")
                if let run = featured {
                    Text(run.game).font(.system(size: 16, weight: .semibold))
                        .padding(.top, 10)
                    Text("\(MachineInfo.shared.summary) · \(run.preset)")
                        .font(.system(size: 11)).foregroundColor(t.tx.opacity(0.55))

                    HStack(spacing: 8) {
                        cardStat(Fmt.int(run.stats.avgFPS), "MEDIA")
                        if run.stats.hasPerFrameDetail {
                            cardStat(Fmt.int(run.stats.low1), "1% LOW")
                        } else {
                            cardStat(run.stats.minFPS.map(Fmt.int) ?? "—", "MÍNIMO")
                        }
                        cardStat("\(Fmt.int(run.maxTemp))°", "TEMP")
                    }
                    .padding(.top, 14)

                    Sparkline(values: run.series, color: t.txDim, fillOpacity: 0.12)
                        .frame(height: 46).padding(.top, 12)

                    HStack(spacing: 8) {
                        GHButton(title: "Exportar CSV", fill: true) { store.exportCSV(run) }
                        GHButton(title: "Copiar resumen", fill: true) { copySummary(run) }
                    }
                    .padding(.top, 14)
                } else {
                    Text("Sin corridas todavía")
                        .font(.system(size: 12.5)).foregroundColor(t.tx.opacity(0.5))
                        .padding(.vertical, 24)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: Theme.rCard, style: .continuous)
                .fill(LinearGradient(colors: [t.ac.opacity(0.35), Color.white.opacity(0.05)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
        )
    }

    private func cardStat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(Theme.mono(22))
            Text(label).font(.system(size: 9.5)).foregroundColor(t.tx.opacity(0.55))
        }
        .frame(maxWidth: .infinity)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: Theme.rInner, style: .continuous).fill(t.sunk))
    }

    private func copySummary(_ run: BenchRun) {
        let text = """
        \(run.game) · \(run.preset)
        \(MachineInfo.shared.summary)
        Media \(Fmt.int(run.stats.avgFPS)) fps · 1% low \(Fmt.int(run.stats.low1)) · 0.1% low \(Fmt.int(run.stats.low01))
        Frametime máx \(Fmt.one(run.stats.ftMaxMs)) ms · \(run.stats.stutters) stutters
        Temp máx \(Fmt.int(run.maxTemp)) °C · \(Fmt.duration(run.duration)) · \(run.stats.frames) frames
        Medido con GameHUD (stream metal-HUD de Apple)
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        model.notice = "Resumen copiado"
    }

    // MARK: - Ajustes de captura

    private var captureSettings: some View {
        Card(padding: 17) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Captura").font(.system(size: 12.5, weight: .semibold))

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Duración objetivo").font(.system(size: 11.5))
                            .foregroundColor(t.tx.opacity(0.65))
                        Spacer()
                        Text(settings.benchDuration > 0
                             ? "\(Fmt.int(settings.benchDuration)) s" : "manual")
                            .font(Theme.mono(11.5, .medium))
                    }
                    Slider(value: $settings.benchDuration, in: 0...300, step: 10)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Descartar el arranque").font(.system(size: 11.5))
                            .foregroundColor(t.tx.opacity(0.65))
                        Spacer()
                        Text(settings.benchWarmup > 0
                             ? "\(Fmt.int(settings.benchWarmup)) s" : "no descartar")
                            .font(Theme.mono(11.5, .medium))
                    }
                    Slider(value: $settings.benchWarmup, in: 0...120, step: 5)
                    Text("Tira los primeros segundos de la corrida antes de calcular las cifras. Al arrancar, un juego compila shaders y carga texturas: esos frames son lentísimos y hundirían la media sin representar cómo se juega de verdad. Súbelo si el juego tarda en estabilizarse.")
                        .font(.system(size: 10)).foregroundColor(t.tx.opacity(0.45))
                        .fixedSize(horizontal: false, vertical: true)
                }

                SettingRow(label: "Guardar CSV al terminar") {
                    GHSwitch(on: $settings.benchAutoCSV)
                }

                Text("La corrida se corta sola al llegar a la duración objetivo (0 = manual). Los primeros segundos se descartan porque incluyen compilación de shaders.")
                    .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.45))
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)
            }
        }
        .frame(maxHeight: .infinity)
    }
}

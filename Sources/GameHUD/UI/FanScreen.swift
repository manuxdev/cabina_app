//
//  FanScreen.swift
//  Ventiladores: editor gráfico de curva, dial de rpm, presets y comportamiento.
//  Todo lo que se toca aquí se escribe en los archivos que lee el daemon root.
//

import SwiftUI
import AppKit
import GameHUDCore

struct FanScreen: View {
    @ObservedObject var model: AppModel
    @Environment(\.theme) private var t

    private var m: MetricsEngine { model.metrics }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            // Cada columna con su propio scroll: el contenido crece (curvas
            // guardadas, comportamiento) y no debe estirar la ventana.
            ScrollView { curvePanel.padding(.trailing, 2) }
            ScrollView {
                VStack(spacing: 14) {
                    daemonCard
                    dialCard
                    behaviourCard
                }
                .padding(.trailing, 2)
            }
            .frame(width: 330)
        }
    }

    // MARK: - Curva

    private var curvePanel: some View {
        Card(raised: true, padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text("Curva de ventilador").font(.system(size: 12.5, weight: .semibold))
                    Pill(text: model.daemonInstalled
                         ? (FanConfig.isControlEnabled() ? "Control activo" : "Servicio listo")
                         : "Servicio no instalado",
                         color: model.daemonInstalled
                         ? (FanConfig.isControlEnabled() ? t.good.opacity(0.85) : nil)
                         : t.warn.opacity(0.85))
                    Spacer()
                    Text("\(Fmt.int(m.temp)) °C → \(Fmt.int(m.targetRPM)) rpm")
                        .font(Theme.mono(11.5, .medium))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: Theme.rSmall, style: .continuous)
                            .fill(t.p2b))
                    IconButton(symbol: "arrow.counterclockwise",
                               help: "Restaurar la curva recomendada") {
                        restoreRecommended()
                    }
                }

                // Alto FIJO: con `minHeight` la gráfica se estiraba a toda la
                // ventana y la tarjeta quedaba desproporcionada.
                CurveEditor(model: model)
                    .frame(height: 240)

                Text(curveHint)
                    .font(.system(size: 10.5))
                    .foregroundColor(model.curveIsEditable ? t.tx.opacity(0.45) : t.warn)
                    .fixedSize(horizontal: false, vertical: true)

                savedCurves

                sessionResponse
            }
        }
    }

    // MARK: - Curvas guardadas

    @State private var namingCurve = false
    @State private var newCurveName = ""

    /// Varias curvas con nombre: se guardan aparte y aplicar una es escribirla
    /// donde el daemon la lee, así que no hace falta tocar nada más.
    private var savedCurves: some View {
        let lib = model.curves
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                SectionLabel(text: "Mis curvas")
                Spacer()
                IconButton(symbol: "plus", help: "Guardar la curva actual con un nombre") {
                    newCurveName = ""
                    namingCurve = true
                }
                if let active = lib.activeID {
                    IconButton(symbol: "arrow.down.doc",
                               help: "Sobrescribir la curva seleccionada con la actual") {
                        lib.update(active, min: m.fanMin, max: m.fanMax)
                    }
                }
            }

            if namingCurve {
                HStack(spacing: 8) {
                    TextField("Nombre de la curva", text: $newCurveName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(t.sunk)
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(t.bd, lineWidth: Theme.hairline)))
                        .onSubmit { commitNewCurve() }
                    GHButton(title: "Guardar", kind: .primary) { commitNewCurve() }
                    GHButton(title: "Cancelar") { namingCurve = false }
                }
            }

            if lib.curves.isEmpty {
                Text("Aún no has guardado ninguna. Dibuja una curva y pulsa + para tenerla a mano (una silenciosa para trabajar, otra para jugar…).")
                    .font(.system(size: 10)).foregroundColor(t.tx.opacity(0.45))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 92, maximum: 160), spacing: 6)],
                          alignment: .leading, spacing: 6) {
                    ForEach(lib.curves) { saved in
                        curveChip(saved, active: lib.activeID == saved.id)
                    }
                }
            }
        }
        .padding(13)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(t.p1b)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(t.bd, lineWidth: Theme.hairline)))
    }

    private func curveChip(_ saved: SavedCurve, active: Bool) -> some View {
        Text(saved.name)
            .font(.system(size: 11.5, weight: active ? .semibold : .regular))
            .foregroundColor(active ? .white : t.tx.opacity(0.75))
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(active ? t.ac : t.p2b))
            .contentShape(Rectangle())
            .onTapGesture {
                model.curves.apply(saved.id)
                // Aplicar una curva propia implica usar el modo "Mi curva".
                if model.fanMode != .curve { model.setFanMode(.curve) }
                model.curveRevision += 1
            }
            .contextMenu {
                Button("Sobrescribir con la actual") {
                    model.curves.update(saved.id, min: m.fanMin, max: m.fanMax)
                }
                Button("Eliminar", role: .destructive) { model.curves.delete(saved.id) }
            }
    }

    private func commitNewCurve() {
        let saved = model.curves.saveCurrent(as: newCurveName, min: m.fanMin, max: m.fanMax)
        _ = saved
        namingCurve = false
        newCurveName = ""
    }

    /// Qué se está viendo en el editor y si se puede tocar.
    private var curveHint: String {
        switch model.fanMode {
        case .curve:
            return "Arrastra los puntos · clic en vacío añade · doble clic elimina · se aplica al instante"
        case .auto:
            return m.observedCurve().count > 2
                ? "Curva de macOS, medida en esta sesión (no la fijamos nosotros). Cambia a «Mi curva» para mandar tú."
                : "En Auto manda macOS. Aún no hay lecturas suficientes para dibujar su curva: deja la app un rato con el Mac en uso."
        case .quiet, .turbo:
            return "El modo \(model.fanMode.label) usa su propio preset, que no se edita. Cambia a «Mi curva» para dibujar la tuya."
        }
    }

    /// Cómo respondió el ventilador a la temperatura durante la sesión.
    private var sessionResponse: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                SectionLabel(text: "Respuesta en la sesión")
                Spacer()
                legend(t.warn, "Temp")
                legend(t.tx.opacity(0.7), "RPM")
            }
            ZStack {
                Sparkline(values: m.tempHistory, color: t.warn, fillOpacity: 0, lineWidth: 1.5,
                          range: 30...100)
                Sparkline(values: m.fanHistory, color: t.tx.opacity(0.7), fillOpacity: 0,
                          lineWidth: 1.5, range: m.fanMin...m.fanMax)
                ChartAxis(values: m.fanHistory, range: m.fanMin...m.fanMax,
                          unit: " rpm", levels: 3)
            }
            .frame(height: 80)
        }
        .padding(15)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(t.sunk)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(t.bd, lineWidth: Theme.hairline)))
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Rectangle().fill(color).frame(width: 12, height: 2)
            Text(text)
        }
        .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.6))
    }

    // MARK: - Servicio

    private var daemonCard: some View {
        VStack(spacing: 10) {
            if model.daemonNeedsUpdate {
                NoticeBox(title: "El servicio instalado está anticuado",
                          body_: "Es de una versión anterior y no entiende los modos Silencio, Máximo ni Boost: los ignora sin avisar, por eso el ventilador no cambia al elegirlos. Actualízalo para que funcionen.",
                          tone: .warn)
                GHButton(title: "Actualizar servicio…", kind: .primary, fill: true) {
                    model.installDaemonAction?()
                }
            }
            daemonToggleCard
        }
    }

    private var daemonToggleCard: some View {
        Card(padding: 15) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Control del ventilador").font(.system(size: 12.5, weight: .semibold))
                    Text(daemonNote)
                        .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if model.daemonInstalled {
                    GHSwitch(on: Binding(
                        get: { FanConfig.isControlEnabled() },
                        set: { on in
                            FanConfig.setControlEnabled(on)
                            model.fanMode = on ? FanMode.current : .auto
                        }))
                } else {
                    GHButton(title: "Instalar…", kind: .primary) { model.installDaemonAction?() }
                }
            }
        }
    }

    private var daemonNote: String {
        if !model.daemonInstalled {
            return "Hace falta un servicio root para escribir en el SMC. Se instala con tu contraseña de administrador."
        }
        return FanConfig.isControlEnabled()
            ? "GameHUD manda sobre el ventilador. Al apagarlo vuelve el control de macOS."
            : "El ventilador lo gestiona macOS. Enciéndelo para aplicar tu curva."
    }

    // MARK: - Dial

    private var dialCard: some View {
        Card(padding: 18) {
            VStack(spacing: 14) {
                ZStack {
                    let range = Swift.max(m.fanMax - m.fanMin, 1)
                    let frac = Swift.min(Swift.max(((m.fanRPM ?? m.fanMin) - m.fanMin) / range, 0), 1)
                    // Arco de 270°, abierto abajo (como el dial del mockup).
                    Group {
                        Circle()
                            .trim(from: 0, to: 0.75)
                            .stroke(t.grid, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        Circle()
                            .trim(from: 0, to: 0.75 * frac)
                            .stroke(t.acL, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    }
                    .rotationEffect(.degrees(135))
                    .padding(6)

                    VStack(spacing: 4) {
                        Text(Fmt.int(m.fanRPM)).font(Theme.mono(34)).tracking(-1)
                        Text("rpm").font(.system(size: 11)).foregroundColor(t.tx.opacity(0.5))
                    }
                }
                .frame(width: 172, height: 172)
                .animation(.easeOut(duration: 0.4), value: m.fanRPM)

                VStack(spacing: 7) {
                    SectionLabel(text: "Modo")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    GHSegmented(selection: Binding(
                        get: { model.fanMode },
                        set: { model.setFanMode($0) }
                    ), options: FanMode.allCases.map { ($0, $0.label) })

                    // Comparar los modos con cifras: a la temperatura de ahora,
                    // qué rpm pediría cada uno. Es lo que hace evidente en qué se
                    // diferencian, que solo con los nombres no se ve.
                    modeComparison

                    Text(model.fanMode.explanation)
                        .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.5))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(height: 42, alignment: .top)
                }

                if !model.daemonInstalled {
                    Text("Instala el servicio para controlar el rpm.")
                        .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.45))
                        .frame(height: 24)
                }
            }
        }
    }

    /// A la temperatura actual, qué rpm pediría cada modo. Auto no pide nada:
    /// decide macOS, y esa es justo la diferencia con Silencio.
    private var modeComparison: some View {
        let temp = m.temp ?? 0
        return VStack(spacing: 3) {
            Text(temp > 0 ? "A \(Fmt.int(temp)) °C, cada modo pediría:"
                          : "Sin lectura de temperatura")
                .font(.system(size: 9.5)).foregroundColor(t.tx.opacity(0.45))
            HStack(spacing: 0) {
                ForEach(FanMode.allCases) { mode in
                    let active = model.fanMode == mode
                    VStack(spacing: 2) {
                        Text(mode.label)
                            .font(.system(size: 9))
                            .foregroundColor(t.tx.opacity(active ? 0.8 : 0.4))
                        Text(rpmText(for: mode, temp: temp))
                            .font(Theme.mono(11, active ? .semibold : .regular))
                            .foregroundColor(active ? t.acL : t.tx.opacity(0.55))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: Theme.rSmall, style: .continuous)
            .fill(t.sunk))
    }

    private func rpmText(for mode: FanMode, temp: Double) -> String {
        guard temp > 0 else { return "—" }
        guard let curve = mode.curve(min: m.fanMin, max: m.fanMax) else {
            return "macOS"   // Auto: no aplicamos curva
        }
        return Fmt.int(curve.rpm(forTemp: temp, min: m.fanMin, max: m.fanMax))
    }

    // MARK: - Comportamiento

    private var behaviourCard: some View {
        Card(padding: 17) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Comportamiento").font(.system(size: 12.5, weight: .semibold))

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Suavizado (anti-oscilación)").font(.system(size: 11.5))
                            .foregroundColor(t.tx.opacity(0.7))
                        Spacer()
                        Text(Fmt.two(params.alpha)).font(Theme.mono(11.5, .medium))
                    }
                    Slider(value: Binding(
                        get: { params.alpha },
                        set: { var p = params; p.alpha = $0; FanConfig.writeParams(p); paramsTick += 1 }
                    ), in: 0.05...1)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Banda muerta").font(.system(size: 11.5))
                            .foregroundColor(t.tx.opacity(0.7))
                        Spacer()
                        Text("\(Fmt.int(params.deadbandRPM)) rpm").font(Theme.mono(11.5, .medium))
                    }
                    Slider(value: Binding(
                        get: { params.deadbandRPM },
                        set: { var p = params; p.deadbandRPM = $0; FanConfig.writeParams(p); paramsTick += 1 }
                    ), in: 0...500, step: 10)
                }

                Text("El suavizado promedia la temperatura y la banda muerta ignora cambios pequeños de rpm: juntos evitan que el ventilador suba y baje sin parar.")
                    .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.45))
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    GHButton(title: "Importar curva", fill: true) { importCurve() }
                    GHButton(title: "Exportar", fill: true) { exportCurve() }
                }
                .padding(.top, 2)
            }
        }
    }

    // Releer los parámetros tras escribirlos (viven en disco, no en memoria).
    @State private var paramsTick = 0
    private var params: ControlParams {
        _ = paramsTick
        return FanConfig.readParams()
    }

    /// Devuelve la curva del usuario al punto de partida recomendado.
    private func restoreRecommended() {
        FanConfig.writeCurve(.recommended(min: m.fanMin, max: m.fanMax))
        // Solo se ve si el modo usa la curva propia; si no, se cambia a ella.
        if !model.curveIsEditable { model.setFanMode(.curve) }
        model.curveRevision += 1
    }

    private func exportCurve() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "curva-gamehud.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let curve = FanConfig.readCurve() ?? .recommended(min: m.fanMin, max: m.fanMax)
        guard let data = try? JSONEncoder().encode(curve) else { return }
        try? data.write(to: url)
    }

    private func importCurve() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url),
              let curve = try? JSONDecoder().decode(FanCurve.self, from: data) else {
            model.notice = "Ese archivo no es una curva de GameHUD"
            return
        }
        FanConfig.writeCurve(curve)
        if !model.curveIsEditable { model.setFanMode(.curve) }
        model.curveRevision += 1
    }
}

// MARK: - Editor gráfico de curva

/// Plano temperatura × rpm con puntos arrastrables. Escribe la curva en cuanto
/// se suelta un punto: el daemon la recoge en su siguiente ciclo (~2 s).
struct CurveEditor: View {
    @ObservedObject var model: AppModel
    @Environment(\.theme) private var t

    private let tempRange: ClosedRange<Double> = 30...100

    @State private var points: [FanCurvePoint] = []
    @State private var dragging: Int? = nil
    @State private var lastClick: (index: Int, at: Date)? = nil

    private var m: MetricsEngine { model.metrics }

    var body: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.24))
                grid(size)
                axisLabels(size)

                // Curva
                Path { p in
                    let pts = shown.map { pos($0, in: size) }
                    guard let first = pts.first else { return }
                    p.move(to: CGPoint(x: 0, y: first.y))
                    p.addLines(pts)
                    if let last = pts.last { p.addLine(to: CGPoint(x: size.width, y: last.y)) }
                }
                .stroke(editable ? t.acL : t.acL.opacity(0.55),
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round,
                                           dash: editable ? [] : [7, 5]))

                // Marca de la temperatura actual sobre la curva
                if let temp = m.temp {
                    let x = xFor(temp, in: size)
                    let rpm = curve.rpm(forTemp: temp, min: m.fanMin, max: m.fanMax)
                    let y = yFor(rpm, in: size)
                    Path { p in
                        p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                    }
                    .stroke(t.warn, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    Circle().fill(t.warn)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(.black.opacity(0.5), lineWidth: 1.5))
                        .position(x: x, y: y)
                }

                // Puntos arrastrables (solo cuando la curva propia está en uso).
                if editable {
                    ForEach(points.indices, id: \.self) { i in
                        Circle()
                            .fill(t.p2)
                            .overlay(Circle().strokeBorder(dragging == i ? t.acL : t.ac,
                                                           lineWidth: 2.5))
                            .frame(width: 20, height: 20)
                            // Área de agarre mayor que el círculo visible.
                            .contentShape(Circle().inset(by: -8))
                            .position(pos(points[i], in: size))
                            .highPriorityGesture(
                                DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
                                    .onChanged { g in
                                        dragging = i
                                        movePoint(i, to: g.location, in: size)
                                    }
                                    .onEnded { g in
                                        dragging = nil
                                        // El arrastre (minimumDistance 0) se come el
                                        // doble clic, así que lo detectamos aquí.
                                        if g.translation == .zero, isDoubleClick(on: i) {
                                            removePoint(i)
                                        } else {
                                            commit()
                                        }
                                    }
                            )
                    }
                }
            }
            .coordinateSpace(name: space)
            // Un gesto de arrastre propio (aunque no haga nada al mover el fondo)
            // impide que AppKit interprete el arrastre como mover la ventana.
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(space))
                .onEnded { g in
                    guard editable, g.translation == .zero else { return }
                    addPoint(at: g.location, in: size)
                })
        }
        .onAppear(perform: load)
        // Recargar cuando la curva cambia desde fuera (presets, importar, modo).
        .onChange(of: model.curveRevision) { _ in load() }
    }

    private let space = "curve"
    private var editable: Bool { model.curveIsEditable }
    private var curve: FanCurve { FanCurve(points: shown) }

    /// Puntos que se dibujan. En Auto se leen en vivo de las mediciones, para que
    /// la curva de macOS se vaya completando mientras la app está abierta.
    private var shown: [FanCurvePoint] {
        model.fanMode == .auto ? m.observedCurve() : points
    }

    private func load() {
        // En Auto los puntos se calculan en vivo (ver `shown`); aquí solo se carga
        // la curva editable o el preset del modo.
        guard model.fanMode != .auto else { return }
        points = model.effectiveCurve(min: m.fanMin, max: m.fanMax).points
    }

    // MARK: Coordenadas

    private func xFor(_ temp: Double, in size: CGSize) -> CGFloat {
        let f = (temp - tempRange.lowerBound) / (tempRange.upperBound - tempRange.lowerBound)
        return size.width * CGFloat(Swift.min(Swift.max(f, 0), 1))
    }

    private func yFor(_ rpm: Double, in size: CGSize) -> CGFloat {
        let span = Swift.max(m.fanMax - m.fanMin, 1)
        let f = (rpm - m.fanMin) / span
        return size.height * (1 - CGFloat(Swift.min(Swift.max(f, 0), 1)))
    }

    private func pos(_ p: FanCurvePoint, in size: CGSize) -> CGPoint {
        CGPoint(x: xFor(p.temp, in: size), y: yFor(p.rpm, in: size))
    }

    private func tempFor(_ x: CGFloat, in size: CGSize) -> Double {
        let f = Double(Swift.min(Swift.max(x / Swift.max(size.width, 1), 0), 1))
        return tempRange.lowerBound + f * (tempRange.upperBound - tempRange.lowerBound)
    }

    private func rpmFor(_ y: CGFloat, in size: CGSize) -> Double {
        let f = 1 - Double(Swift.min(Swift.max(y / Swift.max(size.height, 1), 0), 1))
        return m.fanMin + f * (m.fanMax - m.fanMin)
    }

    // MARK: Edición

    private func movePoint(_ i: Int, to location: CGPoint, in size: CGSize) {
        guard points.indices.contains(i) else { return }
        var p = points[i]
        p.temp = tempFor(location.x, in: size)
        p.rpm = rpmFor(location.y, in: size)
        // No dejar que un punto salte por encima de sus vecinos.
        if i > 0 { p.temp = Swift.max(p.temp, points[i - 1].temp + 0.5) }
        if i < points.count - 1 { p.temp = Swift.min(p.temp, points[i + 1].temp - 0.5) }
        points[i] = p
    }

    private func addPoint(at location: CGPoint, in size: CGSize) {
        let temp = tempFor(location.x, in: size)
        let rpm = rpmFor(location.y, in: size)
        // Ignorar el clic si cae encima de un punto existente (eso es arrastrar).
        if points.contains(where: { abs(xFor($0.temp, in: size) - location.x) < 12 }) { return }
        points.append(FanCurvePoint(temp: temp, rpm: rpm))
        points.sort { $0.temp < $1.temp }
        commit()
    }

    private func removePoint(_ i: Int) {
        // Una curva necesita al menos dos puntos para tener sentido.
        guard points.count > 2, points.indices.contains(i) else { return }
        points.remove(at: i)
        commit()
    }

    /// ¿Este clic es el segundo sobre el mismo punto en menos de 0,4 s?
    private func isDoubleClick(on index: Int) -> Bool {
        let now = Date()
        defer { lastClick = (index, now) }
        guard let last = lastClick, last.index == index,
              now.timeIntervalSince(last.at) < 0.4 else { return false }
        lastClick = nil
        return true
    }

    private func commit() {
        guard editable else { return }
        FanConfig.writeCurve(FanCurve(points: points))
        // Tras editar puede que ya no coincida con la curva guardada que estaba
        // seleccionada: se recomprueba para no marcar como activa una que cambió.
        model.curves.matchActive()
    }

    // MARK: Rejilla y ejes

    private func grid(_ size: CGSize) -> some View {
        ZStack {
            Path { p in
                for temp in stride(from: 40.0, through: 100.0, by: 10) {
                    let x = xFor(temp, in: size)
                    p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                }
                for i in 1..<5 {
                    let y = size.height * CGFloat(i) / 5
                    p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                }
            }
            .stroke(t.grid, lineWidth: 1)
        }
    }

    private func axisLabels(_ size: CGSize) -> some View {
        ZStack {
            ForEach(Array(stride(from: 40.0, through: 100.0, by: 10)), id: \.self) { temp in
                Text("\(Int(temp))°")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(t.txDim)
                    .position(x: xFor(temp, in: size), y: size.height - 10)
            }
            ForEach(0..<5, id: \.self) { i in
                let rpm = m.fanMin + (m.fanMax - m.fanMin) * Double(4 - i) / 4
                Text("\(Int(rpm))")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(t.txDim)
                    .position(x: 26, y: size.height * CGFloat(i) / 4 + (i == 0 ? 8 : 0))
            }
        }
    }
}

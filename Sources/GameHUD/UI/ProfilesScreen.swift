//
//  ProfilesScreen.swift
//  Perfiles por juego: lo que se aplica solo al detectar/lanzar cada juego, sus
//  alertas propias y el historial acumulado.
//

import SwiftUI

struct ProfilesScreen: View {
    @ObservedObject var model: AppModel
    @Environment(\.theme) private var t

    @State private var selectedID: String?
    // Valores en edición de los slider; se sincronizan al cambiar de juego.
    @State private var memGB: Double = 12
    @State private var tempC: Double = 92

    private var games: [Game] { model.library.games.filter { !$0.hidden } }
    private var selected: Game? {
        games.first { $0.id == selectedID } ?? model.activeGame ?? games.first
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            gameList
            if let game = selected {
                detail(for: game)
            } else {
                empty
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear { syncSliders() }
        .onChange(of: selected?.id) { _ in syncSliders() }
    }

    /// Trae al estado local los umbrales del juego seleccionado (o los globales).
    private func syncSliders() {
        guard let game = selected else { return }
        let p = model.profiles.profile(for: game.id)
        memGB = p.memAlertGB ?? AppSettings.shared.memAlertGB
        tempC = p.tempAlertC ?? AppSettings.shared.tempAlertC
    }

    private var gameList: some View {
        Card(padding: 10) {
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(games) { game in
                        row(game)
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(width: 300)
        .frame(maxHeight: .infinity)
    }

    private func row(_ game: Game) -> some View {
        let active = selected?.id == game.id
        let p = model.profiles.profiles[game.id]
        return HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: game.source.tint).opacity(0.45))
                if let icon = game.icon {
                    Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit)
                        .frame(width: 26, height: 26)
                }
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 2) {
                Text(game.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                Text(p == nil ? "Sin perfil" : "\(p!.fanMode.label) · \(p!.sessions) sesiones")
                    .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.45))
            }
            Spacer(minLength: 0)
            if p?.enabled == true {
                Circle().fill(t.good).frame(width: 6, height: 6)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(active ? t.p2b : .clear))
        .contentShape(Rectangle())
        .onTapGesture { selectedID = game.id }
    }

    private var empty: some View {
        Card(padding: 24) {
            VStack(spacing: 8) {
                Text("No hay juegos en la biblioteca")
                    .font(.system(size: 13, weight: .medium))
                Text("Escanea desde la pestaña Juegos: los perfiles se asignan a lo detectado.")
                    .font(.system(size: 11.5)).foregroundColor(t.tx.opacity(0.5))
                GHButton(title: "Ir a Juegos", kind: .primary) { model.screen = .library }
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Detalle

    private func detail(for game: Game) -> some View {
        let p = model.profiles.profile(for: game.id)
        return ScrollView {
            VStack(spacing: 14) {
                header(game, p)
                // `fixedSize` vertical: las dos tarjetas toman su alto natural (la
                // más alta manda) en vez de estirarse a toda la ventana.
                HStack(alignment: .top, spacing: 14) {
                    onLaunch(game, p)
                    alerts(game, p)
                }
                .fixedSize(horizontal: false, vertical: true)
                history(p)
            }
            .padding(.trailing, 2)
        }
        .frame(maxHeight: .infinity)
    }

    private func header(_ game: Game, _ p: GameProfile) -> some View {
        Card(raised: true, padding: 18) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Color(nsColor: game.source.tint).opacity(0.5))
                    if let icon = game.icon {
                        Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit)
                            .frame(width: 36, height: 36)
                    }
                }
                .frame(width: 54, height: 54)

                VStack(alignment: .leading, spacing: 3) {
                    Text(game.name).font(.system(size: 16, weight: .semibold))
                    Text("\(game.source.label) · el perfil se aplica solo al detectar el proceso")
                        .font(.system(size: 11.5)).foregroundColor(t.tx.opacity(0.5))
                }
                Spacer(minLength: 8)
                GHSwitch(on: bind(game, \.enabled))
            }
        }
    }

    private func onLaunch(_ game: Game, _ p: GameProfile) -> some View {
        Card(padding: 17) {
            VStack(alignment: .leading, spacing: 11) {
                Text("Al iniciar el juego").font(.system(size: 12.5, weight: .semibold))
                    .padding(.bottom, 1)
                SettingRow(label: "Activar Metal HUD") { GHSwitch(on: bind(game, \.enableMetalHUD)) }
                SettingRow(label: "Mostrar overlay") { GHSwitch(on: bind(game, \.showOverlay)) }
                SettingRow(label: "Iniciar captura") { GHSwitch(on: bind(game, \.startCapture)) }
                SettingRow(label: "Curva de ventilador") {
                    Menu(p.fanMode.label) {
                        ForEach(FanMode.allCases) { mode in
                            Button(mode.label) { edit(game) { $0.fanMode = mode } }
                        }
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                }
                GHButton(title: "Aplicar ahora", fill: true) { model.applyProfile(for: game) }
                    .padding(.top, 2)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func alerts(_ game: Game, _ p: GameProfile) -> some View {
        Card(padding: 17) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Alertas").font(.system(size: 12.5, weight: .semibold))

                // Estos slider escriben en estado local y guardan al soltar. Si
                // guardaran en cada paso, cada escritura reconstruiría el árbol
                // (AppModel reemite los cambios del almacén) y el arrastre se
                // cortaba al primer movimiento: por eso no se dejaban deslizar.
                slider("Memoria del proceso", value: $memGB,
                       range: 4...32, step: 1, unit: "GB",
                       commit: { edit(game) { $0.memAlertGB = memGB } })

                slider("Temperatura crítica", value: $tempC,
                       range: 70...100, step: 1, unit: "°C",
                       commit: { edit(game) { $0.tempAlertC = tempC } })

                Text("La memoria unificada de las M no se puede liberar desde fuera: al pasar el umbral solo podemos avisarte para que reinicies el juego.")
                    .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.45))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }

    private func slider(_ label: String, value: Binding<Double>,
                        range: ClosedRange<Double>, step: Double, unit: String,
                        commit: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(.system(size: 11.5)).foregroundColor(t.tx.opacity(0.7))
                Spacer()
                Text("\(Fmt.int(value.wrappedValue)) \(unit)").font(Theme.mono(11.5, .medium))
            }
            Slider(value: value, in: range, step: step) { editing in
                if !editing { commit() }   // guardar al soltar, no en cada paso
            }
        }
    }

    private func history(_ p: GameProfile) -> some View {
        Card(padding: 17) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Historial del perfil").font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    if p.sessions > 0, let game = selected {
                        IconButton(symbol: "arrow.counterclockwise",
                                   help: "Reiniciar el historial (no toca los ajustes)") {
                            model.profiles.resetHistory(game.id)
                        }
                    }
                }
                HStack(spacing: 10) {
                    stat("SESIONES", "\(p.sessions)")
                    // En minutos mientras no llegue a una hora: "0.0" no dice nada.
                    stat("TIEMPO", p.seconds > 0 ? Fmt.duration(p.seconds) : "—")
                    stat("MEDIA FPS", p.avgFPS > 0 ? Fmt.int(p.avgFPS) : "—")
                    stat("THROTTLING", "\(Fmt.int(p.throttlePercent)) %",
                         color: p.throttlePercent > 5 ? t.warn : nil)
                }
                if p.sessions == 0 {
                    Text("Aún sin sesiones. Se anota sola cuando el juego se cierra.")
                        .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.45))
                } else if p.avgFPS == 0 {
                    Text("La media de FPS queda vacía porque macOS 26 no expone el frametime de otros procesos; el resto del historial sí se registra.")
                        .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.45))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func stat(_ label: String, _ value: String, color: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.5))
            Text(value).font(Theme.mono(20)).foregroundColor(color ?? t.tx)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(t.p1b))
    }

    // MARK: - Edición

    private func bind(_ game: Game, _ key: WritableKeyPath<GameProfile, Bool>) -> Binding<Bool> {
        Binding(get: { model.profiles.profile(for: game.id)[keyPath: key] },
                set: { new in edit(game) { $0[keyPath: key] = new } })
    }

    private func edit(_ game: Game, _ change: (inout GameProfile) -> Void) {
        var p = model.profiles.profile(for: game.id)
        change(&p)
        model.profiles.save(p)
    }
}

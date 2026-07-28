//
//  MenuBarView.swift
//  Popover de la barra de menú: vistazo en vivo, controles rápidos y navegación
//  a la ventana principal. Mismo lenguaje visual que la app.
//

import SwiftUI
import GameHUDCore

struct MenuBarView: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var settings = AppSettings.shared

    /// Abre la ventana principal en una pantalla concreta.
    var openWindow: (Screen) -> Void

    private var t: Theme { model.theme }
    private var m: MetricsEngine { model.metrics }
    private var f: FPSEngine { model.fps }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            fpsBlock
            tiles
            actions
            Divider().overlay(t.bd)
            toggles
            fanBlock
            Divider().overlay(t.bd)
            navigation
        }
        .padding(14)
        // Ancho fijo y alto por contenido: el popover se mide una sola vez.
        .frame(width: 334, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.theme, t)
        .foregroundColor(t.tx)
        .background(t.pop)
        .preferredColorScheme(t.dark ? .dark : .light)
    }

    // MARK: - Cabecera

    private var header: some View {
        HStack(spacing: 10) {
            AppMark(size: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.activeGameName ?? AppInfo.name)
                    .font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(subtitle).font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.5))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if f.recording {
                Pill(text: "REC \(Fmt.duration(f.recordingElapsed))", color: t.rec)
            }
        }
        .frame(height: 34)   // alto fijo: el pill de grabación no debe mover nada
    }

    private var subtitle: String {
        let session = Fmt.duration(Date().timeIntervalSince(m.sessionStart))
        if let game = model.activeGame { return "Sesión \(session) · \(game.source.label)" }
        return "Sesión \(session)"
    }

    // MARK: - FPS

    private var fpsBlock: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(f.receiving ? Fmt.int(f.fps) : "—")
                    .font(Theme.mono(40)).tracking(-1.5)
                    .foregroundColor(t.acL)
                Text("FPS · \(Fmt.two(f.frametimeMs)) ms")
                    .font(.system(size: 10)).tracking(0.4)
                    .foregroundColor(t.tx.opacity(0.5))
            }
            VStack(spacing: 3) {
                Sparkline(values: f.series, color: t.acL)
                    .frame(height: 38)
                HStack {
                    Text("1% \(Fmt.int(f.live.low1))")
                    Spacer()
                    Text("0.1% \(Fmt.int(f.live.low01))")
                    Spacer()
                    Text("máx \(Fmt.one(f.live.ftMaxMs)) ms")
                }
                .font(Theme.mono(9.5, .medium))
                .foregroundColor(t.tx.opacity(0.45))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous)
            .fill(LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.04)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(t.bd, lineWidth: Theme.hairline)))
    }

    // MARK: - Rejilla de cifras

    private var tiles: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3),
                  spacing: 8) {
            tile("GPU", Fmt.int(m.gpuUsage), "%")
            tile("CPU", Fmt.int(m.cpuUsage), "%")
            tile("TEMP", Fmt.int(m.temp), "°",
                 color: (m.temp ?? 0) >= settings.tempAlertC ? t.bad : nil)
            tile("FAN", Fmt.int(m.fanPercent), "%")
            tile("WATT", Fmt.int(m.watts), "W")
            tile("MEM", f.memoryMB > 0 ? Fmt.one(f.memoryMB / 1024) : "—", "GB",
                 color: f.memoryMB / 1024 >= settings.memAlertGB ? t.bad : nil)
        }
    }

    private func tile(_ key: String, _ value: String, _ unit: String,
                      color: Color? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(key).font(.system(size: 9, weight: .semibold)).tracking(0.6)
                .foregroundColor(t.tx.opacity(0.45))
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(Theme.mono(15)).foregroundColor(color ?? t.tx)
                Text(unit).font(.system(size: 9)).foregroundColor(t.tx.opacity(0.45))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: Theme.rInner, style: .continuous).fill(t.p1b))
    }

    // MARK: - Acciones

    private var actions: some View {
        HStack(spacing: 8) {
            GHButton(title: f.recording ? "Parar captura" : "Capturar",
                     kind: f.recording ? .plain : .primary, fill: true) {
                f.recording ? f.finishRecording().map { _ in } ?? () : f.startRecording()
            }
            GHButton(title: "Abrir") { openWindow(.panel) }
        }
    }

    private var toggles: some View {
        VStack(spacing: 2) {
            row("Overlay en juego", on: Binding(
                get: { model.overlayVisible },
                set: { _ in model.toggleOverlayAction?() }))
            row("Metal HUD", on: Binding(
                get: { MetalHUD.isEnabled() },
                set: { MetalHUD.setEnabled($0) }))
            row("Captura de FPS", on: Binding(
                get: { f.active }, set: { $0 ? f.start() : f.stop() }))
            row("Solo con un juego en marcha", on: Binding(
                get: { settings.overlayOnlyInGame },
                set: { settings.overlayOnlyInGame = $0; model.overlayRuleChanged() }))

            HStack(spacing: 10) {
                Text("Mostrar/ocultar overlay").font(.system(size: 12.5))
                Spacer()
                HotkeyField(code: $settings.hotKeyCode, modifiers: $settings.hotKeyModifiers)
            }
            .padding(.horizontal, 4).padding(.vertical, 3)

            HStack(spacing: 10) {
                Text("Capturar corrida").font(.system(size: 12.5))
                Spacer()
                HotkeyField(code: $settings.recHotKeyCode,
                            modifiers: $settings.recHotKeyModifiers)
            }
            .padding(.horizontal, 4).padding(.vertical, 3)
        }
    }

    private func row(_ label: String, on: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.system(size: 12.5))
            Spacer()
            GHSwitch(on: on)
        }
        .padding(.horizontal, 4).padding(.vertical, 4)
    }

    // MARK: - Ventilador

    private var fanBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel(text: "Perfil de ventilador · \(Fmt.int(m.fanPercent)) %")
            GHSegmented(selection: Binding(
                get: { model.fanMode }, set: { model.setFanMode($0) }
            ), options: FanMode.allCases.map { ($0, $0.label) })

            if !model.daemonInstalled {
                Text("Instala el servicio en Ventiladores para controlar el rpm.")
                    .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.45))
                    .frame(height: 24)
            }
        }
    }

    // MARK: - Navegación

    private var navigation: some View {
        HStack(spacing: 14) {
            link("Biblioteca") { openWindow(.library) }
            link("Ventiladores") { openWindow(.fan) }
            link("Ajustes…") { openWindow(.hud) }
            Spacer()
            link("Salir") { model.quitAction?() }
        }
        .font(.system(size: 11.5))
        .foregroundColor(t.tx.opacity(0.6))
    }

    private func link(_ title: String, action: @escaping () -> Void) -> some View {
        Text(title)
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
    }
}

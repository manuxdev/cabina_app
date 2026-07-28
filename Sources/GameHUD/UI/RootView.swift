//
//  RootView.swift
//  Estructura de la ventana principal: barra lateral de navegación + barra de
//  herramientas + la pantalla activa. Sigue el mockup `GameHUD.dc.html`.
//

import SwiftUI
import GameHUDCore

struct RootView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let t = model.theme
        HStack(spacing: 0) {
            Sidebar(model: model)
            content
        }
        .environment(\.theme, t)
        .foregroundColor(t.tx)
        .background(WindowBackground(wallpaper: model.appearance.wallpaper, dark: t.dark))
        .preferredColorScheme(t.dark ? .dark : .light)
    }

    private var content: some View {
        let t = model.theme
        return VStack(spacing: 0) {
            Toolbar(model: model)
            ZStack {
                switch model.screen {
                case .library:  LibraryScreen(model: model)
                case .panel:    PanelScreen(model: model)
                case .perf:     PerfScreen(model: model)
                case .bench:    BenchScreen(model: model)
                case .fan:      FanScreen(model: model)
                case .profiles: ProfilesScreen(model: model)
                case .hud:      HudScreen(model: model)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(t.dark ? Color.white.opacity(0.03) : Color.white.opacity(0.10))
    }
}

// MARK: - Fondo

/// Tinte de la ventana. El material translúcido lo pone `NSVisualEffectView`
/// por debajo (ver MainWindowController); aquí solo va el color de marca.
private struct WindowBackground: View {
    let wallpaper: Wallpaper
    let dark: Bool

    var body: some View {
        let c = wallpaper.tint
        ZStack {
            (dark ? Color.black.opacity(0.35) : Color.white.opacity(0.35))
            RadialGradient(colors: [c[0].opacity(dark ? 0.55 : 0.30), .clear],
                           center: .init(x: 0.12, y: 0.06), startRadius: 0, endRadius: 800)
            RadialGradient(colors: [c[1].opacity(dark ? 0.45 : 0.25), .clear],
                           center: .init(x: 0.92, y: 0.18), startRadius: 0, endRadius: 700)
            RadialGradient(colors: [c[2].opacity(dark ? 0.40 : 0.22), .clear],
                           center: .init(x: 0.6, y: 1.0), startRadius: 0, endRadius: 800)
        }
        .ignoresSafeArea()
    }
}

// MARK: - Barra lateral

private struct Sidebar: View {
    @ObservedObject var model: AppModel
    @Environment(\.theme) private var t

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // Hueco de los semáforos de la ventana.
            Color.clear.frame(height: 28)

            HStack(spacing: 10) {
                AppMark(size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(AppInfo.name).font(.system(size: 13.5, weight: .semibold))
                    Text(MachineInfo.shared.summary)
                        .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.5))
                }
            }
            .padding(.horizontal, 10).padding(.bottom, 14)

            group("Biblioteca")
            item(.library, count: "\(model.library.games.count)")

            group("Monitor")
            item(.panel)
            item(.perf)
            item(.bench)

            group("Control")
            item(.fan)
            item(.profiles)
            item(.hud)

            Spacer(minLength: 12)
            statusCard
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 14)
        .frame(width: 222)
        .background(t.p1)
        .overlay(alignment: .trailing) { Rectangle().fill(t.bd).frame(width: Theme.hairline) }
    }

    private func group(_ title: String) -> some View {
        Text(title.uppercased())
            .font(Theme.sectionLabel).tracking(0.6)
            .foregroundColor(t.tx.opacity(0.42))
            .padding(.horizontal, 10)
            .padding(.top, 14).padding(.bottom, 6)
    }

    private func item(_ screen: Screen, count: String? = nil) -> some View {
        let active = model.screen == screen
        return HStack(spacing: 10) {
            NavIcon(screen: screen)
                .frame(width: 15, height: 14)
            Text(screen.title).font(.system(size: 12.5, weight: active ? .medium : .regular))
            Spacer(minLength: 4)
            if let count {
                Text(count).font(Theme.mono(10.5, .medium)).foregroundColor(t.tx.opacity(0.5))
            }
        }
        .foregroundColor(active ? t.tx : t.tx.opacity(0.72))
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background {
            if active {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(t.p2b)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(t.bd, lineWidth: Theme.hairline))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { model.screen = screen }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                Circle().fill(model.statusColor).frame(width: 7, height: 7)
                Text(model.statusText).font(.system(size: 11.5, weight: .semibold))
            }
            Text(model.statusNote)
                .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.5))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(t.p1b)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(t.bd, lineWidth: Theme.hairline))
        )
    }
}

/// Marca de la app: cuadrado con degradado y el símbolo del HUD.
struct AppMark: View {
    @Environment(\.theme) private var t
    var size: CGFloat = 30
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
            .fill(LinearGradient(colors: [t.acL, Color(red: 0.64, green: 0.46, blue: 0.92)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: size, height: size)
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.1, style: .continuous)
                    .strokeBorder(.white.opacity(0.95), lineWidth: size * 0.066)
                    .frame(width: size * 0.37, height: size * 0.37)
            }
            .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
    }
}

/// Iconos de la navegación, dibujados a mano para no depender de SF Symbols
/// concretos (cambian entre versiones de macOS).
private struct NavIcon: View {
    @Environment(\.theme) private var t
    let screen: Screen

    var body: some View {
        switch screen {
        case .library:
            let cell = RoundedRectangle(cornerRadius: 1, style: .continuous)
            VStack(spacing: 2) {
                HStack(spacing: 2) { cell; cell }
                HStack(spacing: 2) { cell; cell }
            }
        case .panel:
            HStack(alignment: .bottom, spacing: 2) {
                bar(0.45); bar(1.0); bar(0.68)
            }
        case .perf:
            ZStack(alignment: .bottomLeading) {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: 0, y: 14))
                    p.addLine(to: CGPoint(x: 15, y: 14))
                }.stroke(.primary, lineWidth: 1.8)
                Path { p in
                    p.move(to: CGPoint(x: 2, y: 11)); p.addLine(to: CGPoint(x: 7, y: 5))
                    p.addLine(to: CGPoint(x: 10, y: 8)); p.addLine(to: CGPoint(x: 14, y: 2))
                }.stroke(.primary, style: StrokeStyle(lineWidth: 1.8, lineJoin: .round))
            }
        case .bench:
            ZStack {
                Circle().strokeBorder(.primary, lineWidth: 1.8)
                Capsule().fill(.primary).frame(width: 1.8, height: 5)
                    .offset(y: -2.5)
            }
        case .fan:
            ZStack {
                Circle().strokeBorder(.primary, lineWidth: 1.8)
                Circle().fill(.primary).frame(width: 2.5, height: 2.5)
            }
        case .profiles:
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(.primary, lineWidth: 1.8)
        case .hud:
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(.primary, lineWidth: 1.8)
                .overlay(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 1).fill(.primary)
                        .frame(width: 5, height: 4).padding(2.5)
                }
        }
    }

    private func bar(_ h: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 1).fill(.primary)
            .frame(width: 3, height: 14 * h)
    }
}

// MARK: - Barra de herramientas

private struct Toolbar: View {
    @ObservedObject var model: AppModel
    @Environment(\.theme) private var t

    var body: some View {
        HStack(spacing: 12) {
            Text(model.screen.title)
                .font(.system(size: 15, weight: .semibold))

            if let game = model.activeGameName {
                HStack(spacing: 7) {
                    Circle().fill(t.good).frame(width: 6, height: 6)
                    Text(game).lineLimit(1)
                }
                .font(.system(size: 11.5))
                .padding(.leading, 7).padding(.trailing, 10).padding(.vertical, 4)
                .background(Capsule().fill(t.p2b)
                    .overlay(Capsule().strokeBorder(t.bd, lineWidth: Theme.hairline)))
            }

            if let notice = model.notice {
                Text(notice)
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(t.warn.opacity(0.18))
                        .overlay(Capsule().strokeBorder(t.warn.opacity(0.35), lineWidth: Theme.hairline)))
                    .onTapGesture { model.notice = nil }
            }

            Spacer(minLength: 8)

            toggleChip("Overlay", on: model.overlayVisible) { model.toggleOverlayAction?() }
            recordChip
        }
        .padding(.horizontal, 20)
        .frame(height: 56)
        .background(t.dark ? Color.white.opacity(0.03) : Color.white.opacity(0.25))
        .overlay(alignment: .bottom) { Rectangle().fill(t.bd).frame(height: Theme.hairline) }
    }

    private func toggleChip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Text(title)
            .font(.system(size: 12, weight: on ? .medium : .regular))
            .foregroundColor(on ? .white : t.tx.opacity(0.75))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(on ? t.ac : t.p2b)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(t.bd, lineWidth: Theme.hairline))
            )
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
    }

    private var recordChip: some View {
        let rec = model.fps.recording
        return HStack(spacing: 7) {
            Circle().fill(rec ? .white : t.tx.opacity(0.45)).frame(width: 7, height: 7)
            Text(rec ? Fmt.duration(model.fps.recordingElapsed) : "Capturar")
                .font(rec ? Theme.mono(12, .medium) : .system(size: 12))
        }
        .foregroundColor(rec ? .white : t.tx.opacity(0.85))
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(rec ? t.rec : t.p2b)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(t.bd, lineWidth: Theme.hairline))
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if model.fps.recording { model.fps.finishRecording() } else { model.fps.startRecording() }
        }
    }
}

// MARK: - Información de la máquina (para la cabecera de la barra lateral)

final class MachineInfo {
    static let shared = MachineInfo()
    let summary: String

    private init() {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var brand = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("machdep.cpu.brand_string", &brand, &size, nil, 0)
        let chip = String(cString: brand)
            .replacingOccurrences(of: "Apple ", with: "")
            .trimmingCharacters(in: .whitespaces)

        let cores = ProcessInfo.processInfo.processorCount
        let ramGB = Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded())
        summary = chip.isEmpty ? "\(cores) núcleos · \(ramGB) GB"
                               : "\(chip) · \(cores)C · \(ramGB) GB"
    }
}

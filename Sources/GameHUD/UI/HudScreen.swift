//
//  HudScreen.swift
//  Overlay y HUD: qué widgets se ven, tema de la app, apariencia del overlay y
//  ajustes de sistema. La vista previa de la derecha es el overlay de verdad.
//

import SwiftUI
import AppKit
import Carbon.HIToolbox

struct HudScreen: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var appearance = Appearance.shared
    @Environment(\.theme) private var t

    var body: some View {
        ScrollView {
            // Dos columnas: los ajustes se leen mejor en corto que en una tira
            // larguísima de una sola columna.
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 14) {
                    widgets
                    overlayLook
                }
                VStack(spacing: 14) {
                    metalHudCard
                    themeCard
                    system
                }
            }
            .padding(.trailing, 4)
        }
    }

    // MARK: - Widgets

    private var widgets: some View {
        Card(raised: true, padding: 17) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Widgets del overlay").font(.system(size: 12.5, weight: .semibold))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8),
                                    GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(HUDWidget.allCases) { w in
                        widgetChip(w)
                    }
                }
            }
        }
    }

    private func widgetChip(_ w: HUDWidget) -> some View {
        let on = settings.hudWidgets.contains(w)
        return HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(on ? t.ac : Color.clear)
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(on ? t.ac : t.tx.opacity(0.35), lineWidth: 1.5))
                .frame(width: 14, height: 14)
            Text(w.label).font(.system(size: 12))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11).padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: Theme.rInner, style: .continuous)
            .fill(on ? t.p2b : t.p1b))
        .contentShape(Rectangle())
        .onTapGesture { settings.toggle(w) }
    }

    // MARK: - Metal HUD de Apple

    /// El HUD propio de Apple es otra cosa distinta de nuestro overlay: lo dibuja
    /// el sistema dentro del juego y se configura por variables de sesión.
    private var metalHudCard: some View {
        Card(padding: 17) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Metal HUD de Apple").font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    GHSwitch(on: Binding(
                        get: { MetalHUD.isEnabled() },
                        set: { MetalHUD.setEnabled($0); metalTick += 1 }))
                }
                Text("Lo dibuja macOS dentro del juego, aparte de nuestro overlay. Los cambios afectan a los juegos que se lancen después.")
                    .font(.system(size: 10.5)).foregroundColor(t.tx.opacity(0.45))
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Métricas visibles").font(.system(size: 11.5))
                        .foregroundColor(t.tx.opacity(0.7))
                    FlowChips(options: MetalHUD.Element.allCases,
                              isOn: { settings.metalElements.contains($0) },
                              label: { $0.label },
                              toggle: { settings.toggleMetalElement($0) },
                              minWidth: 92)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Posición").font(.system(size: 11.5)).foregroundColor(t.tx.opacity(0.7))
                    alignmentGrid
                }

                sliderRow("Opacidad", value: Binding(
                    get: { settings.metalOpacity * 100 },
                    set: { settings.metalOpacity = $0 / 100 }), range: 20...100, unit: "%")
                sliderRow("Tamaño", value: Binding(
                    get: { settings.metalScale * 100 },
                    set: { settings.metalScale = $0 / 100 }), range: 5...60, unit: "%")

                GHButton(title: "Reaplicar a la sesión", fill: true) {
                    settings.applyMetalAppearance()
                }
            }
        }
    }

    @State private var metalTick = 0

    /// Rejilla 3×3 con las nueve posiciones que admite el HUD.
    private var alignmentGrid: some View {
        let cells: [[MetalHUD.Alignment]] = [
            [.topleft, .topcenter, .topright],
            [.centerleft, .centered, .centerright],
            [.bottomleft, .bottomcenter, .bottomright]
        ]
        return VStack(spacing: 4) {
            ForEach(cells.indices, id: \.self) { row in
                HStack(spacing: 4) {
                    ForEach(cells[row]) { pos in
                        let on = settings.metalAlignment == pos
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(on ? t.ac : t.p1b)
                            .frame(height: 20)
                            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .strokeBorder(on ? t.acL : t.bd, lineWidth: Theme.hairline))
                            .contentShape(Rectangle())
                            .onTapGesture { settings.metalAlignment = pos }
                            .help(pos.label)
                    }
                }
            }
        }
        .frame(width: 120)
    }

    // MARK: - Tema

    private var themeCard: some View {
        Card(raised: true, padding: 17) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Tema de la app").font(.system(size: 12.5, weight: .semibold))

                GHSegmented(selection: Binding(
                    get: { appearance.dark }, set: { appearance.dark = $0 }
                ), options: [(true, "Oscuro"), (false, "Claro")])

                VStack(alignment: .leading, spacing: 8) {
                    Text("Color principal").font(.system(size: 11.5))
                        .foregroundColor(t.tx.opacity(0.7))
                    HStack(spacing: 10) {
                        ForEach(Accent.allCases) { a in
                            Circle().fill(a.base)
                                .frame(width: 24, height: 24)
                                .overlay(Circle().strokeBorder(
                                    appearance.accent == a ? t.tx : t.bd,
                                    lineWidth: appearance.accent == a ? 2 : Theme.hairline))
                                .onTapGesture { appearance.accent = a }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Fondo").font(.system(size: 11.5)).foregroundColor(t.tx.opacity(0.7))
                    HStack(spacing: 8) {
                        ForEach(Wallpaper.allCases) { w in
                            VStack(spacing: 5) {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(LinearGradient(colors: w.tint,
                                                         startPoint: .topLeading,
                                                         endPoint: .bottomTrailing))
                                    .frame(height: 34)
                                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(appearance.wallpaper == w ? t.acL : t.bd,
                                                      lineWidth: appearance.wallpaper == w ? 1.5 : Theme.hairline))
                                Text(w.label).font(.system(size: 10))
                                    .foregroundColor(t.tx.opacity(appearance.wallpaper == w ? 0.9 : 0.5))
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { appearance.wallpaper = w }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Apariencia del overlay

    private var overlayLook: some View {
        Card(padding: 17) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Apariencia del overlay").font(.system(size: 12.5, weight: .semibold))

                VStack(alignment: .leading, spacing: 6) {
                    Text("Orientación").font(.system(size: 11.5)).foregroundColor(t.tx.opacity(0.7))
                    GHSegmented(selection: $settings.hudOrientation, options: [
                        (HUDOrientation.vertical, "Vertical"), (.horizontal, "Horizontal")
                    ])
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Estilo de las métricas").font(.system(size: 11.5))
                        .foregroundColor(t.tx.opacity(0.7))
                    GHSegmented(selection: $settings.hudLabelMode, options: [
                        (HUDLabelMode.both, "Etiqueta y valor"),
                        (.value, "Solo valor"), (.label, "Solo etiqueta")
                    ])
                }

                sliderRow("Opacidad", value: $settings.hudOpacity, range: 30...100, unit: "%")
                sliderRow("Escala", value: $settings.hudScale, range: 70...150, unit: "%")

                // La gráfica ya no vive aquí: es un widget más, arriba.
                SettingRow(label: "Modo compacto") { GHSwitch(on: $settings.hudCompact) }
            }
        }
    }

    private func sliderRow(_ label: String, value: Binding<Double>,
                           range: ClosedRange<Double>, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label).font(.system(size: 11.5)).foregroundColor(t.tx.opacity(0.7))
                Spacer()
                Text("\(Fmt.int(value.wrappedValue)) \(unit)").font(Theme.mono(11.5, .medium))
            }
            Slider(value: value, in: range, step: 1)
        }
    }

    // MARK: - Sistema

    private var system: some View {
        Card(padding: 17) {
            VStack(alignment: .leading, spacing: 11) {
                Text("Sistema").font(.system(size: 12.5, weight: .semibold))

                SettingRow(label: "Atajo para mostrar/ocultar") {
                    HotkeyField(code: $settings.hotKeyCode, modifiers: $settings.hotKeyModifiers)
                }
                SettingRow(label: "Atajo para capturar") {
                    HotkeyField(code: $settings.recHotKeyCode,
                                modifiers: $settings.recHotKeyModifiers)
                }
                Text("Los atajos son globales: funcionan dentro del juego. El de capturar arranca con 5 segundos de cuenta atrás.")
                    .font(.system(size: 10)).foregroundColor(t.tx.opacity(0.4))
                    .fixedSize(horizontal: false, vertical: true)
                SettingRow(label: "Intervalo de refresco") {
                    Text("\(Fmt.two(settings.refreshInterval)) s")
                        .font(Theme.mono(11.5, .medium))
                }
                Slider(value: $settings.refreshInterval, in: 0.2...3, step: 0.1)
                Text("Cada cuánto se leen los sensores. Más bajo va más fino en juego; por debajo de 0,2 s no compensa, porque los sensores no cambian tan rápido.")
                    .font(.system(size: 10)).foregroundColor(t.tx.opacity(0.4))
                    .fixedSize(horizontal: false, vertical: true)

                SettingRow(label: "Mostrar solo con un juego en marcha") {
                    GHSwitch(on: Binding(
                        get: { settings.overlayOnlyInGame },
                        set: { settings.overlayOnlyInGame = $0; model.overlayRuleChanged() }))
                }
                Text("Se detecta por el proceso del juego, así que aparece y desaparece solo. Apágalo para tener el overlay siempre visible.")
                    .font(.system(size: 10)).foregroundColor(t.tx.opacity(0.4))
                    .fixedSize(horizontal: false, vertical: true)
                SettingRow(label: "Mini-monitor en barra de menú") {
                    GHSwitch(on: $settings.menuBarEnabled)
                }
                if settings.menuBarEnabled {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Métricas de la barra de menú").font(.system(size: 11))
                            .foregroundColor(t.tx.opacity(0.55))
                        FlowChips(options: HUDWidget.menuBarCases,
                                  isOn: { settings.menuBarWidgets.contains($0) },
                                  label: { $0.short },
                                  toggle: { settings.toggleMenuBar($0) })
                        Text("El FPS y el frametime solo aparecen mientras llegan frames del juego.")
                            .font(.system(size: 10)).foregroundColor(t.tx.opacity(0.4))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 2)
                }
                SettingRow(label: "Abrir al iniciar sesión") {
                    GHSwitch(on: Binding(
                        get: { LaunchAtLogin.isEnabled },
                        set: { LaunchAtLogin.set($0) }))
                }
            }
        }
    }

}

// MARK: - Chips compactas

/// Fila de etiquetas seleccionables que salta de línea sola.
private struct FlowChips<T: Hashable>: View {
    @Environment(\.theme) private var t
    let options: [T]
    let isOn: (T) -> Bool
    let label: (T) -> String
    let toggle: (T) -> Void
    var minWidth: CGFloat = 46

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: minWidth, maximum: minWidth * 2), spacing: 5)]
    }

    var body: some View {
        LazyVGrid(columns: columns, alignment: .leading, spacing: 5) {
            ForEach(options, id: \.self) { opt in
                let on = isOn(opt)
                Text(label(opt))
                    .font(.system(size: 10.5, weight: on ? .semibold : .regular,
                                  design: .monospaced))
                    .foregroundColor(on ? .white : t.tx.opacity(0.6))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(on ? t.ac : t.p1b))
                    .contentShape(Rectangle())
                    .onTapGesture { toggle(opt) }
            }
        }
    }
}

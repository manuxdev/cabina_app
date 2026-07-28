//
//  HotkeyField.swift
//  Campo para elegir el atajo global del overlay. Compartido por la pantalla
//  Overlay y HUD y por el popover de la barra de menu.
//

import SwiftUI
import AppKit
import Carbon.HIToolbox

// MARK: - Campo de atajo

/// Captura una combinación de teclas: al pulsarlo escucha el siguiente keyDown.
/// Exige al menos un modificador para no robar teclas sueltas al sistema.
struct HotkeyField: View {
    @Binding var code: Int
    @Binding var modifiers: Int
    @Environment(\.theme) private var t

    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        // Los símbolos de modificador (⌥⌘) son diminutos a tamaño de cuerpo:
        // aquí van más grandes para que el atajo se lea de un vistazo.
        Text(recording ? "Pulsa una combinación…" : HotkeyFormat.string(code: code, mods: modifiers))
            .font(recording ? .system(size: 12)
                            : .system(size: 15, weight: .semibold, design: .monospaced))
            .foregroundColor(recording ? t.acL : t.tx)
            .padding(.horizontal, 11).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(t.p2b)
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(recording ? t.acL.opacity(0.6) : t.bd,
                                  lineWidth: Theme.hairline)))
            .contentShape(Rectangle())
            .onTapGesture { startRecording() }
            .onDisappear { stopRecording() }
    }

    private func startRecording() {
        guard !recording else { stopRecording(); return }
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = HotkeyFormat.carbonModifiers(from: event.modifierFlags)
            guard mods != 0 else { return nil }   // tragarse la tecla suelta
            code = Int(event.keyCode)
            modifiers = mods
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

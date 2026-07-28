//
//  MenuBarController.swift
//  Ítem de la barra de menú con una métrica en vivo (cambia a FPS al detectar
//  juego) + popover SwiftUI de controles.
//

import AppKit
import SwiftUI

final class MenuBarController {
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private let model: AppModel
    private var barTimer: Timer?
    private var hosting: NSHostingController<MenuBarView>!

    /// Ancho del popover; el alto lo fija el contenido de SwiftUI.
    private static let popoverWidth: CGFloat = 334

    init(model: AppModel, openWindow: @escaping (Screen) -> Void) {
        self.model = model

        popover.behavior = .transient
        popover.animates = false

        hosting = NSHostingController(
            rootView: MenuBarView(model: model, openWindow: { [weak self] screen in
                self?.popover.performClose(nil)
                openWindow(screen)
            })
        )
        // Sin esto el popover se abre con un tamaño provisional y salta de sitio
        // en cuanto SwiftUI mide el contenido de verdad.
        hosting.sizingOptions = [.preferredContentSize]
        hosting.view.layoutSubtreeIfNeeded()
        popover.contentSize = NSSize(width: Self.popoverWidth,
                                     height: hosting.view.fittingSize.height)
        popover.contentViewController = hosting

        if AppSettings.shared.menuBarEnabled { install() }

        startTimer()
    }

    private func install() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        item.button?.imagePosition = .imageOnly
        statusItem = item
        updateTitle()
    }

    private func uninstall() {
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }

    /// El título de la barra sigue el mismo ritmo que las métricas, pero sin
    /// bajar de 0,3 s: repintar el `NSStatusItem` más a menudo no se aprecia.
    private func startTimer() {
        barTimer?.invalidate()
        let interval = max(0.3, AppSettings.shared.refreshInterval)
        barTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.sync()
        }
        currentInterval = interval
    }

    private var currentInterval: TimeInterval = 0

    private func sync() {
        // Reajustar si el usuario cambió el intervalo en Ajustes.
        let wantedInterval = max(0.3, AppSettings.shared.refreshInterval)
        if abs(wantedInterval - currentInterval) > 0.01 { startTimer() }

        let wanted = AppSettings.shared.menuBarEnabled
        if wanted && statusItem == nil { install() }
        if !wanted && statusItem != nil { uninstall() }
        updateTitle()
    }

    /// Métricas elegidas en Overlay y HUD, en columnas de dos líneas (etiqueta
    /// arriba, valor abajo). El FPS solo aparece mientras llegan frames.
    private func updateTitle() {
        guard let button = statusItem?.button else { return }
        let m = model.metrics
        let f = model.fps
        let wanted = AppSettings.shared.menuBarWidgets

        // Etiqueta nil = el valor se explica solo (los grados y los vatios llevan
        // su símbolo), así que va a una línea y centrado.
        var columns: [(label: String?, value: String)] = []
        for w in HUDWidget.menuBarCases where wanted.contains(w) {
            switch w {
            case .fps:
                if f.receiving { columns.append(("FPS", String(format: "%.0f", f.fps))) }
            case .frametime:
                if f.receiving { columns.append(("FT", String(format: "%.1f", f.frametimeMs))) }
            case .cpu:
                columns.append(("CPU", String(format: "%.0f%%", m.cpuUsage)))
            case .gpu:
                if let g = m.gpuUsage { columns.append(("GPU", String(format: "%.0f%%", g))) }
            case .temp:
                if let t = m.temp { columns.append((nil, String(format: "%.0f°", t))) }
            case .watts:
                if let w = m.watts { columns.append((nil, String(format: "%.0fW", w))) }
            case .ram:
                // En % de la RAM del sistema, como el resto de porcentajes.
                columns.append(("RAM", String(format: "%.0f%%", m.ramPercent)))
            case .fan:
                if let p = m.fanPercent { columns.append(("FAN", String(format: "%.0f%%", p))) }
            case .chart:
                break   // la gráfica es solo del overlay
            }
        }

        if columns.isEmpty {
            button.image = nil
            button.title = "▦"
        } else {
            button.title = ""
            button.image = Self.render(columns)
        }
    }

    // MARK: - Dibujo del ítem

    /// El título de un `NSStatusItem` es una sola línea, así que las columnas de
    /// dos líneas hay que dibujarlas como imagen. Va marcada como *template*:
    /// macOS la tiñe sola y se adapta a barra clara u oscura, y las diferencias
    /// de alfa mantienen la etiqueta más tenue que el valor.
    private static func render(_ columns: [(label: String?, value: String)]) -> NSImage {
        // Etiqueta pequeña y discreta, cifra grande: lo que se lee de reojo es
        // el número, no el nombre de la métrica.
        let labelFont = NSFont.systemFont(ofSize: 7, weight: .semibold)
        let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        let gap: CGFloat = 10         // separación entre columnas
        let height: CGFloat = 22      // alto estándar de la barra de menú

        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: labelFont,
            .kern: 0.3,
            .foregroundColor: NSColor.black.withAlphaComponent(0.5)
        ]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: valueFont, .foregroundColor: NSColor.black
        ]

        // Ancho de cada columna = el más ancho de sus líneas.
        let widths = columns.map { col -> CGFloat in
            let l = col.label.map { ($0 as NSString).size(withAttributes: labelAttrs).width } ?? 0
            let v = (col.value as NSString).size(withAttributes: valueAttrs).width
            return ceil(max(l, v))
        }
        let total = widths.reduce(0, +) + gap * CGFloat(max(columns.count - 1, 0))

        let image = NSImage(size: NSSize(width: total, height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for (i, col) in columns.enumerated() {
                let w = widths[i]
                let value = col.value as NSString
                let vSize = value.size(withAttributes: valueAttrs)

                if let text = col.label {
                    // Se apila por línea base y altura de mayúsculas, no por el
                    // rectángulo del texto: ese incluye interlineado y hacía que
                    // las dos líneas se solaparan 3 px dentro de los 22 de la barra.
                    let label = text as NSString
                    let lSize = label.size(withAttributes: labelAttrs)
                    let valueY: CGFloat = 1
                    let valueCapTop = valueY - valueFont.descender + valueFont.capHeight
                    let labelY = valueCapTop + 2 + labelFont.descender

                    value.draw(at: NSPoint(x: x + (w - vSize.width) / 2, y: valueY),
                               withAttributes: valueAttrs)
                    label.draw(at: NSPoint(x: x + (w - lSize.width) / 2, y: labelY),
                               withAttributes: labelAttrs)
                } else {
                    // Sin etiqueta: el valor ocupa la columna entera, centrado.
                    value.draw(at: NSPoint(x: x + (w - vSize.width) / 2,
                                           y: (height - vSize.height) / 2),
                               withAttributes: valueAttrs)
                }
                x += w + gap
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    @objc private func togglePopover() {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            // Medir antes de mostrar: así se abre ya con su tamaño final.
            hosting.view.layoutSubtreeIfNeeded()
            popover.contentSize = NSSize(width: Self.popoverWidth,
                                         height: hosting.view.fittingSize.height)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    deinit {
        barTimer?.invalidate()
        uninstall()
    }
}

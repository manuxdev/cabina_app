//
//  AppDelegate.swift
//  Orquesta ventana principal + overlay + métricas + FPS + hotkey + barra de menú.
//

import AppKit
import GameHUDCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let metrics = MetricsEngine()
    private lazy var model = AppModel(metrics: metrics)
    private var overlay: OverlayController!
    private var hotkey: HotkeyManager!
    private var recHotkey: HotkeyManager!
    private var menuBar: MenuBarController!
    private var mainWindow: MainWindowController!
    private let gameWatcher = GameWatcher()

    func applicationDidFinishLaunching(_ notification: Notification) {
        overlay = OverlayController(metrics: metrics, fps: model.fps)
        overlay.onVisibilityChange = { [weak self] visible in
            self?.model.overlayVisible = visible
        }
        metrics.start()

        model.toggleOverlayAction = { [weak self] in self?.overlay.toggle() }
        model.setOverlayVisibleAction = { [weak self] visible in
            visible ? self?.overlay.show() : self?.overlay.hide()
        }
        model.installDaemonAction = { [weak self] in self?.installOrRemoveDaemon() }
        model.quitAction = { NSApp.terminate(nil) }

        mainWindow = MainWindowController(model: model)
        menuBar = MenuBarController(model: model) { [weak self] screen in
            self?.mainWindow.show(screen)
        }

        installHotkey()
        setupGameWatcher()
        setupMainMenu()

        mainWindow.show(.panel)
    }

    private func installHotkey() {
        let s = AppSettings.shared
        hotkey = HotkeyManager(keyCode: s.hotKeyCode, modifiers: s.hotKeyModifiers) { [weak self] in
            self?.overlay.toggle()
        }
        // Atajo de captura: sirve estando dentro del juego, que es cuando hace
        // falta y no se puede ir al menú.
        recHotkey = HotkeyManager(keyCode: s.recHotKeyCode, modifiers: s.recHotKeyModifiers) { [weak self] in
            self?.toggleRecording()
        }
        // Reaplicar cuando el usuario cambia los atajos.
        hotkeyObserver = s.objectWillChange.sink { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.hotkey.update(keyCode: s.hotKeyCode, modifiers: s.hotKeyModifiers)
                self.recHotkey.update(keyCode: s.recHotKeyCode, modifiers: s.recHotKeyModifiers)
                self.metrics.restartTimer()
            }
        }
    }

    private var hotkeyObserver: Any?

    private func setupGameWatcher() {
        gameWatcher.gpuProvider = { [weak self] in self?.metrics.gpuUsage }
        gameWatcher.isKnownGame = { [weak self] pid in
            self?.model.library.runningIDs.values.contains(pid) ?? false
        }
        gameWatcher.onForeignGameChange = { [weak self] active in
            guard let self else { return }
            self.model.foreignGameActive = active
            self.model.syncOverlayWithGameState()
        }
        gameWatcher.start()

        // Estado inicial: si la regla está activa y no hay juego, el overlay
        // arranca oculto en vez de estorbar en el escritorio.
        model.syncOverlayWithGameState()
        if !AppSettings.shared.overlayOnlyInGame { overlay.show() }
    }

    // MARK: - Menú de la app (la ventana no tiene barra de título propia)

    private func setupMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Acerca de \(AppInfo.name)",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Ajustes…", action: #selector(openSettings), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Ocultar \(AppInfo.name)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Salir", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: "Ventana")
        viewMenu.addItem(withTitle: "Panel", action: #selector(showPanel), keyEquivalent: "1")
        viewMenu.addItem(withTitle: "Rendimiento", action: #selector(showPerf), keyEquivalent: "2")
        viewMenu.addItem(withTitle: "Benchmark", action: #selector(showBench), keyEquivalent: "3")
        viewMenu.addItem(withTitle: "Juegos", action: #selector(showLibrary), keyEquivalent: "4")
        viewMenu.addItem(withTitle: "Ventiladores", action: #selector(showFan), keyEquivalent: "5")
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Mostrar/ocultar overlay", action: #selector(toggleOverlay), keyEquivalent: "o")
        viewMenu.addItem(withTitle: "Capturar corrida", action: #selector(toggleRecording), keyEquivalent: "b")
        viewItem.submenu = viewMenu
        main.addItem(viewItem)

        NSApp.mainMenu = main
    }

    @objc private func openSettings() { mainWindow.show(.hud) }
    @objc private func showPanel() { mainWindow.show(.panel) }
    @objc private func showPerf() { mainWindow.show(.perf) }
    @objc private func showBench() { mainWindow.show(.bench) }
    @objc private func showLibrary() { mainWindow.show(.library) }
    @objc private func showFan() { mainWindow.show(.fan) }
    @objc private func toggleOverlay() { overlay.toggle() }

    /// Desde el atajo global se usa la cuenta atrás: da tiempo a soltar las teclas
    /// y colocarse antes de que empiece a medir.
    @objc private func toggleRecording() {
        let fps = model.fps
        if fps.recording { fps.finishRecording() }
        else if fps.countdown > 0 { fps.cancelCountdown() }
        else { fps.startRecordingAfterCountdown() }
    }

    /// Reabrir desde el Dock trae la ventana principal.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        mainWindow.show()
        return true
    }

    // MARK: - Instalar/quitar servicio del daemon

    private func installOrRemoveDaemon() {
        let installing = !DaemonInstaller.isInstalled
        let done: (Bool, String?) -> Void = { [weak self] ok, err in
            let alert = NSAlert()
            if ok {
                alert.messageText = installing ? "Servicio instalado" : "Servicio desinstalado"
                alert.informativeText = installing
                    ? "El control de ventilador arrancará solo. Elige el modo en Ventiladores."
                    : "El ventilador vuelve al control automático de macOS."
            } else {
                alert.alertStyle = .warning
                alert.messageText = "No se pudo completar"
                alert.informativeText = err ?? "Operación cancelada."
            }
            alert.runModal()
            self?.model.refreshDaemonState()
        }
        installing ? DaemonInstaller.install(completion: done)
                   : DaemonInstaller.uninstall(completion: done)
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.fps.stop()
        metrics.stop()
    }
}

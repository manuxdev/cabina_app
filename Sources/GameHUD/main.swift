//
//  main.swift
//  GameHUD — fase 1 (prototipo de viabilidad)
//
//  Overlay flotante sobre el juego con métricas reales de sistema.
//  Reusa el enfoque de lectura de Stats (exelban/stats, MIT).
//

import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory) // sin icono en el Dock; solo overlay
let delegate = AppDelegate()
app.delegate = delegate
app.run()

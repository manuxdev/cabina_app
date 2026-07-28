//
//  AppInfo.swift
//  Nombre visible de la app en un solo sitio.
//
//  El identificador de bundle, el módulo de Swift, la etiqueta del LaunchDaemon y
//  la carpeta de datos (~/Library/Application Support/GameHUD) siguen diciendo
//  "GameHUD" a propósito: cambiarlos borraría los ajustes del usuario, dejaría
//  huérfanos su biblioteca y sus benchmarks, y obligaría a reinstalar el servicio
//  de ventilador. Son identificadores internos y nadie los ve.
//

import Foundation

enum AppInfo {
    /// Nombre de cara al usuario. Viene del bundle para no repetirlo, con
    /// respaldo por si se ejecuta sin empaquetar (`swift run`).
    static let name: String =
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
        ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String)
        ?? "Cabina"
}

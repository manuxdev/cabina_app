//
//  DaemonVersion.swift  (GameHUDCore)
//  Versión del protocolo entre la GUI y el daemon de ventilador.
//
//  Existe porque el daemon se instala como LaunchDaemon y se queda ahí: al añadir
//  funciones nuevas (los modos Silencio/Máximo/Boost llegaron después), la copia
//  instalada seguía siendo la vieja y esas opciones no hacían NADA, en silencio.
//  Con esto la app compara y ofrece actualizar.
//
//  Súbela cuando el daemon empiece a leer algo nuevo del directorio compartido.
//

import Foundation

public enum DaemonVersion {
    /// v1: solo `fan_curve.json`.
    /// v2: además `control_mode.json` (modos quiet/turbo/boost).
    public static let current = "2"
}

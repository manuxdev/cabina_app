//
//  GPUReader.swift
//  Uso de GPU vía IORegistry (IOAccelerator -> PerformanceStatistics).
//  Funciona en Apple Silicon e Intel.
//

import Foundation
import IOKit

final class GPUReader {
    /// Devuelve el % de utilización de la GPU, o nil si no está disponible.
    func usage() -> Double? {
        var iterator = io_iterator_t()
        let matching = IOServiceMatching("IOAccelerator")
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == kIOReturnSuccess else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var best: Double? = nil
        var obj = IOIteratorNext(iterator)
        while obj != 0 {
            defer { IOObjectRelease(obj); obj = IOIteratorNext(iterator) }

            var unmanaged: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(obj, &unmanaged, kCFAllocatorDefault, 0) == kIOReturnSuccess,
                  let props = unmanaged?.takeRetainedValue() as? [String: Any],
                  let perf = props["PerformanceStatistics"] as? [String: Any] else {
                continue
            }

            for key in ["Device Utilization %", "GPU Activity(%)", "GPU Core Utilization"] {
                if let n = perf[key] as? NSNumber {
                    let v = n.doubleValue
                    // "GPU Core Utilization" suele venir en escala 0..10_000_000.
                    let normalized = key == "GPU Core Utilization" ? v / 10_000_000 * 100 : v
                    best = max(best ?? 0, normalized)
                }
            }
        }
        return best
    }
}

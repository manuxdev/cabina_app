//
//  RAMReader.swift
//  Memoria usada/total vía host_statistics64 + sysctl(hw.memsize).
//

import Foundation

final class RAMReader {
    let totalBytes: UInt64

    init() {
        var size: UInt64 = 0
        var len = MemoryLayout<UInt64>.size
        sysctlbyname("hw.memsize", &size, &len, nil, 0)
        totalBytes = size
    }

    /// (usada GB, total GB, porcentaje 0–100)
    func usage() -> (usedGB: Double, totalGB: Double, percent: Double) {
        let totalGB = Double(totalBytes) / 1_073_741_824

        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride
        )
        let result = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS, totalBytes > 0 else {
            return (0, totalGB, 0)
        }

        let page = UInt64(vm_kernel_page_size)
        let active     = UInt64(stats.active_count) * page
        let wired      = UInt64(stats.wire_count) * page
        let compressed = UInt64(stats.compressor_page_count) * page
        let used = active + wired + compressed

        let usedGB = Double(used) / 1_073_741_824
        let percent = Double(used) / Double(totalBytes) * 100
        return (usedGB, totalGB, percent)
    }
}

import Foundation
import os

enum Memory {
    /// What iOS counts against the limit of this process, in MB: now, and the most so far.
    static var footprint: (now: Int, peak: Int) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard ok == KERN_SUCCESS else { return (0, 0) }
        return (Int(info.phys_footprint >> 20), Int(info.ledger_phys_footprint_peak >> 20))
    }

    /// How much more this process may use, in MB. 0 in the simulator, which has no limit.
    static var left: Int { Int(os_proc_available_memory() >> 20) }
}

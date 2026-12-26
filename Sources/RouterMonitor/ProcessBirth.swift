import Darwin

/// Shared with the independent P0 harness. Never persist process lifetimes.
struct Birth: Equatable {
    let pid: Int32
    let seconds: UInt64
    let micros: UInt64
    var valid: Bool { pid > 0 && seconds > 0 && micros < 1_000_000 }

    static func read(_ pid: Int32) -> Birth? {
        var raw = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard pid > 0, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &raw, size) == size,
              raw.pbi_pid == UInt32(pid) else { return nil }
        let birth = Birth(pid: pid, seconds: raw.pbi_start_tvsec, micros: raw.pbi_start_tvusec)
        return birth.valid ? birth : nil
    }
}

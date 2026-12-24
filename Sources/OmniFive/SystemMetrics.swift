import Foundation
import Darwin

/// 读取进程的真实物理内存占用（phys_footprint），比 RSS 更接近“活动监视器 → 内存”口径。
enum SystemMetrics {
    static func footprintBytes(of pid: pid_t) -> UInt64 {
        guard pid > 0 else { return 0 }
        var info = rusage_info_v2()
        let result: Int32 = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in
                proc_pid_rusage(pid, RUSAGE_INFO_V2, rebound)
            }
        }
        guard result == 0 else { return 0 }
        return info.ri_phys_footprint
    }

    static func hostFootprintBytes() -> UInt64 {
        footprintBytes(of: getpid())
    }

    static func formatBytes(_ bytes: UInt64) -> String {
        if bytes == 0 { return "0 MB" }
        let mb = Double(bytes) / 1_048_576.0
        if mb < 10 {
            return String(format: "%.1f MB", mb)
        }
        return String(format: "%.0f MB", mb)
    }

    /// 统计同一进程组内所有进程（主进程 + 辅助进程）的内存合计与数量。
    static func processGroupStats(pgid: pid_t) -> (bytes: UInt64, count: Int) {
        guard pgid > 0 else { return (0, 0) }
        let maxCount = 4096
        var pids = [pid_t](repeating: 0, count: maxCount)
        let byteCount = Int32(maxCount * MemoryLayout<pid_t>.size)
        let returned = proc_listpids(UInt32(PROC_ALL_PIDS), 0, &pids, byteCount)
        guard returned > 0 else { return (0, 0) }
        let count = Int(returned) / MemoryLayout<pid_t>.size

        var totalBytes: UInt64 = 0
        var members = 0
        for index in 0..<min(count, maxCount) {
            let pid = pids[index]
            if pid <= 0 { continue }
            var bsd = proc_bsdinfo()
            let size = Int32(MemoryLayout<proc_bsdinfo>.size)
            let got = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, size)
            guard got == size else { continue }
            if pid_t(bsd.pbi_pgid) == pgid {
                members += 1
                totalBytes += footprintBytes(of: pid)
            }
        }
        return (totalBytes, members)
    }

    static func processExists(_ pid: pid_t) -> Bool {
        guard pid > 0 else { return false }
        if kill(pid, 0) == 0 { return true }
        return errno == EPERM
    }

    /// 等待进程组彻底消失（含子进程），用于验证“关闭后零占用”。
    static func waitUntilProcessGroupGone(_ pgid: pid_t, timeout: TimeInterval) -> Bool {
        guard pgid > 0 else { return true }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if kill(-pgid, 0) != 0 && errno == ESRCH {
                return true
            }
            usleep(50_000)
        }
        return kill(-pgid, 0) != 0 && errno == ESRCH
    }
}
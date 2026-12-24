import Foundation
import AppKit
import Darwin

enum ProcessLaunchError: LocalizedError {
    case launchFailed(String)

    var errorDescription: String? {
        switch self {
        case .launchFailed(let message): return message
        }
    }
}

/// 模块进程管理工具。
/// 模块以独立 .app 形式存放在 ~/Library/Application Support/OmniFive/Modules/，
/// 由 LaunchServices 按需启动（保留各自 Bundle ID、签名与 TCC 权限）；
/// 关闭时按“模块包路径”找出主进程、Electron 辅助进程与解释器脚本，整组结束。
enum ProcessLauncher {
    static let logsDirectory: URL = {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/OmniFive", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()

    static func logURL(for moduleID: String) -> URL {
        logsDirectory.appendingPathComponent("\(moduleID).log")
    }

    static func bundleIdentifier(of bundleURL: URL) -> String? {
        Bundle(url: bundleURL)?.bundleIdentifier
    }

    /// 找出某个 .app 路径下正在运行的应用实例（按 bundle 路径精确匹配）。
    static func runningInstance(at bundleURL: URL, pid: pid_t? = nil) -> NSRunningApplication? {
        guard let bundleID = bundleIdentifier(of: bundleURL) else { return nil }
        let target = bundleURL.standardizedFileURL.resolvingSymlinksInPath().path
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first { app in
            if let pid, app.processIdentifier == pid { return true }
            guard let url = app.bundleURL else { return false }
            return url.standardizedFileURL.resolvingSymlinksInPath().path == target
        }
    }

    /// 通过 LaunchServices 启动独立应用（不抢占焦点、不新建多余实例）。
    static func launchApplication(at bundleURL: URL, completion: @escaping (Result<pid_t, Error>) -> Void) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.createsNewApplicationInstance = false
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: configuration) { app, error in
            DispatchQueue.main.async {
                if let error {
                    completion(.failure(error))
                } else if let app {
                    completion(.success(app.processIdentifier))
                } else {
                    completion(.failure(ProcessLaunchError.launchFailed("LaunchServices 未返回应用实例")))
                }
            }
        }
    }

    /// 找出所有属于指定模块 .app 的进程：
    /// 1. 可执行文件路径位于 .app 包内（主程序、Electron Helper 等）；
    /// 2. 命令行参数包含模块包路径（如 /usr/bin/perl .../mediaremote-adapter.pl）。
    static func processes(underBundlePath bundlePath: String) -> [pid_t] {
        guard !bundlePath.isEmpty else { return [] }
        let prefix = bundlePath.hasSuffix("/") ? bundlePath : bundlePath + "/"
        let maxCount = 4096
        var pids = [pid_t](repeating: 0, count: maxCount)
        let byteCount = Int32(maxCount * MemoryLayout<pid_t>.size)
        let returned = proc_listpids(UInt32(PROC_ALL_PIDS), 0, &pids, byteCount)
        guard returned > 0 else { return [] }
        let count = Int(returned) / MemoryLayout<pid_t>.size
        let myPID = getpid()
        var result: [pid_t] = []
        for index in 0..<min(count, maxCount) {
            let pid = pids[index]
            if pid <= 0 || pid == myPID { continue }
            var buffer = [CChar](repeating: 0, count: 4096)
            let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
            var matched = false
            if length > 0 {
                matched = String(cString: buffer).hasPrefix(prefix)
            }
            if !matched {
                matched = processArgumentsContain(pid: pid, needle: prefix)
            }
            if matched {
                result.append(pid)
            }
        }
        return result
    }

    /// 找出属于指定模块 .app 的全部进程：
    /// 既包括当前安装路径下的进程（含 Electron Helper、解释器脚本），
    /// 也包括本机其他副本（旧 `/Applications`、构建目录等）中同一 Bundle ID 的实例，
    /// 避免“关掉后另一份副本仍在拦截右键菜单”之类的残留。
    static func processes(forBundleURL bundleURL: URL) -> [pid_t] {
        var result = Set(processes(underBundlePath: bundleURL.path))
        if let bundleID = bundleIdentifier(of: bundleURL) {
            let myPID = getpid()
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID) {
                let pid = app.processIdentifier
                if pid > 0, pid != myPID { result.insert(pid) }
            }
        }
        return Array(result)
    }

    /// 结束某模块的全部进程（包括同 Bundle ID 的其他副本）。
    static func terminateProcesses(forBundleURL bundleURL: URL, gracePeriod: TimeInterval = 1.5) {
        let initial = processes(forBundleURL: bundleURL)
        guard !initial.isEmpty else { return }
        for pid in initial { kill(pid, SIGTERM) }
        let deadline = Date().addingTimeInterval(gracePeriod)
        while Date() < deadline {
            if processes(forBundleURL: bundleURL).isEmpty { return }
            usleep(50_000)
        }
        for pid in processes(forBundleURL: bundleURL) { kill(pid, SIGKILL) }
        usleep(80_000)
        for pid in processes(forBundleURL: bundleURL) { kill(pid, SIGKILL) }
    }

    /// 发送 SIGTERM 给某模块全部进程（不等待）。
    static func sendTerminate(forBundleURL bundleURL: URL) {
        for pid in processes(forBundleURL: bundleURL) {
            kill(pid, SIGTERM)
        }
    }

    /// 汇总某模块全部进程（含同 Bundle ID 的其他副本）的内存与数量。
    static func processStats(forBundleURL bundleURL: URL) -> (bytes: UInt64, count: Int) {
        let pids = processes(forBundleURL: bundleURL)
        var total: UInt64 = 0
        for pid in pids {
            total += SystemMetrics.footprintBytes(of: pid)
        }
        return (total, pids.count)
    }

    /// 汇总某模块全部进程的内存（phys_footprint）与数量。
    static func processStats(underBundlePath bundlePath: String) -> (bytes: UInt64, count: Int) {
        let pids = processes(underBundlePath: bundlePath)
        var total: UInt64 = 0
        for pid in pids {
            total += SystemMetrics.footprintBytes(of: pid)
        }
        return (total, pids.count)
    }

    /// 结束模块的全部进程：先 SIGTERM，超时后 SIGKILL；并处理退出阶段才冒出来的辅助进程。
    static func terminateProcesses(underBundlePath bundlePath: String, gracePeriod: TimeInterval = 1.5) {
        let initial = processes(underBundlePath: bundlePath)
        guard !initial.isEmpty else { return }
        for pid in initial { kill(pid, SIGTERM) }
        let deadline = Date().addingTimeInterval(gracePeriod)
        while Date() < deadline {
            if processes(underBundlePath: bundlePath).isEmpty { return }
            usleep(50_000)
        }
        for pid in processes(underBundlePath: bundlePath) { kill(pid, SIGKILL) }
        usleep(80_000)
        for pid in processes(underBundlePath: bundlePath) { kill(pid, SIGKILL) }
    }

    /// 发送 SIGTERM 给模块全部进程（不等待），用于批量退出时并行收尾。
    static func sendTerminate(underBundlePath bundlePath: String) {
        for pid in processes(underBundlePath: bundlePath) {
            kill(pid, SIGTERM)
        }
    }

    /// 读取进程完整命令行（KERN_PROCARGS2），判断是否包含指定模块包路径。
    static func processArgumentsContain(pid: pid_t, needle: String) -> Bool {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return false }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return false }
        guard let text = String(bytes: buffer.prefix(min(size, buffer.count)), encoding: .utf8) else { return false }
        return text.contains(needle)
    }
}
import AppKit

/// 首次启动或发现旧版独立应用仍在运行时，让其优雅退出，避免与内嵌模块重复占用热键/菜单栏。
enum LegacyMigration {
    static let legacyBundleIDs: [String] = [
        "com.Ebullioscopic.Atoll.dev",
        "com.Ebullioscopic.Atoll",
        "com.altswitch.mac",
        "io.kkweb.ocomenu",
        "com.mukong.desktop",
        "com.zjy.terminalhotkey"
    ]

    static func runningLegacyApplications() -> [NSRunningApplication] {
        var result: [NSRunningApplication] = []
        for bundleID in legacyBundleIDs {
            result.append(contentsOf: NSRunningApplication.runningApplications(withBundleIdentifier: bundleID))
        }
        return result
    }

    static func terminateRunningLegacyApps(timeout: TimeInterval = 2.0, completion: @escaping () -> Void) {
        let apps = runningLegacyApplications()
        guard !apps.isEmpty else {
            DispatchQueue.main.async { completion() }
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            for app in apps {
                app.terminate()
            }
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline && apps.contains(where: { !$0.isTerminated }) {
                usleep(50_000)
            }
            for app in apps where !app.isTerminated {
                app.forceTerminate()
            }
            let killDeadline = Date().addingTimeInterval(0.8)
            while Date() < killDeadline && apps.contains(where: { !$0.isTerminated }) {
                usleep(50_000)
            }
            DispatchQueue.main.async { completion() }
        }
    }
}
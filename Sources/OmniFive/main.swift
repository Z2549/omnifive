import AppKit

let arguments = CommandLine.arguments

if arguments.contains("--selftest") {
    let code = MainActor.assumeIsolated {
        SelfTest.run()
    }
    exit(code)
}

MainActor.assumeIsolated {
    // 单实例：若 OmniFive 已在运行，则把控制中心唤到前台后退出。
    if let bundleID = Bundle.main.bundleIdentifier {
        let myPID = getpid()
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != myPID }
        if let existing = others.first {
            existing.activate(options: [.activateAllWindows])
            exit(0)
        }
    }

    let application = NSApplication.shared
    let appDelegate = AppDelegate()
    application.delegate = appDelegate
    application.setActivationPolicy(.accessory)
    application.run()
}
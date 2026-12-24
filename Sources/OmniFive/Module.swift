import AppKit
import Combine

enum ModuleRunState: Equatable {
    case stopped
    case starting
    case stopping
    case running
    case failed(String)

    var label: String {
        switch self {
        case .stopped: return "已关闭"
        case .starting: return "启动中…"
        case .stopping: return "正在关闭…"
        case .running: return "运行中"
        case .failed(let reason): return reason
        }
    }

    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    var isStarting: Bool {
        if case .starting = self { return true }
        return false
    }

    var isStopping: Bool {
        if case .stopping = self { return true }
        return false
    }
}

/// 一个可独立开关的功能模块。
/// - 独立进程模块：对应一个独立存放的 .app，由宿主经 LaunchServices 按需启动，关闭时清理该包下全部进程。
/// - 内嵌模块：直接运行在宿主进程内（如终端热键），关闭时注销热键回调，不保留监听或定时器。
@MainActor
final class Module: ObservableObject, Identifiable {
    let id: String
    let title: String
    let alias: String
    let summary: String
    let detail: String
    let symbolName: String
    let bundleURL: URL?
    let executableURL: URL?
    let isBuiltIn: Bool

    @Published var enabled: Bool
    @Published var state: ModuleRunState = .stopped
    @Published var pid: pid_t = 0
    @Published var memoryBytes: UInt64 = 0
    @Published var processCount: Int = 0
    @Published var lastMessage: String?

    var exitSource: DispatchSourceProcess?
    var stopRequested = false
    /// 每次启停都会递增，用于让上一轮延后清理任务失效，避免“关了又开”时误杀新实例。
    var stopEpoch = 0
    private(set) lazy var icon: NSImage? = {
        if let bundleURL {
            let image = NSWorkspace.shared.icon(forFile: bundleURL.path)
            image.size = NSSize(width: 96, height: 96)
            return image
        }
        let config = NSImage.SymbolConfiguration(pointSize: 44, weight: .medium)
        return NSImage(systemSymbolName: symbolName, accessibilityDescription: title)?.withSymbolConfiguration(config)
    }()

    init(
        id: String,
        title: String,
        alias: String,
        summary: String,
        detail: String,
        symbolName: String,
        bundleURL: URL?,
        executableURL: URL?,
        isBuiltIn: Bool,
        enabled: Bool
    ) {
        self.id = id
        self.title = title
        self.alias = alias
        self.summary = summary
        self.detail = detail
        self.symbolName = symbolName
        self.bundleURL = bundleURL
        self.executableURL = executableURL
        self.isBuiltIn = isBuiltIn
        self.enabled = enabled
    }

    var isAvailable: Bool {
        isBuiltIn || executableURL != nil
    }

    var stateText: String {
        switch state {
        case .stopped: return enabled ? "待启动" : "已关闭"
        case .starting: return "启动中…"
        case .stopping: return "正在关闭…"
        case .running: return "运行中"
        case .failed(let reason): return reason
        }
    }

    var memoryText: String {
        guard state.isRunning else { return "0 MB" }
        if isBuiltIn { return "内嵌 · 不额外占用" }
        return SystemMetrics.formatBytes(memoryBytes)
    }

    var processText: String? {
        guard state.isRunning, !isBuiltIn, pid > 0 else { return nil }
        if processCount > 1 {
            return "PID \(pid) · \(processCount) 个进程"
        }
        return "PID \(pid)"
    }
}
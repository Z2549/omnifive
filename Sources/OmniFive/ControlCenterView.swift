import SwiftUI
import AppKit

@MainActor
final class ControlCenterModel: ObservableObject {
    @Published var hostFootprint: UInt64 = 0
    private var timer: Timer?
    private weak var manager: ModuleManager?

    func attach(_ manager: ModuleManager) {
        self.manager = manager
        refresh()
        startPolling()
    }

    func refresh() {
        manager?.refreshStats()
        hostFootprint = SystemMetrics.hostFootprintBytes()
    }

    func startPolling() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stopPolling() {
        timer?.invalidate()
        timer = nil
    }
}

struct ControlCenterView: View {
    @ObservedObject var manager: ModuleManager
    @ObservedObject var model: ControlCenterModel
    @State private var launchAtLogin: Bool = (UserDefaults.standard.object(forKey: "launchAtLogin") as? Bool) ?? true
    @State private var showDetails = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(manager.modules) { module in
                        ModuleCard(module: module, manager: manager)
                    }
                    if showDetails {
                        Text("架构说明：宿主 OmniFive.app 只包含控制中心与原生终端热键；Atoll / AltSwitch / Ocomenu / MuKong 存放在 ~/Library/Application Support/OmniFive/Modules/，由 LaunchServices 按需启动，保留各自签名与隐私权限。关闭模块时按模块包路径结束其全部进程（含 Electron Helper、媒体适配器等辅助进程），内存与 CPU 占用归零。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                            .transition(.opacity)
                    }
                }
                .padding(20)
            }
            Divider()
            footer
        }
        .frame(width: 820, height: 720)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            model.attach(manager)
            launchAtLogin = (UserDefaults.standard.object(forKey: "launchAtLogin") as? Bool) ?? true
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text("OmniFive")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                    Text("五合一工具中枢")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                }
                Text("用哪个开哪个；关掉开关就结束对应进程，CPU 与内存占用归零。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 8) {
                    StatPill(title: "运行中", value: "\(manager.runningCount) / \(manager.modules.count)", tint: .green)
                    StatPill(title: "模块内存", value: SystemMetrics.formatBytes(manager.totalModuleBytes), tint: .blue)
                }
                HStack(spacing: 8) {
                    StatPill(title: "宿主内存", value: SystemMetrics.formatBytes(model.hostFootprint), tint: .purple)
                    StatPill(title: "合计", value: SystemMetrics.formatBytes(manager.totalModuleBytes + model.hostFootprint), tint: .orange)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Toggle(isOn: $launchAtLogin) {
                Text("开机自启动")
                    .font(.system(size: 12))
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .onChange(of: launchAtLogin) { _, newValue in
                UserDefaults.standard.set(newValue, forKey: "launchAtLogin")
                _ = LoginItem.setEnabled(newValue)
            }

            Button("全部关闭") { manager.stopAll() }
                .disabled(manager.runningCount == 0 && manager.modules.allSatisfy { !$0.enabled })
            Button("全部开启") { manager.startAll() }
            Button(showDetails ? "收起说明" : "架构说明") {
                withAnimation(.easeInOut(duration: 0.18)) { showDetails.toggle() }
            }
            .buttonStyle(.link)

            Spacer()

            Text("模块位于 ~/Library/Application Support/OmniFive/Modules")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
            Text("v1.0.0")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

private struct StatPill: View {
    let title: String
    let value: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .frame(minWidth: 84, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(tint.opacity(0.09))
        )
    }
}

private struct ModuleCard: View {
    @ObservedObject var module: Module
    @ObservedObject var manager: ModuleManager

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            moduleIcon

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 8) {
                    Text(module.title)
                        .font(.system(size: 15.5, weight: .semibold))
                    Text(module.alias)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    tag(module.isBuiltIn ? "原生内嵌" : "独立进程", tint: module.isBuiltIn ? .teal : .indigo)
                    Spacer()
                    statusBadge
                }

                Text(module.summary)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.primary.opacity(0.82))
                    .fixedSize(horizontal: false, vertical: true)

                Text(module.detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 14) {
                    Label(module.memoryText, systemImage: "memorychip")
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(module.state.isRunning ? Color.primary.opacity(0.85) : Color.secondary)
                    if let processText = module.processText {
                        Text(processText)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    if let message = module.lastMessage, !module.state.isRunning {
                        Text(message)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        manager.restart(module)
                    } label: {
                        Label("重启", systemImage: "arrow.clockwise")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(.borderless)
                    .disabled(!module.enabled || !module.isAvailable)

                    Toggle("", isOn: Binding(
                        get: { module.enabled },
                        set: { manager.setEnabled($0, for: module) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .disabled(!module.isAvailable)
                }
                .padding(.top, 2)
            }
        }
        .padding(15)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    module.enabled ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08),
                    lineWidth: 1
                )
        )
    }

    private var moduleIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.055))
            if let icon = module.icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 44, height: 44)
            } else {
                Image(systemName: module.symbolName)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 56, height: 56)
    }

    private var statusBadge: some View {
        let (text, color): (String, Color) = {
            switch module.state {
            case .running: return ("运行中", .green)
            case .stopped: return (module.enabled ? "待启动" : "已关闭", .gray)
            case .starting: return ("启动中…", .orange)
            case .stopping: return ("正在关闭…", .orange)
            case .failed(let reason): return (reason, .red)
            }
        }()
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(color)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.12)))
    }

    private func tag(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(tint.opacity(0.1)))
    }
}
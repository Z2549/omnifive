import AppKit
import Carbon.HIToolbox

/// 原生内嵌的「终端热键」模块：⌘⇧E 唤起系统终端。
/// 关闭时注销全局热键并移除事件回调，不保留任何监听或定时器。
final class TerminalHotkeyController {
    static let shared = TerminalHotkeyController()

    private static let signature: OSType = 0x4F4D_4E46 // 'OMNF'
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?

    var isEnabled: Bool { hotKeyRef != nil }

    private init() {}

    @discardableResult
    func enable() -> Bool {
        if hotKeyRef != nil { return true }
        installHandlerIfNeeded()

        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: 1)
        let status = RegisterEventHotKey(
            UInt32(kVK_ANSI_E),
            UInt32(cmdKey | shiftKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )
        guard status == noErr, let ref else {
            removeHandler()
            return false
        }
        hotKeyRef = ref
        return true
    }

    func disable() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        removeHandler()
    }

    func openTerminal() {
        let terminalURL = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: terminalURL, configuration: configuration) { _, error in
            if let error {
                NSLog("OmniFive: 打开终端失败: \(error.localizedDescription)")
            }
        }
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        var handler: EventHandlerRef?
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, _ -> OSStatus in
                DispatchQueue.main.async {
                    TerminalHotkeyController.shared.openTerminal()
                }
                return noErr
            },
            1,
            &eventType,
            nil,
            &handler
        )
        handlerRef = handler
    }

    private func removeHandler() {
        if let handler = handlerRef {
            RemoveEventHandler(handler)
            handlerRef = nil
        }
    }
}
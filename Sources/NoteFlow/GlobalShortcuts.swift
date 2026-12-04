import AppKit
import Carbon

struct SystemShortcutKey: Equatable {
    let code: UInt32
    let modifiers: UInt32
}

extension ShortcutCombination {
    var globalKey: SystemShortcutKey? {
        guard let code = Self.specialKeyCodes[key] ?? layoutKeyCode() else { return nil }
        var flags: UInt32 = 0
        if modifiers.contains(.command) { flags |= UInt32(cmdKey) }
        if modifiers.contains(.option) { flags |= UInt32(optionKey) }
        if modifiers.contains(.control) { flags |= UInt32(controlKey) }
        if modifiers.contains(.shift) { flags |= UInt32(shiftKey) }
        return SystemShortcutKey(code: code, modifiers: flags)
    }

    private func layoutKeyCode() -> UInt32? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let value = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(value).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        let keyboard = UInt32(LMGetKbdType())
        let levels = modifiers.contains(.shift) ? [UInt32(shiftKey >> 8), 0] : [0]
        for level in levels {
            for code in UInt16(0)...127 {
                var deadKeyState: UInt32 = 0
                var length = 0
                var characters: [UniChar] = [0, 0, 0, 0]
                let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), level, keyboard,
                                            OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeyState,
                                            characters.count, &length, &characters)
                if status == noErr, String(utf16CodeUnits: characters, count: length).lowercased() == key {
                    return UInt32(code)
                }
            }
        }
        return nil
    }

    private static let specialKeyCodes: [String: UInt32] = {
        var result: [String: UInt32] = [
            " ": UInt32(kVK_Space), "\t": UInt32(kVK_Tab), "\r": UInt32(kVK_Return),
            "\u{8}": UInt32(kVK_Delete), "\u{7F}": UInt32(kVK_Delete),
            "\u{F728}": UInt32(kVK_ForwardDelete), "\u{F700}": UInt32(kVK_UpArrow),
            "\u{F701}": UInt32(kVK_DownArrow), "\u{F702}": UInt32(kVK_LeftArrow),
            "\u{F703}": UInt32(kVK_RightArrow)
        ]
        let functionKeys = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8,
                            kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15,
                            kVK_F16, kVK_F17, kVK_F18, kVK_F19]
        for (index, code) in functionKeys.enumerated() {
            if let key = UnicodeScalar(0xF704 + index) { result[String(key)] = UInt32(code) }
        }
        return result
    }()
}

@MainActor final class GlobalShortcuts {
    nonisolated private static let signature: OSType = 0x5A4E4854
    private let settings: ShortcutSettings
    private let action: (ShortcutCommand) -> Void
    private var handler: EventHandlerRef?
    private var registrations: [ShortcutCommand: EventHotKeyRef] = [:]
    private var registeredKeys: [ShortcutCommand: SystemShortcutKey] = [:]
    private var isRecording = false
    private var inputSourceObserver: NSObjectProtocol?

    init(settings: ShortcutSettings, action: @escaping (ShortcutCommand) -> Void) {
        self.settings = settings
        self.action = action
    }

    func start() {
        guard handler == nil else { return }
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            guard status == noErr, identifier.signature == GlobalShortcuts.signature else { return OSStatus(eventNotHandledErr) }
            let shortcuts = Unmanaged<GlobalShortcuts>.fromOpaque(context).takeUnretainedValue()
            let id = identifier.id
            MainActor.assumeIsolated { shortcuts.invoke(id) }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard result == noErr else {
            settings.globalRegistrationErrors = Dictionary(uniqueKeysWithValues: ShortcutCommand.global.map {
                ($0, "无法启动全局快捷键。")
            })
            return
        }

        settings.globalBindingsChanged = { [weak self] in self?.refresh() }
        settings.shortcutRecordingChanged = { [weak self] recording in
            guard let self else { return }
            self.isRecording = recording
            self.refresh()
        }
        settings.validateGlobalBinding = { [weak self] command, combination in
            self?.validate(command, combination)
        }
        let notification = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)
        inputSourceObserver = DistributedNotificationCenter.default().addObserver(
            forName: notification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        refresh()
    }

    func stop() {
        unregisterAll()
        if let handler { RemoveEventHandler(handler); self.handler = nil }
        if let inputSourceObserver { DistributedNotificationCenter.default().removeObserver(inputSourceObserver) }
        inputSourceObserver = nil
        settings.globalBindingsChanged = nil
        settings.shortcutRecordingChanged = nil
        settings.validateGlobalBinding = nil
    }

    private func unregisterAll() {
        for reference in registrations.values { UnregisterEventHotKey(reference) }
        registrations.removeAll()
        registeredKeys.removeAll()
    }

    private func refresh() {
        guard handler != nil else { return }
        if isRecording {
            unregisterAll()
            return
        }

        var wanted: [ShortcutCommand: SystemShortcutKey] = [:]
        var failures: [ShortcutCommand: String] = [:]
        for command in ShortcutCommand.global {
            guard let combination = settings.combination(command) else { continue }
            if let conflict = settings.conflict(for: combination, command: command) {
                failures[command] = conflict
            } else {
                wanted[command] = combination.globalKey
            }
        }
        for command in ShortcutCommand.global where registeredKeys[command] != wanted[command] {
            if let existing = registrations.removeValue(forKey: command) { UnregisterEventHotKey(existing) }
            registeredKeys.removeValue(forKey: command)
        }
        for command in ShortcutCommand.global {
            guard let key = wanted[command], registrations[command] == nil else { continue }
            let (status, reference) = register(command, key: key)
            if let reference, status == noErr {
                registrations[command] = reference
                registeredKeys[command] = key
            } else {
                failures[command] = message(for: status)
            }
        }
        settings.globalRegistrationErrors = failures
    }

    private func validate(_ command: ShortcutCommand, _ combination: ShortcutCombination) -> String? {
        guard let key = combination.globalKey else { return "当前键盘布局无法注册此全局快捷键。" }
        if registeredKeys[command] == key { return nil }
        let (status, reference) = register(command, key: key)
        if let reference { UnregisterEventHotKey(reference) }
        return status == noErr ? nil : message(for: status)
    }

    private func register(_ command: ShortcutCommand, key: SystemShortcutKey) -> (OSStatus, EventHotKeyRef?) {
        guard let index = ShortcutCommand.global.firstIndex(of: command) else { return (OSStatus(paramErr), nil) }
        let id = EventHotKeyID(signature: Self.signature, id: UInt32(index + 1))
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(key.code, key.modifiers, id, GetApplicationEventTarget(),
                                         OptionBits(kEventHotKeyExclusive), &reference)
        return (status, reference)
    }

    private func message(for status: OSStatus) -> String {
        status == eventHotKeyExistsErr ? "此组合键已被系统或其他应用占用。" : "无法注册此全局快捷键，请换一个组合键。"
    }

    private func invoke(_ id: UInt32) {
        guard id > 0, ShortcutCommand.global.indices.contains(Int(id) - 1) else { return }
        let command = ShortcutCommand.global[Int(id) - 1]
        guard registrations[command] != nil, !isRecording else { return }
        action(command)
    }
}

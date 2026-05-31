import Carbon.HIToolbox
import Foundation

final class HotkeyManager {
    enum Action: UInt32 {
        case fullVideo   = 1   // ⌃⌥⌘J — toggle
        case regionVideo = 2   // ⌃⌥⌘I — toggle
        case fullGif     = 3   // ⌃⌥⌘L — toggle
        case regionGif   = 4   // ⌃⌥⌘P — toggle
        case fullShot    = 5   // ⌃⌥⌘K — one-shot
        case regionShot  = 6   // ⌃⌥⌘O — one-shot (native crosshair)
    }

    private var refs: [EventHotKeyRef?] = []
    private var handler: EventHandlerRef?
    private var callback: ((Action) -> Void)?

    func register(_ callback: @escaping (Action) -> Void) {
        self.callback = callback

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, eventRef, userData in
            guard let eventRef, let userData else { return noErr }
            var hk = EventHotKeyID()
            GetEventParameter(eventRef,
                              EventParamName(kEventParamDirectObject),
                              EventParamType(typeEventHotKeyID),
                              nil,
                              MemoryLayout<EventHotKeyID>.size,
                              nil,
                              &hk)
            let mgr = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
            if let action = Action(rawValue: hk.id) {
                DispatchQueue.main.async { mgr.callback?(action) }
            }
            return noErr
        }, 1, &eventType, selfPtr, &handler)

        let mods = UInt32(controlKey | optionKey | cmdKey)
        register(keyCode: UInt32(kVK_ANSI_J), mods: mods, id: Action.fullVideo.rawValue)
        register(keyCode: UInt32(kVK_ANSI_I), mods: mods, id: Action.regionVideo.rawValue)
        register(keyCode: UInt32(kVK_ANSI_L), mods: mods, id: Action.fullGif.rawValue)
        register(keyCode: UInt32(kVK_ANSI_P), mods: mods, id: Action.regionGif.rawValue)
        register(keyCode: UInt32(kVK_ANSI_K), mods: mods, id: Action.fullShot.rawValue)
        register(keyCode: UInt32(kVK_ANSI_O), mods: mods, id: Action.regionShot.rawValue)
    }

    private func register(keyCode: UInt32, mods: UInt32, id: UInt32) {
        let sig: OSType = 0x534B4746 // 'SKGF'
        let hkID = EventHotKeyID(signature: sig, id: id)
        var ref: EventHotKeyRef?
        RegisterEventHotKey(keyCode, mods, hkID, GetApplicationEventTarget(), 0, &ref)
        refs.append(ref)
    }

    deinit {
        for ref in refs { if let ref { UnregisterEventHotKey(ref) } }
        if let handler { RemoveEventHandler(handler) }
    }
}

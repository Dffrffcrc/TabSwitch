import AppKit
import Carbon.HIToolbox
import SafariServices
import os

struct Tab: Decodable, Equatable {
    let id: Int
    let key: String
    let title: String
    let host: String
}

struct Snapshot: Decodable {
    let profile: String
    let windowId: Int
    let focusedAt: Double
    let stamp: Double
    let ack: Double
    let tabs: [Tab]
}

final class Switcher {
    struct Session {
        var tabs: [Tab]
        var index: Int
        let profile: String
        let held: NSEvent.ModifierFlags
        let started: TimeInterval
        var visible = false
        var repeating: (step: Int, id: UInt32, next: TimeInterval)?
    }

    static let shared = Switcher()
    let extensionIdentifier = "sg.zwe.tabswitch.extension"
    let log = Logger(subsystem: "sg.zwe.tabswitch", category: "switcher")
    var root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "TG73Q3A26K.tabswitch")!
    var target = "com.apple.Safari"
    var send: (String, [String: Any]) -> Void = { _, _ in }
    var snapshots: [String: Snapshot] = [:]
    var current: Snapshot?
    var tabs: [Tab] = []
    var privateImages: [String: Data] = [:]
    var imageCache: [String: (date: Date, image: NSImage)] = [:]
    var pending: (seq: Double, at: TimeInterval)?
    var session: Session?
    var hotKeys: [UInt32: (combination: UInt64, reference: EventHotKeyRef)] = [:]
    var timer: Timer?
    let strip = StripView()
    var panel = NSPanel()

    func start() {
        send = { [self] name, info in
            guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").isEmpty else { return }
            SFSafariApplication.dispatchMessage(withName: name, toExtensionWithIdentifier: extensionIdentifier, userInfo: info) { [log] error in
                if let error { log.error("dispatch failed: \(error.localizedDescription, privacy: .public)") }
            }
        }
        #if DEBUG
        if let testTarget = ProcessInfo.processInfo.environment["TABSWITCH_TARGET"], let testRoot = ProcessInfo.processInfo.environment["TABSWITCH_ROOT"] {
            target = testTarget
            root = URL(fileURLWithPath: testRoot)
            send = { [log] name, info in log.notice("test \(name, privacy: .public) \(String(describing: info["id"] ?? ""), privacy: .public)") }
        }
        #endif
        strip.hover = { [self] index in select(index) }
        strip.click = { [self] index in
            select(index)
            finish(commit: true)
        }

        var kinds = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            Switcher.shared.handle(id.id, pressed: GetEventKind(event) == UInt32(kEventHotKeyPressed))
            return noErr
        }, 2, &kinds, nil, nil)

        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            Switcher.shared.reload()
        }, "TG73Q3A26K.tabswitch.changed" as CFString, nil, .deliverImmediately)
        if let port = CFMessagePortCreateLocal(nil, "TG73Q3A26K.tabswitch.private" as CFString, { _, _, data, _ in
            if let data { Switcher.shared.receive(data as Data) }
            return nil
        }, nil, nil) {
            CFRunLoopAddSource(CFRunLoopGetMain(), CFMessagePortCreateRunLoopSource(nil, port, 0), .commonModes)
        }

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didDeactivateApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                if app?.bundleIdentifier == target {
                    if name == NSWorkspace.didActivateApplicationNotification { send("sync", [:]) }
                    if name == NSWorkspace.didTerminateApplicationNotification {
                        for file in (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] where file.lastPathComponent.hasPrefix("state-") {
                            try? FileManager.default.removeItem(at: file)
                        }
                        snapshots = [:]
                        current = nil
                        tabs = []
                        privateImages = [:]
                        imageCache = [:]
                        pending = nil
                    }
                }
                register()
            }
        }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").isEmpty { reload() }
        send("sync", [:])
        register()
    }

    func reload() {
        for file in (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] where file.lastPathComponent.hasPrefix("state-") {
            if let data = try? Data(contentsOf: file) { receive(data) }
        }
    }

    func receive(_ data: Data) {
        if let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) {
            guard snapshot.stamp > snapshots[snapshot.profile]?.stamp ?? 0 else { return }
            #if DEBUG
            log.notice("snapshot first \(snapshot.tabs.first?.id ?? -1) count \(snapshot.tabs.count) ack \(snapshot.ack) waiting \(self.pending?.seq ?? 0)")
            #endif
            snapshots[snapshot.profile] = snapshot
            guard let newest = snapshots.values.max(by: { $0.focusedAt < $1.focusedAt }) else { return }
            if let pending, newest.profile == current?.profile, newest.windowId == current?.windowId, newest.ack < pending.seq,
               ProcessInfo.processInfo.systemUptime - pending.at < 1 { return }
            pending = nil
            let wasReady = tabs.count > 0
            current = newest
            tabs = newest.tabs
            if var active = session {
                let chosen = active.tabs[active.index]
                active.tabs.removeAll { old in !tabs.contains { $0.id == old.id } }
                if active.tabs.count < 2 {
                    finish(commit: false)
                } else if active.tabs.count != session?.tabs.count {
                    active.index = active.tabs.firstIndex(of: chosen) ?? min(active.index, active.tabs.count - 1)
                    session = active
                    if active.visible { show() }
                }
            }
            if wasReady != (tabs.count > 0) {
                log.notice("connected \(self.tabs.count > 0) tabs \(self.tabs.count)")
                register()
            }
            return
        }
        guard let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let profile = message["profile"] as? String else { return }
        if let slot = message["slot"] as? String {
            let image = (message["data"] as? String).flatMap { Data(base64Encoded: $0) }
            privateImages["\(profile)-\(slot)"] = image?.isEmpty == false ? image : nil
        }
        for key in message["keys"] as? [String] ?? [] {
            for kind in ["thumb", "icon", "sketch"] {
                privateImages["\(profile)-\(key).\(kind)"] = nil
                imageCache["\(profile)-\(key).\(kind)"] = nil
            }
        }
    }

    func register() {
        let settings = Settings.shared
        let isFront = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == target
        if !isFront, session != nil {
            finish(commit: false)
            return
        }
        if !isFront || tabs.isEmpty {
            for hotKey in hotKeys.values { UnregisterEventHotKey(hotKey.reference) }
            hotKeys = [:]
            settings.store.set(settings.shortcuts["forward"] != nil, forKey: "shortcutReady")
            return
        }
        var wanted: [(UInt32, UInt32, UInt32)] = []
        for (id, name) in [(1, "forward"), (2, "reverse"), (3, "close")] as [(UInt32, String)] {
            if let shortcut = settings.shortcuts[name] { wanted.append((id, shortcut.keyCode, shortcut.modifiers)) }
        }
        if let session {
            var held: UInt32 = 0
            for (flag, value) in [(NSEvent.ModifierFlags.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)] where session.held.contains(flag) {
                held |= UInt32(value)
            }
            if let forward = settings.shortcuts["forward"] { wanted.append((4, forward.keyCode, held | UInt32(shiftKey))) }
            let keys = [kVK_RightArrow, kVK_DownArrow, kVK_LeftArrow, kVK_UpArrow, kVK_Escape]
            for (offset, key) in keys.enumerated() {
                wanted.append((UInt32(10 + offset), UInt32(key), held))
                if !session.held.contains(.shift) { wanted.append((UInt32(20 + offset), UInt32(key), held | UInt32(shiftKey))) }
            }
        }
        var chosen: [UInt64: UInt32] = [:]
        for (id, key, modifiers) in wanted where chosen[UInt64(key) << 32 | UInt64(modifiers)] == nil {
            chosen[UInt64(key) << 32 | UInt64(modifiers)] = id
        }
        for (id, hotKey) in hotKeys where chosen[hotKey.combination] != id {
            UnregisterEventHotKey(hotKey.reference)
            hotKeys[id] = nil
        }
        for (combination, id) in chosen where hotKeys[id] == nil {
            var reference: EventHotKeyRef?
            let status = RegisterEventHotKey(UInt32(combination >> 32), UInt32(combination & 0xFFFFFFFF), EventHotKeyID(signature: 0x54535754, id: id), GetEventDispatcherTarget(), 0, &reference)
            if let reference { hotKeys[id] = (combination, reference) }
            if status != noErr { log.error("hot key \(id) failed: \(status)") }
        }
        settings.store.set(hotKeys[1] != nil, forKey: "shortcutReady")
    }

    func handle(_ id: UInt32, pressed: Bool) {
        guard pressed else {
            if session?.repeating?.id == id { session?.repeating = nil }
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if id == 3 {
            guard session == nil, tabs.count > 1, let current else { return }
            let closing = tabs.removeFirst()
            let seq = (Date().timeIntervalSince1970 * 1000).rounded()
            pending = (seq, now)
            log.notice("close \(closing.id) in \(current.windowId)")
            send("select", ["id": tabs[0].id, "seq": seq, "close": closing.id])
            return
        }
        if id == 14 || id == 24 {
            finish(commit: false)
            return
        }
        let step = [1, 10, 11, 20, 21].contains(id) ? 1 : -1
        if let session {
            select((session.index + step + session.tabs.count) % session.tabs.count)
            if !session.visible { show() }
        } else {
            guard tabs.count > 1, let current, let shortcut = Settings.shared.shortcuts[id == 1 ? "forward" : "reverse"] else { return }
            var held: NSEvent.ModifierFlags = []
            for (value, flag) in [(controlKey, NSEvent.ModifierFlags.control), (optionKey, .option), (shiftKey, .shift), (cmdKey, .command)] where shortcut.modifiers & UInt32(value) != 0 {
                held.insert(flag)
            }
            if held != .shift { held.remove(.shift) }
            let shown = Array(tabs.prefix(Settings.shared.maximumTabs))
            session = Session(tabs: shown, index: step > 0 ? 1 : shown.count - 1, profile: current.profile, held: held, started: now)
            register()
            timer = Timer(timeInterval: 1 / 120, repeats: true) { [self] _ in tick() }
            RunLoop.main.add(timer!, forMode: .common)
        }
        session?.repeating = (step, id, now + NSEvent.keyRepeatDelay)
        tick()
    }

    func tick() {
        guard let active = session else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let flags = NSEvent.ModifierFlags(rawValue: UInt(CGEventSource.flagsState(.combinedSessionState).rawValue))
        #if DEBUG
        if DebugDriver.holding {
            if !active.visible { show() }
            return
        }
        #endif
        if !flags.isSuperset(of: active.held) {
            finish(commit: true)
        } else if !active.visible, (now - active.started) * 1000 >= Settings.shared.delay {
            show()
        } else if let repeating = active.repeating, let hotKey = hotKeys[repeating.id], !CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(hotKey.combination >> 32)) {
            session?.repeating = nil
        } else if let repeating = active.repeating, now >= repeating.next {
            session?.repeating?.next = now + NSEvent.keyRepeatInterval
            select((active.index + repeating.step + active.tabs.count) % active.tabs.count)
        }
    }

    func select(_ index: Int) {
        guard session?.tabs.indices.contains(index) == true else { return }
        session?.index = index
        strip.selected = index
        #if DEBUG
        log.notice("index \(index)")
        #endif
    }

    func finish(commit: Bool) {
        guard let ended = session else { return }
        session = nil
        timer?.invalidate()
        timer = nil
        if ended.visible, !panel.isOnActiveSpace { log.error("strip was not on the active space") }
        panel.orderOut(nil)
        if commit, ended.index > 0 {
            let chosen = ended.tabs[ended.index]
            tabs.removeAll { $0.id == chosen.id }
            tabs.insert(chosen, at: 0)
            let seq = max((Date().timeIntervalSince1970 * 1000).rounded(), (pending?.seq ?? 0) + 1)
            pending = (seq, ProcessInfo.processInfo.systemUptime)
            log.notice("select \(chosen.id) shown \(ended.visible)")
            send("select", ["id": chosen.id, "seq": seq])
        }
        register()
    }

    func show() {
        guard let active = session else { return }
        let primary = NSScreen.screens.first?.frame.height ?? 0
        let process = NSRunningApplication.runningApplications(withBundleIdentifier: target).first?.processIdentifier
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var frame = NSScreen.main?.visibleFrame ?? .zero
        for window in windows where window[kCGWindowOwnerPID as String] as? pid_t == process && window[kCGWindowLayer as String] as? Int == 0 {
            if let bounds = window[kCGWindowBounds as String] as? NSDictionary, let rect = CGRect(dictionaryRepresentation: bounds), rect.width > 250, rect.height > 200 {
                frame = NSRect(x: rect.minX, y: primary - rect.maxY, width: rect.width, height: rect.height)
                break
            }
        }
        let screen = NSScreen.screens.max {
            let a = $0.frame.intersection(frame), b = $1.frame.intersection(frame)
            return a.width * a.height < b.width * b.height
        }
        let visible = frame.intersection(screen?.frame ?? frame)
        let items = active.tabs.map { tab -> StripItem in
            var images: [NSImage?] = []
            for kind in ["thumb", "icon", "sketch"] {
                let name = "\(active.profile)-\(tab.key).\(kind)"
                let file = root.appendingPathComponent("Images/\(name)")
                if let data = privateImages[name] {
                    images.append(NSImage(data: data))
                } else if let date = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date {
                    if imageCache[name]?.date != date, let image = NSImage(contentsOf: file) { imageCache[name] = (date, image) }
                    images.append(imageCache[name]?.image)
                } else {
                    images.append(nil)
                }
            }
            return StripItem(title: tab.title.isEmpty ? (tab.host.isEmpty ? "Start Page" : tab.host) : tab.title, host: tab.host, thumbnail: images[0] ?? images[2], icon: images[1])
        }
        let size = strip.load(items, selected: active.index, width: visible.width - 32)
        if !active.visible {
            panel.contentView = nil
            panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.level = .popUpMenu
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.animationBehavior = .none
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.hidesOnDeactivate = false
            panel.acceptsMouseMovedEvents = true
            panel.contentView = strip
        }
        panel.setFrame(NSRect(x: (visible.midX - size.width / 2).rounded(), y: (visible.midY - size.height / 2).rounded(), width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        panel.invalidateShadow()
        session?.visible = true
    }
}

#if DEBUG
import AppKit
import SwiftUI

enum DebugDriver {
    static var holding = false

    static func start() {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            let switcher = Switcher.shared
            var step = 0
            var chosen: [Int] = []
            Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { timer in
                if step < 20 {
                    switcher.handle(1, pressed: true)
                    switcher.handle(1, pressed: false)
                    chosen.append(switcher.tabs.first?.id ?? -1)
                } else if step == 40 {
                    timer.invalidate()
                    let alternates = Set(chosen).count == 2 && zip(chosen, chosen.dropFirst()).allSatisfy { $0 != $1 }
                    switcher.log.notice("burst count \(chosen.count) alternates \(alternates) expected \(chosen.last ?? -1) settled \(switcher.tabs.first?.id ?? -1) acknowledged \(switcher.pending == nil)")
                }
                step += 1
            }
        }, "sg.zwe.tabswitch.debug.burst" as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            let switcher = Switcher.shared
            DebugDriver.holding = true
            var results: [String] = []
            let count = min(switcher.tabs.count, Settings.shared.maximumTabs)
            let press = { (id: UInt32) in
                switcher.handle(id, pressed: true)
                switcher.handle(id, pressed: false)
            }
            let original = switcher.tabs
            press(1)
            results.append("second \(switcher.session?.index == 1)")
            for _ in 1..<count { press(1) }
            results.append("wrapForward \(switcher.session?.index == 0)")
            press(2)
            results.append("wrapBack \(switcher.session?.index == count - 1)")
            for (id, expected) in [(10, 0), (11, 1 % count), (12, 0), (13, count - 1)] as [(UInt32, Int)] {
                press(id)
                results.append("arrow\(id) \(switcher.session?.index == expected)")
            }
            results.append("panel \(switcher.panel.isVisible) key \(switcher.panel.isKeyWindow) active \(NSApp.isActive)")
            press(14)
            results.append("escape \(switcher.session == nil && !switcher.panel.isVisible && switcher.tabs == original && switcher.pending == nil)")
            press(2)
            results.append("reverseStart \(switcher.session?.index == count - 1)")
            press(14)
            results.append("hotkeys \(switcher.hotKeys.keys.sorted())")
            DebugDriver.holding = false
            switcher.log.notice("logic count \(count) \(results.joined(separator: ", "), privacy: .public)")
        }, "sg.zwe.tabswitch.debug.logic" as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            let switcher = Switcher.shared
            DebugDriver.holding.toggle()
            if DebugDriver.holding {
                switcher.handle(1, pressed: true)
                switcher.handle(1, pressed: false)
            } else {
                switcher.finish(commit: false)
            }
        }, "sg.zwe.tabswitch.debug.hold" as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            let switcher = Switcher.shared
            guard switcher.session == nil, let index = switcher.tabs.lastIndex(where: { $0.host == "localhost" }), index > 0 else { return }
            DebugDriver.holding = true
            switcher.handle(1, pressed: true)
            switcher.session?.tabs = switcher.tabs
            switcher.session?.index = index
            DebugDriver.holding = false
            switcher.finish(commit: true)
        }, "sg.zwe.tabswitch.debug.visit" as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            let switcher = Switcher.shared
            guard switcher.tabs.first?.host == "localhost", switcher.tabs.count > 1 else {
                switcher.log.notice("close refused")
                return
            }
            let closing = switcher.tabs[0].id
            let next = switcher.tabs[1].id
            switcher.handle(3, pressed: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                switcher.log.notice("close removed \(!switcher.tabs.contains { $0.id == closing }) landed \(switcher.tabs.first?.id == next) left \(switcher.tabs.count)")
            }
        }, "sg.zwe.tabswitch.debug.close" as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            let switcher = Switcher.shared
            DebugDriver.holding = true
            switcher.handle(1, pressed: true)
            switcher.handle(1, pressed: false)
            guard let session = switcher.session, session.tabs.count > 2 else { return }
            let expected = session.tabs[2].id
            let frame = switcher.strip.frames[2]
            let point = NSPoint(x: frame.midX, y: switcher.panel.frame.height - frame.midY)
            if let event = NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: .control, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: switcher.panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1) {
                NSApp.sendEvent(event)
            }
            DebugDriver.holding = false
            switcher.log.notice("click closed \(switcher.session == nil) chose \(switcher.tabs.first?.id == expected)")
            switcher.finish(commit: false)
        }, "sg.zwe.tabswitch.debug.click" as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            let switcher = Switcher.shared
            let folder = URL(fileURLWithPath: NSTemporaryDirectory())
            let local = switcher.tabs.filter { $0.host == "localhost" }
            for tab in local {
                for kind in ["sketch", "thumb", "icon"] {
                    let source = switcher.root.appendingPathComponent("Images/\(switcher.current?.profile ?? "")-\(tab.key).\(kind)")
                    let copy = folder.appendingPathComponent("tabswitch-local-\(kind)")
                    let data = try? Data(contentsOf: source)
                    try? data?.write(to: copy)
                    switcher.log.notice("local \(kind, privacy: .public) bytes \(data?.count ?? 0)")
                }
            }
            for (name, count, width, dark) in [("light", 8, 1400, false), ("dark", 8, 1400, true), ("narrow", 12, 700, false), ("two", 2, 1400, true)] as [(String, Int, CGFloat, Bool)] {
                let items = local.prefix(count).enumerated().map { index, tab -> StripItem in
                    let base = switcher.root.appendingPathComponent("Images/\(switcher.current?.profile ?? "")-\(tab.key)").path
                    let title = tab.title.split(separator: " ").dropFirst(3).joined(separator: " ")
                    return StripItem(title: title, host: ["example.com", "docs.example.org", "localhost"][index % 3], thumbnail: index % 4 == 2 ? nil : NSImage(contentsOfFile: base + ".thumb"), icon: index % 4 == 3 ? nil : NSImage(contentsOfFile: base + ".icon"))
                }
                let view = StripView()
                view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                view.setFrameSize(view.load(items, selected: 1, width: width))
                let bitmap = view.canvas.bitmapImageRepForCachingDisplay(in: view.canvas.bounds)!
                view.canvas.cacheDisplay(in: view.canvas.bounds, to: bitmap)
                try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("tabswitch-\(name).png"))
            }
            let settings = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            settings.isReleasedWhenClosed = false
            settings.setFrameOrigin(NSPoint(x: -5000, y: -5000))
            settings.orderBack(nil)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                if let view = settings.contentView, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("tabswitch-settings.png"))
                }
                settings.close()
                switcher.log.notice("rendered panel \(NSStringFromRect(switcher.panel.frame), privacy: .public)")
            }
        }, "sg.zwe.tabswitch.debug.render" as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            let switcher = Switcher.shared
            var right = 0, wrong = 0, missing = 0, icons = 0
            for tab in switcher.tabs where tab.title.hasPrefix("TS ") {
                let base = switcher.root.appendingPathComponent("Images/\(switcher.current?.profile ?? "")-\(tab.key)")
                if FileManager.default.fileExists(atPath: base.path + ".icon") { icons += 1 }
                guard let data = try? Data(contentsOf: URL(fileURLWithPath: base.path + ".thumb")), let bitmap = NSBitmapImageRep(data: data),
                      let color = bitmap.colorAt(x: 300, y: 180), let value = UInt32(tab.title.split(separator: " ")[2].dropFirst(), radix: 16) else {
                    missing += 1
                    switcher.log.notice("missing \(tab.title, privacy: .public)")
                    continue
                }
                let distance = abs(color.redComponent - CGFloat(value >> 16) / 255) + abs(color.greenComponent - CGFloat(value >> 8 & 255) / 255) + abs(color.blueComponent - CGFloat(value & 255) / 255)
                if distance < 0.2 { right += 1 } else { wrong += 1 }
            }
            switcher.log.notice("thumbs right \(right) wrong \(wrong) missing \(missing) icons \(icons)")
        }, "sg.zwe.tabswitch.debug.thumbs" as CFString, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, { _, _, _, _, _ in
            let switcher = Switcher.shared
            let names = ((try? FileManager.default.contentsOfDirectory(atPath: switcher.root.appendingPathComponent("Images").path)) ?? [])
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
            switcher.log.notice("report profiles \(switcher.snapshots.count) tabs \(switcher.tabs.count) unique \(Set(switcher.tabs.map(\.id)).count) thumbs \(names.filter { $0.hasSuffix(".thumb") }.count) icons \(names.filter { $0.hasSuffix(".icon") }.count) hotkeys \(switcher.hotKeys.keys.sorted().description, privacy: .public) front \(front, privacy: .public) local \(switcher.tabs.filter { $0.host == "localhost" }.map(\.title).description, privacy: .public)")
        }, "sg.zwe.tabswitch.debug.report" as CFString, nil, .deliverImmediately)
    }
}
#endif

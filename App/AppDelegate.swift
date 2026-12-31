import AppKit
import SafariServices
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem?
    var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let main = NSMenu()
        for (title, items) in [
            ("TabSwitch", [("Settings…", #selector(showSettings), ","), ("Quit TabSwitch", #selector(NSApplication.terminate(_:)), "q")]),
            ("Window", [("Close", #selector(NSWindow.performClose(_:)), "w")])
        ] {
            let menu = NSMenu(title: title)
            for (name, action, key) in items { menu.addItem(withTitle: name, action: action, keyEquivalent: key) }
            main.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = menu
        }
        NSApp.mainMenu = main
        Switcher.shared.start()
        let settings = Settings.shared
        settings.changed = { [self] in
            updateMenuIcon()
            Switcher.shared.register()
        }
        updateMenuIcon()
        let event = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        let byLink = event?.eventClass == AEEventClass(kInternetEventClass)
        if !atLogin, !byLink, !settings.showsMenuIcon || !settings.store.bool(forKey: "welcomed") {
            settings.store.set(true, forKey: "welcomed")
            showSettings()
        }
        #if DEBUG
        DebugDriver.start()
        #endif
    }

    func updateMenuIcon() {
        if !Settings.shared.showsMenuIcon {
            statusItem.map(NSStatusBar.system.removeStatusItem)
            statusItem = nil
        } else if statusItem == nil {
            statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            let image = NSImage(named: "MenuIcon")
            image?.isTemplate = true
            image?.accessibilityDescription = "TabSwitch"
            statusItem?.button?.image = image
            let menu = NSMenu()
            menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit TabSwitch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            statusItem?.menu = menu
        }
    }

    @objc func showSettings() {
        if window == nil {
            window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            window?.title = "TabSwitch Settings"
            window?.styleMask = [.titled, .closable, .miniaturizable]
            window?.isReleasedWhenClosed = false
            window?.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        if urls.contains(where: { $0.host == "settings" }) { showSettings() }
        if urls.contains(where: { $0.host == "websites" }) {
            SFSafariApplication.showPreferencesForExtension(withIdentifier: Switcher.shared.extensionIdentifier) { error in
                Switcher.shared.log.notice("extension settings opened \(error == nil)")
            }
        }
    }
}

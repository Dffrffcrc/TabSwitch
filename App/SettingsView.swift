import Carbon.HIToolbox
import Combine
import SafariServices
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings = Settings.shared
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var recording: String?
    @State private var monitor: Any?
    @State private var problem = ""
    @State private var status = "Checking…"
    @State private var statusColor = Color.secondary
    private let clock = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section("General") {
                Toggle("Start TabSwitch when I log in", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) { _, wanted in
                        guard wanted != (SMAppService.mainApp.status == .enabled) else { return }
                        do {
                            if wanted { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            opensAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                Toggle(isOn: $settings.showsMenuIcon) {
                    Text("Keep an icon in the menu bar")
                    Text("With the icon hidden, open TabSwitch again to return here.")
                }
                Stepper(value: $settings.maximumTabs, in: 2...12) {
                    LabeledContent("Tabs in the strip", value: "Up to \(settings.maximumTabs)")
                }
                LabeledContent {
                    HStack {
                        Slider(value: Binding(get: { settings.delay }, set: { settings.delay = ($0 / 10).rounded() * 10 }), in: 0...500)
                            .labelsHidden()
                            .accessibilityLabel("Wait before showing the strip")
                        Text(settings.delay == 0 ? "None" : "\(Int(settings.delay)) ms")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 52, alignment: .trailing)
                    }
                } label: {
                    Text("Wait before showing the strip")
                    Text("Let go sooner to jump straight to your last tab.")
                }
            }
            Section {
                ForEach([("forward", "Next recent tab"), ("reverse", "Previous in the strip"), ("close", "Close tab and go back")], id: \.0) { name, title in
                    LabeledContent(title) {
                        HStack(spacing: 6) {
                            Button(recording == name ? "Press keys…" : settings.shortcuts[name]?.label ?? "Not set") {
                                if let monitor { NSEvent.removeMonitor(monitor) }
                                monitor = nil
                                problem = ""
                                if recording == name {
                                    recording = nil
                                    return
                                }
                                recording = name
                                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                                    record(event, for: name)
                                    return nil
                                }
                            }
                            .frame(minWidth: 96)
                            .accessibilityLabel("\(title) shortcut, \(settings.shortcuts[name]?.label ?? "not set")")
                            Button {
                                settings.shortcuts[name] = nil
                                problem = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                            }
                            .buttonStyle(.borderless)
                            .disabled(settings.shortcuts[name] == nil)
                            .accessibilityLabel("Clear \(title) shortcut")
                        }
                    }
                }
            } header: {
                Text("Shortcuts")
            } footer: {
                Text(problem.isEmpty ? "These keys work only while Safari is in front. Press Esc to stop recording." : problem)
                    .foregroundStyle(problem.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Section("Safari") {
                LabeledContent("Extension") {
                    Label(status, systemImage: "circle.fill")
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(statusColor)
                }
                Button("Open Safari Extension Settings…") {
                    SFSafariApplication.showPreferencesForExtension(withIdentifier: Switcher.shared.extensionIdentifier) { _ in }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 640)
        .onAppear(perform: check)
        .onReceive(clock) { _ in check() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            recording = nil
        }
    }

    private func record(_ event: NSEvent, for name: String) {
        var modifiers: UInt32 = 0
        for (flag, value) in [(NSEvent.ModifierFlags.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey)] where event.modifierFlags.contains(flag) {
            modifiers |= UInt32(value)
        }
        let code = Int(event.keyCode)
        if code != kVK_Escape || modifiers != 0 {
            let names = [kVK_Tab: "⇥", kVK_Space: "Space", kVK_Return: "↩", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_Escape: "⎋", kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12"]
            let key = names[code] ?? event.characters(byApplyingModifiers: [])?.uppercased() ?? "Key \(code)"
            let shortcut = Shortcut(keyCode: UInt32(code), modifiers: modifiers, key: key)
            if modifiers & UInt32(controlKey | optionKey | cmdKey) == 0 {
                problem = "Add Control, Option or Command to that key."
                return
            }
            if settings.shortcuts.contains(where: { $0.key != name && $0.value.keyCode == shortcut.keyCode && $0.value.modifiers == modifiers }) {
                problem = "\(shortcut.label) already does something else here. Try another."
                return
            }
            settings.shortcuts[name] = shortcut
        }
        problem = ""
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = nil
    }

    private func check() {
        opensAtLogin = SMAppService.mainApp.status == .enabled
        SFSafariExtensionManager.getStateOfSafariExtension(withIdentifier: Switcher.shared.extensionIdentifier) { state, _ in
            DispatchQueue.main.async {
                let count = Switcher.shared.tabs.count
                if state?.isEnabled != true {
                    (status, statusColor) = ("Turned off in Safari", .orange)
                } else if NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Safari").isEmpty {
                    (status, statusColor) = ("On, Safari is closed", .secondary)
                } else {
                    (status, statusColor) = count > 0 ? ("Connected, \(count) \(count == 1 ? "tab" : "tabs")", .green) : ("On, waiting for Safari", .secondary)
                }
            }
        }
    }
}

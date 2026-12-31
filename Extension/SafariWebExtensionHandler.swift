import AppKit
import SafariServices

final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let group = "TG73Q3A26K.tabswitch"
        let files = FileManager.default
        var reply: [String: Any] = [:]
        if let item = context.inputItems.first as? NSExtensionItem,
           let message = item.userInfo?[SFExtensionMessageKey] as? [String: Any],
           let type = message["type"] as? String,
           let data = try? JSONSerialization.data(withJSONObject: message),
           let root = files.containerURL(forSecurityApplicationGroupIdentifier: group) {
            let profile = message["profile"] as? String ?? ""
            let isPrivate = message["private"] as? Bool ?? false
            let images = root.appendingPathComponent("Images", isDirectory: true)
            try? files.createDirectory(at: images, withIntermediateDirectories: true)
            if (isPrivate && (type == "state" || type == "image")) || type == "forget" {
                if let port = CFMessagePortCreateRemote(nil, "\(group).private" as CFString) {
                    CFMessagePortSendRequest(port, 0, data as CFData, 1, 0, nil, nil)
                }
            }
            switch type {
            case "state" where !isPrivate:
                try? data.write(to: root.appendingPathComponent("state-\(profile).json"), options: .atomic)
            case "image" where !isPrivate:
                let file = images.appendingPathComponent("\(profile)-\(message["slot"] as? String ?? "")")
                if let text = message["data"] as? String, let image = Data(base64Encoded: text), !image.isEmpty {
                    try? image.write(to: file, options: .atomic)
                } else {
                    try? files.removeItem(at: file)
                }
            case "forget", "prune":
                let keys = message["keys"] as? [String] ?? []
                for file in (try? files.contentsOfDirectory(at: images, includingPropertiesForKeys: nil)) ?? [] {
                    let name = file.deletingPathExtension().lastPathComponent
                    guard name.hasPrefix("\(profile)-") else { continue }
                    if keys.contains(String(name.dropFirst(profile.count + 1))) == (type == "forget") {
                        try? files.removeItem(at: file)
                    }
                }
            case "status":
                reply["running"] = !NSRunningApplication.runningApplications(withBundleIdentifier: "sg.zwe.tabswitch").isEmpty
                reply["shortcut"] = UserDefaults(suiteName: group)?.bool(forKey: "shortcutReady") ?? false
            case "open":
                if let url = URL(string: "tabswitch-app://\(message["page"] as? String ?? "settings")") {
                    reply["opened"] = NSWorkspace.shared.open(url)
                }
            default:
                break
            }
            if type == "state" && !isPrivate {
                CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("\(group).changed" as CFString), nil, nil, true)
            }
        }
        let response = NSExtensionItem()
        response.userInfo = [SFExtensionMessageKey: reply]
        context.completeRequest(returningItems: [response])
    }
}

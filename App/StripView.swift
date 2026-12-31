import AppKit

struct StripItem {
    let title: String
    let host: String
    let thumbnail: NSImage?
    let icon: NSImage?
}

final class StripView: NSView {
    var hover: (Int) -> Void = { _ in }
    var click: (Int) -> Void = { _ in }
    var items: [StripItem] = []
    var frames: [NSRect] = []
    var pointer = NSPoint.zero
    let backdrop = NSVisualEffectView()
    let canvas = StripCanvas()
    var selected = 0 {
        didSet {
            guard selected != oldValue, items.indices.contains(selected) else { return }
            canvas.display()
            announce()
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        backdrop.material = .popover
        backdrop.blendingMode = .behindWindow
        backdrop.state = .active
        backdrop.maskImage = NSImage(size: NSSize(width: 41, height: 41), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: 20, yRadius: 20).fill()
            return true
        }
        backdrop.maskImage?.capInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        backdrop.maskImage?.resizingMode = .stretch
        for view in [backdrop, canvas] {
            view.autoresizingMask = [.width, .height]
            view.frame = bounds
            addSubview(view)
        }
        canvas.strip = self
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.list)
        setAccessibilityLabel("Recent tabs")
    }

    required init?(coder: NSCoder) { nil }

    func load(_ items: [StripItem], selected: Int, width: CGFloat) -> NSSize {
        self.items = items
        let count = CGFloat(items.count)
        let itemWidth = max(24, min(162, (width - 20 - 4 * (count - 1)) / count))
        let itemHeight = ((itemWidth - 12) / 1.6 + 36).rounded()
        frames = items.indices.map { NSRect(x: 10 + CGFloat($0) * (itemWidth + 4), y: 10, width: itemWidth, height: itemHeight) }
        self.selected = selected
        pointer = NSEvent.mouseLocation
        let size = NSSize(width: 20 + count * itemWidth + 4 * (count - 1), height: itemHeight + 20)
        setAccessibilityChildren(items.enumerated().map { index, item in
            let element = NSAccessibilityElement()
            element.setAccessibilityParent(self)
            element.setAccessibilityRole(.button)
            element.setAccessibilityLabel(item.host.isEmpty ? item.title : "\(item.title), \(item.host)")
            element.setAccessibilityFrameInParentSpace(NSRect(x: frames[index].minX, y: size.height - frames[index].maxY, width: itemWidth, height: itemHeight))
            return element
        })
        canvas.needsDisplay = true
        announce()
        return size
    }

    func announce() {
        guard NSWorkspace.shared.isVoiceOverEnabled, items.indices.contains(selected) else { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
            .announcement: "\(items[selected].title), \(selected + 1) of \(items.count)",
            .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
    }

    override func hitTest(_ point: NSPoint) -> NSView? { self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseMoved(with event: NSEvent) {
        let location = NSEvent.mouseLocation
        guard hypot(location.x - pointer.x, location.y - pointer.y) > 2 else { return }
        pointer = NSPoint(x: -10000, y: -10000)
        let point = canvas.convert(event.locationInWindow, from: nil)
        if let index = frames.firstIndex(where: { $0.contains(point) }) { hover(index) }
    }

    override func mouseDown(with event: NSEvent) {
        let point = canvas.convert(event.locationInWindow, from: nil)
        if let index = frames.firstIndex(where: { $0.contains(point) }) { click(index) }
    }

    override func rightMouseDown(with event: NSEvent) { mouseDown(with: event) }
}

final class StripCanvas: NSView {
    weak var strip: StripView?
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let strip else { return }
        let outline = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 19.5, yRadius: 19.5)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            NSColor.windowBackgroundColor.setFill()
            outline.fill()
        } else {
            NSColor.systemGray.withAlphaComponent(0.12).setFill()
            outline.fill()
        }
        NSColor.separatorColor.setStroke()
        outline.stroke()
        let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
        let luminance = 0.299 * accent.redComponent + 0.587 * accent.greenComponent + 0.114 * accent.blueComponent
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        centered.lineBreakMode = .byTruncatingMiddle

        for (index, item) in strip.items.enumerated() {
            let frame = strip.frames[index]
            let isSelected = index == strip.selected
            if isSelected {
                accent.setFill()
                NSBezierPath(roundedRect: frame, xRadius: 12, yRadius: 12).fill()
            }
            let picture = NSRect(x: frame.minX + 6, y: frame.minY + 6, width: frame.width - 12, height: (frame.width - 12) / 1.6)
            let shape = NSBezierPath(roundedRect: picture, xRadius: 7, yRadius: 7)
            let hue = CGFloat(item.host.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31 &+ $1.value) % 360 }) / 360
            let tint = item.host.isEmpty ? NSColor.systemGray : NSColor(hue: hue, saturation: 0.45, brightness: 0.62, alpha: 1)
            let symbol = NSImage(systemSymbolName: item.host.isEmpty ? "star.fill" : "globe", accessibilityDescription: nil)

            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            if let thumbnail = item.thumbnail {
                thumbnail.draw(in: picture, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
            } else {
                NSGradient(starting: tint.blended(withFraction: 0.25, of: .white) ?? tint, ending: tint.blended(withFraction: 0.3, of: .black) ?? tint)?.draw(in: picture, angle: 60)
                let side = min(34, picture.height * 0.4)
                let badge = NSRect(x: picture.midX - side / 2, y: picture.midY - side * 0.8, width: side, height: side)
                if let icon = item.icon {
                    icon.draw(in: badge, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                } else {
                    symbol?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: side * 0.8, weight: .regular).applying(NSImage.SymbolConfiguration(paletteColors: [.white])))?
                        .draw(in: badge, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                }
                if picture.width > 60 {
                    NSAttributedString(string: item.host.isEmpty ? item.title : item.host, attributes: [.font: NSFont.systemFont(ofSize: 10, weight: .medium), .foregroundColor: NSColor.white.withAlphaComponent(0.9), .paragraphStyle: centered])
                        .draw(in: NSRect(x: picture.minX + 6, y: badge.maxY + 6, width: picture.width - 12, height: 14))
                }
            }
            NSGraphicsContext.restoreGraphicsState()
            NSColor.separatorColor.setStroke()
            shape.lineWidth = 0.5
            shape.stroke()

            let small = NSRect(x: picture.minX + 1, y: picture.maxY + 7, width: 14, height: 14)
            if let icon = item.icon {
                icon.draw(in: small, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            } else {
                let shade = isSelected ? (luminance > 0.65 ? NSColor.black : .white) : .secondaryLabelColor
                symbol?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 12, weight: .regular).applying(NSImage.SymbolConfiguration(paletteColors: [shade])))?
                    .draw(in: small, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            let color = isSelected ? (luminance > 0.65 ? NSColor.black : .white) : .secondaryLabelColor
            NSAttributedString(string: item.title.replacingOccurrences(of: "\n", with: " "), attributes: [.font: NSFont.systemFont(ofSize: 11, weight: .medium), .foregroundColor: color, .paragraphStyle: paragraph])
                .draw(with: NSRect(x: small.maxX + 5, y: small.minY - 1, width: max(0, picture.maxX - small.maxX - 6), height: 17), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        }
    }
}

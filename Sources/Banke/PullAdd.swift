import AppKit
import SwiftUI
import BankeCore

/// 「添加」按钮：点击 = 默认 30 分钟；按住往外拖 = 拉线设定提醒时间。
final class PullAddButton: NSView {
    var title: String = "添加"
    var draftIsEmpty: () -> Bool = { true }
    /// 松手时回调：nil 表示普通点击（默认 30 分钟）。
    var onCommit: (ReminderFrequency?) -> Void = { _ in }
    var onEmptyRelease: () -> Void = {}

    private var pressed = false
    private var pulling = false
    private var origin = NSPoint.zero
    private var current = NSPoint.zero
    private var lastStepKey: String?
    private let overlay = PullOverlayController()

    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8)
        let accent = NSColor.controlAccentColor
        (pressed ? accent.blended(withFraction: 0.18, of: .black) ?? accent : accent).setFill()
        path.fill()
        NSColor.white.withAlphaComponent(0.30).setStroke()
        path.lineWidth = 0.75
        path.stroke()

        let font = NSFont.systemFont(ofSize: 12.5, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let text = NSAttributedString(string: title, attributes: attrs)
        let ts = text.size()
        // 右侧画一个小的「拖动」握点，提示可拖拽
        let gripW: CGFloat = 5
        let totalW = ts.width + 5 + gripW
        let x0 = (bounds.width - totalW) / 2
        text.draw(at: NSPoint(x: x0, y: (bounds.height - ts.height) / 2))
        NSColor.white.withAlphaComponent(0.75).setFill()
        let gx = x0 + ts.width + 5
        for row in 0..<3 {
            for col in 0..<2 {
                let dot = NSRect(x: gx + CGFloat(col) * 3, y: bounds.midY + CGFloat(row - 1) * 3.5 - 1, width: 2, height: 2)
                NSBezierPath(ovalIn: dot).fill()
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        pressed = true
        pulling = false
        origin = NSEvent.mouseLocation
        current = origin
        lastStepKey = nil
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard pressed else { return }
        current = NSEvent.mouseLocation
        let d = hypot(current.x - origin.x, current.y - origin.y)
        if !pulling && d >= PullMapping.clickThreshold {
            pulling = true
            overlay.begin(origin: origin)
        }
        if pulling {
            let rule = PullMapping.rule(forDistance: d)
            let key = rule.label
            if let last = lastStepKey, last != key {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            lastStepKey = key
            overlay.update(cursor: current, distance: d, rule: rule, empty: draftIsEmpty())
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard pressed else { return }
        pressed = false
        needsDisplay = true
        current = NSEvent.mouseLocation
        let d = hypot(current.x - origin.x, current.y - origin.y)
        let wasPulling = pulling
        pulling = false
        if wasPulling { overlay.end() }

        if draftIsEmpty() {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            onEmptyRelease()
            return
        }
        if d < PullMapping.clickThreshold {
            onCommit(nil)
        } else {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            onCommit(PullMapping.rule(forDistance: d))
        }
    }
}

struct PullAddButtonRepresentable: NSViewRepresentable {
    var draftIsEmpty: () -> Bool
    var onCommit: (ReminderFrequency?) -> Void
    var onEmptyRelease: () -> Void

    func makeNSView(context: Context) -> PullAddButton {
        let v = PullAddButton()
        v.draftIsEmpty = draftIsEmpty
        v.onCommit = onCommit
        v.onEmptyRelease = onEmptyRelease
        v.toolTip = "点击添加（默认 30 分钟）；按住往外拖，拉线设定提醒时间"
        return v
    }

    func updateNSView(_ v: PullAddButton, context: Context) {
        v.draftIsEmpty = draftIsEmpty
        v.onCommit = onCommit
        v.onEmptyRelease = onEmptyRelease
    }
}

/// 全屏透明悬浮层 + 跟随鼠标的时间浮标。
@MainActor
final class PullOverlayController {
    private var windows: [NSWindow] = []
    private var lines: [PullLineView] = []
    private var hudWindow: NSWindow?
    private let hudModel = PullHUDModel()

    func begin(origin: NSPoint) {
        end()
        for screen in NSScreen.screens {
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.isOpaque = false
            w.backgroundColor = .clear
            w.hasShadow = false
            w.ignoresMouseEvents = true
            w.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            w.isReleasedWhenClosed = false
            let line = PullLineView(frame: NSRect(origin: .zero, size: screen.frame.size))
            line.screenOrigin = screen.frame.origin
            line.origin = origin
            line.cursor = origin
            w.contentView = line
            w.orderFrontRegardless()
            windows.append(w)
            lines.append(line)
        }

        let hud = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 150, height: 64),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        hud.isOpaque = false
        hud.backgroundColor = .clear
        hud.hasShadow = true
        hud.ignoresMouseEvents = true
        hud.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        hud.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hud.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: PullHUDView(model: hudModel))
        hud.contentView = host
        hudWindow = hud
    }

    func update(cursor: NSPoint, distance: CGFloat, rule: ReminderFrequency, empty: Bool) {
        for line in lines {
            line.cursor = cursor
            line.distance = distance
            line.needsDisplay = true
        }
        let now = Date()
        hudModel.title = empty ? "先输入待办内容" : rule.label
        hudModel.empty = empty
        if let next = rule.nextDate(from: now) {
            hudModel.subtitle = ReminderTimeFormat.triggerText(for: next, now: now) + " 提醒"
        } else {
            hudModel.subtitle = ""
        }
        hudModel.distance = Int(distance.rounded())
        hudModel.progress = PullMapping.progress(forDistance: distance)

        guard let hud = hudWindow, let host = hud.contentView else { return }
        host.layoutSubtreeIfNeeded()
        var size = host.fittingSize
        if size.width < 20 { size = NSSize(width: 150, height: 64) }
        var x = cursor.x + 18
        var y = cursor.y - size.height - 18
        let screen = NSScreen.screens.first { NSMouseInRect(cursor, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.frame {
            if x + size.width > f.maxX - 6 { x = cursor.x - size.width - 18 }
            if y < f.minY + 6 { y = cursor.y + 22 }
        }
        hud.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        hud.orderFrontRegardless()
    }

    func end() {
        for w in windows { w.orderOut(nil) }
        windows.removeAll()
        lines.removeAll()
        hudWindow?.orderOut(nil)
        hudWindow = nil
    }
}

final class PullLineView: NSView {
    var screenOrigin = NSPoint.zero
    var origin = NSPoint.zero
    var cursor = NSPoint.zero
    var distance: CGFloat = 0

    private func local(_ p: NSPoint) -> NSPoint {
        NSPoint(x: p.x - screenOrigin.x, y: p.y - screenOrigin.y)
    }

    override func draw(_ dirtyRect: NSRect) {
        let a = local(origin)
        let b = local(cursor)
        let t = CGFloat(PullMapping.progress(forDistance: distance))
        let start = NSColor.controlAccentColor
        let end = NSColor.systemOrange
        let color = start.blended(withFraction: t * 0.85, of: end) ?? start

        // 轻微弹性弧度
        let dx = b.x - a.x
        let dy = b.y - a.y
        let len = max(hypot(dx, dy), 0.001)
        let bow = min(len * 0.06, 18)
        let mid = NSPoint(x: (a.x + b.x) / 2 - dy / len * bow, y: (a.y + b.y) / 2 + dx / len * bow)

        let path = NSBezierPath()
        path.move(to: a)
        path.curve(to: b, controlPoint1: mid, controlPoint2: mid)
        path.lineCapStyle = .round

        // 柔和高光描边
        NSColor.white.withAlphaComponent(0.55).setStroke()
        path.lineWidth = 4.5
        path.stroke()
        color.withAlphaComponent(0.22).setStroke()
        path.lineWidth = 7
        path.stroke()
        color.setStroke()
        path.lineWidth = 1.6
        path.stroke()

        // 刻度：沿线每 30px 一个小点（200px 之后的档位）
        if distance > 200 {
            var s: CGFloat = 230
            while s < min(distance, 500) + 0.1 {
                let f = s / len
                let px = a.x + dx * f
                let py = a.y + dy * f
                NSColor.white.withAlphaComponent(0.9).setFill()
                NSBezierPath(ovalIn: NSRect(x: px - 2.6, y: py - 2.6, width: 5.2, height: 5.2)).fill()
                color.setFill()
                NSBezierPath(ovalIn: NSRect(x: px - 1.6, y: py - 1.6, width: 3.2, height: 3.2)).fill()
                s += 30
            }
        }

        // 起点锚点
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: a.x - 6, y: a.y - 6, width: 12, height: 12)).fill()
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: a.x - 4, y: a.y - 4, width: 8, height: 8)).fill()

        // 终点指示点
        color.withAlphaComponent(0.25).setFill()
        NSBezierPath(ovalIn: NSRect(x: b.x - 9, y: b.y - 9, width: 18, height: 18)).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: b.x - 5.5, y: b.y - 5.5, width: 11, height: 11)).fill()
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: b.x - 3.5, y: b.y - 3.5, width: 7, height: 7)).fill()
    }
}

@MainActor
final class PullHUDModel: ObservableObject {
    @Published var title = ""
    @Published var subtitle = ""
    @Published var distance = 0
    @Published var progress = 0.0
    @Published var empty = false
}

struct PullHUDView: View {
    @ObservedObject var model: PullHUDModel

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(model.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(model.empty ? Theme.clay : Theme.ink)
            HStack(spacing: 6) {
                Text(model.subtitle)
                    .font(.system(size: 11.5))
                    .foregroundColor(Theme.secondary)
                Text("\(model.distance) px")
                    .font(.system(size: 9.5, design: .rounded))
                    .foregroundColor(Theme.tertiary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.segmentTrack)
                    Capsule().fill(Theme.accent.opacity(0.8))
                        .frame(width: max(3, geo.size.width * model.progress))
                }
            }
            .frame(height: 3)
            .padding(.top, 2)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(width: 156, alignment: .leading)
        .background(VisualEffectBackground(material: .hudWindow, cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

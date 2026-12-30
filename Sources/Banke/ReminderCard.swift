import SwiftUI
import AppKit
import BankeCore

struct ReminderEntry: Identifiable, Equatable {
    let id: UUID
    let title: String
    let frequencyLabel: String
}

@MainActor
final class ReminderModel: ObservableObject {
    @Published var entries: [ReminderEntry] = []
    @Published var isTest = false
}

/// 用 AppKit 按钮承载提醒卡片操作：非激活面板上的第一次点击也能稳定送达。
final class FirstMouseButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct ReminderCardView: View {
    @ObservedObject var model: ReminderModel
    var onOpenPanel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Theme.clay.opacity(0.16))
                    Image(systemName: "bell.fill")
                        .font(.system(size: 9.5))
                        .foregroundColor(Theme.clay)
                }
                .frame(width: 18, height: 18)
                Text(model.isTest ? "半刻提醒 · 测试" : "半刻提醒")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(Theme.ink)
                Spacer()
                Text(model.entries.count > 1 ? "\(model.entries.count) 条到点" : "已到点")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundColor(Theme.clay)
            }
            .padding(.bottom, 9)

            VStack(alignment: .leading, spacing: 5) {
                ForEach(model.entries.prefix(5)) { e in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Circle().fill(Theme.clay).frame(width: 4, height: 4)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1 }
                        Text(e.title)
                            .font(.system(size: 13))
                            .foregroundColor(Theme.ink)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Text(e.frequencyLabel)
                            .font(.system(size: 10))
                            .foregroundColor(Theme.secondary)
                    }
                }
                if model.entries.count > 5 {
                    Text("还有 \(model.entries.count - 5) 条…")
                        .font(.system(size: 10.5))
                        .foregroundColor(Theme.secondary)
                }
            }

            // 按钮区域由 AppKit 按钮覆盖（见 ReminderCardContainer），这里只留位置。
            Color.clear.frame(height: 26 + 12)

            Text("点击空白处打开半刻")
                .font(.system(size: 9.5))
                .foregroundColor(Theme.tertiary)
                .contentShape(Rectangle())
                .onTapGesture(perform: onOpenPanel)
        }
        .padding(13)
        .frame(width: 326, alignment: .leading)
        .background(VisualEffectBackground(material: .hudWindow, cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.75)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpenPanel)
    }
}

/// 卡片容器：SwiftUI 内容 + 三个 AppKit 按钮。
final class ReminderCardContainer: NSView {
    let hosting: FirstMouseHostingView<ReminderCardView>
    let completeButton = FirstMouseButton()
    let snoozeButton = FirstMouseButton()
    let ackButton = FirstMouseButton()

    init(model: ReminderModel, onComplete: @escaping () -> Void, onSnooze: @escaping () -> Void,
         onAcknowledge: @escaping () -> Void, onOpenPanel: @escaping () -> Void) {
        hosting = FirstMouseHostingView(rootView: ReminderCardView(model: model, onOpenPanel: onOpenPanel))
        super.init(frame: NSRect(x: 0, y: 0, width: 326, height: 150))
        wantsLayer = true
        addSubview(hosting)
        configure(completeButton, title: "完成", primary: true, action: onComplete)
        configure(snoozeButton, title: "10 分钟后再提示", primary: false, action: onSnooze)
        configure(ackButton, title: "知道了", primary: false, action: onAcknowledge)
    }

    required init?(coder: NSCoder) { fatalError() }

    private var actions: [ObjectIdentifier: () -> Void] = [:]

    private func configure(_ b: NSButton, title: String, primary: Bool, action: @escaping () -> Void) {
        b.title = title
        b.isBordered = false
        b.wantsLayer = true
        b.layer?.cornerRadius = 8
        b.layer?.cornerCurve = .continuous
        b.layer?.borderWidth = 0.75
        let fg: NSColor = primary ? .white : .labelColor
        b.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: primary ? .semibold : .regular),
            .foregroundColor: fg,
        ])
        b.layer?.backgroundColor = (primary ? NSColor.controlAccentColor : NSColor.labelColor.withAlphaComponent(0.07)).cgColor
        b.layer?.borderColor = (primary ? NSColor.white.withAlphaComponent(0.28) : NSColor.labelColor.withAlphaComponent(0.10)).cgColor
        b.target = self
        b.action = #selector(buttonPressed(_:))
        actions[ObjectIdentifier(b)] = action
        addSubview(b)
    }

    @objc private func buttonPressed(_ sender: NSButton) {
        actions[ObjectIdentifier(sender)]?()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    var fitting: NSSize {
        hosting.layoutSubtreeIfNeeded()
        var s = hosting.fittingSize
        if s.width < 10 || s.height < 10 { s = NSSize(width: 326, height: 150) }
        s.width = 326
        return s
    }

    override func layout() {
        super.layout()
        hosting.frame = bounds
        // 按钮行：底部留出「点击空白处打开半刻」一行（约 13 + 12）
        let y: CGFloat = 13 + 12 + 7
        let h: CGFloat = 26
        var x: CGFloat = 13
        for b in [completeButton, snoozeButton, ackButton] {
            let w = ceil(b.attributedTitle.size().width) + 22
            b.frame = NSRect(x: x, y: y, width: w, height: h)
            x += w + 6
        }
    }
}

/// 不抢焦点的浮动面板；允许成为 key 以便控件接收点击，但不激活应用。
final class ReminderPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

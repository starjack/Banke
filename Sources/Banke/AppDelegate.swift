import AppKit
import SwiftUI
import Combine
import BankeCore

let showPanelNotification = Notification.Name("com.gadgetj.banke.showPanel")

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var store: TodoStore!
    private let clock = PanelClock()
    private let panelState = PanelState()
    private var timer: Timer?
    private var uiTimer: Timer?

    private var reminderPanel: ReminderPanel?
    private let reminderModel = ReminderModel()
    private var reminderIDs: [UUID] = []
    private var reminderIsTest = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 单实例：已在运行时，通知已有实例弹出主面板并退出。
        if let bid = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bid)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if !others.isEmpty {
                DistributedNotificationCenter.default().postNotificationName(
                    showPanelNotification, object: nil, userInfo: nil, deliverImmediately: true)
                NSApp.terminate(nil)
                return
            }
        }

        NSApp.setActivationPolicy(.accessory)
        store = TodoStore()
        setupStatusItem()
        setupPopover()
        observe()

        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkDue() }
        }
        timer?.tolerance = 0.5
        uiTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.clock.now = Date() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in self?.checkDue() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPopover()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // MARK: Status item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }
        let image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "半刻")
            ?? NSImage(systemSymbolName: "list.bullet", accessibilityDescription: "半刻")
        image?.isTemplate = true
        button.image = image
        button.imagePosition = .imageLeading
        button.target = self
        button.action = #selector(statusItemClicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.toolTip = "半刻 · 待办备忘"
        updateBadge()
    }


    /// 状态栏图标当前的屏幕位置；若被 Hidden Bar 等工具收进隐藏区（坐标在屏幕外），返回 nil。
    private func statusAnchorRect() -> NSRect? {
        guard let button = statusItem?.button, let win = button.window else { return nil }
        let rect = win.convertToScreen(button.convert(button.bounds, to: nil))
        let onScreen = NSScreen.screens.contains { $0.frame.intersects(rect) }
        return onScreen && rect.width > 1 ? rect : nil
    }

    private var fallbackAnchorWindow: NSWindow?

    /// 图标不可见时，用屏幕右上角菜单栏下方的一个 1pt 隐形窗口作为弹出锚点。
    private func fallbackAnchorView() -> NSView {
        let screen = NSScreen.screens.first ?? NSScreen.main!
        let f = screen.frame
        let menuBarHeight = max(screen.frame.maxY - screen.visibleFrame.maxY, 24)
        let rect = NSRect(x: f.maxX - 220, y: f.maxY - menuBarHeight - 1, width: 1, height: 1)
        let win: NSWindow
        if let existing = fallbackAnchorWindow {
            win = existing
        } else {
            win = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
            win.isOpaque = false
            win.backgroundColor = .clear
            win.hasShadow = false
            win.ignoresMouseEvents = true
            win.level = .statusBar
            win.collectionBehavior = [.canJoinAllSpaces, .stationary]
            fallbackAnchorWindow = win
        }
        win.setFrame(rect, display: false)
        win.orderFrontRegardless()
        return win.contentView!
    }

    private func updateBadge() {
        guard let button = statusItem.button else { return }
        let overdue = store.overdueCount
        let pending = store.pendingCount
        let count = overdue > 0 ? overdue : pending
        if count > 0 {
            button.title = " \(count)"
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: overdue > 0 ? .semibold : .regular)
        } else {
            button.title = ""
        }
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu()
            return
        }
        togglePopover()
    }

    private func showContextMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "打开半刻", action: #selector(menuOpen), keyEquivalent: "")
        menu.addItem(withTitle: "测试提醒", action: #selector(menuTest), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出半刻", action: #selector(menuQuit), keyEquivalent: "q")
        for item in menu.items { item.target = self }
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuOpen() { showPopover() }
    @objc private func menuTest() { showTestReminder() }
    @objc private func menuQuit() { NSApp.terminate(nil) }

    // MARK: Popover

    private func setupPopover() {
        // 拉线需要拖出弹窗边界，所以不用 .transient（拖到外部会被系统收起），改由外部点击监听收起。
        popover.behavior = .applicationDefined
        popover.animates = false
        popover.delegate = self
        let view = MainPanelView(
            store: store,
            clock: clock,
            state: panelState,
            onTestReminder: { [weak self] in self?.showTestReminder() },
            onQuit: { NSApp.terminate(nil) })
        let host = NSHostingController(rootView: view)
        host.view.frame = NSRect(x: 0, y: 0, width: 372, height: 480)
        popover.contentViewController = host
        popover.contentSize = NSSize(width: 372, height: 480)
        installOutsideClickMonitors()
    }

    private func togglePopover() {
        if popover.isShown { popover.performClose(nil) } else { showPopover() }
    }

    func showPopover() {
        guard let button = statusItem?.button else { return }
        hideReminder(acknowledge: false)
        clock.now = Date()
        if !popover.isShown {
            if statusAnchorRect() != nil {
                popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            } else {
                let anchor = fallbackAnchorView()
                popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
            }
        } else {
            fallbackAnchorWindow?.orderOut(nil)
        }
        popover.contentViewController?.view.window?.makeKey()
        NSApp.activate(ignoringOtherApps: true)
    }

    private var outsideMonitors: [Any] = []

    private func installOutsideClickMonitors() {
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            Task { @MainActor in self?.closePopoverIfShown() }
        }) { outsideMonitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.popover.isShown else { return }
                let popWindow = self.popover.contentViewController?.view.window
                if event.window !== popWindow && event.window !== self.statusItem?.button?.window {
                    self.closePopoverIfShown()
                }
            }
            return event
        }) { outsideMonitors.append(l) }
    }

    private func closePopoverIfShown() {
        if popover.isShown { popover.performClose(nil) }
    }

    func popoverDidClose(_ notification: Notification) {
        fallbackAnchorWindow?.orderOut(nil)
    }

    // MARK: Observers

    private func observe() {
        store.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async { self?.storeDidChange() }
            }
            .store(in: &cancellables)

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.clock.now = Date()
                self?.checkDue()
            }
        }
        DistributedNotificationCenter.default().addObserver(
            forName: showPanelNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.showPopover() }
        }
    }

    private var cancellables: Set<AnyCancellable> = []

    private func storeDidChange() {
        updateBadge()
        refreshReminderContents()
    }

    // MARK: Reminders

    private func checkDue() {
        clock.now = Date()
        updateBadge()
        let due = store.dueForReminder
        guard !due.isEmpty else { return }
        if reminderIsTest && reminderPanel?.isVisible == true {
            hideReminder(acknowledge: false)
        }
        if popover.isShown {
            // 主面板已打开时不另弹卡片，直接在列表里以「已到点」显示。
            return
        }
        var ids = reminderPanel?.isVisible == true ? reminderIDs : []
        for d in due where !ids.contains(d.id) { ids.append(d.id) }
        store.markPresented(due.map(\.id))
        presentReminder(ids: ids, test: false)
    }

    private func entries(for ids: [UUID]) -> [ReminderEntry] {
        ids.compactMap { id in
            guard let item = store.item(id), !item.isDone else { return nil }
            return ReminderEntry(id: id, title: item.title, frequencyLabel: item.frequency.label)
        }
    }

    private func refreshReminderContents() {
        guard let panel = reminderPanel, panel.isVisible, !reminderIsTest else { return }
        let list = entries(for: reminderIDs)
        if list.isEmpty {
            hideReminder(acknowledge: false)
            return
        }
        reminderModel.entries = list
        layoutReminder()
    }

    private func presentReminder(ids: [UUID], test: Bool) {
        reminderIsTest = test
        reminderIDs = ids
        reminderModel.isTest = test
        if test {
            let sample = store.pending.prefix(3).map {
                ReminderEntry(id: $0.id, title: $0.title, frequencyLabel: $0.frequency.label)
            }
            reminderModel.entries = sample.isEmpty
                ? [ReminderEntry(id: UUID(), title: "这是一条测试提醒", frequencyLabel: "30 分钟")]
                : Array(sample)
        } else {
            reminderModel.entries = entries(for: ids)
        }

        let panel: ReminderPanel
        if let existing = reminderPanel {
            panel = existing
        } else {
            panel = ReminderPanel(
                contentRect: NSRect(x: 0, y: 0, width: 320, height: 140),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false)
            panel.isFloatingPanel = true
            panel.level = .statusBar
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.hidesOnDeactivate = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.isReleasedWhenClosed = false
            panel.becomesKeyOnlyIfNeeded = true
            let container = ReminderCardContainer(
                model: reminderModel,
                onComplete: { [weak self] in self?.reminderComplete() },
                onSnooze: { [weak self] in self?.reminderSnooze() },
                onAcknowledge: { [weak self] in self?.reminderAcknowledge() },
                onOpenPanel: { [weak self] in self?.reminderOpenPanel() })
            panel.contentView = container
            reminderPanel = panel
        }
        layoutReminder()
        panel.orderFrontRegardless()

        if !test && Prefs.soundEnabled {
            NSSound(named: "Tink")?.play()
        }
    }

    private func layoutReminder() {
        guard let panel = reminderPanel, let container = panel.contentView as? ReminderCardContainer else { return }
        var size = container.fitting
        size.width = 326

        let anchor = statusAnchorRect()
        let screen = (anchor != nil ? statusItem?.button?.window?.screen : nil) ?? NSScreen.screens.first ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var x: CGFloat
        var y: CGFloat
        if let a = anchor {
            x = a.midX - size.width / 2
            y = a.minY - size.height - 6
        } else {
            x = visible.maxX - size.width - 200
            y = visible.maxY - size.height - 6
        }
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
    }

    private func hideReminder(acknowledge: Bool) {
        guard let panel = reminderPanel, panel.isVisible else { return }
        if acknowledge && !reminderIsTest {
            store.acknowledge(reminderIDs)
        }
        panel.orderOut(nil)
        reminderIDs = []
        reminderIsTest = false
    }

    private func reminderComplete() {
        if !reminderIsTest {
            store.completeAll(reminderIDs)
            CompletionFeedback.play()
        }
        hideReminder(acknowledge: false)
    }

    private func reminderSnooze() {
        if !reminderIsTest { store.snooze(reminderIDs) }
        hideReminder(acknowledge: false)
    }

    private func reminderAcknowledge() {
        hideReminder(acknowledge: true)
    }

    private func reminderOpenPanel() {
        hideReminder(acknowledge: true)
        showPopover()
    }

    func showTestReminder() {
        if popover.isShown { popover.performClose(nil) }
        presentReminder(ids: [], test: true)
    }
}

@MainActor private var retainedDelegate: AppDelegate?

@main
enum BankeMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        // NSApplication.delegate 是弱引用，必须自行持有，否则启动回调前就被释放。
        let delegate = AppDelegate()
        retainedDelegate = delegate
        app.delegate = delegate
        app.run()
    }
}

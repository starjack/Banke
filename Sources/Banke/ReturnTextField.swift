import AppKit
import SwiftUI

/// 原生 NSTextField：回车稳定触发添加（兼容中文输入法组字期间的回车只确认候选词）。
final class CommitTextField: NSTextField {
    var onReturn: (() -> Void)?
    private var returnMonitor: Any?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let m = returnMonitor { NSEvent.removeMonitor(m); returnMonitor = nil }
        guard window != nil else { return }
        // 兜底：无论按键先经过输入法还是字段编辑器，只要本输入框正在编辑且没有组字，回车就提交。
        returnMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.keyCode == 36 || event.keyCode == 76 else { return event }
            guard let editor = self.currentEditor() as? NSTextView,
                  self.window?.firstResponder === editor else { return event }
            if editor.hasMarkedText() { return event }
            self.onReturn?()
            return nil
        }
    }

    deinit {
        if let m = returnMonitor { NSEvent.removeMonitor(m) }
    }

    override func keyDown(with event: NSEvent) {
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        if isReturn, let editor = currentEditor() as? NSTextView, !editor.hasMarkedText() {
            onReturn?()
            return
        }
        super.keyDown(with: event)
    }
}

final class CommitFieldCoordinator: NSObject, NSTextFieldDelegate {
    var lastFocus = -1
    var parent: ReturnTextField

    init(_ parent: ReturnTextField) { self.parent = parent }

    func controlTextDidChange(_ obj: Notification) {
        guard let tf = obj.object as? NSTextField else { return }
        parent.text = tf.stringValue
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            if textView.hasMarkedText() { return false }
            parent.onReturn()
            return true
        }
        return false
    }
}

struct ReturnTextField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var focusTrigger: Int
    var onReturn: () -> Void

    func makeCoordinator() -> CommitFieldCoordinator { CommitFieldCoordinator(self) }

    func makeNSView(context: Context) -> CommitTextField {
        let tf = CommitTextField()
        tf.isBordered = false
        tf.isBezeled = false
        tf.drawsBackground = false
        tf.focusRingType = .none
        tf.font = .systemFont(ofSize: 13)
        tf.placeholderString = placeholder
        tf.delegate = context.coordinator
        tf.lineBreakMode = .byTruncatingTail
        tf.cell?.usesSingleLineMode = true
        tf.cell?.isScrollable = true
        tf.onReturn = { [weak coordinator = context.coordinator] in coordinator?.parent.onReturn() }
        DispatchQueue.main.async { tf.window?.makeFirstResponder(tf) }
        return tf
    }

    func updateNSView(_ tf: CommitTextField, context: Context) {
        context.coordinator.parent = self
        if tf.stringValue != text { tf.stringValue = text }
        tf.placeholderString = placeholder
        tf.onReturn = { [weak coordinator = context.coordinator] in coordinator?.parent.onReturn() }
        if context.coordinator.lastFocus != focusTrigger {
            context.coordinator.lastFocus = focusTrigger
            DispatchQueue.main.async { tf.window?.makeFirstResponder(tf) }
        }
    }
}



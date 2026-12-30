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

enum FieldFocus {
    /// 只在尚未编辑时聚焦，并把插入点放到末尾。已经在编辑时再次 makeFirstResponder 会全选文字。
    static func focusAtEndIfNeeded(_ tf: NSTextField) {
        guard let window = tf.window else { return }
        if tf.currentEditor() != nil { return }
        if let editor = window.firstResponder as? NSTextView, editor.delegate === tf { return }
        window.makeFirstResponder(tf)
        placeCaretAtEnd(tf)
    }

    static func placeCaretAtEnd(_ tf: NSTextField) {
        guard let editor = tf.currentEditor() as? NSTextView else { return }
        let end = (editor.string as NSString).length
        editor.setSelectedRange(NSRange(location: end, length: 0))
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
        DispatchQueue.main.async { FieldFocus.focusAtEndIfNeeded(tf) }
        return tf
    }

    func updateNSView(_ tf: CommitTextField, context: Context) {
        context.coordinator.parent = self
        let editor = tf.currentEditor() as? NSTextView
        let editing = editor != nil
        let marked = editor?.hasMarkedText() ?? false
        // 正在输入或输入法组字时，不要把绑定值写回控件，否则会全选并打断组字。
        // 添加成功后外部会把 text 清空；这时即使仍在编辑，也允许清空，但组字中不清。
        if !marked, tf.stringValue != text, !editing || text.isEmpty {
            tf.stringValue = text
            if editing { FieldFocus.placeCaretAtEnd(tf) }
        }
        tf.placeholderString = placeholder
        tf.onReturn = { [weak coordinator = context.coordinator] in coordinator?.parent.onReturn() }
        if context.coordinator.lastFocus != focusTrigger {
            context.coordinator.lastFocus = focusTrigger
            DispatchQueue.main.async {
                // 面板打开或提交后需要焦点。若用户已经在输入，绝不再次 makeFirstResponder。
                if tf.currentEditor() == nil {
                    FieldFocus.focusAtEndIfNeeded(tf)
                } else if text.isEmpty {
                    FieldFocus.placeCaretAtEnd(tf)
                }
            }
        }
    }
}

/// 行内改标题。只在创建时聚焦一次，刷新时不重写正在编辑的文字，也不再次全选。
final class InlineEditTextField: NSTextField {
    var onSubmit: (() -> Void)?
    var onCancel: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onCancel?()
            return
        }
        super.keyDown(with: event)
    }
}

final class InlineEditCoordinator: NSObject, NSTextFieldDelegate {
    var parent: InlineEditField
    init(_ parent: InlineEditField) { self.parent = parent }

    func controlTextDidChange(_ obj: Notification) {
        guard let tf = obj.object as? NSTextField else { return }
        parent.text = tf.stringValue
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            if textView.hasMarkedText() { return false }
            parent.onSubmit()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            parent.onCancel()
            return true
        }
        return false
    }
}

struct InlineEditField: NSViewRepresentable {
    @Binding var text: String
    var onSubmit: () -> Void
    var onCancel: () -> Void

    func makeCoordinator() -> InlineEditCoordinator { InlineEditCoordinator(self) }

    func makeNSView(context: Context) -> InlineEditTextField {
        let tf = InlineEditTextField()
        tf.isBordered = false
        tf.isBezeled = false
        tf.drawsBackground = false
        tf.focusRingType = .none
        tf.font = .systemFont(ofSize: 13)
        tf.delegate = context.coordinator
        tf.lineBreakMode = .byTruncatingTail
        tf.cell?.usesSingleLineMode = true
        tf.cell?.isScrollable = true
        tf.stringValue = text
        tf.onSubmit = { [weak coordinator = context.coordinator] in coordinator?.parent.onSubmit() }
        tf.onCancel = { [weak coordinator = context.coordinator] in coordinator?.parent.onCancel() }
        DispatchQueue.main.async {
            FieldFocus.focusAtEndIfNeeded(tf)
            FieldFocus.placeCaretAtEnd(tf)
        }
        return tf
    }

    func updateNSView(_ tf: InlineEditTextField, context: Context) {
        context.coordinator.parent = self
        tf.onSubmit = { [weak coordinator = context.coordinator] in coordinator?.parent.onSubmit() }
        tf.onCancel = { [weak coordinator = context.coordinator] in coordinator?.parent.onCancel() }
        let editor = tf.currentEditor() as? NSTextView
        let marked = editor?.hasMarkedText() ?? false
        if !marked, tf.currentEditor() == nil, tf.stringValue != text {
            tf.stringValue = text
        }
    }
}

import Foundation
import Combine
import BankeCore

@MainActor
final class PanelClock: ObservableObject {
    /// 倒计时专用时钟。输入框所在的父视图不要观察它，避免定时刷新碰到正在编辑的文字。
    @Published var now: Date = Date()
}

@MainActor
final class TodoStore: ObservableObject {
    @Published private(set) var items: [TodoItem] = []
    @Published var lastError: String?

    let fileURL: URL

    init(fileURL: URL = TodoStorage.defaultURL) {
        self.fileURL = fileURL
        do {
            var loaded = try TodoStorage.load(from: fileURL)
            TodoLogic.resetPresented(&loaded)
            items = loaded
        } catch {
            // 文件损坏时先备份，避免被空数据覆盖。
            let backup = fileURL.deletingPathExtension().appendingPathExtension("corrupt-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.copyItem(at: fileURL, to: backup)
            lastError = "读取待办失败，原文件已备份：\(error.localizedDescription)"
            items = []
        }
    }

    private func persist() {
        do {
            try TodoStorage.save(items, to: fileURL)
            lastError = nil
        } catch {
            lastError = "保存失败：\(error.localizedDescription)"
        }
    }

    private func mutate(_ body: (inout [TodoItem]) -> Void) {
        var copy = items
        body(&copy)
        items = copy
        persist()
    }

    @discardableResult
    func add(_ title: String, frequency: ReminderFrequency = .defaultFrequency) -> TodoItem? {
        var created: TodoItem?
        mutate { created = TodoLogic.add(&$0, title: title, frequency: frequency) }
        return created
    }

    func setFrequency(_ id: UUID, _ f: ReminderFrequency) { mutate { TodoLogic.setFrequency(&$0, id: id, frequency: f) } }
    func toggleDone(_ id: UUID) { mutate { TodoLogic.toggleDone(&$0, id: id) } }
    func setDone(_ id: UUID, _ done: Bool) { mutate { TodoLogic.setDone(&$0, id: id, done: done) } }
    func rename(_ id: UUID, _ title: String) { mutate { TodoLogic.rename(&$0, id: id, title: title) } }
    func togglePin(_ id: UUID) { mutate { TodoLogic.togglePin(&$0, id: id) } }
    func delete(_ id: UUID) { mutate { TodoLogic.delete(&$0, id: id) } }
    func clearCompleted() { mutate { TodoLogic.clearCompleted(&$0) } }
    func snooze(_ ids: [UUID]) { mutate { TodoLogic.snooze(&$0, ids: ids) } }
    func acknowledge(_ ids: [UUID]) { mutate { TodoLogic.acknowledge(&$0, ids: ids) } }
    func markPresented(_ ids: [UUID]) { mutate { TodoLogic.markPresented(&$0, ids: ids) } }

    func completeAll(_ ids: [UUID]) {
        mutate { list in for id in ids { TodoLogic.setDone(&list, id: id, done: true) } }
    }

    var pending: [TodoItem] { TodoLogic.pendingSorted(items) }
    var completed: [TodoItem] { TodoLogic.completedSorted(items) }
    var dueForReminder: [TodoItem] { TodoLogic.dueForReminder(items, now: Date()) }
    var overdueCount: Int { TodoLogic.overdue(items, now: Date()).count }
    var pendingCount: Int { items.filter { !$0.isDone }.count }

    func item(_ id: UUID) -> TodoItem? { items.first { $0.id == id } }
}

enum Prefs {
    static let soundKey = "Banke.soundEnabled"

    static var soundEnabled: Bool {
        get { UserDefaults.standard.object(forKey: soundKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: soundKey) }
    }
}

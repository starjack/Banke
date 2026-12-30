import XCTest
@testable import BankeCore

final class BankeCoreTests: XCTestCase {
    let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func minutes(_ m: Double) -> TimeInterval { m * 60 }

    func testNewTodoDefaultsToThirtyMinutes() throws {
        var items: [TodoItem] = []
        let item = try XCTUnwrap(TodoLogic.add(&items, title: "  写周报 ", now: t0))
        XCTAssertEqual(item.title, "写周报")
        XCTAssertEqual(item.frequency, .thirtyMinutes)
        XCTAssertEqual(item.frequency.minutes, 30)
        let next = try XCTUnwrap(item.nextReminderAt)
        XCTAssertEqual(next.timeIntervalSince(t0), minutes(30), accuracy: 0.001)
        XCTAssertFalse(item.isDone)
        XCTAssertNil(TodoLogic.add(&items, title: "   ", now: t0))
        XCTAssertEqual(items.count, 1)
    }

    func testFrequencyChangesRecomputeNextReminder() throws {
        var items: [TodoItem] = []
        let item = try XCTUnwrap(TodoLogic.add(&items, title: "A", now: t0))
        let t1 = t0.addingTimeInterval(minutes(3))
        let cases: [(ReminderFrequency, Double)] = [
            (.fiveMinutes, 5), (.tenMinutes, 10), (.thirtyMinutes, 30),
            (.oneHour, 60), (.oneDay, 1440), (.twoDays, 2880),
        ]
        for (freq, m) in cases {
            TodoLogic.setFrequency(&items, id: item.id, frequency: freq, now: t1)
            XCTAssertEqual(items[0].frequency, freq)
            let next = try XCTUnwrap(items[0].nextReminderAt, "\(freq.label) 应有下次提醒")
            XCTAssertEqual(next.timeIntervalSince(t1), minutes(m), accuracy: 0.001, freq.label)
        }
        // 自定义分钟
        TodoLogic.setFrequency(&items, id: item.id, frequency: ReminderFrequency(minutes: 45), now: t1)
        XCTAssertEqual(items[0].nextReminderAt!.timeIntervalSince(t1), minutes(45), accuracy: 0.001)
        XCTAssertEqual(items[0].frequency.label, "45 分钟")
        // 关闭提醒
        TodoLogic.setFrequency(&items, id: item.id, frequency: .off, now: t1)
        XCTAssertNil(items[0].nextReminderAt)
        XCTAssertTrue(TodoLogic.dueForReminder(items, now: t1.addingTimeInterval(minutes(100000))).isEmpty)
    }

    func testDueDetectionAndCompletedNeverReminds() throws {
        var items: [TodoItem] = []
        let item = try XCTUnwrap(TodoLogic.add(&items, title: "B", now: t0))
        XCTAssertTrue(TodoLogic.dueForReminder(items, now: t0.addingTimeInterval(minutes(29))).isEmpty)
        XCTAssertEqual(TodoLogic.dueForReminder(items, now: t0.addingTimeInterval(minutes(30))).map(\.id), [item.id])

        TodoLogic.markPresented(&items, ids: [item.id])
        XCTAssertTrue(TodoLogic.dueForReminder(items, now: t0.addingTimeInterval(minutes(31))).isEmpty)
        XCTAssertEqual(TodoLogic.overdue(items, now: t0.addingTimeInterval(minutes(31))).count, 1)

        TodoLogic.setDone(&items, id: item.id, done: true, now: t0.addingTimeInterval(minutes(31)))
        XCTAssertTrue(items[0].isDone)
        XCTAssertNil(items[0].nextReminderAt)
        XCTAssertTrue(TodoLogic.dueForReminder(items, now: t0.addingTimeInterval(minutes(10000))).isEmpty)
        XCTAssertTrue(TodoLogic.overdue(items, now: t0.addingTimeInterval(minutes(10000))).isEmpty)

        // 恢复未完成：从恢复时刻重新按频率计时
        let t2 = t0.addingTimeInterval(minutes(40))
        TodoLogic.setDone(&items, id: item.id, done: false, now: t2)
        XCTAssertEqual(items[0].nextReminderAt!.timeIntervalSince(t2), minutes(30), accuracy: 0.001)
    }

    func testSnoozeTenMinutesAndAcknowledge() throws {
        var items: [TodoItem] = []
        let item = try XCTUnwrap(TodoLogic.add(&items, title: "C", now: t0))
        TodoLogic.setFrequency(&items, id: item.id, frequency: .twoDays, now: t0)
        let due = t0.addingTimeInterval(minutes(2880))
        TodoLogic.markPresented(&items, ids: [item.id])

        TodoLogic.snooze(&items, ids: [item.id], now: due)
        XCTAssertEqual(items[0].nextReminderAt!.timeIntervalSince(due), minutes(10), accuracy: 0.001)
        XCTAssertEqual(items[0].frequency, .twoDays, "延后不改变任务频率")
        XCTAssertFalse(items[0].reminderPresented)
        XCTAssertTrue(TodoLogic.dueForReminder(items, now: due.addingTimeInterval(minutes(9))).isEmpty)
        XCTAssertEqual(TodoLogic.dueForReminder(items, now: due.addingTimeInterval(minutes(10))).count, 1)

        let later = due.addingTimeInterval(minutes(10))
        TodoLogic.acknowledge(&items, ids: [item.id], now: later)
        XCTAssertEqual(items[0].nextReminderAt!.timeIntervalSince(later), minutes(2880), accuracy: 0.001)
    }

    func testPersistenceRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("banke-test-\(UUID().uuidString)")
        let url = dir.appendingPathComponent("todos.json")
        defer { try? FileManager.default.removeItem(at: dir) }

        var items: [TodoItem] = []
        let a = try XCTUnwrap(TodoLogic.add(&items, title: "买菜", now: t0))
        let b = try XCTUnwrap(TodoLogic.add(&items, title: "交稿 \"引号\" 与换行", now: t0.addingTimeInterval(5)))
        TodoLogic.setFrequency(&items, id: b.id, frequency: ReminderFrequency(minutes: 90), now: t0)
        TodoLogic.togglePin(&items, id: a.id, now: t0)
        TodoLogic.setDone(&items, id: a.id, done: true, now: t0.addingTimeInterval(60))
        let c = try XCTUnwrap(TodoLogic.add(&items, title: "关闭提醒项", now: t0))
        TodoLogic.setFrequency(&items, id: c.id, frequency: .off, now: t0)

        try TodoStorage.save(items, to: url)
        let loaded = try TodoStorage.load(from: url)
        XCTAssertEqual(loaded, items)

        // 覆盖写入（文件已存在时替换）
        TodoLogic.delete(&items, id: c.id)
        try TodoStorage.save(items, to: url)
        XCTAssertEqual(try TodoStorage.load(from: url), items)

        // 不残留临时文件
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0 != "todos.json" }
        XCTAssertTrue(leftovers.isEmpty, "\(leftovers)")

        // 不存在的文件返回空
        XCTAssertEqual(try TodoStorage.load(from: dir.appendingPathComponent("missing.json")), [])
    }

    func testSortingAndCaptions() throws {
        var items: [TodoItem] = []
        let a = try XCTUnwrap(TodoLogic.add(&items, title: "旧", now: t0))
        let b = try XCTUnwrap(TodoLogic.add(&items, title: "新", now: t0.addingTimeInterval(10)))
        XCTAssertEqual(TodoLogic.pendingSorted(items).map(\.id), [b.id, a.id])
        TodoLogic.togglePin(&items, id: a.id)
        XCTAssertEqual(TodoLogic.pendingSorted(items).map(\.id), [a.id, b.id])

        XCTAssertEqual(items.first { $0.id == b.id }!.reminderCaption(now: t0.addingTimeInterval(10 + minutes(2))), "28 分钟后提醒")
        XCTAssertEqual(items.first { $0.id == b.id }!.reminderCaption(now: t0.addingTimeInterval(10 + minutes(31))), "已到点")
        TodoLogic.setFrequency(&items, id: b.id, frequency: .twoDays, now: t0)
        XCTAssertEqual(items.first { $0.id == b.id }!.reminderCaption(now: t0.addingTimeInterval(minutes(60))), "1 天 23 小时后提醒")
        TodoLogic.clearCompleted(&items)
        XCTAssertEqual(items.count, 2)
    }
}

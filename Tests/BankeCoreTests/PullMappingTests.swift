import XCTest
@testable import BankeCore

final class PullMappingTests: XCTestCase {
    func rule(_ d: Double) -> ReminderFrequency { PullMapping.rule(forDistance: d) }

    func testClickZoneIsDefaultThirtyMinutes() {
        XCTAssertEqual(PullMapping.result(forDistance: 0), .click)
        XCTAssertEqual(PullMapping.result(forDistance: 9.9), .click)
        XCTAssertEqual(rule(0), .thirtyMinutes)
        XCTAssertEqual(rule(9.9), .thirtyMinutes)
    }

    func testMinuteRangeBoundaries() {
        XCTAssertEqual(PullMapping.result(forDistance: 10), .rule(.interval(1)))
        XCTAssertEqual(rule(10), .interval(1))
        // 1 + round((105-10)/190*59) = 1 + round(29.5) = 31
        XCTAssertEqual(rule(105), .interval(31))
        XCTAssertEqual(rule(200), .interval(60))
        // 单调不减，且始终在 1...60
        var last = 0
        var d = 10.0
        while d <= 200 {
            let m = rule(d).minutes ?? -1
            XCTAssertTrue((1...60).contains(m), "d=\(d) m=\(m)")
            XCTAssertGreaterThanOrEqual(m, last)
            last = m
            d += 0.5
        }
        // 每 1 分钟步进都可达
        let reached = Set(stride(from: 10.0, through: 200.0, by: 0.25).compactMap { rule($0).minutes })
        XCTAssertEqual(reached.count, 60)
    }

    func testLongStepsEveryBoundary() {
        let steps = ReminderFrequency.longSteps
        XCTAssertEqual(steps.count, 10)
        XCTAssertEqual(rule(201), steps[0])
        let boundaries: [(Double, Int)] = [
            (230, 0), (230.5, 1),
            (260, 1), (260.5, 2),
            (290, 2), (290.5, 3),
            (320, 3), (320.5, 4),
            (350, 4), (350.5, 5),
            (380, 5), (380.5, 6),
            (410, 6), (410.5, 7),
            (440, 7), (440.5, 8),
            (470, 8), (470.5, 9),
            (500, 9), (600, 9),
        ]
        for (d, i) in boundaries {
            XCTAssertEqual(rule(d), steps[i], "d=\(d)")
        }
        XCTAssertEqual(rule(201), .interval(120))
        XCTAssertEqual(rule(230), .interval(120))
        XCTAssertEqual(rule(260), .interval(180))
        XCTAssertEqual(rule(290), .interval(360))
        XCTAssertEqual(rule(320), .interval(720))
        XCTAssertEqual(rule(350), .dayTime(days: 1, hour: 9))
        XCTAssertEqual(rule(380), .dayTime(days: 1, hour: 10))
        XCTAssertEqual(rule(410), .dayTime(days: 1, hour: nil))
        XCTAssertEqual(rule(440), .dayTime(days: 2, hour: 9))
        XCTAssertEqual(rule(470), .dayTime(days: 2, hour: 10))
        XCTAssertEqual(rule(500), .dayTime(days: 2, hour: nil))
        XCTAssertEqual(rule(600), .dayTime(days: 2, hour: nil))
    }

    func testLabels() {
        XCTAssertEqual(ReminderFrequency.interval(25).label, "25 分钟")
        XCTAssertEqual(ReminderFrequency.interval(120).label, "2 小时")
        XCTAssertEqual(ReminderFrequency.dayTime(days: 1, hour: 9).label, "1天后早9点")
        XCTAssertEqual(ReminderFrequency.dayTime(days: 1, hour: 10).label, "1天后早10点")
        XCTAssertEqual(ReminderFrequency.dayTime(days: 1, hour: nil).label, "1天后此时")
        XCTAssertEqual(ReminderFrequency.dayTime(days: 2, hour: 9).label, "2天后早9点")
        XCTAssertEqual(ReminderFrequency.dayTime(days: 2, hour: 10).label, "2天后早10点")
        XCTAssertEqual(ReminderFrequency.dayTime(days: 2, hour: nil).label, "2天后此时")
    }

    func shanghaiCalendar() -> Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return c
    }

    func date(_ c: Calendar, _ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int) -> Date {
        c.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    func testDayTimeNextDates() {
        let c = shanghaiCalendar()
        let now = date(c, 2026, 12, 30, 17, 21)
        XCTAssertEqual(ReminderFrequency.dayTime(days: 1, hour: 9).nextDate(from: now, calendar: c), date(c, 2026, 12, 31, 9, 0))
        XCTAssertEqual(ReminderFrequency.dayTime(days: 1, hour: 10).nextDate(from: now, calendar: c), date(c, 2026, 12, 31, 10, 0))
        XCTAssertEqual(ReminderFrequency.dayTime(days: 1, hour: nil).nextDate(from: now, calendar: c), date(c, 2026, 12, 31, 17, 21))
        XCTAssertEqual(ReminderFrequency.dayTime(days: 2, hour: 9).nextDate(from: now, calendar: c), date(c, 2027, 1, 1, 9, 0))
        XCTAssertEqual(ReminderFrequency.dayTime(days: 2, hour: 10).nextDate(from: now, calendar: c), date(c, 2027, 1, 1, 10, 0))
        XCTAssertEqual(ReminderFrequency.dayTime(days: 2, hour: nil).nextDate(from: now, calendar: c), date(c, 2027, 1, 1, 17, 21))
        XCTAssertEqual(ReminderFrequency.interval(25).nextDate(from: now, calendar: c), now.addingTimeInterval(25 * 60))

        XCTAssertEqual(ReminderTimeFormat.triggerText(for: date(c, 2026, 12, 31, 9, 0), now: now, calendar: c), "明日 09:00")
        XCTAssertEqual(ReminderTimeFormat.triggerText(for: date(c, 2027, 1, 1, 10, 0), now: now, calendar: c), "后天 10:00")
        XCTAssertEqual(ReminderTimeFormat.triggerText(for: date(c, 2026, 12, 30, 17, 46), now: now, calendar: c), "17:46")
    }

    func testAddWithPulledFrequencyAndLegacyDecoding() throws {
        var items: [TodoItem] = []
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let f = PullMapping.rule(forDistance: 440)
        let item = try XCTUnwrap(TodoLogic.add(&items, title: "拉线", now: now, frequency: f))
        XCTAssertEqual(item.frequency, .dayTime(days: 2, hour: 9))
        XCTAssertEqual(item.nextReminderAt, f.nextDate(from: now))

        // 旧版数据兼容
        let legacy = """
        {"version":1,"items":[{"id":"3CF95776-F8FA-4AF4-907E-11D48CFE31F7","title":"旧","isDone":false,"isPinned":false,"createdAt":1,"updatedAt":1,"frequency":{"minutes":30},"nextReminderAt":1801,"reminderPresented":false},
        {"id":"3CF95776-F8FA-4AF4-907E-11D48CFE31F8","title":"关","isDone":false,"isPinned":false,"createdAt":1,"updatedAt":1,"frequency":{},"reminderPresented":false}]}
        """.data(using: .utf8)!
        let decoded = try TodoStorage.decoder().decode(TodoArchive.self, from: legacy)
        XCTAssertEqual(decoded.items[0].frequency, .thirtyMinutes)
        XCTAssertEqual(decoded.items[1].frequency, .off)

        // 新规则持久化往返
        var roundTrip = decoded.items + items
        TodoLogic.setFrequency(&roundTrip, id: decoded.items[0].id, frequency: .dayTime(days: 1, hour: 10), now: now)
        let data = try TodoStorage.encoder().encode(TodoArchive(items: roundTrip))
        XCTAssertEqual(try TodoStorage.decoder().decode(TodoArchive.self, from: data).items, roundTrip)
    }
}

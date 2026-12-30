import Foundation

/// 提醒规则：固定间隔 / 指定天数后的整点 / 指定天数后的此时 / 关闭。
/// 兼容旧版 JSON：旧数据只有 {"minutes": N} 或 {}（关闭）。
public struct ReminderFrequency: Codable, Equatable, Hashable {
    public enum Mode: String, Codable {
        case interval
        case dayTime
        case off
    }

    public var mode: Mode
    public var minutes: Int?
    public var days: Int?
    public var hour: Int?
    public var minute: Int?

    public init(minutes: Int?) {
        if let m = minutes, m > 0 {
            self.mode = .interval
            self.minutes = m
        } else {
            self.mode = .off
            self.minutes = nil
        }
    }

    public static func interval(_ minutes: Int) -> ReminderFrequency { ReminderFrequency(minutes: minutes) }

    public static func dayTime(days: Int, hour: Int?, minute: Int = 0) -> ReminderFrequency {
        var f = ReminderFrequency(minutes: nil)
        f.mode = .dayTime
        f.days = max(days, 0)
        f.hour = hour
        f.minute = hour == nil ? nil : minute
        return f
    }

    private enum CodingKeys: String, CodingKey { case mode, minutes, days, hour, minute }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let minutes = try c.decodeIfPresent(Int.self, forKey: .minutes)
        if let mode = try c.decodeIfPresent(Mode.self, forKey: .mode) {
            self.mode = mode
            self.minutes = mode == .interval ? minutes : nil
            self.days = try c.decodeIfPresent(Int.self, forKey: .days)
            self.hour = try c.decodeIfPresent(Int.self, forKey: .hour)
            self.minute = try c.decodeIfPresent(Int.self, forKey: .minute)
            if mode == .interval && (minutes ?? 0) <= 0 { self.mode = .off }
        } else if let m = minutes, m > 0 {
            self.mode = .interval
            self.minutes = m
        } else {
            self.mode = .off
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch mode {
        case .interval:
            try c.encodeIfPresent(minutes, forKey: .minutes)
        case .off:
            break
        case .dayTime:
            try c.encode(mode, forKey: .mode)
            try c.encodeIfPresent(days, forKey: .days)
            try c.encodeIfPresent(hour, forKey: .hour)
            try c.encodeIfPresent(minute, forKey: .minute)
        }
    }

    public static let fiveMinutes = ReminderFrequency(minutes: 5)
    public static let tenMinutes = ReminderFrequency(minutes: 10)
    public static let thirtyMinutes = ReminderFrequency(minutes: 30)
    public static let oneHour = ReminderFrequency(minutes: 60)
    public static let oneDay = ReminderFrequency(minutes: 60 * 24)
    public static let twoDays = ReminderFrequency(minutes: 60 * 48)
    public static let off = ReminderFrequency(minutes: nil)

    /// 拉线后段的 10 个档位。
    public static let longSteps: [ReminderFrequency] = [
        .interval(120),
        .interval(180),
        .interval(360),
        .interval(720),
        .dayTime(days: 1, hour: 9),
        .dayTime(days: 1, hour: 10),
        .dayTime(days: 1, hour: nil),
        .dayTime(days: 2, hour: 9),
        .dayTime(days: 2, hour: 10),
        .dayTime(days: 2, hour: nil),
    ]

    /// 新建待办的默认频率：30 分钟。
    public static let defaultFrequency = ReminderFrequency.thirtyMinutes

    public static let presets: [ReminderFrequency] = [
        .fiveMinutes, .tenMinutes, .thirtyMinutes, .oneHour,
    ] + longSteps + [.oneDay, .twoDays, .off]

    public var isOff: Bool { mode == .off }

    public var interval: TimeInterval? {
        guard mode == .interval, let m = minutes else { return nil }
        return TimeInterval(m) * 60
    }

    /// 计算从 now 起的下一次提醒时间。
    public func nextDate(from now: Date, calendar: Calendar = .current) -> Date? {
        switch mode {
        case .off:
            return nil
        case .interval:
            guard let m = minutes, m > 0 else { return nil }
            return now.addingTimeInterval(TimeInterval(m) * 60)
        case .dayTime:
            let d = days ?? 1
            if let h = hour {
                let base = calendar.startOfDay(for: now)
                guard let day = calendar.date(byAdding: .day, value: d, to: base) else { return nil }
                return calendar.date(bySettingHour: h, minute: minute ?? 0, second: 0, of: day)
            }
            return calendar.date(byAdding: .day, value: d, to: now) ?? now.addingTimeInterval(TimeInterval(d) * 86400)
        }
    }

    public var label: String {
        switch mode {
        case .off:
            return "关闭提醒"
        case .interval:
            let m = minutes ?? 0
            if m % 1440 == 0 { return "\(m / 1440) 天" }
            if m % 60 == 0 { return "\(m / 60) 小时" }
            return "\(m) 分钟"
        case .dayTime:
            let d = days ?? 1
            let prefix = d == 1 ? "1天后" : (d == 2 ? "2天后" : "\(d)天后")
            if let h = hour {
                if (minute ?? 0) == 0 {
                    return h < 12 ? "\(prefix)早\(h)点" : "\(prefix)\(h)点"
                }
                return String(format: "%@%d:%02d", prefix, h, minute ?? 0)
            }
            return "\(prefix)此时"
        }
    }

    public var shortLabel: String {
        switch mode {
        case .off: return "不提醒"
        case .interval:
            let m = minutes ?? 0
            if m % 1440 == 0 { return "\(m / 1440)天" }
            if m % 60 == 0 { return "\(m / 60)小时" }
            return "\(m)分"
        case .dayTime:
            return label
        }
    }
}

/// 「添加」按钮拉线：像素距离 → 提醒规则。
public enum PullMapping {
    public static let clickThreshold: Double = 10
    public static let minuteRangeEnd: Double = 200
    public static let maxDistance: Double = 500
    public static let stepWidth: Double = 30

    public enum Result: Equatable {
        case click
        case rule(ReminderFrequency)
    }

    public static func result(forDistance d: Double) -> Result {
        if d < clickThreshold { return .click }
        return .rule(rule(forDistance: d))
    }

    /// d >= 10 时的规则；d < 10 返回默认 30 分钟。
    public static func rule(forDistance d: Double) -> ReminderFrequency {
        if d < clickThreshold { return .defaultFrequency }
        if d <= minuteRangeEnd {
            let raw = 1.0 + ((d - 10.0) / 190.0 * 59.0).rounded()
            let m = min(60, max(1, Int(raw)))
            return .interval(m)
        }
        // (200,230] → 第 1 档 … (470,500] → 第 10 档；>500 封顶。
        let idx = Int(((d - minuteRangeEnd) / stepWidth).rounded(.up)) - 1
        let clamped = min(max(idx, 0), ReminderFrequency.longSteps.count - 1)
        return ReminderFrequency.longSteps[clamped]
    }

    public static func progress(forDistance d: Double) -> Double {
        min(max(d / maxDistance, 0), 1)
    }
}

public struct TodoItem: Identifiable, Codable, Equatable {
    public var id: UUID
    public var title: String
    public var isDone: Bool
    public var isPinned: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var completedAt: Date?
    public var frequency: ReminderFrequency
    public var nextReminderAt: Date?
    public var reminderPresented: Bool

    public init(title: String, now: Date = Date(), frequency: ReminderFrequency = .defaultFrequency) {
        self.id = UUID()
        self.title = title
        self.isDone = false
        self.isPinned = false
        self.createdAt = now
        self.updatedAt = now
        self.completedAt = nil
        self.frequency = frequency
        self.nextReminderAt = frequency.nextDate(from: now)
        self.reminderPresented = false
    }

    public static func nextDate(for frequency: ReminderFrequency, from: Date) -> Date? {
        frequency.nextDate(from: from)
    }

    public func isDue(at now: Date) -> Bool {
        guard !isDone, !frequency.isOff, let next = nextReminderAt else { return false }
        return next <= now
    }

    public func reminderCaption(now: Date) -> String {
        if isDone { return "" }
        guard !frequency.isOff, let next = nextReminderAt else { return "不提醒" }
        let delta = next.timeIntervalSince(now)
        if delta <= 0 { return "已到点" }
        let mins = Int(ceil(delta / 60.0 - 0.0001))
        if mins < 60 { return "\(max(mins, 1)) 分钟后提醒" }
        if mins < 1440 {
            let h = mins / 60
            let m = mins % 60
            return m == 0 ? "\(h) 小时后提醒" : "\(h) 小时 \(m) 分钟后提醒"
        }
        let d = mins / 1440
        let h = (mins % 1440) / 60
        return h == 0 ? "\(d) 天后提醒" : "\(d) 天 \(h) 小时后提醒"
    }
}

public struct TodoArchive: Codable, Equatable {
    public var version: Int
    public var items: [TodoItem]

    public init(version: Int = 1, items: [TodoItem]) {
        self.version = version
        self.items = items
    }
}

public enum TodoStorage {
    public static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Banke", isDirectory: true).appendingPathComponent("todos.json")
    }

    public static func encoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .custom { date, encoder in
            var c = encoder.singleValueContainer()
            try c.encode(date.timeIntervalSinceReferenceDate)
        }
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    public static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            if let t = try? c.decode(Double.self) {
                return Date(timeIntervalSinceReferenceDate: t)
            }
            let s = try c.decode(String.self)
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = f.date(from: s) { return date }
            f.formatOptions = [.withInternetDateTime]
            if let date = f.date(from: s) { return date }
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "无法解析日期 \(s)")
        }
        return d
    }

    public static func load(from url: URL) throws -> [TodoItem] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data = try Data(contentsOf: url)
        if data.isEmpty { return [] }
        if let archive = try? decoder().decode(TodoArchive.self, from: data) {
            return archive.items
        }
        return try decoder().decode([TodoItem].self, from: data)
    }

    public static func save(_ items: [TodoItem], to url: URL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try encoder().encode(TodoArchive(items: items))
        let tmp = dir.appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        try data.write(to: tmp, options: [.atomic])
        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
        } else {
            try FileManager.default.moveItem(at: tmp, to: url)
        }
        try? FileManager.default.removeItem(at: tmp)
    }
}

public enum TodoLogic {
    public static let snoozeMinutes = 10

    @discardableResult
    public static func add(_ items: inout [TodoItem], title: String, now: Date = Date(), frequency: ReminderFrequency = .defaultFrequency) -> TodoItem? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let item = TodoItem(title: trimmed, now: now, frequency: frequency.isOff ? .defaultFrequency : frequency)
        items.append(item)
        return item
    }

    public static func setFrequency(_ items: inout [TodoItem], id: UUID, frequency: ReminderFrequency, now: Date = Date()) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].frequency = frequency
        items[i].reminderPresented = false
        items[i].nextReminderAt = items[i].isDone ? nil : frequency.nextDate(from: now)
        items[i].updatedAt = now
    }

    public static func setDone(_ items: inout [TodoItem], id: UUID, done: Bool, now: Date = Date()) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].isDone = done
        items[i].completedAt = done ? now : nil
        items[i].reminderPresented = false
        items[i].nextReminderAt = done ? nil : items[i].frequency.nextDate(from: now)
        items[i].updatedAt = now
    }

    public static func toggleDone(_ items: inout [TodoItem], id: UUID, now: Date = Date()) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        setDone(&items, id: id, done: !items[i].isDone, now: now)
    }

    public static func rename(_ items: inout [TodoItem], id: UUID, title: String, now: Date = Date()) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].title = trimmed
        items[i].updatedAt = now
    }

    public static func togglePin(_ items: inout [TodoItem], id: UUID, now: Date = Date()) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].isPinned.toggle()
        items[i].updatedAt = now
    }

    public static func delete(_ items: inout [TodoItem], id: UUID) {
        items.removeAll { $0.id == id }
    }

    public static func clearCompleted(_ items: inout [TodoItem]) {
        items.removeAll { $0.isDone }
    }

    public static func snooze(_ items: inout [TodoItem], ids: [UUID], minutes: Int = snoozeMinutes, now: Date = Date()) {
        for id in ids {
            guard let i = items.firstIndex(where: { $0.id == id }), !items[i].isDone else { continue }
            items[i].nextReminderAt = now.addingTimeInterval(TimeInterval(minutes) * 60)
            items[i].reminderPresented = false
        }
    }

    public static func acknowledge(_ items: inout [TodoItem], ids: [UUID], now: Date = Date()) {
        for id in ids {
            guard let i = items.firstIndex(where: { $0.id == id }) else { continue }
            items[i].reminderPresented = false
            if items[i].isDone {
                items[i].nextReminderAt = nil
            } else {
                items[i].nextReminderAt = items[i].frequency.nextDate(from: now)
            }
        }
    }

    public static func markPresented(_ items: inout [TodoItem], ids: [UUID]) {
        for id in ids {
            guard let i = items.firstIndex(where: { $0.id == id }) else { continue }
            items[i].reminderPresented = true
        }
    }

    public static func dueForReminder(_ items: [TodoItem], now: Date = Date()) -> [TodoItem] {
        items.filter { $0.isDue(at: now) && !$0.reminderPresented }
    }

    public static func overdue(_ items: [TodoItem], now: Date = Date()) -> [TodoItem] {
        items.filter { $0.isDue(at: now) }
    }

    public static func resetPresented(_ items: inout [TodoItem]) {
        for i in items.indices { items[i].reminderPresented = false }
    }

    public static func pendingSorted(_ items: [TodoItem]) -> [TodoItem] {
        items.filter { !$0.isDone }.sorted { a, b in
            if a.isPinned != b.isPinned { return a.isPinned }
            return a.createdAt > b.createdAt
        }
    }

    public static func completedSorted(_ items: [TodoItem]) -> [TodoItem] {
        items.filter { $0.isDone }.sorted { a, b in
            (a.completedAt ?? a.updatedAt) > (b.completedAt ?? b.updatedAt)
        }
    }
}

public enum ReminderTimeFormat {
    public static func triggerText(for date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        let time = f.string(from: date)
        let d0 = calendar.startOfDay(for: now)
        let d1 = calendar.startOfDay(for: date)
        let days = calendar.dateComponents([.day], from: d0, to: d1).day ?? 0
        switch days {
        case 0: return time
        case 1: return "明日 \(time)"
        case 2: return "后天 \(time)"
        default:
            f.dateFormat = "M月d日 HH:mm"
            return f.string(from: date)
        }
    }
}

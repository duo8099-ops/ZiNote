import Foundation
import Combine

enum PlannerPriority: Int, Codable, CaseIterable {
    case none, low, medium, high

    var title: String {
        switch self {
        case .none: "无"
        case .low: "低"
        case .medium: "中"
        case .high: "高"
        }
    }
}

enum PlannerRepeat: String, Codable, CaseIterable {
    case never, daily, weekly, monthly

    var title: String {
        switch self {
        case .never: "不重复"
        case .daily: "每天"
        case .weekly: "每周"
        case .monthly: "每月"
        }
    }
}

struct PlannerTask: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var details = ""
    var listID: UUID?
    var noteID: UUID?
    var due: Date?
    var timed = false
    var endTime: Date?
    var priority = PlannerPriority.none
    var recurrence = PlannerRepeat.never
    var monthlyDay: Int?
    var successorID: UUID?
    var completedAt: Date?

    func isOverdue(before day: Date) -> Bool {
        guard completedAt == nil, let due, due < day else { return false }
        return !hasValidEndTime || (endTime ?? due) <= day
    }

    var scheduleLabel: String? {
        guard let due else { return nil }
        let start = due.formatted(date: .abbreviated, time: timed ? .shortened : .omitted)
        guard let endTime else { return start }
        let end = endTime.formatted(date: Calendar.planner.isDate(due, inSameDayAs: endTime) ? .omitted : .abbreviated,
                                    time: .shortened)
        return "\(start) – \(end)"
    }

    func compactScheduleLabel(today: Date) -> String? {
        guard let due else { return nil }
        let cal = Calendar.planner
        let isToday = cal.isDate(due, inSameDayAs: today)
        let isTomorrow = cal.isDate(due, inSameDayAs: cal.plannerAddingDays(1, to: today))
        func shortDate(_ d: Date) -> String {
            let comps = cal.dateComponents([.year, .month, .day], from: d)
            let todayYear = cal.component(.year, from: today)
            if comps.year != todayYear {
                return "\(comps.year ?? 0)/\(comps.month ?? 1)/\(comps.day ?? 1)"
            }
            return "\(comps.month ?? 1)/\(comps.day ?? 1)"
        }
        func shortTime(_ d: Date) -> String {
            let comps = cal.dateComponents([.hour, .minute], from: d)
            return String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
        }
        if let endTime, hasValidEndTime {
            if cal.isDate(due, inSameDayAs: endTime) {
                let range = "\(shortTime(due))–\(shortTime(endTime))"
                if isToday { return range }
                if isTomorrow { return "明天 \(range)" }
                return "\(shortDate(due)) \(range)"
            } else {
                return "\(shortDate(due))–\(shortDate(endTime))"
            }
        }
        if isToday { return timed ? shortTime(due) : "今天" }
        if isTomorrow { return timed ? "明天 \(shortTime(due))" : "明天" }
        return timed ? "\(shortDate(due)) \(shortTime(due))" : shortDate(due)
    }

    var hasValidEndTime: Bool {
        guard let endTime else { return true }
        return timed && due.map { endTime > $0 } == true
    }

    mutating func reschedule(to start: Date?, timed: Bool) {
        if timed, let start, let due, let endTime {
            self.endTime = start.addingTimeInterval(endTime.timeIntervalSince(due))
        } else {
            endTime = nil
        }
        due = start
        self.timed = timed
    }
}

struct PlannerCalendarSpan: Identifiable {
    let task: PlannerTask
    let columns: Range<Int>
    let lane: Int
    let continuesBefore: Bool
    let continuesAfter: Bool

    var id: UUID { task.id }

    static func layout(tasks: [PlannerTask], days: [Date], calendar: Calendar) -> [Self] {
        guard let first = days.first, let last = days.last else { return [] }
        let boundary = calendar.plannerAddingDays(1, to: last)
        let candidates = tasks.compactMap { task -> (task: PlannerTask, start: Date, end: Date, columns: Range<Int>)? in
            guard let start = task.due, let end = task.endTime, task.hasValidEndTime,
                  start < boundary, end > first,
                  let leading = days.firstIndex(where: { calendar.plannerAddingDays(1, to: $0) > start }),
                  let trailing = days.lastIndex(where: { $0 < end }) else { return nil }
            return (task, start, end, leading..<(trailing + 1))
        }.sorted { lhs, rhs in
            if lhs.columns.lowerBound != rhs.columns.lowerBound { return lhs.columns.lowerBound < rhs.columns.lowerBound }
            if lhs.columns.upperBound != rhs.columns.upperBound { return lhs.columns.upperBound > rhs.columns.upperBound }
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            return lhs.task.id.uuidString < rhs.task.id.uuidString
        }

        var laneEnds: [Int] = []
        return candidates.map { candidate in
            let lane = laneEnds.firstIndex { $0 <= candidate.columns.lowerBound } ?? laneEnds.count
            if lane == laneEnds.count { laneEnds.append(candidate.columns.upperBound) }
            else { laneEnds[lane] = candidate.columns.upperBound }
            return Self(task: candidate.task, columns: candidate.columns, lane: lane,
                        continuesBefore: candidate.start < first, continuesAfter: candidate.end > boundary)
        }
    }
}

struct PlannerList: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
}

enum PlannerFilter: Hashable {
    case today, thisWeek, inbox, all, completed, list(UUID)

    var listID: UUID? {
        if case .list(let id) = self { return id }
        return nil
    }

    func defaultDue(today: Date) -> Date? {
        switch self {
        case .today, .thisWeek, .list: today
        case .inbox, .all, .completed: nil
        }
    }

    func includes(_ task: PlannerTask, today: Date, calendar: Calendar) -> Bool {
        if self == .completed { return task.completedAt != nil }
        guard task.completedAt == nil else { return false }
        switch self {
        case .today:
            return task.due.map { $0 < calendar.plannerAddingDays(1, to: today) } ?? false
        case .thisWeek:
            guard let week = calendar.dateInterval(of: .weekOfYear, for: today),
                  let start = task.due, start < week.end else { return false }
            return start >= week.start || (task.hasValidEndTime && task.endTime.map { $0 > week.start } == true)
        case .inbox: return task.listID == nil
        case .all: return true
        case .completed: return false
        case .list(let id): return task.listID == id
        }
    }
}

enum PlannerDropTime {
    case preserve, allDay, hour(Int)
}

extension Calendar {
    static var planner: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        return calendar
    }

    func plannerAddingDays(_ count: Int, to date: Date) -> Date {
        self.date(byAdding: .day, value: count, to: startOfDay(for: date)) ?? date
    }

    func plannerDefaultStart(on day: Date) -> Date {
        date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? startOfDay(for: day)
    }

    func plannerDate(on day: Date, matchingTimeOf date: Date) -> Date {
        let time = dateComponents([.hour, .minute], from: date)
        return self.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: day)
            ?? startOfDay(for: day)
    }

    func plannerMonthDays(containing date: Date) -> [Date] {
        guard let month = dateInterval(of: .month, for: date),
              let first = dateInterval(of: .weekOfYear, for: month.start),
              let last = dateInterval(of: .weekOfYear, for: plannerAddingDays(-1, to: month.end)),
              let count = dateComponents([.day], from: first.start, to: last.end).day else { return [] }
        return (0..<count).map { plannerAddingDays($0, to: first.start) }
    }

    func plannerNextDue(for task: PlannerTask) -> Date? {
        guard let due = task.due else { return nil }
        let next: Date
        switch task.recurrence {
        case .never: return nil
        case .daily: next = plannerAddingDays(1, to: due)
        case .weekly: next = plannerAddingDays(7, to: due)
        case .monthly:
            guard let month = dateInterval(of: .month, for: due),
                  let days = range(of: .day, in: .month, for: month.end) else { return nil }
            let day = task.monthlyDay ?? component(.day, from: due)
            next = plannerAddingDays(max(1, min(day, days.count)) - 1, to: month.end)
        }
        return task.timed ? plannerDate(on: next, matchingTimeOf: due) : next
    }
}

@MainActor final class PlannerStore: ObservableObject {
    private struct DataSet: Codable {
        var tasks: [PlannerTask] = []
        var lists: [PlannerList] = []
    }

    private struct Completion {
        let taskID: UUID
        let date: Date
        let generatedSuccessor: PlannerTask?
    }

    @Published private var completionHistory: [Completion] = []
    @Published private var data = DataSet()
    @Published private(set) var error: String?
    private var folder: URL?
    private var lastRead: Data?
    private var canWrite = false

    var tasks: [PlannerTask] { data.tasks }
    var lists: [PlannerList] { data.lists }
    var isReady: Bool { canWrite }
    var canUndoCompletion: Bool { canWrite && !completionHistory.isEmpty }

    func load(from folder: URL) {
        self.folder = folder
        reload()
    }

    func ensureLoaded(from folder: URL) {
        if self.folder != folder { load(from: folder) }
    }

    func reload() {
        guard let folder else { return }
        canWrite = false
        completionHistory = []
        lastRead = nil
        do {
            let bytes = try read(folder.appendingPathComponent(".zinote-planner.json"))
            let loaded = try bytes.map { try JSONDecoder().decode(DataSet.self, from: $0) } ?? DataSet()
            guard Set(loaded.tasks.map(\.id)).count == loaded.tasks.count,
                  Set(loaded.lists.map(\.id)).count == loaded.lists.count else {
                throw CocoaError(.fileReadCorruptFile)
            }
            lastRead = bytes
            canWrite = true
            data = loaded
            error = nil
        } catch {
            data = DataSet()
            self.error = "无法读取待办数据。请检查当前数据文件夹后重试。"
        }
    }

    func addChecklistItems(_ items: [DocumentChecklistItem], from noteID: UUID, now: Date = Date()) -> Int? {
        guard canWrite else { return nil }
        var titles = Set(tasks.lazy.filter { $0.noteID == noteID }.map(\.title))
        let newTasks = items.compactMap { item -> PlannerTask? in
            guard titles.insert(item.title).inserted else { return nil }
            return PlannerTask(title: item.title, noteID: noteID, completedAt: item.isCompleted ? now : nil)
        }
        guard !newTasks.isEmpty else { return 0 }
        var next = data
        next.tasks.append(contentsOf: newTasks)
        return write(next) ? newTasks.count : nil
    }

    @discardableResult
    func save(_ task: PlannerTask) -> Bool {
        var task = task
        task.title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !task.title.isEmpty, task.hasValidEndTime else { return false }
        if task.due == nil {
            task.timed = false
            task.recurrence = .never
        }
        if task.recurrence != .monthly { task.monthlyDay = nil }
        if let id = task.listID, !lists.contains(where: { $0.id == id }) { task.listID = nil }
        var next = data
        if let index = next.tasks.firstIndex(where: { $0.id == task.id }) {
            next.tasks[index] = task
        } else {
            next.tasks.append(task)
        }
        return write(next)
    }

    @discardableResult
    func complete(_ id: UUID, now: Date = Date()) -> Bool {
        var next = data
        guard let index = next.tasks.firstIndex(where: { $0.id == id }) else { return false }
        var task = next.tasks[index]
        var generatedSuccessor: PlannerTask?
        if task.completedAt != nil {
            task.completedAt = nil
        } else {
            task.completedAt = now
            let calendar = Calendar.planner
            if task.successorID == nil, let due = calendar.plannerNextDue(for: task) {
                var successor = task
                successor.id = UUID()
                successor.completedAt = nil
                successor.reschedule(to: due, timed: task.timed)
                if task.recurrence == .monthly {
                    successor.monthlyDay = task.monthlyDay ?? task.due.map { calendar.component(.day, from: $0) }
                }
                task.successorID = successor.id
                next.tasks.append(successor)
                generatedSuccessor = successor
            }
        }
        next.tasks[index] = task
        guard write(next) else { return false }
        if task.completedAt != nil {
            completionHistory.append(Completion(taskID: id, date: now, generatedSuccessor: generatedSuccessor))
        }
        return true
    }

    @discardableResult
    func undoCompletion() -> Bool {
        guard canUndoCompletion, let completion = completionHistory.last,
              let index = tasks.firstIndex(where: { $0.id == completion.taskID }) else { return false }
        var next = data
        next.tasks[index].completedAt = nil
        if let successor = completion.generatedSuccessor, next.tasks[index].successorID == successor.id {
            let current = next.tasks.first { $0.id == successor.id }
            // Keep subsequent edits to a recurring occurrence.
            if current == nil || current == successor {
                next.tasks[index].successorID = nil
                next.tasks.removeAll { $0.id == successor.id }
            }
        }
        return write(next)
    }

    @discardableResult
    func move(_ id: UUID, to day: Date, time: PlannerDropTime = .preserve) -> Bool {
        guard var task = tasks.first(where: { $0.id == id }), task.completedAt == nil else { return false }
        let calendar = Calendar.planner
        let old = task
        switch time {
        case .preserve:
            if let due = task.due, calendar.isDate(due, inSameDayAs: day) { return true }
            let start = task.timed && task.due != nil
                ? task.due.map { calendar.plannerDate(on: day, matchingTimeOf: $0) }
                : calendar.startOfDay(for: day)
            task.reschedule(to: start, timed: task.timed)
        case .allDay:
            task.reschedule(to: calendar.startOfDay(for: day), timed: false)
        case .hour(let hour):
            let minute = task.timed ? task.due.map { calendar.component(.minute, from: $0) } ?? 0 : 0
            guard let time = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                  calendar.isDate(time, inSameDayAs: day) else { return false }
            task.reschedule(to: time, timed: true)
        }
        if let due = old.due, !calendar.isDate(due, inSameDayAs: day) { task.monthlyDay = nil }
        return task == old || save(task)
    }

    @discardableResult
    func deleteTask(_ id: UUID) -> Bool {
        var next = data
        next.tasks.removeAll { $0.id == id }
        return write(next)
    }

    @discardableResult
    func saveList(_ list: PlannerList) -> Bool {
        var list = list
        list.title = list.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !list.title.isEmpty else { return false }
        var next = data
        if let index = next.lists.firstIndex(where: { $0.id == list.id }) {
            next.lists[index] = list
        } else {
            next.lists.append(list)
        }
        return write(next)
    }

    @discardableResult
    func deleteList(_ id: UUID) -> Bool {
        var next = data
        next.lists.removeAll { $0.id == id }
        for index in next.tasks.indices where next.tasks[index].listID == id {
            next.tasks[index].listID = nil
        }
        return write(next)
    }

    private func read(_ url: URL) throws -> Data? {
        do { return try Data(contentsOf: url) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    }

    private func write(_ next: DataSet) -> Bool {
        guard canWrite, let folder else { return false }
        let url = folder.appendingPathComponent(".zinote-planner.json")
        do {
            guard try read(url) == lastRead else {
                canWrite = false
                error = "待办文件已被其他窗口或进程修改，请重新读取。"
                return false
            }
            let bytes = try JSONEncoder().encode(next)
            try bytes.write(to: url, options: .atomic)
            lastRead = bytes
            data = next
            if !completionHistory.isEmpty {
                let completed = Dictionary(uniqueKeysWithValues: next.tasks.compactMap { task in
                    task.completedAt.map { (task.id, $0) }
                })
                completionHistory.removeAll { completed[$0.taskID] != $0.date }
            }
            error = nil
            return true
        } catch {
            self.error = "无法保存待办。请检查当前数据文件夹的权限和可用空间。"
            return false
        }
    }
}

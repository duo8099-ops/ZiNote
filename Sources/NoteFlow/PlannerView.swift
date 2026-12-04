import SwiftUI
import UniformTypeIdentifiers

enum PlannerPage {
    case tasks, calendar
}

extension FocusedValues {
    private struct PlannerPageKey: FocusedValueKey {
        typealias Value = PlannerPage
    }

    var plannerPage: PlannerPage? {
        get { self[PlannerPageKey.self] }
        set { self[PlannerPageKey.self] = newValue }
    }
}

struct PlannerTaskDrag: Codable, Transferable {
    let id: UUID

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "local.noteflow.planner-task"))
    }
}

struct PlannerView: View {
    let page: PlannerPage
    @Binding var filter: PlannerFilter
    @Binding var listDraft: PlannerList?
    @Binding var listToDelete: PlannerList?
    @Binding var editedTask: PlannerTask?
    @ObservedObject var planner: PlannerStore
    @ObservedObject var store: Store
    let sidebarVisible: Bool
    let showSidebar: () -> Void
    let openNote: (UUID) -> Void

    @Binding var date: Date
    @Binding var calendarMode: PlannerCalendarMode
    @Binding var dayOnly: Bool
    @Binding var showCompleted: Bool
    @Binding var showTasks: Bool
    @Binding var showDocuments: Bool
    let calendarTasks: [PlannerTask]
    let calendarDocuments: [Date: [Note]]
    let calendarJumpRequest: Int
    @AppStorage("planner.monthGridFraction") private var monthGridFraction = PlannerCalendarViewDefaults.gridFraction
    @AppStorage("planner.calendarBelowTaskList") private var calendarBelowTasks = false
    @AppStorage("planner.calendarTaskListHidden") private var calendarTaskListHidden = false
    @AppStorage("planner.monthWeekHeights") private var monthWeekHeightsData = Data()
    @AppStorage("planner.overdueCollapsed") private var overdueCollapsed = false
    @State private var taskToDelete: PlannerTask?
    @State private var hoveredTaskID: UUID?

    @ObservedObject private var skins = SkinStore.shared
    private var calendar: Calendar { .planner }
    private var colors: SkinColors { skins.current.colors }

    var body: some View {
        TimelineView(.everyMinute) { clock in
            let today = calendar.startOfDay(for: clock.date)
            VStack(spacing: 0) {
                header(today: today)
                Divider()
                if let error = planner.error {
                    HStack {
                        Label(error, systemImage: "exclamationmark.circle")
                            .foregroundStyle(.red)
                        Spacer()
                        Button("重新读取", action: planner.reload)
                    }
                    .font(.callout)
                    .padding(12)
                }
                if page == .tasks {
                    taskWorkspace(today: today)
                } else {
                    PlannerCalendarView(
                        date: $date, gridFraction: $monthGridFraction, gridBelowTasks: $calendarBelowTasks,
                        taskListHidden: $calendarTaskListHidden,
                        weekHeights: monthWeekHeights,
                        mode: $calendarMode, dayOnly: $dayOnly, showTasks: showTasks,
                        jumpRequest: calendarJumpRequest,
                        today: today, tasks: calendarTasks, documentsByDay: calendarDocuments,
                        canAdd: planner.isReady, openDocument: openNote,
                        reset: { resetCalendar(today: today) },
                        edit: { editedTask = $0 }, add: { newTask(due: $0, timed: $1) },
                        move: { planner.move($0, to: $1, time: $2) },
                        changeCompletion: { planner.complete($0) },
                        calendarTaskList: { day, items in
                            let title = day.map {
                                $0 == today ? "今天" : $0.formatted(.dateTime.year().month().day().locale(Locale(identifier: "zh_CN")))
                            } ?? "全部待办"
                            taskList(title: title, items: items, today: today,
                                     entryFilter: .inbox, due: calendar.startOfDay(for: date), compact: true,
                                     dayOnly: $dayOnly)
                                .id(day)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 6)
                        }
                    )
                }
            }
        }
        .foregroundStyle(colors.ink.color)
        .background {
            let useSheet = skins.current.insetWorkspace
            let shape = RoundedRectangle(cornerRadius: useSheet ? SkinMetrics.Radius.lg : 0, style: .continuous)
            shape.fill(colors.canvas.color)
                .shadow(color: useSheet ? skins.current.metrics.panelShadow.color.opacity(0.26) : .clear, radius: 10, y: 2)
                .overlay {
                    if useSheet {
                        shape.strokeBorder(colors.hairline.color, lineWidth: 1).allowsHitTesting(false)
                    }
                }
        }
        .clipShape(RoundedRectangle(cornerRadius: skins.current.insetWorkspace ? SkinMetrics.Radius.lg : 0, style: .continuous))
        .padding(skins.current.insetWorkspace ? 8 : 0)
        .focusedSceneValue(\.plannerPage, page)
        .overlay(alignment: .bottomTrailing) {
            if planner.canUndoCompletion {
                Button {
                    planner.undoCompletion()
                } label: {
                    HStack(spacing: 7) {
                        DesignGlyph.calReset.icon(13.5)
                            .foregroundStyle(colors.accent.color)
                        Text("撤销完成")
                    }
                }
                .buttonStyle(PrismButtonStyle(height: 34, horizontalPadding: 13, fontSize: 12))
                .padding(18)
            }
        }
        .sheet(item: $editedTask) { task in
            PlannerTaskEditor(task: task, lists: planner.lists, notes: store.visibleNotes,
                              startsWithCollapsedDetails: page == .calendar, save: planner.save)
        }
        .alert("清单名称", isPresented: Binding(get: { listDraft != nil }, set: { if !$0 { listDraft = nil } })) {
            TextField("名称", text: Binding(get: { listDraft?.title ?? "" }, set: { listDraft?.title = $0 }))
            Button("取消", role: .cancel) {}
            Button("保存") {
                guard let listDraft else { return }
                let isNew = !planner.lists.contains { $0.id == listDraft.id }
                if planner.saveList(listDraft), isNew {
                    filter = .list(listDraft.id)
                }
            }
        }
        .alert("删除清单？", isPresented: Binding(get: { listToDelete != nil }, set: { if !$0 { listToDelete = nil } })) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                guard let listToDelete, planner.deleteList(listToDelete.id) else { return }
                if filter == .list(listToDelete.id) { filter = .inbox }
            }
        } message: {
            Text("这个清单里的任务会移到收集箱。")
        }
        .alert("删除任务？", isPresented: Binding(get: { taskToDelete != nil }, set: { if !$0 { taskToDelete = nil } })) {
            Button("取消", role: .cancel) {}
            Button("删除", role: .destructive) {
                if let taskToDelete { _ = planner.deleteTask(taskToDelete.id) }
            }
        } message: {
            Text(taskToDelete?.title ?? "")
        }
    }

    private func header(today: Date) -> some View {
        HStack(spacing: 10) {
            if !sidebarVisible {
                Button(action: showSidebar) {
                    WorkspaceGlyph.sidebar.icon(15)
                }
                .buttonStyle(PrismIconButtonStyle(size: 28))
                .accessibilityLabel("展开侧栏")
                .help("展开侧栏")
            }
            if page == .calendar {
                WorkspaceGlyph.calendar
                    .icon(17)
                    .foregroundStyle(colors.accent.color)
                Text("日历")
                    .font(.system(size: 16, weight: .semibold))
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(filterTitle)
                        .font(.system(size: 18, weight: .semibold))
                    if filter == .thisWeek, let week = calendar.dateInterval(of: .weekOfYear, for: today) {
                        let format = Date.FormatStyle().month().day().locale(Locale(identifier: "zh_CN"))
                        let lastDay = calendar.plannerAddingDays(-1, to: week.end)
                        Text("\(week.start.formatted(format)) – \(lastDay.formatted(format))")
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(colors.ink3.color)
                    }
                }
            }
            Spacer(minLength: 8)
                .overlay { WindowDragArea() }
            Button {
                if page == .calendar {
                    newTask(due: calendar.plannerDefaultStart(on: date), timed: true)
                } else {
                    newTask(due: filter.defaultDue(today: today))
                }
            } label: {
                HStack(spacing: 5) {
                    DesignGlyph.plus.icon(13)
                    Text(page == .calendar ? "新建任务" : "新建待办")
                }
            }
            .buttonStyle(PrismButtonStyle(prominent: page == .calendar, height: 30, horizontalPadding: 12, fontSize: 12.5))
            .disabled(!planner.isReady || (page == .tasks && filter == .completed))
        }
        .padding(.horizontal, page == .tasks ? 24 : 16)
        .frame(height: 54)
    }

    private func resetCalendar(today: Date) {
        calendarMode = .month
        date = today
        monthGridFraction = PlannerCalendarViewDefaults.gridFraction
        calendarBelowTasks = false
        calendarTaskListHidden = false
        dayOnly = false
        monthWeekHeightsData = Data()
        showCompleted = false
        showTasks = true
        showDocuments = true
    }

    private var monthWeekHeights: Binding<[Date: CGFloat]> {
        Binding {
            (try? JSONDecoder().decode([Date: CGFloat].self, from: monthWeekHeightsData)) ?? [:]
        } set: { heights in
            if let data = try? JSONEncoder().encode(heights) { monthWeekHeightsData = data }
        }
    }

    private func taskWorkspace(today: Date) -> some View {
        let allItems = filteredTasks(today: today)
        let currentItems: [PlannerTask]
        let overdue: [PlannerTask]
        if filter == .today {
            currentItems = allItems.filter { !$0.isOverdue(before: today) }
            overdue = allItems.filter { $0.isOverdue(before: today) }
        } else if filter == .thisWeek, let week = calendar.dateInterval(of: .weekOfYear, for: today) {
            currentItems = allItems
            overdue = planner.tasks.filter { $0.isOverdue(before: week.start) }.sorted { $0.plannerPrecedes($1) }
        } else {
            currentItems = allItems
            overdue = []
        }
        return taskList(title: filterTitle, items: currentItems, today: today,
                        entryFilter: filter, due: filter.defaultDue(today: today), overdue: overdue)
    }

    private func taskList(title: String, items: [PlannerTask], today: Date,
                          entryFilter: PlannerFilter, due: Date?, compact: Bool = false,
                          dayOnly: Binding<Bool>? = nil, overdue: [PlannerTask] = []) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if compact {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title)
                        .font(.system(size: 16, weight: .semibold))
                    Text("\(items.count)")
                        .font(.system(size: 12, weight: .medium).monospacedDigit())
                        .foregroundStyle(colors.ink3.color)
                    Spacer()
                    if let dayOnly {
                        Button(dayOnly.wrappedValue ? "显示全部" : "只看当天") {
                            dayOnly.wrappedValue.toggle()
                        }
                        .buttonStyle(PrismButtonStyle(height: 26, horizontalPadding: 9, fontSize: 12))
                    }
                }
                .padding(.bottom, 10)
                if entryFilter != .completed {
                    PlannerQuickEntry(listID: entryFilter.listID, lists: planner.lists, due: due, today: today,
                                      timed: true, save: planner.save)
                        .id(entryFilter)
                        .disabled(!planner.isReady)
                        .padding(.bottom, 10)
                }
                if items.isEmpty {
                    Text(dayOnly?.wrappedValue == true ? "当天暂无任务" : "暂无待办")
                        .font(.caption)
                        .foregroundStyle(colors.ink3.color)
                        .padding(.vertical, 8)
                } else {
                    ScrollView {
                        taskGroupCard(items, today: today, entryFilter: entryFilter)
                    }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if entryFilter != .completed {
                            PlannerQuickEntry(listID: entryFilter.listID, lists: planner.lists, due: due, today: today,
                                              timed: false, save: planner.save)
                                .id(entryFilter)
                                .disabled(!planner.isReady)
                                .padding(.bottom, 22)
                        }
                        if items.isEmpty && overdue.isEmpty {
                            VStack(spacing: 10) {
                                DesignGlyph.ringDone.icon(28)
                                    .foregroundStyle(colors.ink3.color.opacity(0.65))
                                Text("暂无待办")
                                    .font(.system(size: 13))
                                    .foregroundStyle(colors.ink3.color)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 64)
                        } else {
                            if !items.isEmpty {
                                if entryFilter != .completed {
                                    HStack(spacing: 7) {
                                        Circle()
                                            .fill(colors.accent.color)
                                            .frame(width: 6, height: 6)
                                        Text("待办")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(colors.ink2.color)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.bottom, 8)
                                }
                                taskGroupCard(items, today: today, entryFilter: entryFilter)
                                    .padding(.bottom, overdue.isEmpty ? 0 : 18)
                            }
                            if !overdue.isEmpty {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        overdueCollapsed.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        DesignGlyph.chevronDown.icon(11)
                                            .rotationEffect(.degrees(overdueCollapsed ? -90 : 0))
                                            .foregroundStyle(Color.red.opacity(0.75))
                                        Circle()
                                            .fill(Color.red)
                                            .frame(width: 6, height: 6)
                                        Text("已逾期")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(.red)
                                        Text("\(overdue.count)")
                                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                                            .foregroundStyle(Color.red.opacity(0.65))
                                    }
                                    .padding(.horizontal, 8)
                                    .frame(height: 24)
                                    .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                }
                                .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 6, style: .continuous))))
                                .help(overdueCollapsed ? "展开已逾期待办" : "折叠已逾期待办")
                                .accessibilityLabel(overdueCollapsed ? "展开已逾期（\(overdue.count) 项）" : "折叠已逾期（\(overdue.count) 项）")
                                .padding(.bottom, overdueCollapsed ? 0 : 6)

                                if !overdueCollapsed {
                                    taskGroupCard(overdue, today: today, entryFilter: entryFilter)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: 740, alignment: .leading)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 28)
                    .padding(.top, 24)
                    .padding(.bottom, 40)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func taskGroupCard(_ tasks: [PlannerTask], today: Date, entryFilter: PlannerFilter) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(spacing: 0) {
            ForEach(Array(tasks.enumerated()), id: \.element.id) { index, task in
                taskRow(task, today: today, entryFilter: entryFilter)
                if index < tasks.count - 1 {
                    Rectangle()
                        .fill(colors.hairline.color)
                        .frame(height: 1)
                }
            }
        }
        .background(colors.canvas.color, in: shape)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(colors.hairline.color, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder private func taskRow(_ task: PlannerTask, today: Date, entryFilter: PlannerFilter) -> some View {
        let done = task.completedAt != nil
        let hovered = hoveredTaskID == task.id
        let hasPriority = task.priority != .none
        let ringColor: Color = hasPriority ? task.priority.plannerColor : colors.ink3.color.opacity(0.45)
        let checkHelp: String = {
            if done { return "恢复为待办" }
            if task.priority == .none { return "完成任务" }
            return "完成任务（优先级：\(task.priority.title)）"
        }()
        let row = HStack(spacing: 11) {
            Button { planner.complete(task.id) } label: {
                ZStack {
                    if done {
                        Circle()
                            .fill(colors.accent.color)
                            .frame(width: 18, height: 18)
                        DesignGlyph.check.icon(10)
                            .foregroundStyle(colors.accentInk)
                    } else {
                        Circle()
                            .fill(hasPriority ? ringColor.opacity(0.08) : .clear)
                            .frame(width: 18, height: 18)
                            .overlay {
                                Circle()
                                    .strokeBorder(ringColor, lineWidth: 1.5)
                            }
                    }
                }
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(checkHelp)
            .accessibilityLabel(checkHelp)
            .disabled(!planner.isReady)

            Button { editedTask = task } label: {
                HStack(spacing: 8) {
                    Text(task.title)
                        .font(.system(size: 13.5, weight: .regular))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .strikethrough(done, color: colors.ink3.color)
                        .foregroundStyle(done ? colors.ink3.color : colors.ink.color)
                    Spacer(minLength: 12)
                    if let schedule = task.compactScheduleLabel(today: today) {
                        let overdue = task.isOverdue(before: today)
                        let isToday = task.due.map { calendar.isDate($0, inSameDayAs: today) } ?? false
                        Text(schedule)
                            .font(.system(size: 11.5, weight: (!done && (overdue || isToday)) ? .medium : .regular).monospacedDigit())
                            .foregroundStyle(
                                done ? colors.ink3.color.opacity(0.75)
                                : overdue ? .red
                                : isToday ? colors.accent.color
                                : colors.ink3.color
                            )
                            .lineLimit(1)
                            .help(task.scheduleLabel ?? schedule)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("编辑任务")
            .disabled(!planner.isReady)

            PrismMenuButton(
                edge: .bottom,
                alignTrailing: true,
                entries: { taskMenuEntries(for: task, today: today, done: done) }
            ) {
                DesignGlyph.more.icon(14)
                    .foregroundStyle(hovered ? colors.ink.color : colors.ink3.color)
                    .frame(width: 26, height: 26)
                    .contentShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
            }
            .disabled(!planner.isReady)
            .help("更多操作")
            .accessibilityLabel("任务操作")
        }
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .background(hovered ? colors.raised.color.opacity(0.75) : .clear)
        .onHover { inside in
            if inside { hoveredTaskID = task.id }
            else if hoveredTaskID == task.id { hoveredTaskID = nil }
        }
        if !done {
            row.draggable(PlannerTaskDrag(id: task.id))
        } else {
            row
        }
    }

    private func taskMenuEntries(for task: PlannerTask, today: Date, done: Bool) -> [PrismMenuEntry] {
        var entries: [PrismMenuEntry] = [
            .item(title: "编辑任务…", designGlyph: .tbPrompt) { editedTask = task }
        ]
        if task.due == nil && !done {
            entries.append(.item(title: "安排到今天", designGlyph: .tdToday) { planner.move(task.id, to: today) })
        }
        entries.append(
            .item(title: done ? "恢复为待办" : "标为完成", designGlyph: done ? .calReset : .ringDone) {
                planner.complete(task.id)
            }
        )
        entries.append(.divider)
        entries.append(
            .item(title: "删除任务…", designGlyph: .cmTrash, destructive: true) { taskToDelete = task }
        )
        return entries
    }

    private var filterTitle: String {
        switch filter {
        case .today: "今天"
        case .thisWeek: "本周待办"
        case .inbox: "收集箱"
        case .all: "所有待办"
        case .completed: "已完成"
        case .list(let id): planner.lists.first { $0.id == id }?.title ?? "清单"
        }
    }

    private func filteredTasks(today: Date) -> [PlannerTask] {
        planner.tasks.filter { filter.includes($0, today: today, calendar: calendar) }.sorted { lhs, rhs in
            if filter == .completed, lhs.completedAt != rhs.completedAt {
                return (lhs.completedAt ?? .distantPast) > (rhs.completedAt ?? .distantPast)
            }
            return lhs.plannerPrecedes(rhs)
        }
    }

    private func newTask(due: Date?, timed: Bool = false) {
        guard planner.isReady else { return }
        var task = PlannerTask(due: due, timed: timed)
        if page == .tasks { task.listID = filter.listID }
        editedTask = task
    }
}

struct PlannerViewButton: View {
    let title: String
    let selected: Bool
    var accessibility: String?
    let action: () -> Void

    init(_ title: String, selected: Bool, accessibility: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.selected = selected
        self.accessibility = accessibility
        self.action = action
    }

    var body: some View {
        let skin = SkinStore.shared.current
        let colors = skin.colors
        let useElevatedPill = skin.id == Skin.prism.id || skin.id == Skin.creamFruit.id
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? (useElevatedPill ? colors.ink.color : colors.accent.color) : colors.ink2.color)
                .padding(.horizontal, 9)
                .frame(minWidth: 30, minHeight: 24)
                .background {
                    if selected {
                        shape
                            .fill(useElevatedPill ? colors.canvas.color : colors.accentSoft.color)
                            .shadow(color: useElevatedPill ? skin.metrics.panelShadow.color.opacity(0.24) : .clear,
                                    radius: 2, y: 1)
                    }
                }
                .overlay {
                    if selected && useElevatedPill {
                        shape.strokeBorder(colors.hairline.color, lineWidth: 0.75)
                            .allowsHitTesting(false)
                    }
                }
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(shape), mutedHover: selected))
        .accessibilityLabel(accessibility ?? title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct PlannerSidebar: View {
    @ObservedObject var planner: PlannerStore
    @ObservedObject private var skins = SkinStore.shared
    let selectedFilter: PlannerFilter?
    let selectFilter: (PlannerFilter) -> Void
    let editList: (PlannerList) -> Void
    let removeList: (PlannerList) -> Void

    private let calendar = Calendar.planner
    private var colors: SkinColors { skins.current.colors }

    var body: some View {
        TimelineView(.everyMinute) { clock in
            filters(today: calendar.startOfDay(for: clock.date))
        }
    }

    private func filters(today: Date) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                filterButton(.today, "今天", .tdToday, today: today)
                filterButton(.thisWeek, "本周待办", .tdWeek, today: today)
                filterButton(.inbox, "收集箱", .inbox, today: today)
                filterButton(.all, "所有待办", .tdAll, today: today)
                filterButton(.completed, "已完成", .ringDone, today: today)
                HStack {
                    Text("我的清单")
                        .font(.system(size: SkinMetrics.sectionFont, weight: .semibold))
                        .tracking(0.35)
                    Spacer()
                    Button { editList(PlannerList(title: "")) } label: {
                        DesignGlyph.plus.icon(13)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.xs, style: .continuous))))
                    .accessibilityLabel("新建清单")
                    .help("新建清单")
                    .disabled(!planner.isReady)
                }
                .foregroundStyle(colors.ink3.color)
                .padding(.horizontal, 8)
                .padding(.top, 16)
                .padding(.bottom, 6)
                ForEach(planner.lists) { list in
                    filterButton(.list(list.id), list.title, .tdList, today: today)
                        .prismContextMenu {
                            [
                                .item(title: "重命名", designGlyph: .tbPrompt) { editList(list) },
                                .divider,
                                .item(title: "删除清单…", designGlyph: .cmTrash, destructive: true) { removeList(list) }
                            ]
                        }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 2)
            .padding(.bottom, 12)
        }
        .defaultScrollAnchor(.top)
    }

    private func filterButton(_ value: PlannerFilter, _ title: String, _ glyph: DesignGlyph, today: Date) -> some View {
        let count: Int? = if case .list = value {
            nil
        } else {
            planner.tasks.lazy.filter { value.includes($0, today: today, calendar: calendar) }.count
        }
        let selected = selectedFilter == value
        let skin = skins.current
        let isPrism = skin.id == Skin.prism.id
        let shape = RoundedRectangle(cornerRadius: skin.metrics.itemRadius, style: .continuous)
        return Button { selectFilter(value) } label: {
            HStack(spacing: 9) {
                glyph.icon(15)
                    .foregroundStyle(selected ? colors.accent.color : colors.ink3.color)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? colors.ink.color : colors.ink2.color)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 11, weight: selected ? .semibold : .medium))
                        .monospacedDigit()
                        .foregroundStyle(selected ? colors.accent.color : colors.ink3.color)
                        .frame(minWidth: 16, alignment: .trailing)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: skin.metrics.sidebarItemHeight)
            .background {
                if selected {
                    shape
                        .fill(isPrism ? colors.canvas.color : colors.accentSoft.color)
                        .shadow(color: isPrism ? skin.metrics.panelShadow.color.opacity(0.26) : .clear,
                                radius: 3, y: 1)
                }
            }
            .overlay {
                if selected && isPrism {
                    shape.strokeBorder(colors.hairline.color, lineWidth: 0.75)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(shape), mutedHover: selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension PlannerTask {
    func plannerPrecedes(_ other: Self) -> Bool {
        if (completedAt == nil) != (other.completedAt == nil) { return completedAt == nil }
        if due != other.due { return (due ?? .distantFuture) < (other.due ?? .distantFuture) }
        if priority != other.priority { return priority.rawValue > other.priority.rawValue }
        return title.localizedStandardCompare(other.title) == .orderedAscending
    }
}

extension PlannerPriority {
    var plannerColor: Color {
        switch self {
        case .none: Theme.colors.accent.color
        case .low: .blue
        case .medium: .orange
        case .high: .red
        }
    }
}

struct PlannerEntryBar<Content: View>: View {
    @ObservedObject private var skins = SkinStore.shared
    @ViewBuilder let content: () -> Content

    var body: some View {
        let colors = skins.current.colors
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        HStack(spacing: 10) {
            DesignGlyph.plus.icon(15)
                .foregroundStyle(colors.accent.color)
                .accessibilityHidden(true)
            content()
        }
        .padding(.leading, 13)
        .padding(.trailing, 8)
        .frame(height: 44)
        .background(colors.raised.color, in: shape)
        .overlay { shape.strokeBorder(colors.hairline.color).allowsHitTesting(false) }
    }
}

private struct PlannerQuickEntry: View {
    @ObservedObject private var skins = SkinStore.shared
    let lists: [PlannerList]
    let due: Date?
    let today: Date
    let timed: Bool
    let save: (PlannerTask) -> Bool
    @State private var title = ""
    @State private var selectedListID: UUID?

    init(listID: UUID?, lists: [PlannerList], due: Date?, today: Date, timed: Bool,
         save: @escaping (PlannerTask) -> Bool) {
        _selectedListID = State(initialValue: listID)
        self.lists = lists
        self.due = due
        self.today = today
        self.timed = timed
        self.save = save
    }

    private var selectedList: PlannerList? {
        lists.first { $0.id == selectedListID }
    }

    private var canSubmit: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var listMenuEntries: [PrismMenuEntry] {
        var entries: [PrismMenuEntry] = [
            .item(title: "收集箱", designGlyph: .inbox, checked: selectedListID == nil) { selectedListID = nil }
        ]
        if !lists.isEmpty {
            entries.append(.divider)
            for list in lists {
                entries.append(
                    .item(title: list.title, designGlyph: .tdList, checked: selectedListID == list.id) {
                        selectedListID = list.id
                    }
                )
            }
        }
        return entries
    }

    var body: some View {
        let colors = skins.current.colors
        PlannerEntryBar {
            TextField("添加待办", text: $title)
                .font(.system(size: 14, weight: .regular))
                .textFieldStyle(.plain)
                .onSubmit(add)
            HStack(spacing: 6) {
                PrismMenuButton(
                    edge: .bottom,
                    alignTrailing: true,
                    entries: { listMenuEntries }
                ) {
                    HStack(spacing: 5) {
                        DesignGlyph.inbox.icon(13)
                        Text(selectedList?.title ?? "收集箱")
                            .font(.system(size: 12, weight: .regular))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        DesignGlyph.chevronDown.icon(10)
                            .opacity(0.75)
                    }
                    .foregroundStyle(colors.ink3.color)
                    .padding(.horizontal, 8)
                    .frame(maxWidth: 140)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(height: 27)
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .help("切换所属清单")
                .accessibilityLabel("所属清单：\(selectedList?.title ?? "收集箱")")
                Button("添加", action: add)
                    .buttonStyle(PrismButtonStyle(prominent: canSubmit, height: 28, horizontalPadding: 12, fontSize: 12))
                    .disabled(!canSubmit)
            }
        }
    }

    private func add() {
        let listID = selectedList?.id
        let day = due ?? (listID == nil ? nil : today)
        let start = timed ? day.map { Calendar.planner.plannerDefaultStart(on: $0) } : day
        let task = PlannerTask(title: title, listID: listID, due: start, timed: timed && start != nil)
        if save(task) { title = "" }
    }
}

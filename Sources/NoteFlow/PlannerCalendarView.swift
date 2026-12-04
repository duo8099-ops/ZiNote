import SwiftUI
import AppKit

enum PlannerCalendarViewDefaults {
    static let gridFraction = 0.5
}

enum PlannerCalendarMode: String, CaseIterable, Identifiable {
    case month = "月"
    case week = "周"
    case day = "日"

    var id: Self { self }
}

struct PlannerCalendarView<TaskList: View>: View {
    @Binding var date: Date
    @Binding var gridFraction: Double
    @Binding var gridBelowTasks: Bool
    @Binding var taskListHidden: Bool
    @Binding var weekHeights: [Date: CGFloat]
    @Binding var mode: PlannerCalendarMode
    @Binding var dayOnly: Bool
    let showTasks: Bool
    let jumpRequest: Int
    let today: Date
    let tasks: [PlannerTask]
    let documentsByDay: [Date: [Note]]
    let canAdd: Bool
    let openDocument: (UUID) -> Void
    let reset: () -> Void
    let edit: (PlannerTask) -> Void
    let add: (Date, Bool) -> Void
    let move: (UUID, Date, PlannerDropTime) -> Bool
    let changeCompletion: (UUID) -> Void
    @ViewBuilder let calendarTaskList: (Date?, [PlannerTask]) -> TaskList

    @GestureState private var splitDrag: CGFloat = 0
    @GestureState private var weekDrag: WeekDrag?
    @State private var centerRequest = 0
    @State private var monthScrollAnchor: Date?
    @State private var hoveredWeek: Date?
    @State private var hoveredDay: Date?
    @State private var splitHovered = false
    @ObservedObject private var skins = SkinStore.shared
    private let calendar = Calendar.planner
    private let weekdays = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
    private var colors: SkinColors { skins.current.colors }
    private let weekDividerHeight: CGFloat = 10
    private let chipHeight: CGFloat = 18
    private let columnSpacing: CGFloat = 6
    private let monthHeaderHeight: CGFloat = 22
    private let cellPadding: CGFloat = 6
    private let chipSpacing: CGFloat = 3

    private var laneHeight: CGFloat { chipHeight + chipSpacing }
    private var listHidden: Bool { !showTasks || taskListHidden }

    private struct WeekDrag {
        let start: Date
        let delta: CGFloat
    }

    var body: some View {
        let ordered = tasks.sorted { $0.plannerPrecedes($1) }
        let scheduled = ordered.filter { $0.due != nil }
        let ranges = scheduled.filter { $0.endTime != nil && $0.hasValidEndTime }
        let byDay = Dictionary(grouping: scheduled) { calendar.startOfDay(for: $0.due ?? date) }
        VStack(spacing: 0) {
            navigation
                .padding(.bottom, 10)
            calendarSplit(ordered, byDay: byDay, ranges: ranges)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onChange(of: showTasks) { _, _ in
            if mode == .month { centerRequest += 1 }
        }
        .onChange(of: date) { _, day in centerMonth(on: day) }
        .onChange(of: jumpRequest) { _, _ in centerMonth(on: date) }
    }

    private var navigation: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                periodHeading.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                calendarOptions
                periodActions
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 7) {
                    periodHeading
                    Spacer(minLength: 0)
                    periodActions
                }
                calendarOptions
            }
        }
    }

    private var periodHeading: some View {
        Text(periodTitle)
            .font(.system(size: 19, weight: .semibold))
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }

    private var calendarOptions: some View {
        HStack(spacing: 2) {
            ForEach(PlannerCalendarMode.allCases) { choice in
                let title = choice.rawValue
                PlannerViewButton(title, selected: mode == choice, accessibility: "\(title)视图") {
                    mode = choice
                }
            }
        }
        .padding(3)
        .background(colors.raised.color, in: RoundedRectangle(cornerRadius: SkinMetrics.Radius.md, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SkinMetrics.Radius.md, style: .continuous)
                .strokeBorder(colors.hairline.color, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("日历范围")
        .fixedSize(horizontal: true, vertical: false)
    }

    private var periodActions: some View {
        let navShape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return HStack(spacing: 6) {
            if !listHidden {
                let positionAction = gridBelowTasks ? "互换日历与清单上下（日历移到上方）" : "互换日历与清单上下（日历移到下方）"
                Button { gridBelowTasks.toggle() } label: {
                    DesignGlyph.calSwap.icon(14.5)
                }
                .accessibilityLabel(positionAction)
                .help(positionAction)
                .buttonStyle(PrismIconButtonStyle(size: 28, bordered: true))
            }
            if showTasks {
                let toggleLabel = taskListHidden ? "显示清单" : "隐藏清单"
                let listVisible = !taskListHidden
                Button { taskListHidden.toggle() } label: {
                    DesignGlyph.calSplit.icon(14.5)
                }
                .buttonStyle(PrismIconButtonStyle(size: 28, active: listVisible, bordered: true))
                .accessibilityLabel(toggleLabel)
                .accessibilityAddTraits(listVisible ? .isSelected : [])
                .help(toggleLabel)
            }
            Button {
                reset()
                monthScrollAnchor = today
                centerRequest += 1
            } label: {
                DesignGlyph.calReset.icon(14)
            }
            .accessibilityLabel("恢复默认视图")
            .help("恢复默认视图")
            .buttonStyle(PrismIconButtonStyle(size: 28, bordered: true))

            HStack(spacing: 0) {
                Button { changePeriod(by: -1) } label: {
                    DesignGlyph.calPrev.icon(13)
                        .foregroundStyle(colors.ink2.color)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("上一个时段")
                .help("上一个时段")
                Rectangle()
                    .fill(colors.hairline.color)
                    .frame(width: 1, height: 14)
                Button { selectDay(today, filterTasks: true) } label: {
                    Text("今天")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(colors.ink.color)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("回到今天")
                Rectangle()
                    .fill(colors.hairline.color)
                    .frame(width: 1, height: 14)
                Button { changePeriod(by: 1) } label: {
                    DesignGlyph.calNext.icon(13)
                        .foregroundStyle(colors.ink2.color)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("下一个时段")
                .help("下一个时段")
            }
            .background(colors.canvas.color, in: navShape)
            .overlay {
                navShape.strokeBorder(colors.hairline.color, lineWidth: 1)
                    .allowsHitTesting(false)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var periodTitle: String {
        switch mode {
        case .month:
            date.formatted(.dateTime.year().month(.wide).locale(Locale(identifier: "zh_CN")))
        case .week:
            "\(dayTitle(visibleDays.first ?? date)) – \(dayTitle(visibleDays.last ?? date))"
        case .day: dayTitle(date)
        }
    }

    private var visibleDays: [Date] {
        let selected = calendar.startOfDay(for: date)
        let first = mode == .week ? calendar.dateInterval(of: .weekOfYear, for: selected)?.start ?? selected : selected
        return (0..<(mode == .day ? 1 : 7)).map { calendar.plannerAddingDays($0, to: first) }
    }

    private func changePeriod(by direction: Int) {
        let step = mode == .week ? direction * 7 : direction
        selectDay(calendar.date(byAdding: mode == .month ? .month : .day, value: step, to: date) ?? date)
    }

    private func selectDay(_ day: Date, filterTasks: Bool = false) {
        if filterTasks { dayOnly = true }
        if date == day { centerMonth(on: day) }
        else { date = day }
    }

    private func centerMonth(on day: Date) {
        guard mode == .month else { return }
        monthScrollAnchor = monthAnchor(for: day)
        centerRequest += 1
    }

    private func monthAnchor(for day: Date) -> Date {
        guard let anchor = monthScrollAnchor else { return day }
        let earliest = calendar.plannerAddingDays(-56, to: anchor)
        let latest = calendar.plannerAddingDays(57, to: anchor)
        return day >= earliest && day < latest ? anchor : day
    }

    private func dayTitle(_ date: Date) -> String {
        date.formatted(.dateTime.year().month(.abbreviated).day().locale(Locale(identifier: "zh_CN")))
    }

    private func calendarSplit(_ allTasks: [PlannerTask], byDay: [Date: [PlannerTask]],
                               ranges: [PlannerTask]) -> some View {
        let selected = calendar.startOfDay(for: date)
        let visibleTasks = dayOnly ? allTasks.filter { task in
            guard let start = task.due else { return false }
            return calendar.isDate(start, inSameDayAs: selected)
                || (start < selected && task.hasValidEndTime && task.endTime.map { $0 > selected } == true)
        } : allTasks

        return GeometryReader { geometry in
            let available = max(0, geometry.size.height - (listHidden ? 0 : 16))
            let base = calendarGridHeight(gridFraction * available, available: available)
            let height = listHidden ? available : calendarGridHeight(base + calendarDelta(splitDrag), available: available)
            let list = calendarTaskList(dayOnly ? selected : nil, visibleTasks)
                .frame(height: available - height)
            VStack(spacing: 0) {
                if !listHidden && gridBelowTasks {
                    list
                    calendarDivider(base: base, available: available)
                }
                calendarPane(selected: selected, byDay: byDay, ranges: ranges, height: height)
                if !listHidden && !gridBelowTasks {
                    calendarDivider(base: base, available: available)
                    list
                }
            }
        }
    }

    private func calendarPane(selected: Date, byDay: [Date: [PlannerTask]],
                              ranges: [PlannerTask], height: CGFloat) -> some View {
        Group {
            switch mode {
            case .month: monthGrid(selected: selected, byDay: byDay, ranges: ranges, height: height)
            case .week, .day: timeline(byDay)
            }
        }
        .frame(height: height)
    }

    private func monthGrid(selected: Date, byDay: [Date: [PlannerTask]],
                           ranges: [PlannerTask], height: CGFloat) -> some View {
        let anchor = monthAnchor(for: selected)
        let anchorWeek = calendar.dateInterval(of: .weekOfYear, for: anchor)?.start ?? anchor
        let starts = (-12...12).map { calendar.plannerAddingDays($0 * 7, to: anchorWeek) }
        let viewport = max(0, height - 20)
        let monthWeekCount = max(1, calendar.plannerMonthDays(containing: selected).count / 7)
        let defaultHeight = max(60, (viewport - 2) / CGFloat(monthWeekCount) - weekDividerHeight)
        let centerWeek = calendar.dateInterval(of: .weekOfYear, for: selected)?.start
        return VStack(spacing: 4) {
            HStack(spacing: 4) {
                ForEach(weekdays, id: \.self) {
                    Text($0).frame(maxWidth: .infinity)
                }
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(colors.ink3.color)
            .frame(height: 16)
            .padding(.horizontal, 1)
            ScrollViewReader { proxy in
                let monthScroll = ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(starts, id: \.self) { week in
                            let base = weekHeights[week] ?? defaultHeight
                            let delta = weekDrag?.start == week ? weekDrag?.delta ?? 0 : 0
                            let rowHeight = limitedWeekHeight(base + delta)
                            VStack(spacing: 0) {
                                monthWeek(week, selected: selected, byDay: byDay, ranges: ranges, height: rowHeight)
                                weekDivider(week, base: base, height: rowHeight)
                            }
                        }
                    }
                    .padding(1)
                }
                Group {
                    if #available(macOS 15, *) {
                        monthScroll.defaultScrollAnchor(.center, for: .initialOffset)
                    } else {
                        monthScroll
                    }
                }
                .task(id: centerRequest) {
                    guard let centerWeek else { return }
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    proxy.scrollTo(centerWeek, anchor: .center)
                }
                .onAppear {
                    monthScrollAnchor = anchor
                }
            }
        }
        .frame(height: height)
    }

    private func weekDivider(_ week: Date, base: CGFloat, height: CGFloat) -> some View {
        resizeBar(height: weekDividerHeight, gripWidth: 18, visible: hoveredWeek == week || weekDrag?.start == week)
            .onHover { inside in
                if inside { hoveredWeek = week }
                else if hoveredWeek == week { hoveredWeek = nil }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .updating($weekDrag) { value, state, _ in
                        state = WeekDrag(start: week, delta: value.translation.height)
                    }
                    .onEnded { value in
                        weekHeights[week] = limitedWeekHeight(base + value.translation.height)
                    }
            )
            .accessibilityLabel("调整\(dayTitle(week))起这一周的行高")
            .accessibilityValue("\(Int(height.rounded())) 点")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: weekHeights[week] = limitedWeekHeight(base + 16)
                case .decrement: weekHeights[week] = limitedWeekHeight(base - 16)
                @unknown default: break
                }
            }
    }

    private func limitedWeekHeight(_ height: CGFloat) -> CGFloat {
        min(max(height, 34), 320)
    }

    private func resizeBar(height: CGFloat, gripWidth: CGFloat, visible: Bool) -> some View {
        ZStack {
            Color.clear
            Rectangle().fill(colors.hairline.color).frame(height: 1)
                .opacity(visible ? 1 : 0)
            Capsule()
                .fill(colors.ink3.color.opacity(0.65))
                .frame(width: gripWidth, height: 3)
                .opacity(visible ? 1 : 0)
        }
        .frame(height: height)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            if case .active = phase { NSCursor.resizeUpDown.set() } else { NSCursor.arrow.set() }
        }
    }

    private func calendarDivider(base: CGFloat, available: CGFloat) -> some View {
        resizeBar(height: 16, gripWidth: 30, visible: splitHovered || splitDrag != 0)
        .onHover { splitHovered = $0 }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .updating($splitDrag) { value, state, _ in state = value.translation.height }
                .onEnded { value in
                    resizeCalendar(to: base + calendarDelta(value.translation.height), available: available)
                }
        )
        .accessibilityLabel("调整日历高度")
        .accessibilityValue(available > 0 ? Double(base / available).formatted(.percent.precision(.fractionLength(0))) : "")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: resizeCalendar(to: base + 32, available: available)
            case .decrement: resizeCalendar(to: base - 32, available: available)
            @unknown default: break
            }
        }
    }

    private func calendarDelta(_ verticalDelta: CGFloat) -> CGFloat {
        gridBelowTasks ? -verticalDelta : verticalDelta
    }

    private func calendarGridHeight(_ height: CGFloat, available: CGFloat) -> CGFloat {
        min(max(height, min(150, available * 0.5)), available - min(120, available * 0.35))
    }

    private func resizeCalendar(to height: CGFloat, available: CGFloat) {
        guard available > 0 else { return }
        gridFraction = calendarGridHeight(height, available: available) / available
    }

    private func monthWeek(_ week: Date, selected: Date, byDay: [Date: [PlannerTask]],
                           ranges: [PlannerTask], height: CGFloat) -> some View {
        let days = (0..<7).map { calendar.plannerAddingDays($0, to: week) }
        let spans = PlannerCalendarSpan.layout(tasks: ranges, days: days, calendar: calendar)
        let capacity = max(0, Int((height - cellPadding * 2 - monthHeaderHeight) / laneHeight))
        let laneCount = min(capacity, (spans.map(\.lane).max() ?? -1) + 1)
        let visible = spans.filter { $0.lane < laneCount }

        return HStack(spacing: columnSpacing) {
            ForEach(Array(days.enumerated()), id: \.element) { column, day in
                let items = byDay[day, default: []].filter { $0.endTime == nil || !$0.hasValidEndTime }
                let cellSpans = spans.filter { $0.columns.contains(column) }
                let reservedLanes = (cellSpans.filter { $0.lane < laneCount }.map(\.lane).max() ?? -1) + 1
                let hiddenSpans = cellSpans.count { $0.lane >= laneCount }
                monthCell(day, selected: selected, items: items, height: height, reservedLanes: reservedLanes,
                          previewCount: capacity - reservedLanes, hiddenSpans: hiddenSpans)
            }
        }
        .overlay(alignment: .topLeading) {
            if !visible.isEmpty {
                spanStrip(visible, columnCount: days.count, height: CGFloat(laneCount) * laneHeight)
                    .padding(.top, cellPadding + monthHeaderHeight + chipSpacing)
            }
        }
    }

    private func spanStrip(_ spans: [PlannerCalendarSpan], columnCount: Int, height: CGFloat) -> some View {
        GeometryReader { geometry in
            let columnWidth = max(0, (geometry.size.width - CGFloat(columnCount - 1) * columnSpacing) / CGFloat(columnCount))
            let step = columnWidth + columnSpacing
            ForEach(spans) { span in
                let width = CGFloat(span.columns.count) * step - columnSpacing - 2 * cellPadding
                spanBar(span)
                    .frame(width: max(0, width))
                    .offset(x: CGFloat(span.columns.lowerBound) * step + cellPadding, y: CGFloat(span.lane) * laneHeight)
            }
        }
        .frame(height: height)
    }

    private func spanBar(_ span: PlannerCalendarSpan) -> some View {
        let task = span.task
        let done = task.completedAt != nil
        let tint = task.priority == .none ? colors.accent.color : task.priority.plannerColor
        let shape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.xs, style: .continuous)
        return calendarTaskActions(HStack(spacing: 4) {
            completionButton(task)
            Button { edit(task) } label: {
                HStack(spacing: 4) {
                    if span.continuesBefore {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(done ? colors.ink3.color : colors.ink2.color)
                            .accessibilityHidden(true)
                    }
                    Text(task.title)
                        .strikethrough(done, color: colors.ink3.color)
                        .foregroundStyle(done ? colors.ink3.color : colors.ink.color)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                    if span.continuesAfter {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(done ? colors.ink3.color : colors.ink2.color)
                            .accessibilityHidden(true)
                    }
                }
                .font(.system(size: 10.5, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: chipHeight, maxHeight: chipHeight, alignment: .leading)
                .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, 4)
        .frame(height: chipHeight)
        .background(done ? colors.raised.color : tint.opacity(0.18), in: shape)
        .overlay {
            shape.strokeBorder(done ? colors.hairline.color : tint.opacity(0.32), lineWidth: 0.75)
                .allowsHitTesting(false)
        },
        task: task, allowsDrag: !span.continuesBefore)
    }

    private func monthCell(_ day: Date, selected: Date, items: [PlannerTask], height: CGFloat,
                           reservedLanes: Int, previewCount: Int, hiddenSpans: Int) -> some View {
        let components = calendar.dateComponents([.month, .day], from: day)
        let number = components.day ?? 1
        let isMonthStart = number == 1
        let isHighlighted = day == today || day == selected
        let dateLabel = isMonthStart ? "\(components.month ?? 1)月1日" : String(number)
        let dateFont: Font = isMonthStart
            ? .system(size: 12.5, weight: .semibold).monospacedDigit()
            : .system(size: 11.5, weight: isHighlighted ? .semibold : .medium).monospacedDigit()
        let dateColor = isHighlighted ? colors.accent.color : isMonthStart ? colors.ink.color : colors.ink2.color
        let documents = documentsByDay[day, default: []]
        let taskCapacity = !documents.isEmpty && previewCount > 1 ? previewCount - 1 : previewCount
        let documentCapacity = max(0, previewCount - min(items.count, taskCapacity))
        let overflow = max(0, items.count - taskCapacity) + max(0, documents.count - documentCapacity) + hiddenSpans
        let isHovered = hoveredDay == day
        return VStack(alignment: .leading, spacing: chipSpacing) {
            HStack(spacing: 4) {
                Button { selectDay(day, filterTasks: true) } label: {
                    if day == today && !isMonthStart {
                        Text(dateLabel)
                            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(colors.accentInk)
                            .frame(width: 22, height: 22)
                            .background(colors.accent.color, in: Circle())
                    } else {
                        Text(dateLabel)
                            .font(dateFont)
                            .foregroundStyle(dateColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("查看\(dayTitle(day))")
                .calendarDateClicks(select: { selectDay(day, filterTasks: true) },
                                    create: { addInGrid(day, hour: 9) })
                Spacer(minLength: 0)
                Button { addInGrid(day, hour: 9) } label: {
                    DesignGlyph.plus.icon(11)
                        .foregroundStyle(colors.accent.color)
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.xs, style: .continuous))))
                .opacity(isHovered ? 1 : 0)
                .animation(.easeOut(duration: 0.12), value: isHovered)
                .accessibilityLabel("新建\(dayTitle(day))任务")
                .help("新建\(dayTitle(day))任务")
                .disabled(!canAdd)
                if overflow > 0 {
                    Button {
                        selectDay(day, filterTasks: true)
                        mode = .day
                    } label: {
                        Text("+\(overflow)").foregroundStyle(colors.ink3.color)
                            .font(.system(size: 9).monospacedDigit())
                            .padding(.horizontal, 3)
                            .frame(height: 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: SkinMetrics.Radius.xs, style: .continuous))))
                    .accessibilityLabel("查看\(dayTitle(day))的全部日历项目")
                }
            }
            .frame(height: monthHeaderHeight)
            VStack(spacing: chipSpacing) {
                ForEach(items.prefix(taskCapacity)) { task in
                    chip(task, showTime: false)
                }
                ForEach(documents.prefix(documentCapacity)) { note in
                    documentChip(note)
                }
            }
            .offset(y: CGFloat(reservedLanes) * laneHeight)
        }
        .padding(cellPadding)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: height, alignment: .topLeading)
        .background {
            let shape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous)
            Button { selectDay(day, filterTasks: true) } label: {
                shape.fill(day == selected ? colors.accentSoft.color : (isHovered ? colors.raised.color : colors.canvas.color))
                    .contentShape(shape)
            }
            .buttonStyle(.plain)
            .calendarDateClicks(select: { selectDay(day, filterTasks: true) },
                                create: { addInGrid(day, hour: 9) })
            .accessibilityHidden(true)
        }
        .overlay {
            RoundedRectangle(cornerRadius: SkinMetrics.Radius.sm, style: .continuous)
                .strokeBorder(day == selected ? colors.accent.color.opacity(0.55) : (isHovered ? colors.separatorStrong.color : colors.hairline.color), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .onHover { inside in
            if inside { hoveredDay = day }
            else if hoveredDay == day { hoveredDay = nil }
        }
        .contentShape(Rectangle())
        .opacity(isMonthStart || calendar.isDate(day, equalTo: selected, toGranularity: .month) ? 1 : 0.6)
        .dropDestination(for: PlannerTaskDrag.self) { items, _ in
            guard let item = items.first, move(item.id, day, .preserve) else { return false }
            date = day
            return true
        }
        .contextMenu { Button("新建当日任务") { addInGrid(day, hour: 9) }.disabled(!canAdd) }
    }

    private func timeline(_ byDay: [Date: [PlannerTask]]) -> some View {
        let days = visibleDays
        let spans = PlannerCalendarSpan.layout(tasks: tasks.filter { task in
            guard let start = task.due, let end = task.endTime else { return false }
            return end > calendar.plannerAddingDays(1, to: calendar.startOfDay(for: start))
        }, days: days, calendar: calendar)
        let spanHeight = CGFloat((spans.map(\.lane).max() ?? -1) + 1) * laneHeight
        let stripTasks = Set(spans.map(\.id))
        let byHour = byDay.mapValues { items in
            Dictionary(grouping: items.filter { !stripTasks.contains($0.id) }) { task in
                task.timed ? task.due.map { calendar.component(.hour, from: $0) } ?? -1 : -1
            }
        }
        return VStack(spacing: 3) {
            HStack(spacing: 4) {
                Color.clear.frame(width: 42, height: 1).accessibilityHidden(true)
                ForEach(days, id: \.self) { day in
                    Button { selectDay(day, filterTasks: true) } label: {
                        Text(day.formatted(.dateTime.month().day().weekday(.abbreviated)))
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 24)
                            .background(calendar.isDate(date, inSameDayAs: day) ? colors.accentSoft.color : .clear,
                                        in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(day == today ? colors.accent.color : colors.ink2.color)
                    .calendarDateClicks(select: { selectDay(day, filterTasks: true) },
                                        create: { addInGrid(day, hour: 9) })
                    .dropDestination(for: PlannerTaskDrag.self) { items, _ in
                        guard let item = items.first, move(item.id, day, .preserve) else { return false }
                        date = day
                        return true
                    }
                }
            }
            if !spans.isEmpty {
                ScrollView {
                    spanStrip(spans, columnCount: days.count, height: spanHeight)
                }
                .frame(height: min(spanHeight, 5 * laneHeight))
                .padding(.leading, 42 + columnSpacing)
            }
            let allDayHeight = timelineRowHeight(-1, days: days, byHour: byHour)
            ScrollView {
                timeRow(-1, days: days, byHour: byHour)
            }
            .frame(height: min(allDayHeight, 120))
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(0..<24) { hour in
                            timeRow(hour, days: days, byHour: byHour).id(hour)
                        }
                    }
                }
                .onAppear {
                    let first = days.compactMap { day in byHour[day]?.keys.filter { $0 >= 0 }.min() }.min() ?? 8
                    proxy.scrollTo(min(8, first), anchor: .top)
                }
            }
        }
    }

    private func timelineRowHeight(_ hour: Int, days: [Date], byHour: [Date: [Int: [PlannerTask]]]) -> CGFloat {
        let stackCount = days.map { day in
            (byHour[day]?[hour]?.count ?? 0) + (hour < 0 ? documentsByDay[day, default: []].count : 0)
        }.max() ?? 0
        return max(32, CGFloat(stackCount) * 24 + 6)
    }

    private func timeRow(_ hour: Int, days: [Date], byHour: [Date: [Int: [PlannerTask]]]) -> some View {
        let height = timelineRowHeight(hour, days: days, byHour: byHour)
        return HStack(alignment: .top, spacing: 4) {
            Text(hour < 0 ? "全天" : String(format: "%02d:00", hour))
                .font(.caption.monospacedDigit())
                .foregroundStyle(colors.ink3.color)
                .frame(width: 42, alignment: .trailing)
                .padding(.top, 5)
            ForEach(days, id: \.self) { day in
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(byHour[day]?[hour] ?? []) { task in
                        chip(task, showTime: hour >= 0)
                    }
                    if hour < 0 {
                        ForEach(documentsByDay[day, default: []]) { note in
                            documentChip(note)
                        }
                    }
                }
                .padding(3)
                .frame(maxWidth: .infinity)
                .frame(height: height, alignment: .topLeading)
                .background {
                    addSurface(day, hour: hour, fill: colors.raised.color.opacity(0.6), radius: 4)
                }
                .contentShape(Rectangle())
                .dropDestination(for: PlannerTaskDrag.self) { items, _ in
                    guard let item = items.first, move(item.id, day, hour < 0 ? .allDay : .hour(hour)) else { return false }
                    date = day
                    return true
                }
                .contextMenu {
                    Button(hour < 0 ? "新建全天任务" : "新建任务") { addInGrid(day, hour: hour) }
                        .disabled(!canAdd)
                }
            }
        }
    }

    private func addSurface(_ day: Date, hour: Int, fill: Color, radius: CGFloat) -> some View {
        let time = hour < 0 ? "全天" : String(format: "%02d:00", hour)
        let label = "新建\(dayTitle(day))\(time)任务"
        let shape = RoundedRectangle(cornerRadius: radius)
        return Button { addInGrid(day, hour: hour) } label: {
            shape.fill(fill).contentShape(shape)
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(shape)))
        .calendarDateClicks(select: { addInGrid(day, hour: hour) },
                            create: { addInGrid(day, hour: hour) })
        .accessibilityLabel(label)
        .help(label)
        .disabled(!canAdd)
    }

    private func addInGrid(_ day: Date, hour: Int) {
        guard canAdd else { return }
        if hour < 0 {
            date = day
            add(day, false)
        } else if let time = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day),
                  calendar.isDate(time, inSameDayAs: day) {
            date = day
            add(time, true)
        }
    }

    private func completionButton(_ task: PlannerTask) -> some View {
        let done = task.completedAt != nil
        let ringColor: Color = task.priority == .none ? colors.ink3.color : task.priority.plannerColor
        return Button { changeCompletion(task.id) } label: {
            Group {
                if done {
                    DesignGlyph.ringDone.icon(12)
                        .foregroundStyle(colors.accent.color)
                } else {
                    DesignGlyph.ringOpen.icon(12)
                        .foregroundStyle(ringColor)
                }
            }
            .frame(width: 14, height: chipHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canAdd)
        .help(done ? "恢复为待办" : "完成待办")
        .accessibilityLabel(done ? "恢复为待办：\(task.title)" : "完成待办：\(task.title)")
    }

    private func chip(_ task: PlannerTask, showTime: Bool) -> some View {
        let done = task.completedAt != nil
        let tint = task.priority == .none ? colors.accent.color : task.priority.plannerColor
        let shape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.xs, style: .continuous)
        return calendarTaskActions(HStack(spacing: 4) {
            completionButton(task)
            Button { edit(task) } label: {
                HStack(spacing: 3) {
                    if showTime, let due = task.due {
                        Text(due.formatted(date: .omitted, time: .shortened))
                            .monospacedDigit()
                            .foregroundStyle(done ? colors.ink3.color : colors.ink2.color)
                    }
                    Text(task.title)
                        .strikethrough(done, color: colors.ink3.color)
                        .foregroundStyle(done ? colors.ink3.color : colors.ink.color)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .font(.system(size: 10.5, weight: .regular))
                .frame(maxWidth: .infinity, minHeight: chipHeight, maxHeight: chipHeight, alignment: .leading)
                .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, 4)
        .frame(height: chipHeight)
        .background(done ? colors.raised.color : tint.opacity(0.13), in: shape)
        .overlay {
            shape.strokeBorder(done ? colors.hairline.color : tint.opacity(0.24), lineWidth: 0.75)
                .allowsHitTesting(false)
        }, task: task)
    }

    private func documentChip(_ note: Note) -> some View {
        let shape = RoundedRectangle(cornerRadius: SkinMetrics.Radius.xs, style: .continuous)
        return Button { openDocument(note.id) } label: {
            HStack(spacing: 4) {
                DesignGlyph.doc.icon(11)
                    .foregroundStyle(colors.accent.color)
                Text(note.name)
                    .font(.system(size: 10.5))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 5)
            .frame(maxWidth: .infinity, minHeight: chipHeight, maxHeight: chipHeight, alignment: .leading)
            .background(colors.accentSoft.color, in: shape)
            .contentShape(shape)
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(shape)))
        .foregroundStyle(colors.ink.color)
        .help(note.name)
        .accessibilityLabel("打开文档：\(note.name)")
    }

    @ViewBuilder private func calendarTaskActions<V: View>(_ view: V, task: PlannerTask, allowsDrag: Bool = true) -> some View {
        let done = task.completedAt != nil
        let label = view
        .buttonStyle(.plain)
        .help(task.endTime == nil ? task.title : [task.title, task.scheduleLabel].compactMap { $0 }.joined(separator: "\n"))
        .prismContextMenu {
            [
                .item(title: done ? "恢复为待办" : "标为完成", designGlyph: done ? .calReset : .ringDone) { changeCompletion(task.id) },
                .item(title: "编辑任务…", designGlyph: .tbPrompt) { edit(task) }
            ]
        }
        if task.completedAt == nil && allowsDrag {
            label.draggable(PlannerTaskDrag(id: task.id))
        } else {
            label
        }
    }
}

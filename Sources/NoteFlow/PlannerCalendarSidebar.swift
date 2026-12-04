import SwiftUI

struct PlannerCalendarSidebar: View {
    @Binding var date: Date
    @Binding var mode: PlannerCalendarMode
    @Binding var dayOnly: Bool
    @Binding var showTasks: Bool
    @Binding var showDocuments: Bool
    @Binding var showCompleted: Bool
    let tasks: [PlannerTask]
    let documentDays: Set<Date>
    let recenter: () -> Void
    let createTask: (Date) -> Void

    @State private var browsingMonth: Date?
    @State private var dateDraft = Date()
    @State private var showingJump = false
    @AppStorage("planner.calendarLayersCollapsed") private var layersCollapsed = false
    @ObservedObject private var skins = SkinStore.shared
    private let calendar = Calendar.planner
    private let locale = Locale(identifier: "zh_CN")
    private let weekdays = ["一", "二", "三", "四", "五", "六", "日"]
    private let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 0), count: 7)
    private var colors: SkinColors { skins.current.colors }
    private var month: Date { browsingMonth ?? monthStart(for: date) }

    var body: some View {
        TimelineView(.everyMinute) { clock in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    miniCalendar(today: calendar.startOfDay(for: clock.date))
                    calendarLayerCard
                }
                .padding(.horizontal, 12)
                .padding(.top, 2)
                .padding(.bottom, 12)
            }
            .defaultScrollAnchor(.top)
        }
        .onChange(of: date) { _, newDate in browsingMonth = monthStart(for: newDate) }
    }

    private var calendarLayerCard: some View {
        let headerShape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    layersCollapsed.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Text("图层")
                        .font(.system(size: SkinMetrics.sectionFont, weight: .semibold))
                        .tracking(0.35)
                    Spacer(minLength: 0)
                    (layersCollapsed ? SidebarGlyph.chevronRight : SidebarGlyph.chevronDown).icon(12.5)
                }
                .foregroundStyle(colors.ink3.color)
                .padding(.horizontal, 6)
                .frame(height: 24)
                .contentShape(headerShape)
            }
            .buttonStyle(SkinActionStyle(shape: AnyShape(headerShape)))
            .accessibilityLabel("图层")
            .accessibilityValue(layersCollapsed ? "已折叠" : "已展开")
            .accessibilityAddTraits(.isHeader)
            .help(layersCollapsed ? "展开图层" : "折叠图层")

            if !layersCollapsed {
                VStack(alignment: .leading, spacing: 2) {
                    Toggle(isOn: $showTasks) {
                        HStack(spacing: 8) {
                            SidebarGlyph.todo.icon(14)
                                .foregroundStyle(colors.ink3.color)
                            Text("待办任务")
                        }
                    }
                    Toggle(isOn: $showDocuments) {
                        HStack(spacing: 8) {
                            DesignGlyph.doc.icon(14)
                                .foregroundStyle(colors.ink3.color)
                            Text("关联文档")
                        }
                    }
                    Toggle(isOn: $showCompleted) {
                        HStack(spacing: 8) {
                            DesignGlyph.ringDone.icon(14)
                                .foregroundStyle(colors.ink3.color)
                            Text("已完成")
                        }
                    }
                    .disabled(!showTasks)
                }
                .toggleStyle(CalendarLayerToggleStyle())
            }
        }
    }

    private func miniCalendar(today: Date) -> some View {
        let days = calendar.plannerMonthDays(containing: month)
        let scheduled = tasks.compactMap { task -> (start: Date, end: Date?)? in
            guard let due = task.due else { return nil }
            return (calendar.startOfDay(for: due), task.hasValidEndTime ? task.endTime : nil)
        }
        let monthTitle = month.formatted(.dateTime.year().month(.wide).locale(locale))

        return VStack(spacing: 10) {
            HStack(spacing: 2) {
                Button {
                    dateDraft = date
                    showingJump = true
                } label: {
                    HStack(spacing: 3) {
                        Text(monthTitle)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(colors.ink.color)
                            .lineLimit(1)
                        DesignGlyph.chevronDown.icon(11)
                            .foregroundStyle(colors.ink3.color)
                    }
                    .padding(.horizontal, 4)
                    .frame(height: 24)
                }
                .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 6, style: .continuous))))
                .layoutPriority(1)
                .accessibilityLabel("跳转到日期")
                .accessibilityValue(monthTitle)
                .help("跳转到日期")
                .popover(isPresented: $showingJump, arrowEdge: .bottom) { dateJump }
                Spacer(minLength: 2)
                Button("今天") {
                    dayOnly = true
                    select(today)
                }
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(colors.accent.color)
                .padding(.horizontal, 6)
                .frame(height: 22)
                .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 6, style: .continuous))))
                .accessibilityLabel("小日历回到今天")
                monthArrow(-1, glyph: .calPrev, title: "小日历上个月")
                monthArrow(1, glyph: .calNext, title: "小日历下个月")
            }
            VStack(spacing: 4) {
                LazyVGrid(columns: columns, spacing: 0) {
                    ForEach(weekdays, id: \.self) { weekday in
                        Text(weekday)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(colors.ink3.color)
                            .frame(maxWidth: .infinity)
                            .frame(height: 20)
                            .accessibilityHidden(true)
                    }
                }
                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(days, id: \.self) { day in
                        let hasContent = documentDays.contains(day) || scheduled.contains {
                            $0.start == day || ($0.start < day && $0.end.map { $0 > day } == true)
                        }
                        dayButton(day, today: today, hasContent: hasContent)
                    }
                }
            }
            Rectangle()
                .fill(colors.hairline.color)
                .frame(height: 1)
                .padding(.top, 4)
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("小日历")
    }

    private var dateJump: some View {
        VStack(alignment: .leading, spacing: 10) {
            DatePicker("跳转到日期", selection: $dateDraft, displayedComponents: .date)
                .datePickerStyle(.field)
                .environment(\.locale, locale)
                .environment(\.calendar, calendar)
            HStack {
                Spacer()
                Button("取消") { showingJump = false }
                Button("前往") {
                    select(dateDraft)
                    showingJump = false
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(12)
    }

    private func monthArrow(_ direction: Int, glyph: DesignGlyph, title: String) -> some View {
        let arrowShape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        return Button {
            browsingMonth = calendar.date(byAdding: .month, value: direction, to: month)
        } label: {
            glyph.icon(12.5)
                .foregroundStyle(colors.ink2.color)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(arrowShape)))
        .accessibilityLabel(title)
        .help(title)
    }

    private func dayButton(_ day: Date, today: Date, hasContent: Bool) -> some View {
        let selected = calendar.isDate(day, inSameDayAs: date)
        let currentMonth = calendar.isDate(day, equalTo: month, toGranularity: .month)
        let isToday = day == today
        let badgeShape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        let cellShape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return Button { select(day) } label: {
            VStack(spacing: 2) {
                Text("\(calendar.component(.day, from: day))")
                    .font(.system(size: 11.5, weight: selected || isToday ? .semibold : .regular).monospacedDigit())
                    .foregroundStyle(selected ? colors.accentInk :
                        isToday ? colors.accent.color : currentMonth ? colors.ink.color : colors.ink3.color.opacity(0.65))
                    .frame(width: 24, height: 24)
                    .background(selected ? colors.accent.color : isToday ? colors.accentSoft.color : .clear, in: badgeShape)
                Circle()
                    .fill(hasContent ? (selected ? colors.accent.color : colors.accent.color.opacity(0.85)) : .clear)
                    .frame(width: 3.5, height: 3.5)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .contentShape(cellShape)
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(cellShape), mutedHover: selected))
        .calendarDateClicks(select: { select(day) }, create: {
            select(day)
            createTask(day)
        })
        .contextMenu { Button("打开日视图") { openDay(day) } }
        .accessibilityLabel(day.formatted(.dateTime.year().month().day().locale(locale)))
        .accessibilityValue(isToday ? "今天" : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func monthStart(for day: Date) -> Date {
        calendar.dateInterval(of: .month, for: day)?.start ?? day
    }

    private func select(_ day: Date) {
        let selectedDay = calendar.startOfDay(for: day)
        browsingMonth = monthStart(for: selectedDay)
        if date == selectedDay { recenter() }
        else { date = selectedDay }
    }

    private func openDay(_ day: Date) {
        mode = .day
        select(day)
    }
}

extension View {
    func calendarDateClicks(select: @escaping () -> Void, create: @escaping () -> Void) -> some View {
        highPriorityGesture(
            TapGesture(count: 2).onEnded { create() }
                .exclusively(before: TapGesture().onEnded { select() }),
            including: .all
        )
    }
}

private struct CalendarLayerToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        CalendarLayerToggleRow(configuration: configuration)
    }

    private struct CalendarLayerToggleRow: View {
        @ObservedObject private var skins = SkinStore.shared
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovered = false
        let configuration: Configuration

        var body: some View {
            let colors = skins.current.colors
            let rowShape = RoundedRectangle(cornerRadius: 7, style: .continuous)
            let boxShape = RoundedRectangle(cornerRadius: 4.5, style: .continuous)
            Button {
                configuration.isOn.toggle()
            } label: {
                HStack(spacing: 8) {
                    configuration.label
                        .font(.system(size: 12.5))
                        .foregroundStyle(isEnabled ? colors.ink.color : colors.ink3.color.opacity(0.6))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    ZStack {
                        boxShape
                            .fill(configuration.isOn ? colors.accent.color : colors.raised.color)
                        if !configuration.isOn {
                            boxShape
                                .strokeBorder(colors.separatorStrong.color, lineWidth: 1.25)
                        }
                        if configuration.isOn {
                            DesignGlyph.check.icon(10)
                                .foregroundStyle(colors.accentInk)
                        }
                    }
                    .frame(width: 16, height: 16)
                    .opacity(isEnabled ? 1 : 0.45)
                }
                .padding(.horizontal, 8)
                .frame(height: 30)
                .background(hovered && isEnabled ? colors.ink.color.opacity(0.045) : .clear, in: rowShape)
                .contentShape(rowShape)
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.12), value: hovered)
        }
    }
}


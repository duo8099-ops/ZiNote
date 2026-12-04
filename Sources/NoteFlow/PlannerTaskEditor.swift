import SwiftUI

struct PlannerTaskEditor: View {
    @ObservedObject private var skins = SkinStore.shared
    @Environment(\.dismiss) private var dismiss
    @FocusState private var titleFocused: Bool
    @State private var task: PlannerTask
    let lists: [PlannerList]
    let notes: [Note]
    let save: (PlannerTask) -> Bool
    private let allowsCollapsingDetails: Bool
    @State private var detailsExpanded: Bool
    @State private var selectNote = false
    @State private var saveFailed = false

    init(task: PlannerTask, lists: [PlannerList], notes: [Note],
         startsWithCollapsedDetails: Bool, save: @escaping (PlannerTask) -> Bool) {
        _task = State(initialValue: task)
        self.lists = lists
        self.notes = notes
        self.save = save
        allowsCollapsingDetails = startsWithCollapsedDetails
        _detailsExpanded = State(initialValue: !startsWithCollapsedDetails)
    }

    private var colors: SkinColors { skins.current.colors }
    private var calendar: Calendar { .planner }

    private var pickedDate: Binding<Date> {
        Binding(get: { task.due ?? calendar.startOfDay(for: Date()) }, set: { date in
            if let old = task.due, !calendar.isDate(old, inSameDayAs: date) { task.monthlyDay = nil }
            task.reschedule(to: task.timed ? date : calendar.startOfDay(for: date), timed: task.timed)
        })
    }

    private var selectedListTitle: String {
        guard let id = task.listID else { return "收集箱" }
        return lists.first { $0.id == id }?.title ?? "收集箱"
    }

    private var canSave: Bool {
        !task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && task.hasValidEndTime
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Text(detailsExpanded ? "任务详情" : "任务")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(colors.ink.color)
                    Spacer()
                }

                entryCard

                if detailsExpanded {
                    detailsCards
                }

                if !task.hasValidEndTime {
                    Text("结束时间须晚于开始时间。")
                        .foregroundStyle(.red)
                        .font(.callout)
                } else if saveFailed {
                    Text("任务未保存。请检查待办数据是否可写。")
                        .foregroundStyle(.red)
                        .font(.callout)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, detailsExpanded ? 16 : 14)

            if detailsExpanded {
                Rectangle()
                    .fill(colors.hairline.color)
                    .frame(height: 1)
            }

            HStack(spacing: 8) {
                if allowsCollapsingDetails {
                    Button {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            detailsExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            DesignGlyph.chevronDown.icon(12.5)
                                .rotationEffect(.degrees(detailsExpanded ? 180 : 0))
                            Text(detailsExpanded ? "收起详情" : "更多选项")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .foregroundStyle(detailsExpanded ? colors.accent.color : colors.ink2.color)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(
                            detailsExpanded ? colors.accentSoft.color : colors.raised.color,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(detailsExpanded ? colors.accent.color.opacity(0.22) : colors.hairline.color, lineWidth: 1)
                                .allowsHitTesting(false)
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 8, style: .continuous)), mutedHover: detailsExpanded))
                    .help(detailsExpanded ? "收起详情" : "展开日期、清单、优先级与备注")
                    .accessibilityLabel(detailsExpanded ? "收起详情" : "展开更多选项")
                }
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(PrismButtonStyle(prominent: false, height: 30, horizontalPadding: 14, fontSize: 12.5))
                    .keyboardShortcut(.cancelAction)
                Button("保存") {
                    if save(task) { dismiss() } else { saveFailed = true }
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(PrismButtonStyle(prominent: true, height: 30, horizontalPadding: 16, fontSize: 12.5))
                .disabled(!canSave)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .frame(width: 452)
        .background(colors.canvas.color)
        .foregroundStyle(colors.ink.color)
        .onAppear { titleFocused = true }
        .onChange(of: task.recurrence) { _, _ in task.monthlyDay = nil }
        .sheet(isPresented: $selectNote) {
            NoteSearchSheet(notes: notes, recent: notes.map(\.id), location: { _ in "" },
                            title: "关联笔记", titleOnly: true) { result in
                task.noteID = result.id
                selectNote = false
            }
        }
    }

    private var entryCard: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                DesignGlyph.plus.icon(14)
                    .foregroundStyle(colors.accent.color)
                    .accessibilityHidden(true)
                TextField("添加待办", text: $task.title)
                    .font(.system(size: 14, weight: .regular))
                    .textFieldStyle(.plain)
                    .focused($titleFocused)
                    .accessibilityLabel("添加待办")
            }
            .padding(.horizontal, 12)
            .frame(height: 44)

            if detailsExpanded {
                Rectangle()
                    .fill(colors.hairline.color)
                    .frame(height: 1)
                    .padding(.horizontal, 12)
                ZStack(alignment: .topLeading) {
                    if task.details.isEmpty {
                        Text("备注")
                            .font(.system(size: 13))
                            .foregroundStyle(colors.ink3.color)
                            .padding(.top, 9)
                            .padding(.leading, 14)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $task.details)
                        .font(.system(size: 13))
                        .foregroundStyle(colors.ink.color)
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .frame(height: 60)
                        .accessibilityLabel("备注")
                }
            }
        }
        .background(colors.raised.color, in: shape)
        .overlay {
            shape.strokeBorder(colors.hairline.color, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var detailsCards: some View {
        VStack(spacing: 10) {
            // Card 1: Schedule
            propCard {
                propRow(label: "日期", icon: { SidebarGlyph.calendar.icon(14) }) {
                    if task.due != nil {
                        HStack(spacing: 6) {
                            DatePicker("", selection: pickedDate, displayedComponents: .date)
                                .labelsHidden()
                                .datePickerStyle(.compact)
                                .controlSize(.small)
                            timeModeSegment
                            clearButton("清除日期") {
                                task.reschedule(to: nil, timed: false)
                                task.recurrence = .never
                                task.monthlyDay = nil
                            }
                        }
                    } else {
                        Button("+ 设置日期") {
                            task.reschedule(to: calendar.startOfDay(for: Date()), timed: false)
                        }
                        .buttonStyle(PrismButtonStyle(height: 26, horizontalPadding: 10, fontSize: 12))
                    }
                }

                if task.due != nil && task.timed, let start = task.due {
                    propDivider
                    propRow(label: "时间", icon: { DesignGlyph.clock.icon(14) }) {
                        HStack(spacing: 6) {
                            DatePicker("", selection: pickedDate, displayedComponents: .hourAndMinute)
                                .labelsHidden()
                                .datePickerStyle(.compact)
                                .controlSize(.small)
                            if task.endTime != nil {
                                let end = Binding(get: { task.endTime ?? start }, set: { task.endTime = $0 })
                                Text("→")
                                    .font(.system(size: 12))
                                    .foregroundStyle(colors.ink3.color)
                                DatePicker("", selection: end, displayedComponents: [.date, .hourAndMinute])
                                    .labelsHidden()
                                    .datePickerStyle(.compact)
                                    .controlSize(.small)
                                clearButton("移除结束时间") {
                                    task.endTime = nil
                                }
                            } else {
                                Button("+ 结束时间") {
                                    task.endTime = start.addingTimeInterval(3600)
                                }
                                .buttonStyle(PrismButtonStyle(height: 26, horizontalPadding: 9, fontSize: 12))
                            }
                        }
                    }
                }

                if task.due != nil {
                    propDivider
                    propRow(label: "重复", icon: { DesignGlyph.repeatIcon.icon(14) }) {
                        PrismMenuButton(
                            edge: .bottom,
                            alignTrailing: true,
                            entries: {
                                PlannerRepeat.allCases.map { item in
                                    .item(title: item.title, checked: task.recurrence == item) {
                                        task.recurrence = item
                                    }
                                }
                            }
                        ) {
                            quietSelectLabel(task.recurrence.title)
                        }
                        .accessibilityLabel("重复：\(task.recurrence.title)")
                    }
                }
            }

            // Card 2: Attributes
            propCard {
                propRow(label: "清单", icon: { DesignGlyph.inbox.icon(14) }) {
                    PrismMenuButton(
                        edge: .bottom,
                        alignTrailing: true,
                        entries: { listEntries }
                    ) {
                        quietSelectLabel(selectedListTitle)
                    }
                    .accessibilityLabel("清单：\(selectedListTitle)")
                }
                propDivider
                propRow(label: "优先级", icon: { DesignGlyph.flag.icon(14) }) {
                    prioritySegment
                }
                propDivider
                propRow(label: "关联笔记", icon: { DesignGlyph.doc.icon(14) }) {
                    HStack(spacing: 6) {
                        Button {
                            selectNote = true
                        } label: {
                            HStack(spacing: 5) {
                                DesignGlyph.doc.icon(13)
                                    .foregroundStyle(task.noteID != nil ? colors.accent.color : colors.ink3.color)
                                Text(linkedNoteName)
                                    .font(.system(size: 12, weight: .regular))
                                    .foregroundStyle(task.noteID != nil ? colors.ink.color : colors.ink3.color)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .frame(maxWidth: 165, alignment: .leading)
                            }
                            .padding(.horizontal, 9)
                            .frame(height: 27)
                            .background(colors.canvas.color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(colors.hairline.color, lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                        if task.noteID != nil {
                            clearButton("移除笔记关联") { task.noteID = nil }
                        }
                    }
                }
            }
        }
    }

    private var listEntries: [PrismMenuEntry] {
        var items: [PrismMenuEntry] = [
            .item(title: "收集箱", designGlyph: .inbox, checked: task.listID == nil) { task.listID = nil }
        ]
        if !lists.isEmpty {
            items.append(.divider)
            for list in lists {
                items.append(.item(title: list.title, designGlyph: .tdList, checked: task.listID == list.id) {
                    task.listID = list.id
                })
            }
        }
        return items
    }

    private var timeModeSegment: some View {
        let bg = RoundedRectangle(cornerRadius: 7, style: .continuous)
        return HStack(spacing: 2) {
            segButton("全天", active: !task.timed) { setTimed(false) }
            segButton("时段", active: task.timed) { setTimed(true) }
        }
        .padding(2)
        .background(colors.ink.color.opacity(0.05), in: bg)
    }

    private var prioritySegment: some View {
        let bg = RoundedRectangle(cornerRadius: 7.5, style: .continuous)
        return HStack(spacing: 2) {
            ForEach(PlannerPriority.allCases, id: \.self) { level in
                let active = task.priority == level
                Button {
                    task.priority = level
                } label: {
                    HStack(spacing: 4) {
                        if level != .none {
                            Circle()
                                .fill(level.plannerColor)
                                .frame(width: 6, height: 6)
                        }
                        Text(level.title)
                            .font(.system(size: 12, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? colors.ink.color : colors.ink2.color)
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(colors.canvas.color)
                                .shadow(color: skins.current.metrics.panelShadow.color.opacity(0.22), radius: 2, y: 1)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2.5)
        .background(colors.ink.color.opacity(0.05), in: bg)
    }

    private func segButton(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? colors.ink.color : colors.ink3.color)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background {
                    if active {
                        RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                            .fill(colors.canvas.color)
                            .shadow(color: skins.current.metrics.panelShadow.color.opacity(0.22), radius: 2, y: 1)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private func quietSelectLabel(_ text: String) -> some View {
        HStack(spacing: 5) {
            Text(text)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(colors.ink.color)
                .lineLimit(1)
            DesignGlyph.chevronDown.icon(11)
                .foregroundStyle(colors.ink3.color)
        }
        .padding(.horizontal, 9)
        .frame(height: 27)
        .background(colors.canvas.color, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(colors.hairline.color, lineWidth: 1)
        }
    }

    private func clearButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            DesignGlyph.closeX.icon(12)
                .foregroundStyle(colors.ink3.color)
                .frame(width: 24, height: 24)
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(SkinActionStyle(shape: AnyShape(RoundedRectangle(cornerRadius: 6, style: .continuous))))
        .accessibilityLabel(label)
        .help(label)
    }

    private func propCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return VStack(spacing: 0) {
            content()
        }
        .background(colors.raised.color, in: shape)
        .overlay {
            shape.strokeBorder(colors.hairline.color, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }

    private var propDivider: some View {
        Rectangle()
            .fill(colors.hairline.color)
            .frame(height: 1)
            .padding(.horizontal, 12)
    }

    private func propRow<Icon: View, Right: View>(
        label: String,
        @ViewBuilder icon: () -> Icon,
        @ViewBuilder right: () -> Right
    ) -> some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                icon()
                    .foregroundStyle(colors.ink3.color)
                    .frame(width: 15)
                Text(label)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(colors.ink2.color)
            }
            Spacer(minLength: 8)
            right()
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 42)
    }

    private var linkedNoteName: String {
        guard let id = task.noteID else { return "选择笔记…" }
        return notes.first { $0.id == id }?.name ?? "笔记不可用"
    }

    private func setTimed(_ timed: Bool) {
        guard let due = task.due else { return }
        let start = timed ? calendar.plannerDefaultStart(on: due) : calendar.startOfDay(for: due)
        task.reschedule(to: start, timed: timed)
    }
}

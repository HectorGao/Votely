import SwiftUI
import VotelyCore

struct DesktopCard: View {
    static let width: CGFloat = 348
    let workspace: Workspace
    let note: Note
    let others: [Note]
    var motion: PageTurn? = nil
    private var focused: Bool { workspace.focusID == note.id }
    private var now: Date { workspace.now }
    private var plan: Schedule { note.schedule }
    private var labelSignal: Schedule.Urgency {
        plan.deadline == nil ? note.edgeSignal(at: now) : plan.urgency(at: now)
    }
    private var tone: Color { Ink.tone(labelSignal) }
    private var hasStack: Bool { !others.isEmpty }
    private var pageNumbers: [UUID: Int] { workspace.board.pageNumbers(for: note) }
    private var drop: Bool {
        workspace.stackTarget != nil && (workspace.stackTarget == note.id || workspace.draggingID == note.id)
    }
    private var detail: String {
        String(note.text.dropFirst(note.title.count)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        if let motion {
            TurnTimeline(turn: motion) { pose in deck(at: pose) }
        } else { deck(at: nil) }
    }

    private func deck(at pose: PageTurn.Pose?) -> some View {
        ZStack(alignment: .bottom) {
            if others.count > 2 { overflow }
            if hasStack { previews(at: pose).padding(.bottom, overflowHeight) }
            Group {
                if let motion, let pose {
                    let old = DesktopCard(workspace: workspace, note: motion.from,
                                          others: [note] + others.filter { $0.id != motion.from.id })
                    TurningPage(turn: motion, pose: pose, incoming: sheet, outgoing: old.sheet)
                } else { sheet }
            }
            .shadow(color: .black.opacity(hasStack ? 0.14 : 0), radius: 4, y: 3)
            .padding(.bottom, CGFloat(min(2, others.count)) * Self.step + overflowHeight)
        }
        .fixedSize()
    }

    @ViewBuilder private var sheet: some View {
        if let editor = workspace.inlineEditor, editor.draft.target == note.id {
            InlinePaper(workspace: workspace, editor: editor, note: note)
        } else { paper }
    }

    private var paper: some View {
        Surface(radius: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    Group {
                        VStack(alignment: .leading, spacing: 7) {
                            Text(note.title)
                                .font(.system(size: 19, weight: .semibold))
                                .lineSpacing(4).lineLimit(5).multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            if !detail.isEmpty {
                                Text(detail).font(.system(size: 14)).foregroundStyle(Ink.muted)
                                    .lineSpacing(3).lineLimit(3).multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: hasStack && plan.anchor == nil ? 62 : 0, alignment: .leading)
                        .padding(.top, 18).padding(.bottom, plan.anchor == nil ? 18 : 24)
                        .contentShape(Rectangle())
                    }.onTapGesture(count: 2) { workspace.editInPlace(note.id) }
                        .help("双击直接修改这张便签")
                        .accessibilityAction(named: "编辑便签") { workspace.editInPlace(note.id) }
                    if plan.anchor != nil { timing }
                    if note.pendingReason != nil && plan.anchor == nil { choices }
                    controls
                }.padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 14)
                .frame(width: Self.width)
            }
            .paperEdge(note.edgeSignal(at: now))
            .overlay {
                if drop {
                    RoundedRectangle(cornerRadius: 14).strokeBorder(Ink.orange, lineWidth: 2.5)
                        .overlay(alignment: .top) {
                            Text("松开叠放").font(.system(size: 12, weight: .semibold))
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .foregroundStyle(Ink.paper).background(Capsule().fill(Ink.text)).padding(.top, 10)
                        }.allowsHitTesting(false)
                }
            }
        .contextMenu {
            Button("编辑便签") { workspace.editInPlace(note.id) }
            Button("设置时间…") { workspace.compose(note.id, timing: true) }
            Button(note.isFloating ? "取消单张置顶" : "单独置顶这一张") { workspace.toggleFloat(note.id) }
            Button(focused ? "退出专注" : "只看这一张") { workspace.setFocus(focused ? nil : note.id) }
            stackCommands
            Divider()
            Button("复制文字") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(note.text, forType: .string)
            }
            Button("新建便签") { workspace.compose() }
            Button("完成") { workspace.complete(note.id) }
            Button("仅收起") { workspace.archive(note.id) }
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            if focused {
                Button("退出专注") { workspace.setFocus(nil) }
                    .buttonStyle(KeyStyle(compact: true))
            } else if !note.isFloating {
                if hasStack {
                    Button { workspace.cycle(note.id) } label: {
                        PageNumber(number: pageNumbers[note.id] ?? 1, urgency: note.edgeSignal(at: now))
                    }.buttonStyle(.plain).help("下一张")
                }
                Menu {
                    if hasStack {
                        ForEach([note] + others) { item in
                            Button {
                                workspace.reveal(item.id, preview: false)
                            } label: {
                                if item.id == note.id {
                                    Label(numberedTitle(item), systemImage: "checkmark")
                                } else { Text(numberedTitle(item)) }
                            }
                        }
                        Divider()
                    }
                    stackCommands
                    Button("全部便签") { workspace.showList() }
                } label: {
                    HStack(spacing: 5) {
                        if hasStack {
                            Text(note.example != nil ? "示例 · 共 \(others.count + 1) 张" : "共 \(others.count + 1) 张")
                                .monospacedDigit()
                        } else { Grip(); Text("桌面便签") }
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium))
                    }.font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.muted).frame(height: 26)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help(hasStack ? "滚动翻页，点开查看这一叠的全部标题" : "选择便签叠放")
            } else {
                Text("已置顶").font(.system(size: 12)).foregroundStyle(Ink.muted)
            }
            DragRegion(workspace: workspace, noteID: note.id)
                .frame(maxWidth: .infinity).frame(height: 28)
                .overlay { Grip().allowsHitTesting(false) }
                .help("拖动便签，拖至另一张中心停留后松开可叠放")
            Tool(symbol: focused ? "moon.fill" : "moon", title: focused ? "退出专注" : "只看这一张",
                 selected: focused) { workspace.setFocus(focused ? nil : note.id) }
            Tool(symbol: "pencil", title: "编辑便签") { workspace.editInPlace(note.id) }
            Tool(symbol: "clock", title: "设置时间") { workspace.compose(note.id, timing: true) }
            Tool(symbol: note.isFloating ? "pin.fill" : "pin", title: note.isFloating ? "取消单张置顶" : "单独置顶这一张",
                 selected: note.isFloating) { workspace.toggleFloat(note.id) }
        }.padding(.trailing, -4)
    }

    private func numberedTitle(_ item: Note) -> String {
        String(format: "%02d  ", pageNumbers[item.id] ?? 1) + String(item.title.prefix(25))
    }

    @ViewBuilder private var stackCommands: some View {
        if note.example != nil {
            Button("收起全部示例") { workspace.hideExamples() }
            Divider()
        }
        if note.group != nil && (hasStack || note.isFloating) {
            Button("移出这一叠") { workspace.detach(note.id) }
        }
        if !note.isFloating && !focused {
            let targets = workspace.board.visible.filter { !$0.isFloating && $0.groupKey != note.groupKey }
            if !targets.isEmpty {
                Menu(hasStack ? "整叠合并到" : "叠放到") {
                    ForEach(targets) { other in
                        Button(String(other.title.prefix(25))) { workspace.stack(note.id, onto: other.id) }
                    }
                }
            }
        }
    }

    private var timing: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button { workspace.compose(note.id, timing: true) } label: {
                HStack(spacing: 7) {
                    Dial(urgency: labelSignal)
                    Text(Stamp.primary(plan, now: now)).font(.system(size: 13, weight: .semibold)).layoutPriority(1)
                    Spacer(minLength: 2)
                    if let status = plan.status(at: now), !(plan.deadline == nil && plan.alertDue(at: now)) {
                        Text(status).font(.system(size: 12, weight: .medium))
                    }
                }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.85).foregroundStyle(tone)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
            if let repeating = plan.repeatingLabel {
                Label(repeating + (plan.regularReminder == nil ? "重复" : "重复 · 仅本次推迟"), systemImage: "repeat")
                    .font(.system(size: 12)).foregroundStyle(Ink.muted)
            }
            if plan.reminder != nil && plan.deadline != nil {
                Label(Stamp.reminder(plan, now: now), systemImage: plan.alertDue(at: now) ? "bell.badge" : "bell")
                    .font(.system(size: 12)).monospacedDigit()
                    .foregroundStyle(note.showsReminderOnEdge(at: now) ? Ink.tone(note.edgeSignal(at: now)) : Ink.muted)
            } else if let label = Stamp.lead(plan, now: now) {
                Label(label, systemImage: "bell").font(.system(size: 12)).monospacedDigit().foregroundStyle(Ink.muted)
            }
            if let message = workspace.notificationNotice, let reminder = plan.reminder, reminder > now {
                Button { workspace.settings(.notifications) } label: {
                    Label(message, systemImage: "bell.slash").font(.system(size: 12)).foregroundStyle(Ink.wine)
                }.buttonStyle(.plain)
            }
            if plan.alertDue(at: now), let deadline = plan.deadline, deadline > now, deadline.timeIntervalSince(now) < 600 {
                let later = now.addingTimeInterval(600)
                Text("\(Stamp.clock(later)) 再提醒将晚于截止 \(Schedule.distance(later.timeIntervalSince(deadline)))。")
                    .font(.system(size: 12)).foregroundStyle(Ink.wine)
            }
        }.padding(.bottom, 14)
    }

    private var choices: some View {
        let upcoming = note.choices.filter { $0.time > now }
        return VStack(alignment: .leading, spacing: 7) {
            Text(note.choices.isEmpty ? (note.pendingReason ?? "请确认时间") : "时间待确认 · 尚未安排")
                .font(.system(size: 12)).foregroundStyle(Ink.muted)
            HStack(spacing: 6) {
                ForEach(upcoming, id: \.time) { choice in
                    Button(Stamp.name(choice.time, now: now, today: true)) { workspace.choose(choice, for: note.id) }
                        .buttonStyle(KeyStyle(compact: true))
                }
                if upcoming.isEmpty {
                    Button("设置时间") { workspace.compose(note.id, timing: true) }.buttonStyle(KeyStyle(compact: true))
                }
                Button("只留文字") { workspace.ignoreTime(note.id) }
                    .buttonStyle(KeyStyle(kind: .quiet, compact: true))
            }
        }.padding(.bottom, 12)
    }

    private var controls: some View {
        HStack(spacing: 7) {
            if workspace.board.drafts[note.id.uuidString] != nil {
                Button("继续编辑") { workspace.editInPlace(note.id) }.buttonStyle(.plain).foregroundStyle(Ink.muted)
            } else if hasStack {
                Button { workspace.cycle(note.id) } label: {
                    Label("滚动翻页", systemImage: "arrow.up.arrow.down")
                        .font(.system(size: 12)).foregroundStyle(Ink.muted)
                }.buttonStyle(.plain).help("滚轮或双指上下滑动，也可点按翻到下一张")
                    .accessibilityLabel("下一张")
            }
            if note.example != nil {
                Button("收起示例") { workspace.hideExamples() }
                    .buttonStyle(KeyStyle(kind: .quiet, compact: true)).help("收起全部未改写的示例")
            }
            Spacer()
            if plan.alertDue(at: now) {
                Button("10 分钟后提醒") { workspace.snooze(note.id) }.buttonStyle(KeyStyle())
            }
            Button { workspace.complete(note.id) } label: {
                Label(plan.repetition == nil ? "完成" : "完成本次", systemImage: "checkmark")
            }.buttonStyle(KeyStyle(kind: plan.alertDue(at: now) ? .primary : .light))
                .help("完成并移到「已完成」")
        }
    }

    private static let step: CGFloat = 50
    private var overflowHeight: CGFloat { others.count > 2 ? 31 : 0 }

    /// Rotate the exposed edges with the front sheet. Only adjacent turns
    /// translate the rows; a jump through the full list can skip many cards.
    private func previews(at pose: PageTurn.Pose?) -> some View {
        let count = min(2, others.count)
        let height = Self.step * CGFloat(count)
        let shift: CGFloat = {
            guard let motion, let pose else { return 0 }
            if motion.direction == .next && others.last?.id == motion.from.id { return pose.edgeShift }
            if motion.direction == .previous && others.first?.id == motion.from.id { return -pose.edgeShift }
            return 0
        }()
        return ZStack(alignment: .bottom) {
            if shift < 0 {
                exposed(others.count > count ? others[count] : note, depth: CGFloat(count + 1) + shift)
                    .padding(.bottom, -(1 + shift) * Self.step)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            if count == 2 {
                exposed(others[1], depth: 2 + shift).padding(.bottom, -shift * Self.step)
            }
            exposed(others[0], depth: 1 + shift).padding(.bottom, height - (1 + shift) * Self.step)
            if shift > 0 {
                exposed(note, depth: shift).padding(.bottom, height - shift * Self.step)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .frame(width: Self.width, height: height + 22, alignment: .bottom)
        .clipped()
        .allowsHitTesting(shift == 0)
    }

    private func exposed(_ item: Note, depth: CGFloat) -> some View {
        let summary = String(item.text.dropFirst(item.title.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        let paper = depth < 1.5 ? Ink.paleSheet : Ink.deepSheet
        return HStack(spacing: 6) {
            CompleteButton(workspace: workspace, item: item)
            Button { workspace.reveal(item.id, preview: false) } label: {
                HStack(spacing: 7) {
                    PageNumber(number: pageNumbers[item.id] ?? 1, urgency: item.edgeSignal(at: now), compact: true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                        if !summary.isEmpty {
                            Text(summary).lineLimit(1).font(.system(size: 11.5)).foregroundStyle(Ink.muted)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    if item.schedule.anchor != nil {
                        Text(Stamp.edge(item, now: now))
                            .font(.system(size: 11.5)).foregroundStyle(Ink.tone(item.edgeSignal(at: now)))
                            .monospacedDigit().fixedSize()
                    }
                    Image(systemName: "chevron.up").font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.muted)
                }.frame(height: Self.step - 2).contentShape(Rectangle())
            }.buttonStyle(.plain).help("翻到「\(String(item.title.prefix(32)))」")
        }
        .foregroundStyle(Ink.text).padding(.horizontal, 13)
        .frame(width: Self.width - 12 * depth, height: Self.step)
        .padding(.top, 22)
        .background {
            RoundedRectangle(cornerRadius: 13, style: .continuous).fill(paper)
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Ink.text.opacity(0.13)))
                .shadow(color: .black.opacity(0.13), radius: 3, y: 2)
        }
        .paperEdge(item.edgeSignal(at: now), below: true)
    }

    private var overflow: some View {
        let hidden = others.dropFirst(2)
        let attention = hidden.filter { $0.edgeSignal(at: now) == .expired }
        let priority = attention.first ?? hidden.min {
            let a = $0.showsReminderOnEdge(at: now) ? $0.schedule.reminder : $0.schedule.deadline
            let b = $1.showsReminderOnEdge(at: now) ? $1.schedule.reminder : $1.schedule.deadline
            return (a ?? .distantFuture) < (b ?? .distantFuture)
        }
        return Button {
            if let priority { workspace.reveal(priority.id, preview: false) }
        } label: {
            HStack(spacing: 8) {
                Text("另有 \(hidden.count) 张")
                if let priority {
                    Circle().fill(Ink.tone(priority.edgeSignal(at: now))).frame(width: 7, height: 7)
                    Text(priority.title).lineLimit(1)
                    if priority.schedule.anchor != nil {
                        Text(attention.isEmpty ? Stamp.edge(priority, now: now) : "\(attention.count) 张已到时间")
                            .foregroundStyle(Ink.tone(priority.edgeSignal(at: now))).lineLimit(1).fixedSize()
                    }
                }
                Spacer()
                Image(systemName: "ellipsis")
            }.padding(.horizontal, 17).font(.system(size: 12, weight: .medium))
                .foregroundStyle(Ink.muted).frame(width: Self.width - 36, height: overflowHeight)
                .padding(.top, 22).background(RoundedRectangle(cornerRadius: 12).fill(Ink.surface))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help("优先翻到后面已到时间的便签")
    }
}

struct CompleteButton: View {
    let workspace: Workspace
    let item: Note
    @ViewState private var hover = false

    var body: some View {
        Button { workspace.complete(item.id) } label: {
            Image(systemName: hover ? "checkmark.circle" : "circle")
                .font(.system(size: 15))
                .foregroundStyle(hover ? Ink.done : Ink.tone(item.edgeSignal(at: workspace.now)))
                .frame(width: 22, height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }
            .help("完成「\(String(item.title.prefix(32)))」")
            .accessibilityLabel("完成，\(item.title)")
    }
}

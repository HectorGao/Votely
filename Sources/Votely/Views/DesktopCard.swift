import SwiftUI
import VotelyCore

struct DesktopCard: View {
    static let width: CGFloat = 348
    let workspace: Workspace
    let note: Note
    let others: [Note]
    private var now: Date { workspace.now }
    private var plan: Schedule { note.schedule }
    private var tone: Color { Ink.tone(plan.urgency(at: now)) }
    private var hasStack: Bool { !others.isEmpty }
    private var drop: Bool {
        workspace.stackTarget != nil && (workspace.stackTarget == note.id || workspace.draggingID == note.id)
    }
    private var detail: String {
        String(note.text.dropFirst(note.title.count)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if others.count > 1 { backing(inset: 20, bottom: 0) }
            if hasStack { backing(inset: 10, bottom: others.count > 1 ? 6 : 0) }
            Surface(radius: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    Button { workspace.compose(note.id) } label: {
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
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 18).padding(.bottom, plan.anchor == nil ? 18 : 24)
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).help("编辑完整便签").accessibilityHint("打开编辑")
                    if plan.anchor != nil { timing }
                    if note.pendingReason != nil && plan.anchor == nil { choices }
                    controls
                    if hasStack { footer }
                }.padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 14)
                .frame(width: Self.width)
            }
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
            .padding(.bottom, hasStack ? (others.count > 1 ? 12 : 6) : 0)
        }
        .fixedSize()
        .contextMenu {
            Button("编辑便签") { workspace.compose(note.id) }
            Button("设置时间…") { workspace.compose(note.id, timing: true) }
            Button(note.isFloating ? "取消置顶" : "置顶这一张") { workspace.toggleFloat(note.id) }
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

    private func backing(inset: CGFloat, bottom: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 13)
            .fill(Ink.surface)
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Ink.text.opacity(0.15)))
            .frame(width: Self.width - 2 * inset, height: 38).padding(.bottom, bottom)
    }

    private var header: some View {
        HStack(spacing: 4) {
            if !note.isFloating {
                Menu {
                    if hasStack {
                        ForEach([note] + others) { item in
                            Button {
                                workspace.reveal(item.id, preview: false)
                            } label: {
                                if item.id == note.id {
                                    Label(String(item.title.prefix(25)), systemImage: "checkmark")
                                } else { Text(String(item.title.prefix(25))) }
                            }
                        }
                        Divider()
                    }
                    stackCommands
                    Button("全部便签") { workspace.showList() }
                } label: {
                    HStack(spacing: 5) {
                        if hasStack {
                            Image(systemName: "square.3.layers.3d")
                            Text("\(others.count + 1) 张")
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
            Tool(symbol: "pencil", title: "编辑便签") { workspace.compose(note.id) }
            Tool(symbol: "clock", title: "设置时间") { workspace.compose(note.id, timing: true) }
            Tool(symbol: note.isFloating ? "pin.fill" : "pin", title: note.isFloating ? "取消置顶" : "置顶这一张",
                 selected: note.isFloating) { workspace.toggleFloat(note.id) }
        }.padding(.trailing, -4)
    }

    @ViewBuilder private var stackCommands: some View {
        if note.group != nil && (hasStack || note.isFloating) {
            Button("移出这一叠") { workspace.detach(note.id) }
        }
        if !note.isFloating {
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
                    Dial(urgency: plan.urgency(at: now))
                    Text(Stamp.primary(plan, now: now)).font(.system(size: 13, weight: .semibold)).layoutPriority(1)
                    Spacer(minLength: 2)
                    if let status = plan.status(at: now), !(plan.deadline == nil && plan.alertDue(at: now)) {
                        Text(status).font(.system(size: 12, weight: .medium))
                    }
                }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.85).foregroundStyle(tone)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
            if plan.reminder != nil && plan.deadline != nil {
                Label(Stamp.reminder(plan, now: now), systemImage: plan.alertDue(at: now) ? "bell.badge" : "bell")
                    .font(.system(size: 12)).monospacedDigit().foregroundStyle(Ink.muted)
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
                Button("继续编辑") { workspace.compose(note.id) }.buttonStyle(.plain).foregroundStyle(Ink.muted)
            } else if hasStack {
                Button { workspace.cycle(note.id) } label: {
                    Label("滚动翻页", systemImage: "arrow.up.arrow.down")
                        .font(.system(size: 12)).foregroundStyle(Ink.muted)
                }.buttonStyle(.plain).help("滚轮或双指上下滑动，也可点按翻到下一张")
                    .accessibilityLabel("下一张")
            }
            Spacer()
            if plan.alertDue(at: now) {
                Button("10 分钟后提醒") { workspace.snooze(note.id) }.buttonStyle(KeyStyle())
            }
            Button { workspace.complete(note.id) } label: {
                Label("完成", systemImage: "checkmark")
            }.buttonStyle(KeyStyle(kind: plan.alertDue(at: now) ? .primary : .light))
                .help("完成并移到「已完成」")
        }
    }

    private var footer: some View {
        let hidden = others.dropFirst(2)
        let attention = hidden.filter { $0.section(at: now) == .attention }
        return VStack(spacing: 0) {
            Rule().padding(.bottom, 5)
            ForEach(others.prefix(2)) { item in
                HStack(spacing: 5) {
                    CompleteButton(workspace: workspace, item: item)
                    Button { workspace.reveal(item.id, preview: false) } label: {
                        HStack(spacing: 6) {
                            Text(item.title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            Spacer(minLength: 0)
                            if item.schedule.anchor != nil {
                                Text(Stamp.primary(item.schedule, now: now))
                                    .foregroundStyle(Ink.tone(item.schedule.urgency(at: now)))
                                    .monospacedDigit().fixedSize()
                            }
                            Image(systemName: "chevron.right").foregroundStyle(Ink.muted).font(.system(size: 10))
                        }.font(.system(size: 12)).frame(height: 28).contentShape(Rectangle())
                    }.buttonStyle(.plain).help("翻到「\(String(item.title.prefix(32)))」")
                }
            }
            if let first = attention.first ?? hidden.first {
                Button { workspace.reveal(first.id, preview: false) } label: {
                    HStack {
                        Text("另有 \(hidden.count) 张")
                        if !attention.isEmpty { Text("其中 \(attention.count) 张已到时间").foregroundStyle(Ink.wine) }
                        Spacer()
                        Image(systemName: "ellipsis")
                    }.font(.system(size: 12)).foregroundStyle(Ink.muted).frame(height: 23).contentShape(Rectangle())
                }.buttonStyle(.plain).help("跳到后面的便签，优先查看已经到时间的那张")
            }
        }.padding(.top, 11)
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
                .foregroundStyle(hover ? Ink.done : Ink.tone(item.schedule.urgency(at: workspace.now)))
                .frame(width: 22, height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }
            .help("完成「\(String(item.title.prefix(32)))」")
            .accessibilityLabel("完成，\(item.title)")
    }
}

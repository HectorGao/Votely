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
    private var inHand: Bool { workspace.pickup?.source == note.id }
    private var detail: String {
        String(note.text.dropFirst(note.title.count)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    @ViewState private var edgeTravel: PaperTravel?
    @ViewState private var leaving: [Note] = []

    private static func edgeHeight(_ count: Int) -> CGFloat {
        CGFloat(min(2, count)) * step + (count > 2 ? 31 : 0)
    }

    var body: some View {
        TimelineView(.animation(paused: edgeTravel == nil)) { _ in
            let height = edgeTravel?.height(at: ProcessInfo.processInfo.systemUptime) ?? Self.edgeHeight(others.count)
            if let motion {
                TurnTimeline(turn: motion) { pose in deck(at: pose, exposedHeight: height) }
            } else { deck(at: nil, exposedHeight: height) }
        }
        .onChange(of: others) { old, new in
            let before = Self.edgeHeight(old.count), after = Self.edgeHeight(new.count)
            guard before != after else { return }
            guard !workspace.reduceMotion else { edgeTravel = nil; leaving = []; return }
            let now = ProcessInfo.processInfo.systemUptime
            let current = edgeTravel?.height(at: now) ?? before
            leaving = before > after ? old : []
            // Let the arriving panels get under the front sheet first.
            edgeTravel = PaperTravel(start: now + (after > before ? 0.055 : 0),
                                      from: current, to: after, duration: after > before ? 0.25 : 0.19)
        }
        .task(id: edgeTravel?.start) {
            guard let edgeTravel else { return }
            let end = edgeTravel.start + edgeTravel.duration
            do { try await Task.sleep(for: .seconds(max(0, end - ProcessInfo.processInfo.systemUptime))) }
            catch { return }
            if self.edgeTravel?.start == edgeTravel.start { self.edgeTravel = nil; leaving = [] }
        }
    }

    private func deck(at pose: PageTurn.Pose?, exposedHeight: CGFloat) -> some View {
        let edges = leaving.isEmpty ? others : leaving
        return ZStack(alignment: .bottom) {
            if !edges.isEmpty {
                let preview = DesktopCard(workspace: workspace, note: note, others: edges, motion: motion)
                ZStack(alignment: .bottom) {
                    if edges.count > 2 { preview.overflow }
                    preview.previews(at: pose).padding(.bottom, preview.overflowHeight)
                }
                .frame(height: exposedHeight + 22, alignment: .bottom)
                .clipped()
                .contentShape(Rectangle())
                .allowsHitTesting(leaving.isEmpty && exposedHeight >= 24)
            }
            Group {
                if let motion, let pose {
                    let old = DesktopCard(workspace: workspace, note: motion.from,
                                          others: [note] + others.filter { $0.id != motion.from.id })
                    TurningPage(turn: motion, pose: pose, incoming: sheet, outgoing: old.sheet)
                } else { sheet }
            }
            .shadow(color: .black.opacity(hasStack ? 0.14 : 0), radius: 4, y: 3)
            .padding(.bottom, exposedHeight)
        }
        .fixedSize()
    }

    private var local: Editor? {
        guard let editor = workspace.inlineEditor, editor.draft.target == note.id else { return nil }
        return editor
    }
    private var clockOpen: Bool { local?.timing == true }
    private var previewTime: Note {
        guard let editor = local, editor.timing else { return note }
        var copy = note
        copy.schedule = editor.schedule
        if copy.schedule.reminder != plan.reminder { copy.acknowledgedReminder = nil }
        return copy
    }
    private var loose: Bool { note.spreadID != nil && workspace.board.looseSheets(for: note.id).count > 1 }

    private func editTime() {
        workspace.editInPlace(note.id, timing: true)
    }

    @ViewBuilder private var sheet: some View {
        if let editor = local, !editor.timing {
            InlinePaper(workspace: workspace, editor: editor, note: note)
        } else {
            FoldingPaper(reduceMotion: workspace.reduceMotion) {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    descriptionBlock
                    if let editor = local, editor.timing {
                        timeControls(editor).modifier(RevealedControls(reduceMotion: workspace.reduceMotion))
                    } else {
                        if plan.anchor != nil { timing }
                        if note.pendingReason != nil && plan.anchor == nil { choices }
                        controls
                    }
                }
                .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 14)
                .frame(width: Self.width)
            }
            .countdownEdge(previewTime, now: now)
            .overlay { dragFeedback.allowsHitTesting(false) }
            .contextMenu {
                if clockOpen {
                    Button(L("保存时间")) { workspace.finishInline() }
                    Button(L("取消")) { workspace.finishInline(cancel: true) }
                } else { paperMenu }
            }
        }
    }

    @ViewBuilder private var paperMenu: some View {
        Button(L("编辑便签")) { workspace.editInPlace(note.id) }
        Button(L("设置时间…")) { editTime() }
        Button(note.isFloating ? L("取消单张置顶") : L("单独置顶这一张")) { workspace.toggleFloat(note.id) }
        Button(focused ? L("退出专注") : L("只看这一张")) { workspace.setFocus(focused ? nil : note.id) }
        stackCommands
        Divider()
        Button(L("复制文字")) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(note.text, forType: .string)
        }
        Button(L("新建便签")) { workspace.compose() }
        Button(L("完成")) { workspace.complete(note.id) }
        Button(L("仅收起")) { workspace.archive(note.id) }
    }

    private var descriptionBlock: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(note.title)
                .font(.system(size: 19, weight: .semibold))
                .lineSpacing(4).lineLimit(clockOpen ? 2 : 5).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if !detail.isEmpty && !clockOpen {
                Text(detail).font(.system(size: 14)).foregroundStyle(Ink.muted)
                    .lineSpacing(3).lineLimit(3).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: !clockOpen && hasStack && plan.anchor == nil ? 62 : 0, alignment: .leading)
        .padding(.top, 18).padding(.bottom, clockOpen ? 14 : plan.anchor == nil ? 18 : 24)
        .contentShape(Rectangle())
        .overlay {
            if !clockOpen {
                DragRegion(workspace: workspace, noteID: note.id, editsOnDoubleClick: true)
            }
        }
        .hoverHelp(clockOpen ? L("设置时间") : L("双击编辑，") + dragHint)
        .accessibilityAction(named: L("编辑便签")) { workspace.editInPlace(note.id) }
    }

    private func timeControls(_ editor: Editor) -> some View {
        // Leave room for the two-line title, action row, and the exposed
        // papers. At high zoom on a laptop only the form needs to scroll.
        let size = workspace.paperSize
        let limit = max(110, floor(size.displayHeight(at: note.position) / size.scale)
                        - Self.edgeHeight(others.count) - 215)
        let form = VStack(alignment: .leading, spacing: 10) {
            ScheduleEditor(editor: editor, now: now, onPaper: true)
            if let message = editor.issue ?? workspace.storageNotice {
                Text(message).font(.system(size: 12)).foregroundStyle(Ink.wine)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }.fixedSize(horizontal: false, vertical: true)
        return VStack(alignment: .leading, spacing: 10) {
            Rule()
            ViewThatFits(in: .vertical) {
                form
                ScrollView(.vertical) { form }
                    .frame(height: limit)
            }
            .frame(maxHeight: limit)
            Rule()
            HStack(spacing: 7) {
                if editor.schedule.anchor != nil {
                    Button(L("清除时间")) {
                        editor.draft.customSchedule = Schedule()
                    }.buttonStyle(KeyStyle(kind: .quiet, compact: true))
                }
                Spacer()
                Button(L("取消")) { workspace.finishInline(cancel: true) }.buttonStyle(KeyStyle(kind: .quiet))
                Button(L("保存")) { workspace.finishInline() }.buttonStyle(KeyStyle(kind: .primary))
                    .hoverHelp(L("保存时间 ⌘↩"))
            }
        }
    }

    private var dragHint: String {
        if focused || note.isFloating { return L("拖动便签") }
        if hasStack { return L("快速摇动可散开，长按后拖动可继续叠放") }
        if loose { return L("长按后拖动可逐张叠放，快速摇动可按原序叠回") }
        return L("长按后拖到其他便签上，停一下可继续带走下一张")
    }

    private var pickupHint: String {
        if workspace.pickup?.returning == true { return L("松手取消叠放") }
        if workspace.stackTarget != nil {
            return inHand ? L("松手叠放 · 停一下可带走") : L("松开叠放")
        }
        if workspace.pickup?.collected.isEmpty == false {
            return L("已选 %ld 张 · 拖回原位可取消", others.count + 1)
        }
        return L("拖到另一张便签上")
    }

    private var dragFeedback: some View {
        let active = drop || inHand
        let cancel = workspace.pickup?.returning == true
        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(cancel ? Ink.muted : Ink.orange, lineWidth: 1.7)
            if active && workspace.draggingID == note.id {
                Label(pickupHint, systemImage: cancel ? "arrow.uturn.backward" : "square.stack")
                    .font(.system(size: 12, weight: .medium)).lineLimit(1)
                    .padding(.horizontal, 12).frame(height: 28)
                    .foregroundStyle(Ink.paper).background(Capsule().fill(Ink.text))
                    .contentTransition(.opacity)
                    .padding(.top, 12)
            }
        }
        .opacity(active ? 1 : 0)
        .animation(workspace.reduceMotion ? nil : .easeOut(duration: 0.14), value: active)
        .animation(workspace.reduceMotion ? nil : .easeOut(duration: 0.12), value: pickupHint)
    }

    private var header: some View {
        HStack(spacing: 4) {
            if clockOpen {
                Label(L("设置时间"), systemImage: "clock").foregroundStyle(Ink.muted)
                    .font(.system(size: 12, weight: .medium))
                Spacer()
                Tool(symbol: "xmark", title: L("取消修改")) { workspace.finishInline(cancel: true) }
            } else {
                pageMenu
                DragRegion(workspace: workspace, noteID: note.id)
                    .frame(maxWidth: .infinity).frame(height: 28)
                    .overlay { Grip().allowsHitTesting(false) }
                    .hoverHelp(dragHint)
                Tool(symbol: focused ? "moon.fill" : "moon", title: focused ? L("退出专注") : L("只看这一张"),
                     selected: focused) { workspace.setFocus(focused ? nil : note.id) }
                Tool(symbol: "pencil", title: L("编辑便签")) { workspace.editInPlace(note.id) }
                Tool(symbol: "clock", title: L("设置时间")) { editTime() }
                Tool(symbol: note.isFloating ? "pin.fill" : "pin", title: note.isFloating ? L("取消单张置顶") : L("单独置顶这一张"),
                     selected: note.isFloating) { workspace.toggleFloat(note.id) }
            }
        }.padding(.trailing, -4)
            .opacity(inHand || (drop && workspace.draggingID == note.id) ? 0 : 1)
    }

    @ViewBuilder private var pageMenu: some View {
        if focused {
            Button(L("退出专注")) { workspace.setFocus(nil) }
                .buttonStyle(KeyStyle(compact: true))
        } else if !note.isFloating {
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
                Button(L("全部便签")) { workspace.showList() }
            } label: {
                Group {
                    if hasStack {
                        let index = pageNumbers[note.id] ?? 1
                        Text((note.example != nil ? L("示例  ") : "") + "\(index) / \(others.count + 1)")
                            .monospacedDigit()
                            .accessibilityLabel(L("第 %ld 张，共 %ld 张", index, others.count + 1))
                    } else { Text(L("桌面便签")) }
                }.font(.system(size: 12)).foregroundStyle(Ink.muted).frame(height: 26)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .opacity(0.63)
                .hoverHelp(hasStack ? L("滚动翻页，点开查看这一叠的全部标题") : L("选择便签叠放"))
        } else {
            Text(L("已置顶")).font(.system(size: 12)).foregroundStyle(Ink.muted)
        }
    }

    private func numberedTitle(_ item: Note) -> String {
        "\(pageNumbers[item.id] ?? 1)  " + String(item.title.prefix(25))
    }

    @ViewBuilder private var stackCommands: some View {
        if note.example != nil {
            Button(L("收起全部示例")) { workspace.hideExamples() }
            Divider()
        }
        if hasStack { Button(L("散开这一叠")) { workspace.spread(note.id) } }
        if loose && !focused { Button(L("按原序叠回")) { workspace.gather(note.id) } }
        if note.group != nil && (hasStack || note.isFloating) {
            Button(L("移出这一叠")) { workspace.detach(note.id) }
        }
        if !note.isFloating && !focused {
            let targets = workspace.board.visible.filter { !$0.isFloating && $0.groupKey != note.groupKey }
            if !targets.isEmpty {
                Menu(hasStack ? L("整叠合并到") : L("叠放到")) {
                    ForEach(targets) { other in
                        Button(String(other.title.prefix(25))) { workspace.stack(note.id, onto: other.id) }
                    }
                }
            }
        }
    }

    private var timing: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button { editTime() } label: {
                HStack(spacing: 7) {
                    Dial(urgency: labelSignal)
                    Text(Stamp.primary(plan, now: now)).font(.system(size: 13, weight: .semibold)).layoutPriority(1)
                    Spacer(minLength: 2)
                    if let status = plan.status(at: now, language: AppLanguage.shared.current), !(plan.deadline == nil && plan.alertDue(at: now)) {
                        let seconds = plan.anchor?.timeIntervalSince(now) ?? 0
                        Text(seconds > 0 && seconds < 60 ? L("还剩 %ld 秒", Int(ceil(seconds))) : status)
                            .font(.system(size: 12, weight: .medium))
                    }
                }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.85).foregroundStyle(tone)
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).hoverHelp(labelSignal.detail + " · " + L("点按修改时间"))
            if let repeating = plan.repeatingLabel {
                Button(action: editTime) {
                    Label(L(plan.regularReminder == nil ? "%@重复" : "%@重复 · 仅本次推迟", L(repeating)), systemImage: "repeat")
                }.buttonStyle(.plain).hoverHelp(L("重复规则"))
                    .font(.system(size: 12)).foregroundStyle(Ink.muted)
            }
            if plan.reminder != nil && plan.deadline != nil {
                Button(action: editTime) {
                    Label(Stamp.reminder(plan, now: now), systemImage: plan.alertDue(at: now) ? "bell.badge" : "bell")
                }.buttonStyle(.plain).hoverHelp(L("点按修改时间"))
                    .font(.system(size: 12)).monospacedDigit()
                    .foregroundStyle(note.showsReminderOnEdge(at: now) ? Ink.tone(note.edgeSignal(at: now)) : Ink.muted)
            } else if let label = Stamp.lead(plan, now: now) {
                Button(action: editTime) { Label(label, systemImage: "bell") }
                    .buttonStyle(.plain).hoverHelp(L("点按修改时间")).font(.system(size: 12)).monospacedDigit().foregroundStyle(Ink.muted)
            }
            if let message = workspace.notificationNotice, let reminder = plan.reminder, reminder > now {
                Button { workspace.settings(.notifications) } label: {
                    Label(message, systemImage: "bell.slash").font(.system(size: 12)).foregroundStyle(Ink.wine)
                }.buttonStyle(.plain).hoverHelp(L("通知设置…"))
            }
            if plan.alertDue(at: now), let deadline = plan.deadline, deadline > now, deadline.timeIntervalSince(now) < 600 {
                let later = now.addingTimeInterval(600)
                Text(L("%@ 再提醒将晚于截止 %@。", Stamp.clock(later), Stamp.distance(later.timeIntervalSince(deadline))))
                    .font(.system(size: 12)).foregroundStyle(Ink.wine)
            }
        }.padding(.bottom, 14)
    }

    private var choices: some View {
        let upcoming = note.choices.filter { $0.time > now }
        return VStack(alignment: .leading, spacing: 7) {
            Text(note.choices.isEmpty ? L(note.pendingReason ?? "请确认时间") : L("时间待确认 · 尚未安排"))
                .font(.system(size: 12)).foregroundStyle(Ink.muted)
            HStack(spacing: 6) {
                ForEach(upcoming, id: \.time) { choice in
                    Button(Stamp.name(choice.displayedTime, now: now, today: true)) { workspace.choose(choice, for: note.id) }
                        .buttonStyle(KeyStyle(compact: true))
                }
                if upcoming.isEmpty {
                    Button(L("设置时间")) { editTime() }.buttonStyle(KeyStyle(compact: true))
                }
                Button(L("只留文字")) { workspace.ignoreTime(note.id) }
                    .buttonStyle(KeyStyle(kind: .quiet, compact: true))
            }
        }.padding(.bottom, 12)
    }

    private var controls: some View {
        let compact = plan.alertDue(at: now) && AppLanguage.shared.current == .english
        return HStack(spacing: 7) {
            if workspace.board.drafts[note.id.uuidString] != nil {
                Button { workspace.editInPlace(note.id) } label: {
                    if compact { Image(systemName: "pencil") } else { Text(L("继续编辑")) }
                }.buttonStyle(.plain).foregroundStyle(Ink.muted)
                    .hoverHelp(L("继续编辑")).accessibilityLabel(L("继续编辑"))
            } else if loose && !focused && !plan.alertDue(at: now) {
                Button { workspace.gather(note.id) } label: {
                    Label(L("按原序叠回"), systemImage: "square.stack")
                        .font(.system(size: 12)).foregroundStyle(Ink.muted)
                }.buttonStyle(.plain).hoverHelp(L("将这组便签按原顺序收回这里"))
            } else if hasStack {
                Button { workspace.cycle(note.id) } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.up.arrow.down")
                        if !compact { Text(L("滚动翻页")) }
                    }.font(.system(size: 12)).foregroundStyle(Ink.muted)
                }.buttonStyle(.plain).hoverHelp(L("滚轮或双指上下滑动，也可点按翻到下一张"))
                    .accessibilityLabel(L("下一张"))
            }
            if note.example != nil {
                Button(L("收起示例")) { workspace.hideExamples() }
                    .buttonStyle(KeyStyle(kind: .quiet, compact: true)).hoverHelp(L("收起全部未改写的示例"))
            }
            Spacer()
            if plan.alertDue(at: now) {
                Button(L("10 分钟后提醒")) { workspace.snooze(note.id) }.buttonStyle(KeyStyle())
            }
            Button { workspace.complete(note.id) } label: {
                Label(plan.repetition == nil ? L("完成") : L("完成本次"), systemImage: "checkmark")
            }.buttonStyle(KeyStyle(kind: plan.alertDue(at: now) ? .primary : .light))
                .hoverHelp(L("完成并移到「已完成」"))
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
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                        if !summary.isEmpty {
                            Text(summary).lineLimit(1).font(.system(size: 11.5)).foregroundStyle(Ink.muted)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: Self.step - 2).contentShape(Rectangle())
            }.buttonStyle(.plain).hoverHelp(L("翻到「%@」", String(item.title.prefix(32))))
            if let clock = Countdown(note: item, at: now) {
                Button { workspace.editInPlace(item.id, timing: true) } label: {
                    HStack(spacing: 4) {
                        Dial(urgency: item.edgeSignal(at: now), size: 12)
                        Text(clock.label(in: AppLanguage.shared.current)).monospacedDigit()
                    }.font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Ink.tone(item.edgeSignal(at: now)))
                        .frame(height: 34).fixedSize().contentShape(Rectangle())
                }
                .buttonStyle(.plain).hoverHelp(Stamp.edge(item, now: now) + L("，点按修改"))
                .accessibilityLabel(L("%@，%@，修改时间", Stamp.edge(item, now: now), clock.label(in: AppLanguage.shared.current)))
            } else {
                Button { workspace.reveal(item.id, preview: false) } label: {
                    Image(systemName: "chevron.up").font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.muted)
                        .frame(width: 20, height: 32).contentShape(Rectangle())
                }.buttonStyle(.plain).hoverHelp(L("翻到「%@」", String(item.title.prefix(32))))
            }
        }
        .foregroundStyle(Ink.text).padding(.horizontal, 13)
        .frame(width: Self.width - 12 * depth, height: Self.step)
        .padding(.top, 22)
        .background {
            RoundedRectangle(cornerRadius: 13, style: .continuous).fill(paper)
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Ink.text.opacity(0.13)))
                .shadow(color: .black.opacity(0.13), radius: 3, y: 2)
        }
        .countdownEdge(item, now: now, exposed: true)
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
                Text(L("另有 %ld 张", hidden.count))
                if let priority {
                    Circle().fill(Ink.tone(priority.edgeSignal(at: now))).frame(width: 7, height: 7)
                    Text(priority.title).lineLimit(1)
                    if priority.schedule.anchor != nil {
                        Text(attention.isEmpty ? Stamp.edge(priority, now: now) : L("%ld 张已到时间", attention.count))
                            .foregroundStyle(Ink.tone(priority.edgeSignal(at: now))).lineLimit(1).fixedSize()
                    }
                }
                Spacer()
                Image(systemName: "ellipsis")
            }.padding(.horizontal, 17).font(.system(size: 12, weight: .medium))
                .foregroundStyle(Ink.muted).frame(width: Self.width - 36, height: overflowHeight)
                .padding(.top, 22).background(RoundedRectangle(cornerRadius: 12).fill(Ink.surface))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).hoverHelp(L("优先翻到后面已到时间的便签"))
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
                .foregroundStyle(hover ? Ink.done : Ink.muted)
                .frame(width: 22, height: 28).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }
            .hoverHelp(L("完成「%@」", String(item.title.prefix(32))))
            .accessibilityLabel(L("完成，%@", item.title))
    }
}

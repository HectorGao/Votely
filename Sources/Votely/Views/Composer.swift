import SwiftUI
import VotelyCore

struct Composer: View {
    let workspace: Workspace
    let editor: Editor
    private var voice: VoiceSession { workspace.voice }
    private var busy: Bool { voice.phase != .ready }
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            top
            if editor.draft.splitRows == nil { entry }
            if editor.draft.splitRows != nil {
                SplitEditor(workspace: workspace, editor: editor)
            } else if busy {
                recording
            } else {
                if let message = voice.message {
                    HStack {
                        Text(message).foregroundStyle(Ink.muted).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        switch voice.remedy {
                        case .model:
                            Button(L("准备资源")) { voice.installModel() }.buttonStyle(KeyStyle(compact: true))
                        case .microphone:
                            Button(L("系统设置")) { workspace.settings(.microphone) }.buttonStyle(KeyStyle(compact: true))
                        case .none: EmptyView()
                        }
                    }.font(.system(size: 12))
                }
                if editor.timing {
                    Rule()
                    ScheduleEditor(editor: editor, now: workspace.now)
                } else {
                    preview
                }
                if let issue = editor.issue ?? workspace.storageNotice {
                    Text(issue).font(.system(size: 12)).foregroundStyle(Ink.wine)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Rule()
                actions
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 17)
        .frame(width: 442)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { focused = !busy && !editor.timing }
        .onChange(of: editor.focus) { focused = true }
        .onChange(of: editor.timing) { _, visible in if !visible { focused = true } }
    }

    private var top: some View {
        HStack(spacing: 8) {
            if busy {
                Circle().fill(voice.phase == .listening ? Ink.led : Ink.muted).frame(width: 9, height: 9)
                Text(phaseTitle).font(.system(size: 13, weight: .semibold))
            } else {
                Mark()
                Text(editor.draft.target == nil ? "Votely" : L("编辑便签")).font(.system(size: 15, weight: .semibold))
            }
            Spacer()
            if !busy {
                Button { workspace.showList() } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "rectangle.split.1x2")
                        Text(L("全部便签"))
                    }.foregroundStyle(Ink.muted)
                }.buttonStyle(KeyStyle(kind: .quiet, compact: true))
                .hoverHelp(L("查看所有便签和已完成记录"))
                HubMenu(workspace: workspace)
            }
            Tool(symbol: "xmark", title: busy ? L("停止并保留文字") : L("关闭并保留草稿")) { workspace.hide() }
        }
    }

    private var phaseTitle: String {
        switch voice.phase {
        case .listening: L("正在听")
        case .preparing: L("准备口述…")
        case .finishing: L("正在整理文字…")
        case .downloading: L("正在准备中文语音资源…")
        case .ready: "Votely"
        }
    }

    @ViewBuilder private var entry: some View {
        if busy {
            let text = editor.draft.text + (editor.draft.text.isEmpty ? "" : "\n") + voice.transcript
            ScrollViewReader { proxy in
                ScrollView {
                    Text(text.isEmpty ? (voice.phase == .listening ? L("开始说话…") : L("稍等片刻…")) : text)
                        .font(.system(size: 18, weight: .medium)).lineSpacing(4)
                        .foregroundStyle(text.isEmpty ? Ink.muted : Ink.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id("speech")
                }.frame(height: 98)
                    .onChange(of: text) { proxy.scrollTo("speech", anchor: .bottom) }
            }
        } else {
            TextEditor(text: Binding(get: { editor.draft.text }, set: { editor.type($0) }))
                .scrollContentBackground(.hidden).font(.system(size: 18, weight: .medium)).lineSpacing(4)
                .focused($focused)
                .padding(.horizontal, -5)
                .frame(height: editor.timing ? 78 : 102)
                .overlay(alignment: .topLeading) {
                    if editor.draft.text.isEmpty {
                        Text(L("记下一件事，或说出一个灵感…"))
                            .font(.system(size: 18)).foregroundStyle(Ink.muted.opacity(0.82))
                            .padding(.top, 1).allowsHitTesting(false)
                    }
                }
                .accessibilityLabel(L("便签正文"))
        }
    }

    private var recording: some View {
        HStack(spacing: 8) {
            if voice.phase == .listening {
                ForEach(0..<14, id: \.self) { index in
                    Capsule().fill(Float(index) < voice.level * 14 ? Ink.led : Ink.rule)
                        .frame(width: 3, height: 14)
                }
            } else { ProgressView().controlSize(.small) }
            Spacer(minLength: 4)
            if voice.phase == .listening {
                if voice.held {
                    Text(L("松开结束")).foregroundStyle(Ink.muted)
                } else {
                    Button(L("结束口述")) { voice.finish() }.buttonStyle(KeyStyle(kind: .primary))
                }
            } else {
                Button(L("取消")) { workspace.cancelVoice() }.buttonStyle(KeyStyle())
            }
        }.frame(height: 31)
    }

    @ViewBuilder private var preview: some View {
        let value = editor.parsed
        let count = editor.suggestions.count
        if count > 1 {
            Button { editor.beginSplit() } label: {
                HStack {
                    Image(systemName: "square.stack")
                    Text(L("拆成 %ld 张待办", count))
                    Spacer()
                    Text(L("预览")).foregroundStyle(Ink.muted)
                    Image(systemName: "chevron.right").font(.system(size: 11))
                }.padding(.horizontal, 10).frame(height: 32)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Ink.surface))
            }.buttonStyle(.plain).hoverHelp(L("逐条核对后再保存"))
        }
        if let caution = value.caution {
            VStack(alignment: .leading, spacing: 8) {
                Text(L(caution)).font(.system(size: 12)).foregroundStyle(Ink.muted)
                if !value.choices.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(value.choices, id: \.time) { choice in
                            Button(Stamp.name(choice.displayedTime, now: workspace.now, today: true)) {
                                editor.draft.choose(choice)
                            }.buttonStyle(KeyStyle(compact: true))
                        }
                        Button(L("仅保留文字")) { editor.draft.customSchedule = Schedule() }
                            .buttonStyle(KeyStyle(kind: .quiet, compact: true))
                    }
                }
            }
        } else if value.schedule.anchor != nil {
            HStack(spacing: 5) {
                Button { editor.beginTiming() } label: {
                    ScheduleLine(plan: value.schedule, now: workspace.now)
                }.buttonStyle(.plain).hoverHelp(L("调整时间"))
                Spacer(minLength: 0)
                Tool(symbol: "xmark.circle", title: L("取消时间")) {
                    editor.draft.customSchedule = Schedule()
                }
            }
            if let label = Stamp.lead(value.schedule, now: workspace.now) {
                Text(label).font(.system(size: 12)).monospacedDigit().foregroundStyle(Ink.muted)
            }
        } else if editor.draft.target == nil && editor.draft.customSchedule != nil {
            Button(L("重新识别文字中的时间")) { editor.draft.customSchedule = nil }
                .buttonStyle(.plain).foregroundStyle(Ink.muted).font(.system(size: 12))
        } else if editor.draft.text.isEmpty {
            HStack(spacing: 5) {
                Text(L("按住")).foregroundStyle(Ink.muted)
                Text("⌃⌥V").fontWeight(.medium)
                Text(L("口述")).foregroundStyle(Ink.muted)
                Spacer()
                Text(L("⌘↩ 钉上")).foregroundStyle(Ink.muted)
            }.font(.system(size: 12))
        }
    }

    private var actions: some View {
        HStack(spacing: 6) {
            Tool(symbol: "mic", title: L("开始普通话口述")) { workspace.beginVoice() }
            Tool(symbol: "clock", title: L("设置提醒和截止"), selected: editor.timing || editor.schedule.anchor != nil) {
                if editor.timing { editor.timing = false } else { editor.beginTiming() }
            }
            if editor.schedule.anchor == nil {
                Button {
                    editor.draft.marked.toggle()
                } label: {
                    Label(editor.draft.marked ? L("待办") : L("标为待办"), systemImage: editor.draft.marked ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(editor.draft.marked ? Ink.text : Ink.muted)
                        .font(.system(size: 12))
                }.buttonStyle(.plain).padding(.leading, 3).hoverHelp(L("放入「待办」分组，随手记也可以完成"))
            }
            Spacer()
            if editor.timing {
                Button(L("收起时间")) { editor.timing = false }.buttonStyle(KeyStyle(kind: .quiet, compact: true))
            }
            Button(editor.draft.target == nil ? L("钉到桌面") : L("保存修改")) { workspace.save(editor) }
                .buttonStyle(KeyStyle(kind: .primary))
                .disabled(editor.draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .hoverHelp(L("保存  ⌘↩"))
        }
    }
}

struct ScheduleLine: View {
    let plan: Schedule
    let now: Date
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 9) { labels }.fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 5) { labels }
        }
        .labelStyle(.titleAndIcon).font(.system(size: 12)).monospacedDigit()
        .lineLimit(1).minimumScaleFactor(0.83)
    }

    @ViewBuilder private var labels: some View {
        if let repeating = plan.repeatingLabel {
            Label(L(repeating), systemImage: "repeat").foregroundStyle(Ink.muted)
        }
        if plan.reminder != nil {
            Label(Stamp.reminder(plan, now: now), systemImage: "bell")
                .foregroundStyle(plan.deadline != nil ? Ink.muted : Ink.tone(plan.urgency(at: now)))
        }
        if plan.deadline != nil {
            Label(Stamp.deadline(plan, now: now), systemImage: "flag")
                .foregroundStyle(Ink.tone(plan.urgency(at: now)))
        }
    }
}

import SwiftUI
import VotelyCore

struct GuideCaptureView: View {
    @Bindable var session: GuideSession
    private var voice: VoiceSession { session.voice }
    private var example: String { session.step.example ?? "" }
    private var recording: Bool { voice.phase == .listening }
    private var motion: Animation? { session.workspace.reduceMotion ? nil : .smooth(duration: 0.22) }
    @FocusState private var keyboard: Bool

    var body: some View {
        Group {
            if !session.receipt.isEmpty {
                GuideReceipt(session: session)
            } else if session.editing && !session.busy {
                textEntry
            } else {
                recorder
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 20)
        .animation(motion, value: session.receipt.isEmpty)
        .animation(motion, value: session.editing)
    }

    private var recorder: some View {
        VStack(spacing: 0) {
            // Keep Start and Stop under the same pointer as text arrives.
            VStack(spacing: 0) {
                if session.busy && !voice.transcript.isEmpty {
                    ScrollViewReader { proxy in
                        ScrollView {
                            Text(voice.transcript).font(.system(size: 18, weight: .medium))
                                .frame(maxWidth: .infinity).multilineTextAlignment(.center).lineSpacing(4)
                            Color.clear.frame(height: 1).id(1)
                        }
                        .onChange(of: voice.transcript) { _, _ in proxy.scrollTo(1, anchor: .bottom) }
                    }.frame(height: 86)
                } else {
                    Text(recording ? L("正在听，可以说") : L("试着说")).foregroundStyle(Ink.muted)
                    Text(example.replacingOccurrences(of: "，然后", with: "，\n然后"))
                        .font(.system(size: session.step == .reminder ? 22 : 19, weight: .semibold))
                        .multilineTextAlignment(.center).lineSpacing(5)
                        .frame(maxWidth: 286).padding(.top, 9)
                }
            }.frame(height: 105).padding(.bottom, 8)
            Button {
                session.record()
            } label: {
                ZStack {
                    Circle().fill(Ink.rule.shadow(.inner(color: .black.opacity(0.14), radius: 3, y: 2)))
                    Circle().fill(.linearGradient(colors: [Color(red: 1, green: 0.4, blue: 0.16),
                                                            Color(red: 0.88, green: 0.27, blue: 0.065)],
                                                  startPoint: .top, endPoint: .bottom))
                        .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1.2))
                        .shadow(color: .black.opacity(0.18), radius: 2, y: 2)
                        .padding(6)
                    if recording {
                        RoundedRectangle(cornerRadius: 4).fill(.white).frame(width: 19, height: 19)
                    } else if session.busy {
                        ProgressView().controlSize(.small).tint(.white)
                    } else {
                        Image(systemName: "mic.fill").font(.system(size: 26)).foregroundStyle(.white)
                    }
                }.frame(width: 76, height: 76).contentShape(Circle())
            }
            .buttonStyle(.plain).disabled(session.busy && !recording)
            .accessibilityLabel(recording ? L("结束口述并生成便签") : L("开始口述"))
            .hoverHelp(recording ? L("结束口述并生成便签") : L("开始口述"))
            .background {
                if recording {
                    VoiceLevel(level: voice.level).frame(width: 238, height: 50)
                }
            }
            Text(status).font(.system(size: 13, weight: .medium)).padding(.top, 9)
            Spacer(minLength: 8)
            if session.busy {
                Button(voice.phase == .downloading ? L("取消安装") : L("取消口述"), action: session.cancelRecording).buttonStyle(KeyStyle(kind: .quiet))
            } else {
                HStack(spacing: 12) {
                    Button(L("用示例生成"), action: session.useExample)
                    Rectangle().fill(Ink.muted.opacity(0.36)).frame(width: 1, height: 13)
                    Button(L("自己输入"), action: session.toggleText)
                    remedy
                }
                .buttonStyle(.plain)
                .foregroundStyle(Ink.orange)
                .fontWeight(.medium)
                .frame(height: 29)
                feedback
            }
        }
    }

    @ViewBuilder private var remedy: some View {
        switch voice.remedy {
        case .model:
            Button(L("安装语音资源"), action: voice.installModel)
        case .microphone:
            Button(L("麦克风权限")) { session.workspace.settings(.microphone) }
        case .none: EmptyView()
        }
    }

    private var status: String {
        switch voice.phase {
        case .ready: L("点按开始口述")
        case .listening: L("点按结束并生成")
        case .preparing: L("正在准备麦克风…")
        case .finishing: L("正在整理文字…")
        case .downloading: L("正在安装中文语音资源…")
        }
    }

    private var textEntry: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("输入或修改这句话")).font(.system(size: 16, weight: .semibold))
            TextField(AppLanguage.shared.current == .english ? L("用普通话输入可自动识别时间") : example,
                      text: $session.input, axis: .vertical)
                .font(.system(size: 17)).textFieldStyle(.plain)
                .lineLimit(4...5).lineSpacing(5)
                .focused($keyboard)
                .padding(13).background(Ink.paper, in: RoundedRectangle(cornerRadius: 11))
                .accessibilityLabel(L("试用文字"))
            feedback
            Spacer(minLength: 0)
            HStack {
                Button(L("返回口述"), action: session.toggleText).buttonStyle(KeyStyle(kind: .quiet))
                Spacer()
                Button(L("生成便签")) { session.receive(session.input, final: true) }
                    .buttonStyle(KeyStyle(kind: .primary)).keyboardShortcut(.return, modifiers: .command)
                    .disabled(session.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(.vertical, 6).onAppear { keyboard = true }
    }

    private var feedback: some View {
        VStack(spacing: 4) {
            if let message = voice.message ?? session.issue {
                Text(message).lineLimit(3).fixedSize(horizontal: false, vertical: true).foregroundStyle(Ink.wine)
            }
            Text(L("会创建真实便签和提醒，可在这一步撤销。")).foregroundStyle(Ink.muted)
        }.font(.system(size: 12)).padding(.top, 5)
    }
}

/// Use the input meter, never simulated activity, while the mic is live.
private struct VoiceLevel: View {
    let level: Float
    var body: some View {
        Canvas { context, size in
            for side in [CGFloat(-1), 1] {
                for index in 0..<13 {
                    let f = CGFloat(index) / 12
                    let height = 2 + (1 - f) * min(1, CGFloat(level) * 1.4) * (index.isMultiple(of: 3) ? 39 : 22)
                    let x = size.width / 2 + side * (50 + 5 * CGFloat(index))
                    let rect = CGRect(x: x, y: (size.height - height) / 2, width: 1.7, height: height)
                    context.fill(Path(roundedRect: rect, cornerRadius: 0.85), with: .color(Ink.orange))
                }
            }
        }.accessibilityHidden(true)
    }
}

private struct GuideReceipt: View {
    let session: GuideSession
    private var workspace: Workspace { session.workspace }
    private var notes: [Note] { session.receipt.compactMap { workspace.board.note($0.id) } }

    var body: some View {
        VStack(spacing: 12) {
            Label(notes.count > 1 ? L("已拆成 %ld 张便签", notes.count) : L("便签已保存"), systemImage: "checkmark.circle.fill")
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.done)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(notes) { note in
                            row(note, now: context.date)
                        }
                    }.padding(.vertical, 2)
                }
                .scrollBounceBehavior(.basedOnSize)
                .defaultScrollAnchor(.center, for: .alignment)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text(hint).font(.system(size: 12)).foregroundStyle(Ink.muted).lineLimit(2)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            Button { session.undo() } label: {
                Label(L("撤销这次生成"), systemImage: "arrow.uturn.backward")
            }.buttonStyle(KeyStyle(kind: .quiet))
        }
    }

    private var hint: String {
        if let issue = session.issue { return issue }
        if !notes.contains(where: \.active) { return L("已处理，可在菜单栏中回看。") }
        if notes.contains(where: { $0.schedule.reminder != nil }) {
            if !workspace.reminderCards { return L("提醒卡已关闭，请确认系统通知已开启。") }
            if workspace.desktopHidden { return L("桌面已收起，Votely 运行时仍会提醒。") }
            return L("可以继续下一步，Votely 运行时到点会弹出提醒卡。")
        }
        if notes.contains(where: { $0.schedule.deadline != nil }) { return L("只设截止时间会变色，设置提醒才会弹卡。") }
        return L("没有设置提醒。点便签上的时钟可以补上时间。")
    }

    private func row(_ note: Note, now: Date) -> some View {
        let single = notes.count == 1
        return Surface(radius: 11) {
            VStack(alignment: .leading, spacing: single ? 12 : 3) {
                Text(note.title).font(.system(size: single ? 24 : 15, weight: .semibold))
                    .strikethrough(note.isCompleted).lineLimit(single ? 2 : 1)
                if !note.active {
                    Text(note.isCompleted ? L("已完成") : L("已收起")).foregroundStyle(Ink.done)
                } else if let countdown = Countdown(note: note, at: now) {
                    HStack(spacing: 6) {
                        Dial(urgency: note.edgeSignal(at: now), size: single ? 13 : 11)
                            .hoverHelp(note.edgeSignal(at: now).detail)
                        Text(Stamp.edge(note, now: now)).lineLimit(1)
                        Spacer()
                        Text(countdown.label(in: AppLanguage.shared.current)).fontWeight(.medium)
                    }.monospacedDigit().foregroundStyle(Ink.tone(note.edgeSignal(at: now)))
                        .font(.system(size: single ? 14 : 12))
                }
            }.padding(.horizontal, 15).padding(.vertical, single ? 22 : 10)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .countdownEdge(note, now: now)
    }
}

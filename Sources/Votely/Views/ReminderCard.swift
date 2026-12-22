import SwiftUI
import VotelyCore

/// A pending reminder is independent of desktop visibility and focus.
struct ReminderCard: View {
    let workspace: Workspace
    let note: Note
    let count: Int
    let preview: Bool

    private func dismiss(_ fire: Date) {
        if preview { workspace.cancelReminderPreview() }
        else { workspace.acknowledge(note.id, fire: fire) }
    }

    var body: some View {
        if let fire = note.schedule.reminder {
            Surface(radius: 15) {
                VStack(alignment: .leading, spacing: 13) {
                    HStack(spacing: 8) {
                        Image(systemName: "bell.badge.fill")
                        Text(preview ? "测试提醒" : "到点提醒").fontWeight(.semibold)
                        Text(Stamp.name(fire, now: workspace.now, today: true)).monospacedDigit()
                        Spacer()
                        if count > 1 { Text("还有 \(count - 1) 条").foregroundStyle(Ink.muted) }
                        Tool(symbol: "xmark", title: "关闭提醒") {
                            dismiss(fire)
                        }
                    }.foregroundStyle(Ink.wine).font(.system(size: 12, weight: .medium))
                    Button {
                        dismiss(fire)
                        if !preview { workspace.reveal(note.id) }
                    } label: {
                        Text(note.text).lineLimit(3).multilineTextAlignment(.leading)
                            .font(.system(size: 19, weight: .semibold)).lineSpacing(3)
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(preview ? "关闭测试提醒" : "显示这张便签")
                    if let due = note.schedule.deadline, due > workspace.now, due.timeIntervalSince(workspace.now) < 600 {
                        Text("推迟 10 分钟将晚于截止时间").foregroundStyle(Ink.wine).font(.system(size: 12))
                    }
                    HStack(spacing: 8) {
                        if preview {
                            Text("仅作演示，不会新增便签").foregroundStyle(Ink.muted).font(.system(size: 12))
                            Spacer()
                            Button("知道了") { dismiss(fire) }.buttonStyle(KeyStyle(kind: .primary))
                        } else {
                            Button("知道了") { dismiss(fire) }.buttonStyle(KeyStyle(kind: .quiet))
                            Spacer()
                            Button("10 分钟后") { workspace.snooze(note.id) }.buttonStyle(KeyStyle())
                            Button(note.schedule.repetition == nil ? "完成" : "完成本次") { workspace.complete(note.id) }
                                .buttonStyle(KeyStyle(kind: .primary))
                        }
                    }.padding(.top, 4)
                }.padding(.horizontal, 17).padding(.vertical, 15).frame(width: 356)
            }.paperEdge(.expired)
        }
    }
}

struct InlinePaper: View {
    let workspace: Workspace
    let editor: Editor
    let note: Note
    @FocusState private var hasFocus: Bool

    var body: some View {
        Surface(radius: 14) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 7) {
                    Image(systemName: "pencil.line").foregroundStyle(Ink.orange)
                    Text("编辑便签").fontWeight(.medium)
                    Spacer()
                    if let time = editor.draft.inlineReminder(for: note, now: workspace.now)?.schedule {
                        Label(Stamp.reminder(time, now: workspace.now), systemImage: "bell")
                            .monospacedDigit().foregroundStyle(Ink.tone(time.signal(at: workspace.now)))
                    } else if editor.schedule.anchor != nil {
                        Text(Stamp.primary(editor.schedule, now: workspace.now)).monospacedDigit()
                    }
                }.font(.system(size: 12)).foregroundStyle(Ink.muted)
                TextEditor(text: Binding(get: { editor.draft.text }, set: editor.type))
                    .scrollContentBackground(.hidden)
                    .font(.system(size: 17, weight: .medium)).lineSpacing(4)
                    .padding(.horizontal, -5).frame(height: 108).focused($hasFocus)
                    .accessibilityLabel("在桌面修改便签")
                if let error = editor.issue ?? workspace.storageNotice {
                    Text(error).foregroundStyle(Ink.wine).font(.system(size: 12))
                }
                HStack(spacing: 7) {
                    Text("⌘↩ 保存").font(.system(size: 12)).foregroundStyle(Ink.muted)
                    Spacer()
                    Button("取消") { workspace.finishInline(cancel: true) }.buttonStyle(KeyStyle(kind: .quiet))
                    Button("保存") { workspace.finishInline() }.buttonStyle(KeyStyle(kind: .primary))
                }
            }
            .padding(.horizontal, 18).padding(.vertical, 16).frame(width: DesktopCard.width)
        }
        .paperEdge(note.edgeSignal(at: workspace.now))
        .onAppear { hasFocus = true }
    }
}

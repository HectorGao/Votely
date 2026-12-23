import SwiftUI
import VotelyCore

struct SplitEditor: View {
    let workspace: Workspace
    let editor: Editor
    private var parts: [Draft] { editor.draft.splitParts() }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Image(systemName: "square.stack").hoverHelp(L("逐条核对后再保存"))
                Text(L("拆成 %ld 张待办", parts.count)).font(.system(size: 15, weight: .semibold))
                Spacer()
                Text(L("每行一张，可直接修改")).foregroundStyle(Ink.muted).font(.system(size: 12))
            }
            Rule()
            ScrollView {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                        let parsed = part.resolved()
                        HStack(alignment: .top, spacing: 10) {
                            Text(String(format: "%02d", index + 1))
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundStyle(Ink.muted).padding(.top, 3)
                            VStack(alignment: .leading, spacing: 6) {
                                TextField(L("待办内容"), text: row(index), axis: .vertical)
                                    .textFieldStyle(.plain).font(.system(size: 15, weight: .medium))
                                    .lineLimit(1...3).accessibilityLabel(L("第 %ld 张", index + 1))
                                if parsed.schedule.anchor != nil {
                                    ScheduleLine(plan: parsed.schedule, now: workspace.now)
                                } else if parsed.caution != nil {
                                    Text(L("时间待确认，先保留原话")).font(.system(size: 12)).foregroundStyle(Ink.orange)
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 11).padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 9).fill(Ink.surface))
                    }
                }
            }.frame(height: min(310, CGFloat(parts.count) * 65))
            if let message = editor.issue ?? workspace.storageNotice {
                Text(message).font(.system(size: 12)).foregroundStyle(Ink.wine)
            }
            Rule()
            HStack {
                Button(L("保留原文")) { editor.cancelSplit() }.buttonStyle(KeyStyle(kind: .quiet))
                    .hoverHelp(L("返回最初的原文，放弃本次拆分的修改"))
                Spacer()
                Button(L("保存 %ld 张", parts.count)) { workspace.save(editor) }
                    .disabled(parts.count < 2 || parts.contains { $0.text.isEmpty })
                    .buttonStyle(KeyStyle(kind: .primary)).hoverHelp(L("保存到桌面  ⌘↩"))
            }
        }
    }

    private func row(_ index: Int) -> Binding<String> {
        Binding {
            guard let rows = editor.draft.splitRows, rows.indices.contains(index) else { return "" }
            return rows[index]
        } set: { text in
            guard editor.draft.splitRows?.indices.contains(index) == true else { return }
            editor.draft.splitRows?[index] = text
        }
    }
}

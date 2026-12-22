import SwiftUI
import VotelyCore

struct Hub: View {
    let workspace: Workspace
    var body: some View {
        Surface {
            if workspace.page == .compose {
                Composer(workspace: workspace, editor: workspace.editor)
                    .id(workspace.editor.id)
            } else {
                Library(workspace: workspace, page: workspace.page).id(workspace.page)
            }
        }
    }
}

struct HubMenu: View {
    let workspace: Workspace

    var body: some View {
        Menu {
            Button("新建便签    ⌃⌥N") { workspace.compose() }
            Button("全部便签") { workspace.showList() }
            Button("已完成") { workspace.showList(.completed) }
            if !workspace.board.shelved.isEmpty {
                Button("已收起") { workspace.showList(.archive) }
            }
            if workspace.focusID != nil {
                Button("退出专注") { workspace.setFocus(nil) }
            }
            if workspace.board.active.contains(where: { $0.example != nil }) {
                Button("收起全部示例") { workspace.hideExamples() }
            } else {
                Button("重看三张示例") { workspace.installExamplesIfNeeded(force: true) }
            }
            Divider()
            if workspace.page == .compose {
                if let id = workspace.editor.draft.target, let original = workspace.board.note(id)?.original {
                    Button("复制最初的原话") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(original, forType: .string)
                    }
                }
                if workspace.board.drafts[workspace.editor.draft.key] != nil {
                    Button("放弃当前修改", role: .destructive) { workspace.discard() }
                }
            }
            Picker("外观", selection: Bindable(workspace).appearance) {
                Text("跟随系统").tag("system")
                Text("暖瓷白").tag("light")
                Text("炭黑").tag("dark")
            }.pickerStyle(.menu)
            Button("在 Finder 中查看数据") { workspace.showFile() }
            Button("通知设置…") { workspace.settings(.notifications) }
            Divider()
            Button("退出 Votely") { NSApp.terminate(nil) }.keyboardShortcut("q")
        } label: {
            Image(systemName: "ellipsis.circle").font(.system(size: 15))
                .foregroundStyle(Ink.muted).frame(width: 26, height: 26)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel("更多选项").help("外观、数据与退出")
    }
}

private struct Library: View {
    let workspace: Workspace
    let page: Workspace.Page
    @ViewState private var query = ""
    private var archive: Bool { page != .list }
    private var completed: Bool { page == .completed }
    private var source: [Note] {
        if completed { return workspace.board.completed }
        return archive ? workspace.board.shelved : workspace.board.active
    }
    private var notes: [Note] { query.isEmpty ? source : source.filter { $0.text.localizedCaseInsensitiveContains(query) } }
    private var byDay: [Date: [Note]] {
        Dictionary(grouping: notes) { Calendar.current.startOfDay(for: $0.archivedAt ?? $0.createdAt) }
    }
    private var hasDraft: Bool { workspace.board.drafts["new"] != nil }
    private var scrollHeight: CGFloat {
        let rows = CGFloat(notes.count) * 55
        let groups = archive ? byDay.count : Set(notes.map { $0.section(at: workspace.now) }).count
        return min(392, max(166, rows + CGFloat(groups) * 32 + 12))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(completed ? "已完成" : archive ? "已收起" : "全部便签").font(.system(size: 16, weight: .semibold))
                Text("\(source.count)").foregroundStyle(Ink.muted).monospacedDigit()
                Spacer()
                Tool(symbol: "mic", title: "口述新便签") {
                    workspace.compose()
                    workspace.beginVoice()
                }.disabled(workspace.readError)
                Tool(symbol: "plus", title: hasDraft ? "继续草稿  ⌃⌥N" : "新建便签  ⌃⌥N") { workspace.compose() }
                    .disabled(workspace.readError)
                HubMenu(workspace: workspace)
                Tool(symbol: "xmark", title: "收起面板") { workspace.hide() }
            }
            if let notice = workspace.storageNotice ?? workspace.notificationNotice ?? workspace.shortcutNotice {
                Button {
                    if workspace.storageNotice != nil { workspace.showFile() }
                    else if workspace.notificationNotice != nil { workspace.settings(.notifications) }
                } label: {
                    Label(notice, systemImage: "exclamationmark.circle").foregroundStyle(Ink.wine)
                        .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                }.buttonStyle(.plain)
            }
            if workspace.focusID != nil && !archive {
                Button { workspace.setFocus(nil) } label: {
                    HStack {
                        Image(systemName: "moon.fill")
                        Text("正在专注").fontWeight(.medium)
                        Spacer()
                        Text("显示全部便签").foregroundStyle(Ink.muted)
                    }.padding(.horizontal, 10).frame(height: 32)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Ink.surface))
                }.buttonStyle(.plain)
            }
            if hasDraft && !archive {
                Button {
                    workspace.compose()
                } label: {
                    HStack {
                        Image(systemName: "square.and.pencil")
                        Text("继续写草稿")
                        Spacer()
                        Image(systemName: "chevron.right")
                    }.font(.system(size: 12)).foregroundStyle(Ink.muted)
                        .padding(.horizontal, 10).frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Ink.surface))
                }.buttonStyle(.plain)
            }
            if source.count >= 5 || !query.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Ink.muted)
                    TextField("搜索便签", text: $query).textFieldStyle(.plain)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9).frame(height: 29)
                .background(RoundedRectangle(cornerRadius: 7).fill(Ink.surface))
            }
            if notes.isEmpty {
                VStack(spacing: 12) {
                    if query.isEmpty && !archive {
                        Mark()
                        Text("桌面上还没有便签").font(.system(size: 15, weight: .medium))
                        Text("按住 ⌃⌥V 口述，或用 ⌃⌥N 键入。").foregroundStyle(Ink.muted)
                        Button("写一张便签") { workspace.compose() }.buttonStyle(KeyStyle(kind: .primary))
                            .disabled(workspace.readError)
                    } else {
                        Image(systemName: query.isEmpty ? (completed ? "checkmark.circle" : "archivebox") : "magnifyingglass")
                            .font(.system(size: 20)).foregroundStyle(completed ? Ink.done : Ink.muted)
                        Text(query.isEmpty ? (completed ? "点便签上的「完成」，就会记录在这里" : "收起的便签会留在这里") : "没有找到相关便签")
                            .foregroundStyle(Ink.muted)
                    }
                }.frame(maxWidth: .infinity).frame(height: 174)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if archive {
                            let days = byDay
                            ForEach(days.keys.sorted(by: >), id: \.self) { day in
                                let group = days[day] ?? []
                                Text(Stamp.name(day, now: workspace.now, allDay: true) + "   \(group.count)")
                                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.muted)
                                    .padding(.leading, 9).padding(.top, 10).padding(.bottom, 5)
                                rows(group)
                            }
                        } else {
                            ForEach(Note.Section.allCases, id: \.self) { section in
                                let group = notes.filter { $0.section(at: workspace.now) == section }
                                if !group.isEmpty {
                                    Text(section.rawValue).font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(Ink.muted).padding(.leading, 9).padding(.top, 10).padding(.bottom, 5)
                                    rows(group.sorted { ($0.schedule.firstEvent ?? .distantFuture) < ($1.schedule.firstEvent ?? .distantFuture) })
                                }
                            }
                        }
                    }
                }.frame(height: scrollHeight)
            }
            Rule()
            HStack {
                Button { workspace.showList(archive ? .list : .completed) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: archive ? "chevron.left" : "checkmark.circle.fill")
                            .foregroundStyle(archive ? Ink.muted : Ink.done)
                        Text(archive ? "全部便签" : "已完成  \(workspace.board.completed.count)")
                    }
                }.buttonStyle(.plain).foregroundStyle(Ink.muted)
                Spacer()
                Text("⌃⌥N 键入   ·   按住 ⌃⌥V 口述").foregroundStyle(Ink.muted).font(.system(size: 11.5))
            }.padding(.vertical, 2)
        }.padding(.horizontal, 17).padding(.vertical, 15).frame(width: 396)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func rows(_ group: [Note]) -> some View {
        ForEach(group) { item in
            LibraryRow(workspace: workspace, item: item, archive: archive)
        }
    }
}

private struct LibraryRow: View {
    let workspace: Workspace
    let item: Note
    let archive: Bool
    @ViewState private var hover = false
    @ViewState private var expanded = false
    var body: some View {
        HStack(spacing: 8) {
            if archive {
                Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "archivebox")
                    .font(.system(size: 16)).foregroundStyle(item.isCompleted ? Ink.done : Ink.muted)
                    .frame(width: 22).accessibilityLabel(item.isCompleted ? "已完成" : "已收起")
            } else {
                CompleteButton(workspace: workspace, item: item)
            }
            Button {
                if archive { expanded.toggle() } else { workspace.reveal(item.id) }
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Text(expanded ? item.text : item.title).lineLimit(expanded ? nil : 1)
                            .font(.system(size: 14, weight: .medium)).multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .strikethrough(item.isCompleted && !expanded, color: Ink.muted.opacity(0.65))
                            .foregroundStyle(item.isCompleted && !expanded ? Ink.muted : Ink.text)
                        if !archive && item.isFloating { Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(Ink.muted) }
                        if workspace.board.drafts[item.id.uuidString] != nil {
                            Text("草稿").foregroundStyle(Ink.muted).font(.system(size: 11))
                        }
                    }
                    if archive, let date = item.archivedAt {
                        Text(Stamp.clock(date) + (item.isCompleted ? " 完成" : " 收起"))
                            .foregroundStyle(Ink.muted).font(.system(size: 12))
                    } else if item.schedule.anchor != nil {
                        ScheduleLine(plan: item.schedule, now: workspace.now)
                    } else if item.pendingReason != nil {
                        Text("时间待确认").foregroundStyle(Ink.muted).font(.system(size: 12))
                    }
                }.frame(maxWidth: .infinity, minHeight: 54, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).help(archive ? (expanded ? "收起全文" : "查看全文") : "查看桌面便签")
            if archive {
                Button("恢复") { workspace.restore(item.id) }.buttonStyle(KeyStyle(compact: true))
            } else {
                Tool(symbol: "pencil", title: "编辑便签") { workspace.compose(item.id) }
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, expanded ? 6 : 0)
        .background(RoundedRectangle(cornerRadius: 9).fill(hover ? Ink.surface : .clear))
        .onHover { hover = $0 }
        .contextMenu {
            Button("复制文字") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.text, forType: .string)
            }
            if !archive {
                Button(workspace.focusID == item.id ? "退出专注" : "只看这一张") {
                    workspace.setFocus(workspace.focusID == item.id ? nil : item.id)
                    workspace.hide()
                }
                Button("完成") { workspace.complete(item.id) }
                Button("仅收起") { workspace.archive(item.id) }
            }
        }
    }
}

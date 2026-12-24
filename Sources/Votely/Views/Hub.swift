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
            Button(L("新建便签    ⌃⌥N")) { workspace.compose() }
            Button(L("全部便签")) { workspace.showList() }
            Button(L("已完成")) { workspace.showList(.completed) }
            if !workspace.board.shelved.isEmpty {
                Button(L("已收起")) { workspace.showList(.archive) }
            }
            if workspace.focusID != nil {
                Button(L("退出专注")) { workspace.setFocus(nil) }
            }
            Button(L("新手引导…")) { workspace.windows?.showGuide() }
                .disabled(workspace.readError || workspace.voice.phase != .ready)
            if workspace.board.active.contains(where: { $0.example != nil }) {
                Button(L("收起全部示例")) { workspace.hideExamples() }
            } else {
                Button(L("重看三张示例")) { workspace.installExamplesIfNeeded(force: true) }
            }
            Divider()
            if workspace.page == .compose {
                if let id = workspace.editor.draft.target, let original = workspace.board.note(id)?.original {
                    Button(L("复制最初的原话")) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(original, forType: .string)
                    }
                }
                if workspace.board.drafts[workspace.editor.draft.key] != nil {
                    Button(L("放弃当前修改"), role: .destructive) { workspace.discard() }
                }
            }
            Button(L("设置…")) { workspace.windows?.showSettings() }.keyboardShortcut(",", modifiers: .command)
            Divider()
            Button(L("退出 Votely")) { NSApp.terminate(nil) }.keyboardShortcut("q")
        } label: {
            Image(systemName: "ellipsis.circle").font(.system(size: 15))
                .foregroundStyle(Ink.muted).frame(width: 26, height: 26)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .accessibilityLabel(L("更多选项")).hoverHelp(L("外观、数据与退出"))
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
                Text(completed ? L("已完成") : archive ? L("已收起") : L("全部便签")).font(.system(size: 16, weight: .semibold))
                Text("\(source.count)").foregroundStyle(Ink.muted).monospacedDigit()
                Spacer()
                Tool(symbol: "mic", title: L("口述新便签")) {
                    workspace.compose()
                    workspace.beginVoice()
                }.disabled(workspace.readError)
                Tool(symbol: "plus", title: hasDraft ? L("继续草稿  ⌃⌥N") : L("新建便签  ⌃⌥N")) { workspace.compose() }
                    .disabled(workspace.readError)
                HubMenu(workspace: workspace)
                Tool(symbol: "xmark", title: L("收起面板")) { workspace.hide() }
            }
            if !archive { DesktopControls(workspace: workspace) }
            if !archive, let version = workspace.availableVersion {
                Button { workspace.updateService?.checkNow() } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.down.circle")
                        Text(L("Votely %@ 可用", version)).fontWeight(.medium)
                        Spacer()
                        Text(L("查看更新"))
                        Image(systemName: "chevron.right")
                    }.foregroundStyle(Ink.orange).font(.system(size: 12))
                        .frame(height: 23).contentShape(Rectangle())
                }.buttonStyle(.plain).hoverHelp(L("查看更新"))
            }
            if let notice = workspace.storageNotice ?? workspace.notificationNotice ?? workspace.shortcutNotice {
                Button {
                    if workspace.storageNotice != nil { workspace.showFile() }
                    else if workspace.notificationNotice != nil { workspace.windows?.showSettings(.reminders) }
                } label: {
                    Label(notice, systemImage: "exclamationmark.circle").foregroundStyle(Ink.wine)
                        .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                }.buttonStyle(.plain).hoverHelp(notice)
            }
            if workspace.focusID != nil && !archive {
                Button { workspace.setFocus(nil) } label: {
                    HStack {
                        Image(systemName: "moon.fill")
                        Text(L("正在专注")).fontWeight(.medium)
                        Spacer()
                        Text(L("显示全部便签")).foregroundStyle(Ink.muted)
                    }.padding(.horizontal, 10).frame(height: 32)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Ink.surface))
                }.buttonStyle(.plain).hoverHelp(L("退出专注"))
            }
            if hasDraft && !archive {
                Button {
                    workspace.compose()
                } label: {
                    HStack {
                        Image(systemName: "square.and.pencil")
                        Text(L("继续写草稿"))
                        Spacer()
                        Image(systemName: "chevron.right")
                    }.font(.system(size: 12)).foregroundStyle(Ink.muted)
                        .padding(.horizontal, 10).frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Ink.surface))
                }.buttonStyle(.plain).hoverHelp(L("继续写草稿"))
            }
            if source.count >= 5 || !query.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Ink.muted).hoverHelp(L("搜索便签"))
                    TextField(L("搜索便签"), text: $query).textFieldStyle(.plain)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
                            .accessibilityLabel(L("清除搜索")).hoverHelp(L("清除搜索"))
                    }
                }
                .padding(.horizontal, 9).frame(height: 29)
                .background(RoundedRectangle(cornerRadius: 7).fill(Ink.surface))
            }
            if notes.isEmpty {
                VStack(spacing: 12) {
                    if query.isEmpty && !archive {
                        Mark()
                        Text(L("桌面上还没有便签")).font(.system(size: 15, weight: .medium))
                        Text(L("按住 ⌃⌥V 口述，或用 ⌃⌥N 键入。")).foregroundStyle(Ink.muted)
                        Button(L("写一张便签")) { workspace.compose() }.buttonStyle(KeyStyle(kind: .primary))
                            .disabled(workspace.readError)
                    } else {
                        Image(systemName: query.isEmpty ? (completed ? "checkmark.circle" : "archivebox") : "magnifyingglass")
                            .font(.system(size: 20)).foregroundStyle(completed ? Ink.done : Ink.muted)
                        Text(query.isEmpty ? (completed ? L("点便签上的「完成」，就会记录在这里") : L("收起的便签会留在这里")) : L("没有找到相关便签"))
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
                                    Text(L(section.rawValue)).font(.system(size: 12, weight: .medium))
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
                        Text(archive ? L("全部便签") : L("已完成  %ld", workspace.board.completed.count))
                    }
                }.buttonStyle(.plain).foregroundStyle(Ink.muted)
                    .hoverHelp(archive ? L("全部便签") : L("已完成"))
                Spacer()
                Text(L("⌃⌥N 键入   ·   按住 ⌃⌥V 口述")).foregroundStyle(Ink.muted).font(.system(size: 11.5))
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

struct NotePin: View {
    let workspace: Workspace
    let item: Note
    var inList = false
    var body: some View {
        let pinned = workspace.isOnTop(item)
        Tool(symbol: pinned ? "pin.fill" : "pin", title: pinned ? L("取消单张置顶") : L("单独置顶这一张"),
             selected: pinned && !inList, urgent: pinned && !inList) {
            workspace.toggleFloat(item.id)
        }
        .accessibilityValue(pinned ? L("已置顶") : L("仅在桌面"))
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
                    .frame(width: 22).accessibilityLabel(item.isCompleted ? L("已完成") : L("已收起"))
                    .hoverHelp(item.isCompleted ? L("右键可复制、恢复或删除这条完成记录") : L("已收起"))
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
                        if workspace.board.drafts[item.id.uuidString] != nil {
                            Text(L("草稿")).foregroundStyle(Ink.muted).font(.system(size: 11))
                        }
                    }
                    if archive, let date = item.archivedAt {
                        Text(Stamp.clock(date) + (item.isCompleted ? L(" 完成") : L(" 收起")))
                            .foregroundStyle(Ink.muted).font(.system(size: 12))
                    } else if item.schedule.anchor != nil {
                        ScheduleLine(plan: item.schedule, now: workspace.now)
                    } else if item.pendingReason != nil {
                        Text(L("时间待确认")).foregroundStyle(Ink.muted).font(.system(size: 12))
                    }
                }.frame(maxWidth: .infinity, minHeight: 54, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).hoverHelp(archive ? (expanded ? L("收起全文") : L("查看全文")) : L("查看桌面便签"))
            if archive {
                Button(L("恢复")) { workspace.restore(item.id) }.buttonStyle(KeyStyle(compact: true))
            } else {
                HStack(spacing: 2) {
                    NotePin(workspace: workspace, item: item, inList: true)
                    Tool(symbol: "pencil", title: L("编辑便签")) { workspace.compose(item.id) }
                }
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, expanded ? 6 : 0)
        .contentShape(Rectangle())
        .background(RoundedRectangle(cornerRadius: 9).fill(hover ? Ink.surface : .clear))
        .onHover { hover = $0 }
        .contextMenu {
            Button(L("复制文字")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.text, forType: .string)
            }
            if item.isCompleted {
                Button(L("恢复")) { workspace.restore(item.id) }
                Divider()
                Button(role: .destructive) { workspace.deleteCompleted(item.id) } label: {
                    Label(L("删除"), systemImage: "trash")
                }
            }
            if !archive {
                Button(workspace.isOnTop(item) ? L("取消单张置顶") : L("单独置顶这一张")) {
                    workspace.toggleFloat(item.id)
                }
                Button(workspace.focusID == item.id ? L("退出专注") : L("只看这一张")) {
                    workspace.setFocus(workspace.focusID == item.id ? nil : item.id)
                    workspace.hide()
                }
                Button(L("完成")) { workspace.complete(item.id) }
                Button(L("仅收起")) { workspace.archive(item.id) }
            }
        }
    }
}

private struct DesktopControls: View {
    let workspace: Workspace
    var body: some View {
        HStack(spacing: 5) {
            Button { workspace.setDesktopHidden(!workspace.desktopHidden) } label: {
                Label(workspace.desktopHidden ? L("显示便签") : L("收起便签"),
                      systemImage: workspace.desktopHidden ? "eye" : "eye.slash")
                    .frame(maxWidth: .infinity)
            }
            .hoverHelp(L("按住 ⌥ 点菜单栏图标也可切换，不会停止提醒"))
            Divider().frame(height: 15)
            let exceptions = workspace.board.pinExceptions
            let count = workspace.board.active.count
            let partial = workspace.alwaysOnTop && exceptions > 0
            Button { workspace.toggleAllPins() } label: {
                HStack(spacing: 6) {
                    Image(systemName: workspace.alwaysOnTop ? "pin.fill" : "pin")
                        .foregroundStyle(workspace.alwaysOnTop ? Ink.orange : Ink.muted)
                    Text(L("全部置顶"))
                    Text(partial ? "\(count - exceptions)/\(count)" : (workspace.alwaysOnTop ? L("开") : L("关")))
                        .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(workspace.alwaysOnTop ? Ink.orange : Ink.muted)
                }.frame(maxWidth: .infinity)
            }.hoverHelp(partial ? L("恢复全部置顶") :
                (workspace.alwaysOnTop ? L("关闭全部置顶，保留单张图钉") : L("把桌面便签置于其他窗口上方")))
            Divider().frame(height: 15)
            Tool(symbol: "gearshape", title: L("设置  ⌘,")) { workspace.windows?.showSettings() }
                .padding(.horizontal, 6)
        }
        .buttonStyle(KeyStyle(kind: .quiet, compact: true))
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 10).fill(Ink.surface))
    }
}

import AppKit
import SwiftUI
import VotelyCore

enum SettingsSection: String, CaseIterable {
    case general = "通用"
    case reminders = "提醒与时间"
    case shortcuts = "快捷操作"
    case updates = "软件更新"

    var icon: String {
        switch self {
        case .general: "switch.2"
        case .reminders: "bell"
        case .shortcuts: "keyboard"
        case .updates: "arrow.triangle.2.circlepath"
        }
    }
}

extension WindowManager {
    func showSettings(_ section: SettingsSection = .general) {
        guard workspace.finishInline(), workspace.voice.phase == .ready else { return }
        dismissGuideForAction()
        _ = workspace.flush()
        closeHub()
        let window = settingsWindow ?? NSWindow(contentRect: NSRect(x: 0, y: 0, width: 626, height: 462),
            styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = L("Votely 设置")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.backgroundColor = .windowBackgroundColor
        window.level = showingUpdater ? Self.desktop : .floating
        let host = NSHostingView(rootView: SettingsView(workspace: workspace, section: section))
        host.sizingOptions = []
        host.safeAreaRegions = []
        window.contentView = host
        if settingsWindow == nil { window.center() }
        settingsWindow = window
        if !workspace.testing { NSApp.activate() }
        window.makeKeyAndOrderFront(nil)
        Task { await workspace.alerts?.refreshPermission() }
    }
}

struct SettingsView: View {
    @Bindable var workspace: Workspace
    @ViewState private var selected: SettingsSection

    init(workspace: Workspace, section: SettingsSection) {
        self.workspace = workspace
        _selected = ViewState(initialValue: section)
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Mark()
                    Text("Votely").font(.system(size: 17, weight: .semibold))
                }.padding(.horizontal, 11).padding(.bottom, 20)
                ForEach(SettingsSection.allCases, id: \.self) { entry in
                    Button {
                        selected = entry
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: entry.icon).frame(width: 20)
                                .foregroundStyle(selected == entry ? Ink.orange : Ink.muted)
                            Text(L(entry.rawValue))
                            Spacer()
                        }.padding(.horizontal, 10).frame(height: 35)
                            .font(.system(size: 13, weight: selected == entry ? .semibold : .regular))
                            .background(RoundedRectangle(cornerRadius: 8).fill(selected == entry ? Ink.paper : .clear))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).hoverHelp(L(entry.rawValue))
                }
                Spacer()
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("语言")).font(.system(size: 12)).foregroundStyle(Ink.muted)
                    LanguagePicker(workspace: workspace)
                }
                .padding(.horizontal, 10).padding(.bottom, 10)
                Text("Votely \(version)").monospacedDigit().foregroundStyle(Ink.muted)
                    .font(.system(size: 12)).padding(.leading, 10)
            }.padding(.top, 48).padding(.bottom, 21).padding(.horizontal, 12)
                .frame(width: 169).background(Ink.surface)
            VStack(alignment: .leading, spacing: selected == .general ? 14 : (selected == .reminders ? 16 : 18)) {
                Text(L(selected.rawValue)).font(.system(size: 21, weight: .semibold))
                switch selected {
                case .general: general
                case .reminders: reminders
                case .shortcuts: shortcuts
                case .updates:
                    if let service = workspace.updateService {
                        UpdatePreferences(service: service, workspace: workspace, version: version)
                    } else {
                        Text(L("更新服务未启动")).foregroundStyle(Ink.muted)
                    }
                }
                Spacer(minLength: 0)
            }.padding(.horizontal, 28).padding(.top, 45).padding(.bottom, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 626, height: 462)
        .font(.system(size: 13)).foregroundStyle(Ink.text).background(Ink.paper)
        .environment(\.locale, AppLanguage.shared.locale)
        .ignoresSafeArea()
    }

    @ViewBuilder private var general: some View {
        HStack {
            Text(L("外观"))
            Spacer()
            Picker(L("外观"), selection: $workspace.appearance) {
                Text(L("跟随系统")).tag("system")
                Text(L("暖瓷白")).tag("light")
                Text(L("炭黑")).tag("dark")
            }.pickerStyle(.segmented).labelsHidden().frame(width: 270)
        }
        HStack(spacing: 10) {
            Text(L("便签大小"))
            Spacer()
            Slider(value: Binding(get: { workspace.paperSize.scale },
                                  set: { workspace.paperSize.set(($0 * 100).rounded() / 100) }),
                   in: PaperScale.range) { Text(L("全部便签大小")) }
                .labelsHidden().controlSize(.small).frame(width: 164)
                .accessibilityValue("\(workspace.paperSize.percent)%")
            Text("\(workspace.paperSize.percent)%").monospacedDigit().frame(width: 42, alignment: .trailing)
            Button(L("重置")) { workspace.paperSize.reset(reduceMotion: workspace.reduceMotion) }
                .buttonStyle(KeyStyle(compact: true)).disabled(workspace.paperSize.percent == 100)
        }
        hint(L("拖动任意便签右下角可一起调节，双击恢复 100%。"))
        Rule()
        SettingSwitch(title: L("显示桌面便签"), detail: L("收起到菜单栏后，提醒和快捷键仍然有效。"), value:
            Binding(get: { !workspace.desktopHidden }, set: { workspace.setDesktopHidden(!$0) }))
        SettingSwitch(title: L("在所有窗口上方显示"), detail: L("开启后可逐张取消置顶。关闭后保留原有的单张置顶。"),
                      value: $workspace.alwaysOnTop)
        Rule()
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text(L("本地数据")).fontWeight(.medium)
                hint(L("便签和草稿保存在此 Mac，不保存录音。"))
            }
            Spacer()
            Button(L("在 Finder 中查看")) { workspace.showFile() }.buttonStyle(KeyStyle(compact: true))
        }
        HStack(spacing: 8) {
            Button(L("新手引导…")) { workspace.windows?.showGuide() }
            Button(L("重看三张示例")) {
                workspace.windows?.settingsWindow?.orderOut(nil)
                workspace.installExamplesIfNeeded(force: true)
            }
        }.buttonStyle(KeyStyle(compact: true)).disabled(workspace.readError)
    }

    @ViewBuilder private var reminders: some View {
        SettingSwitch(title: L("到点显示提醒卡"), detail: L("Votely 运行时单独弹出，收起便签后也能看到。关闭后仅使用系统通知。"), value: $workspace.reminderCards)
        HStack {
            Button(workspace.waitingForPreview ? L("即将弹出…") : L("试一下提醒卡")) { workspace.previewReminderCard() }
                .buttonStyle(KeyStyle(compact: true))
                .disabled(!workspace.reminderCards || workspace.waitingForPreview || workspace.reminderPreview != nil ||
                          !workspace.board.remindersDue(at: workspace.now).isEmpty)
            hint(L("3 秒后预览，不创建便签"))
        }
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text(L("系统通知")).fontWeight(.medium)
                hint(L(workspace.systemNotificationStatus))
            }
            Spacer()
            Button(L("通知设置…")) { workspace.settings(.notifications) }.buttonStyle(KeyStyle(compact: true))
        }
        Rule()
        VStack(alignment: .leading, spacing: 11) {
            Text(L("时间刻度")).fontWeight(.medium)
            let examples: [(Schedule.Urgency, TimeInterval)] = [
                (.none, 0), (.distant, 7 * 86400), (.today, 6 * 3600), (.soon, 1200), (.expired, 0)
            ]
            HStack(spacing: 7) {
                ForEach(examples.indices, id: \.self) { i in
                    let (level, seconds) = examples[i]
                    VStack(spacing: 6) {
                        VStack(spacing: 6) {
                            Dial(urgency: level, size: 20)
                            TimeRail(fraction: Countdown.fraction(remaining: seconds), urgency: level, compact: true)
                                .padding(.horizontal, 8).opacity(level == .none ? 0 : 1)
                        }
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .background(Ink.tone(level).opacity(0.09), in: RoundedRectangle(cornerRadius: 8))
                        Text(level.label).font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Ink.tone(level)).lineLimit(1).minimumScaleFactor(0.9)
                    }
                    .contentShape(Rectangle()).hoverHelp(level.detail)
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                hint(L("线越短，剩余时间越少。刻度代表 1 小时和 1 天。只设截止时静音。"))
                hint(L("输入日期和任务，默认当天 09:00 提醒。写明时刻则提前 15 分钟。"))
            }
        }
    }

    @ViewBuilder private var shortcuts: some View {
        VStack(spacing: 11) {
            hotkey(L("按住口述，松开保存"), "⌃ ⌥ V")
            hotkey(L("键入新便签"), "⌃ ⌥ N")
            hotkey(L("保存修改"), "⌘ ↩")
            hotkey(L("取消原位编辑"), "Esc")
            Rule()
            hotkey(L("直接修改纸面"), L("双击正文"))
            hotkey(L("微调日期和时间"), L("点选数字后上下滚动"))
            hotkey(L("上下翻页"), L("滚轮或双指滑动"))
            hotkey(L("摇散或按原序叠回"), L("按住顶部点阵快速来回摇动"))
            hotkey(L("连续叠放"), L("长按后拖动，在每张上稍停"))
            hotkey(L("显示或收起全部便签"), L("⌥ 点菜单栏图标"))
        }
        if let warning = workspace.shortcutNotice { hint(warning) }
        Button(L("麦克风设置…")) { workspace.settings(.microphone) }.buttonStyle(KeyStyle(compact: true))
    }

    private func hotkey(_ caption: String, _ key: String) -> some View {
        HStack {
            Text(caption)
            Spacer()
            Text(key).font(.system(size: 12.5, weight: .medium))
                .padding(.horizontal, 9).frame(height: 23)
                .background(RoundedRectangle(cornerRadius: 5).fill(Ink.surface))
        }
    }
}

private func hint(_ text: String) -> some View {
    Text(text).foregroundStyle(Ink.muted).font(.system(size: 12))
        .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
}

private struct SettingSwitch: View {
    let title: String
    let detail: String
    @Binding var value: Bool
    var body: some View {
        HStack(spacing: 15) {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).fontWeight(.medium)
                hint(detail)
            }
            Spacer(minLength: 0)
            Toggle(title, isOn: $value).labelsHidden().toggleStyle(.switch).controlSize(.small).tint(Ink.orange)
        }
    }
}

private struct UpdatePreferences: View {
    @ObservedObject var service: UpdateService
    let workspace: Workspace
    let version: String
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Votely \(version)").font(.system(size: 15, weight: .semibold))
                    hint(L("GitHub 正式版 · Apple 芯片"))
                }
                Spacer()
                Button(workspace.availableVersion == nil ? L("检查更新…") : L("查看更新…")) { service.checkNow() }.buttonStyle(KeyStyle(kind: .primary))
                    .disabled(!service.canCheck)
            }
            Rule()
            SettingSwitch(title: L("自动检查更新"), detail: L("启动时检查一次，运行期间每小时检查 GitHub 正式版。"),
                          value: Binding(get: { service.checks }, set: service.setChecks))
            SettingSwitch(title: L("自动下载并安装"), detail: L("验证签名后，在没有编辑、录音或临近提醒时自动重启安装。"),
                          value: Binding(get: { service.downloads }, set: service.setDownloads))
                .disabled(!service.checks)
            Rule()
            if let status = service.status { hint(status) }
            if let date = service.lastCheck {
                hint(L("上次检查 ") + date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(AppLanguage.shared.locale)))
            }
            Link(L("在 GitHub 查看版本记录 ↗"), destination: URL(string: "https://github.com/HectorGao/Votely/releases")!)
                .foregroundStyle(Ink.orange)
        }
    }
}

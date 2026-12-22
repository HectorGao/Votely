import SwiftUI
import VotelyCore

@MainActor private extension GuideStep {
    var title: String {
        switch self {
        case .reminder: L("说一句，\n到点提醒你。")
        case .split: L("一口气，\n记下三件事。")
        case .stack: L("看一眼，\n知道先做什么。")
        case .menu: L("随时收起，\n随时找回来。")
        }
    }

    var instruction: String {
        switch self {
        case .reminder: L("点麦克风，说出时间和要做的事。\n说完再点一下，便签就保存好了。")
        case .split: L("用「然后」或「最后」分开几件事。\n说完自动分成一叠，各自算时间。")
        case .stack: L("时间条越短，事情越近。点露出的纸边或用滚轮翻页，看看哪件最急。")
        case .menu: L("在菜单栏点声波图标，查看所有便签。按住 ⌥ 再点，就能收起或还原整个桌面。")
        }
    }

    var detail: String {
        switch self {
        case .reminder: L("按住 ⌃⌥V 说话，松开保存")
        case .split: L("按 ⌃⌥N 也能打字记事")
        case .stack: L("按住顶部点阵摇散，长按再拖动叠回")
        case .menu: L("收起桌面后，到点照常提醒")
        }
    }
}

struct GuideView: View {
    static let size = CGSize(width: 758, height: 488)
    let session: GuideSession
    private var step: GuideStep { session.step }
    private var motion: Animation? { session.workspace.reduceMotion ? nil : .smooth(duration: 0.26) }

    private func end() { session.workspace.windows?.guideWindow?.close() }
    private func move(_ delta: Int) {
        withAnimation(motion) { session.move(delta) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Mark(size: 18)
                Text("Votely").font(.system(size: 15, weight: .semibold))
            }.frame(maxWidth: .infinity).frame(height: 51)
            .overlay(alignment: .trailing) {
                LanguagePicker(workspace: session.workspace)
                    .frame(width: 121).padding(.trailing, 25)
            }
            HStack(spacing: 24) {
                introduction.frame(width: 284, alignment: .leading)
                ZStack {
                    InstrumentTray()
                    Group {
                        switch step {
                        case .reminder, .split: GuideCaptureView(session: session)
                        case .stack: GuideStack(session: session)
                        case .menu: GuideMenu(session: session)
                        }
                    }.id(step).transition(.opacity)
                }
                .frame(width: 380, height: 340)
            }.padding(.top, 5)
            Spacer()
            Rule().padding(.horizontal, 34)
            HStack(spacing: 12) {
                Button(step == .menu ? L("关闭引导") : L("跳过引导")) { end() }
                    .buttonStyle(KeyStyle(kind: .quiet))
                    .foregroundStyle(Ink.muted)
                    .disabled(session.busy)
                Spacer()
                if step != .reminder {
                    Button(L("上一步")) { move(-1) }.buttonStyle(KeyStyle(kind: .quiet)).disabled(session.busy)
                }
                Button {
                    if step == .menu {
                        if session.workspace.desktopHidden { session.workspace.setDesktopHidden(false) }
                        end()
                    } else { move(1) }
                } label: {
                    HStack(spacing: 9) {
                        Text(step == .menu ? (session.workspace.desktopHidden ? L("显示桌面便签") : L("开始使用")) : L("下一步"))
                        Image(systemName: step == .menu ? "checkmark" : "arrow.right")
                            .font(.system(size: 11, weight: .semibold))
                    }.frame(minWidth: 69)
                }
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .buttonStyle(KeyStyle(kind: .primary))
                .disabled(session.busy)
            }
            .padding(.leading, 22).padding(.trailing, 35).frame(height: 74)
        }
        .font(.system(size: 13))
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(Ink.text)
        .background(Ink.paper)
        .environment(\.locale, AppLanguage.shared.locale)
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                ForEach(GuideStep.allCases, id: \.self) { position in
                    Capsule().fill(position == step ? Ink.led : position.rawValue < step.rawValue ? Ink.muted : Ink.rule)
                        .frame(width: 21, height: 4)
                }
                Text("\(step.rawValue + 1) / 4").font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Ink.muted).padding(.leading, 6)
            }.accessibilityElement(children: .ignore).accessibilityLabel(L("第 %ld 步，共四步", step.rawValue + 1))
            VStack(alignment: .leading, spacing: 20) {
                Text(step.title).font(.system(size: 32, weight: .semibold)).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text(step.instruction).font(.system(size: 15)).lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(Ink.muted)
            }.id(step).transition(.opacity).padding(.top, 24)
            Spacer(minLength: 16)
            Label(step.detail, systemImage: step.example != nil ? "keyboard" : step == .stack ? "hand.draw" : "bell")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Ink.muted)
                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }.frame(height: 268, alignment: .leading)
    }
}

private struct InstrumentTray: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(Ink.surface.shadow(.inner(color: .black.opacity(0.07), radius: 4, y: 2)))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Ink.text.opacity(0.09), lineWidth: 0.8)
            }
            .accessibilityHidden(true)
    }
}

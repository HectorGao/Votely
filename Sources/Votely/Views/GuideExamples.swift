import SwiftUI
import VotelyCore

/// An isolated deck for learning the time scale. The example clock is frozen
/// so a day never slips to 23 hours while reading the instructions.
struct GuideStack: View {
    let session: GuideSession
    private var samples: [(title: String, seconds: Double, detail: String)] {
        [(L("整理旅行照片"), 604800, L("雾蓝 · 超过一天")),
         (L("核对行程单"), 86400, L("黄铜 · 一天以内")),
         (L("出门取快递"), 600, L("陶橙 · 最后一小时"))]
    }

    var body: some View {
        VStack(spacing: 20) {
            Text(L("点纸边翻页")).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.muted)
            VStack(spacing: -7) {
                ForEach(0..<3, id: \.self) { offset in
                    let index = (session.stackPage + offset) % 3
                    Button { session.stackPage = offset == 0 ? (index + 1) % 3 : index } label: {
                        sample(index, front: offset == 0)
                    }
                    .buttonStyle(.plain)
                    .hoverHelp(L("翻到%@", samples[offset == 0 ? (index + 1) % 3 : index].title))
                    .zIndex(Double(3 - offset))
                    .accessibilityLabel(L("翻到%@", samples[offset == 0 ? (index + 1) % 3 : index].title))
                }
            }
            .id(session.stackPage)
            .transition(.asymmetric(insertion: .offset(y: 8).combined(with: .opacity), removal: .opacity))
            .animation(session.workspace.reduceMotion ? nil : .smooth(duration: 0.24), value: session.stackPage)
            Text(L("双击正文改字，点时钟改时间。")).font(.system(size: 12)).foregroundStyle(Ink.muted)
        }
    }

    private func sample(_ index: Int, front: Bool) -> some View {
        let sample = samples[index]
        let level: Schedule.Urgency = [.distant, .today, .soon][index]
        return Surface(radius: 13) {
            VStack(spacing: 8) {
                if front { Grip().padding(.bottom, 4) }
                HStack {
                    Text(sample.title).font(.system(size: front ? 20 : 14, weight: front ? .semibold : .medium))
                    Spacer()
                    Text(Stamp.distance(sample.seconds)).monospacedDigit().foregroundStyle(Ink.tone(level))
                    Dial(urgency: level)
                }
                if front {
                    HStack {
                        Text(sample.detail).foregroundStyle(Ink.tone(level))
                        Spacer()
                    }.padding(.top, 6)
                }
                TimeRail(fraction: Countdown.fraction(remaining: sample.seconds), urgency: level, compact: !front)
            }
            .padding(.horizontal, 17).padding(.top, front ? 13 : 16).padding(.bottom, front ? 16 : 10)
            .frame(width: front ? 313 : 303)
        }
        .shadow(color: .black.opacity(front ? 0.14 : 0.07), radius: 5, y: 3)
    }
}

struct GuideMenu: View {
    let session: GuideSession
    private var hidden: Bool { session.sampleHidden }
    private var done: Bool { session.sampleDone }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 18) {
            Text(L("试试右上角的声波图标")).fontWeight(.medium).foregroundStyle(Ink.muted)
            VStack(spacing: 0) {
                HStack(spacing: 13) {
                    Text("Votely").fontWeight(.semibold)
                    Spacer()
                    Button { session.sampleHidden.toggle() } label: {
                        Image(nsImage: VotelySymbol.menuImage(hidden ? .hidden : .ready))
                            .renderingMode(.template)
                            .frame(width: 36, height: 29)
                            .background(Ink.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
                            .foregroundStyle(Ink.orange)
                    }.buttonStyle(.plain).contentShape(Rectangle()).accessibilityLabel(hidden ? L("显示示例") : L("收起示例"))
                        .hoverHelp(hidden ? L("显示示例") : L("收起示例"))
                    Image(systemName: "wifi")
                    Text("09:41").monospacedDigit()
                }.padding(.horizontal, 15).frame(height: 37).background(Ink.paper)
                ZStack {
                    if hidden {
                        Label(L("示例已收起"), systemImage: "rectangle.stack")
                            .foregroundStyle(Ink.muted).transition(.opacity)
                    } else {
                        Surface(radius: 12) {
                            VStack(alignment: .leading, spacing: 14) {
                                Grip().frame(maxWidth: .infinity)
                                Button { session.sampleDone.toggle() } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(done ? Ink.done : Ink.muted)
                                        Text(L("完成第一张便签"))
                                            .strikethrough(done).foregroundStyle(done ? Ink.muted : Ink.text)
                                    }.font(.system(size: 16, weight: .medium))
                                    .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).accessibilityLabel(done ? L("恢复示例") : L("完成示例"))
                                    .hoverHelp(done ? L("恢复示例") : L("完成示例"))
                                Text(done ? L("已完成 · 再点一次恢复") : L("点圆圈，完成这件事"))
                                    .foregroundStyle(Ink.muted).font(.system(size: 12))
                            }.padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 17)
                            .frame(width: 244, alignment: .leading)
                        }
                        .shadow(color: .black.opacity(0.11), radius: 6, y: 4)
                        .transition(.scale(scale: 0.12, anchor: UnitPoint(x: 0.74, y: -0.44)).combined(with: .opacity))
                    }
                }
                .frame(width: 320, height: 167).background(Ink.deepSheet)
                .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: hidden)
            }
            .frame(width: 320)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Ink.text.opacity(0.08)))
            Text(L("在菜单栏的「已完成」中回看或恢复。")).font(.system(size: 12)).foregroundStyle(Ink.muted)
        }
    }
}

import AppKit
import SwiftUI
import VotelyCore

// Select the property wrapper explicitly: the 27 SDK also exports a same-name
// macro whose plug-in isn't included in standalone Command Line Tools.
typealias ViewState<Value> = SwiftUI.State<Value>

enum Ink {
    static func pair(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let c = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(c >> 16) / 255, green: CGFloat(c >> 8 & 255) / 255,
                           blue: CGFloat(c & 255) / 255, alpha: 1)
        })
    }

    static let paper = pair(0xF8F7F2, 0x242623)
    static let paleSheet = pair(0xF1EFE7, 0x30332F)
    static let deepSheet = pair(0xEAE7DC, 0x393D37)
    static let text = pair(0x232624, 0xF5F3EC)
    static let muted = pair(0x62665F, 0xB7BBB5)
    static let surface = pair(0xECEBE5, 0x343732)
    static let rule = pair(0xDADAD1, 0x484C45)
    static let orange = pair(0xB04424, 0xFF966E)
    static let led = pair(0xD45525, 0xFF966E)
    static let wine = pair(0x872F45, 0xF694A5)
    static let done = pair(0x446959, 0x99C6AA)

    static func tone(_ level: Schedule.Urgency) -> Color {
        switch level {
        case .none: muted
        case .distant: pair(0x486476, 0xA3BDCB)
        case .today: pair(0x8B611B, 0xE5B864)
        case .soon: orange
        case .expired: wine
        }
    }
}

@MainActor enum Stamp {
    static func distance(_ seconds: TimeInterval) -> String {
        Schedule.distance(seconds, language: AppLanguage.shared.current)
    }
    static func clock(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour,.minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    static func name(_ date: Date, now: Date, allDay: Bool = false, today: Bool = false) -> String {
        let cal = Calendar.current
        let diff = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: date)).day
        let day: String
        switch diff {
        case -1: day = L("昨天")
        case 0: day = today || allDay ? L("今天") : ""
        case 1: day = L("明天")
        case 2 where AppLanguage.shared.current == .chinese: day = "后天"
        default:
            let parts = cal.dateComponents([.year,.month,.day], from: date)
            let sameYear = parts.year == cal.component(.year, from: now)
            if AppLanguage.shared.current == .english {
                let style = Date.FormatStyle().locale(AppLanguage.shared.locale).month(.abbreviated).day()
                day = date.formatted(sameYear ? style : style.year())
            } else {
                let year = sameYear ? "" : "\(parts.year!)年"
                day = "\(year)\(parts.month!)月\(parts.day!)日"
            }
        }
        return allDay ? day : (day.isEmpty ? clock(date) : day + " " + clock(date))
    }
    static func deadline(_ plan: Schedule, now: Date) -> String {
        guard let date = plan.displayedDeadline else { return "" }
        return L("%@ 截止", name(date, now: now, allDay: plan.allDay))
    }
    static func reminder(_ plan: Schedule, now: Date) -> String {
        guard let date = plan.reminder else { return "" }
        return L(date <= now ? "%@ 提醒已到" : "%@ 提醒", name(date, now: now))
    }
    static func lead(_ plan: Schedule, now: Date) -> String? {
        guard let date = plan.reminder, let minutes = plan.leadMinutes else { return nil }
        let boundary = date.addingTimeInterval(Double(minutes) * 60)
        return L("比%1$@ 提前 %2$ld 分钟", name(boundary, now: now, today: true), minutes)
    }
    static func edge(_ note: Note, now: Date) -> String {
        note.showsReminderOnEdge(at: now) ? reminder(note.schedule, now: now) : deadline(note.schedule, now: now)
    }
    static func primary(_ plan: Schedule, now: Date) -> String {
        plan.deadline == nil ? reminder(plan, now: now) : deadline(plan, now: now)
    }
}

struct Mark: View {
    var size: CGFloat = 21
    var body: some View {
        Canvas { context, size in
            let ink = Ink.text.resolve(in: context.environment).cgColor
            let signal = Ink.led.resolve(in: context.environment).cgColor
            context.withCGContext { cg in
                VotelySymbol.draw(in: cg, rect: CGRect(origin: .zero, size: size), ink: ink, signal: signal,
                                  small: size.width < 24)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension Schedule.Urgency {
    var symbol: String {
        switch self {
        case .none: "minus.circle"
        case .distant: "calendar"
        case .today: "clock"
        case .soon: "timer"
        case .expired: "exclamationmark.circle.fill"
        }
    }

    @MainActor var label: String {
        switch self {
        case .none: L("无时间")
        case .distant: L("24 小时外")
        case .today: L("1–24 小时")
        case .soon: L("最后 1 小时")
        case .expired: L("已到时间")
        }
    }

    @MainActor var detail: String {
        switch self {
        case .none: L("未设置提醒或截止时间，纸边不显示时间条")
        case .distant: L("日历 · 还剩一天以上")
        case .today: L("时钟 · 剩余时间超过 1 小时，最多 24 小时")
        case .soon: L("计时器 · 只剩最后 60 分钟")
        case .expired: L("感叹号 · 提醒已到或已截止")
        }
    }
}

struct Dial: View {
    let urgency: Schedule.Urgency
    var size: CGFloat = 14
    var body: some View {
        Image(systemName: urgency.symbol).font(.system(size: size, weight: .medium))
            .foregroundStyle(Ink.tone(urgency)).frame(width: size + 4, height: size + 1)
            .accessibilityLabel(urgency.detail)
    }
}

struct Rule: View {
    var body: some View { Rectangle().fill(Ink.rule).frame(height: 0.8) }
}

struct Surface<Content: View>: View {
    var radius: CGFloat = 16
    @ViewBuilder let content: () -> Content
    var body: some View {
        content()
            .font(.system(size: 13))
            .foregroundStyle(Ink.text)
            .background(Ink.paper)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Ink.text.opacity(0.105), lineWidth: 0.8).allowsHitTesting(false))
            .environment(\.locale, AppLanguage.shared.locale)
    }
}

struct KeyStyle: ButtonStyle {
    enum Kind { case quiet, light, primary, record }
    var kind: Kind = .light
    var compact = false
    @Environment(\.isEnabled) private var enabled
    @ViewState private var hover = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: kind == .quiet ? .regular : .medium))
            .lineLimit(1)
            .padding(.horizontal, compact ? 9 : 12)
            .frame(height: compact ? 26 : 31)
            .foregroundStyle(kind == .primary ? Ink.paper : kind == .record ? Ink.orange : Ink.text)
            .background {
                RoundedRectangle(cornerRadius: compact ? 7 : 8, style: .continuous)
                    .fill(kind == .primary ? Ink.text : (kind == .quiet && !hover ? Color.clear : Ink.surface))
            }
            .contentShape(Rectangle())
            .onHover { hover = $0 }
            .opacity(!enabled ? 0.42 : configuration.isPressed ? 0.60 : hover && kind != .quiet ? 0.84 : 1)
    }
}

struct Tool: View {
    let symbol: String
    let title: String
    var selected = false
    var urgent = false
    let action: () -> Void
    @ViewState private var hovered = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(urgent ? Ink.orange : selected ? Ink.text : Ink.muted)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 7).fill(hovered || selected ? Ink.surface : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .hoverHelp(title)
        .accessibilityLabel(title)
    }
}

struct Grip: View {
    var body: some View {
        Canvas { context, _ in
            for row in 0..<2 {
                for col in 0..<5 {
                    context.fill(Path(ellipseIn: CGRect(x: CGFloat(col * 4), y: CGFloat(row * 4), width: 1.9, height: 1.9)),
                                 with: .color(Ink.muted.opacity(0.68)))
                }
            }
        }.frame(width: 18, height: 6).accessibilityHidden(true)
    }
}

extension View {
    func paperEdge(_ level: Schedule.Urgency, below: Bool = false) -> some View {
        overlay(alignment: below ? .bottom : .top) {
            if level != .none {
                Capsule().fill(Ink.tone(level))
                    .frame(height: below ? 3 : 4)
                    .padding(.horizontal, 14)
                    .padding(below ? .bottom : .top, 1)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

/// A time bar starts at the same edge of every exposed sheet. The two
/// engraved marks indicate one hour and one day. A fixed stop remains when
/// the last sliver runs out, so an expired reminder cannot look untimed.
struct TimeRail: View {
    let fraction: Double
    let urgency: Schedule.Urgency
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Fill: Shape {
        var fraction: Double
        var animatableData: Double {
            get { fraction }
            set { fraction = newValue }
        }
        func path(in rect: CGRect) -> Path {
            var fill = rect
            fill.size.width = max(rect.height, rect.width * fraction)
            return Capsule().path(in: fill)
        }
    }

    var body: some View {
        let ink = Ink.tone(urgency)
        let thickness: CGFloat = compact ? 2.5 : 3
        GeometryReader { bounds in
            let width = bounds.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Ink.text.opacity(0.095)).frame(height: thickness)
                if urgency == .expired {
                    Circle().fill(ink).frame(width: 6, height: 6)
                } else {
                    Fill(fraction: fraction).fill(ink)
                        .animation(reduceMotion ? nil : .smooth(duration: 0.25), value: fraction)
                        .frame(height: thickness)
                }
                ForEach([3600.0, 86400.0], id: \.self) { time in
                    Rectangle().fill(Ink.paper.opacity(0.9)).frame(width: 1, height: thickness)
                        .offset(x: width * Countdown.fraction(remaining: time))
                }
            }.frame(height: bounds.size.height)
        }
        .frame(height: 6).clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    func countdownEdge(_ note: Note, now: Date, exposed: Bool = false) -> some View {
        overlay(alignment: .top) {
            if let value = Countdown(note: note, at: now) {
                TimeRail(fraction: value.fraction, urgency: note.edgeSignal(at: now), compact: exposed)
                    .padding(.horizontal, exposed ? 13 : 16)
                    .padding(.top, exposed ? 23 : 1)
            }
        }
    }
}

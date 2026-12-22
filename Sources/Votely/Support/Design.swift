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

enum Stamp {
    static func clock(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour,.minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
    static func name(_ date: Date, now: Date, allDay: Bool = false, today: Bool = false) -> String {
        let cal = Calendar.current
        let diff = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: date)).day
        let day: String
        switch diff {
        case -1: day = "昨天"
        case 0: day = today || allDay ? "今天" : ""
        case 1: day = "明天"
        case 2: day = "后天"
        default:
            let parts = cal.dateComponents([.year,.month,.day], from: date)
            let year = parts.year == cal.component(.year, from: now) ? "" : "\(parts.year!)年"
            day = "\(year)\(parts.month!)月\(parts.day!)日"
        }
        return allDay ? day : (day.isEmpty ? clock(date) : day + " " + clock(date))
    }
    static func deadline(_ plan: Schedule, now: Date) -> String {
        guard let date = plan.displayedDeadline else { return "" }
        return name(date, now: now, allDay: plan.allDay) + " 截止"
    }
    static func reminder(_ plan: Schedule, now: Date) -> String {
        guard let date = plan.reminder else { return "" }
        return name(date, now: now) + (date <= now ? " 提醒已到" : " 提醒")
    }
    static func lead(_ plan: Schedule, now: Date) -> String? {
        guard let date = plan.reminder, let minutes = plan.leadMinutes else { return nil }
        let boundary = date.addingTimeInterval(Double(minutes) * 60)
        return "比\(name(boundary, now: now, today: true)) 提前 \(minutes) 分钟"
    }
    static func edge(_ note: Note, now: Date) -> String {
        note.showsReminderOnEdge(at: now) ? reminder(note.schedule, now: now) : deadline(note.schedule, now: now)
    }
    static func primary(_ plan: Schedule, now: Date) -> String {
        plan.deadline == nil ? reminder(plan, now: now) : deadline(plan, now: now)
    }
}

struct Mark: View {
    var body: some View {
        HStack(alignment: .center, spacing: 1.8) {
            ForEach(Array([6, 12, 19, 13, 6, 11, 5].enumerated()), id: \.offset) { i, h in
                Capsule().fill(i == 2 ? Ink.led : Ink.text).frame(width: 2.2, height: CGFloat(h))
            }
        }.accessibilityHidden(true)
    }
}

struct Dial: View {
    let urgency: Schedule.Urgency
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<4, id: \.self) { index in
                RoundedRectangle(cornerRadius: 0.85)
                    .fill(index < urgency.rawValue ? Ink.tone(urgency) : Ink.rule)
                    .frame(width: 3.4, height: 12)
            }
        }.accessibilityHidden(true)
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
            .environment(\.locale, Locale(identifier: "zh-Hans-CN"))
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
        .help(title)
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

struct PageNumber: View {
    let number: Int
    let urgency: Schedule.Urgency
    var compact = false
    // Untimed pages use quiet index inks. Only scheduled notes get a
    // matching time stripe, and orange and red always mean time pressure.
    private var ink: Color {
        guard urgency == .none else { return Ink.tone(urgency) }
        switch (number - 1) % 3 {
        case 0: return Ink.pair(0x38645B, 0x9CC8BA)
        case 1: return Ink.pair(0x635878, 0xC7BBDA)
        default: return Ink.muted
        }
    }
    var body: some View {
        Text(String(format: "%02d", number))
            .font(.system(size: compact ? 11.5 : 12, weight: .bold, design: .monospaced))
            .foregroundStyle(Ink.paper)
            .frame(minWidth: compact ? 23 : 26, minHeight: compact ? 19 : 21)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(ink))
            .accessibilityLabel("第 \(number) 张")
    }
}

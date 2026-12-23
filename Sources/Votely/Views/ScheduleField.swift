import AppKit
import SwiftUI
import VotelyCore

/// The same segmented editor lives on a scaled paper and in the menu panel.
/// Each segment owns its hit area. Calendar arithmetic never depends on glyph
/// widths, the physical cursor position, or a synthesized key event.
struct ScheduleField: View {
    let title: String
    @Binding var date: Date
    let allDay: Bool
    let small: Bool
    let weekdaysOnly: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focus: Calendar.Component?
    @ViewState private var showingCalendar = false
    @ViewState private var digits = ""
    @ViewState private var preferredDay: Int?

    private var parts: [Calendar.Component] {
        allDay ? [.year, .month, .day] : [.year, .month, .day, .hour, .minute]
    }

    var body: some View {
        HStack(spacing: 0) {
            segment(.year, L("年"))
            Text("/")
            segment(.month, L("月"))
            Text("/")
            segment(.day, L("日"))
            if !allDay {
                segment(.hour, L("小时")).padding(.leading, 5)
                Text(":")
                segment(.minute, L("分钟"))
            }
        }
        .font(.system(size: small ? 12 : 13).monospacedDigit())
        .foregroundStyle(Ink.muted)
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7).fill(Ink.surface))
        .fixedSize()
        .hoverHelp(L("点选数字，上下滚动调整。双击日期打开日历。"))
        .onChange(of: focus) { resetInput() }
        .task(id: digits) {
            guard !digits.isEmpty else { return }
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            digits = ""
        }
        .popover(isPresented: $showingCalendar) {
            DatePicker(title, selection: $date, displayedComponents: .date)
                .labelsHidden().datePickerStyle(.graphical)
                .environment(\.locale, AppLanguage.shared.locale)
                .padding(8)
                .onChange(of: date) { showingCalendar = false }
        }
    }

    private func segment(_ part: Calendar.Component, _ name: String) -> some View {
        let active = focus == part
        let number = Calendar.current.component(part, from: date)
        let value = String(format: part == .year ? "%04d" : "%02d", number)
        let typingYear = active && part == .year && (1...3).contains(digits.count)
        return Text(typingYear ? digits.padding(toLength: 4, withPad: "·", startingAt: 0) : value)
            .contentTransition(.numericText(value: date.timeIntervalSinceReferenceDate))
            .animation(reduceMotion ? nil : .smooth(duration: 0.12), value: number)
            .foregroundStyle(active ? Ink.paper : Ink.text)
            .frame(width: part == .year ? (small ? 36 : 39) : (small ? 21 : 23), height: small ? 20 : 22)
            .background(RoundedRectangle(cornerRadius: 5).fill(active ? Ink.orange : .clear))
            .overlay {
                Input(title: title, part: part, active: active, select: { double in
                    resetInput()
                    focus = part
                    if double && ![.hour, .minute].contains(part) { showingCalendar = true }
                }, step: { step(part, by: $0) })
                .accessibilityHidden(true)
            }
            .focusable()
            .focused($focus, equals: part)
            .focusEffectDisabled()
            .onKeyPress { key in handle(key, part: part) }
            .accessibilityLabel(title + (AppLanguage.shared.current == .english ? " " : "") + name)
            .accessibilityValue(value)
            .accessibilityAdjustableAction { direction in
                step(part, by: direction == .increment ? 1 : -1)
            }
    }

    private func resetInput() {
        digits = ""
        preferredDay = nil
    }

    private func step(_ part: Calendar.Component, by delta: Int) {
        digits = ""
        if (part == .month || part == .year) && preferredDay == nil {
            preferredDay = Calendar.current.component(.day, from: date)
        }
        guard let next = ScheduleAdjustment.step(date, part, by: delta, preferredDay: preferredDay,
                                                weekdaysOnly: weekdaysOnly) else { return }
        date = next
    }

    private func handle(_ key: KeyPress, part: Calendar.Component) -> KeyPress.Result {
        guard key.modifiers.intersection([.command, .option, .control]).isEmpty else { return .ignored }
        switch key.key {
        case .upArrow: step(part, by: 1)
        case .downArrow: step(part, by: -1)
        case .leftArrow, .rightArrow:
            guard let index = parts.firstIndex(of: part) else { return .ignored }
            focus = parts[(index + (key.key == .leftArrow ? -1 : 1) + parts.count) % parts.count]
        default:
            guard let digit = key.characters.first?.wholeNumberValue else { return .ignored }
            preferredDay = nil
            let length = part == .year ? 4 : 2
            if digits.count == length { digits = "" }
            digits += String(digit)
            if part == .year && digits.count < length { return .handled }
            if let value = Int(digits), let next = ScheduleAdjustment.entering(value, in: part, of: date) {
                date = next
            }
        }
        return .handled
    }

    fileprivate struct Input: NSViewRepresentable {
        let title: String
        let part: Calendar.Component
        let active: Bool
        let select: (Bool) -> Void
        let step: (Int) -> Void

        func makeNSView(context: Context) -> Field { Field() }
        func updateNSView(_ view: Field, context: Context) { view.input = self }
    }

    final class Field: NSView {
        fileprivate var input: Input?
        var part: Calendar.Component? { input?.part }
        var title: String? { input?.title }
        private var travel: CGFloat = 0
        private var lastScroll: TimeInterval = 0

        override var needsPanelToBecomeKey: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            travel = 0
            input?.select(event.clickCount == 2)
        }

        override func scrollWheel(with event: NSEvent) {
            guard let input, input.active, window?.isKeyWindow == true,
                  event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty else {
                travel = 0
                super.scrollWheel(with: event)
                return
            }
            let delta = event.scrollingDeltaY
            guard event.momentumPhase.isEmpty, event.phase.intersection([.ended, .cancelled]).isEmpty,
                  abs(delta) > abs(event.scrollingDeltaX) else {
                travel = 0
                return
            }
            // Discrete wheels move one unit per notch. Require deliberate
            // movement on a trackpad and discard motion on reversal or lift.
            if event.hasPreciseScrollingDeltas {
                if event.phase.contains(.began) || event.timestamp - lastScroll > 0.25 || delta * travel < 0 {
                    travel = 0
                }
                lastScroll = event.timestamp
                travel += delta
                guard abs(travel) >= 20 else { return }
            }
            travel = 0
            input.step(delta > 0 ? 1 : -1)
        }
    }
}

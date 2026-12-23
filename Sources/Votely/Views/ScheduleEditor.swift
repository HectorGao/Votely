import SwiftUI
import VotelyCore

struct ScheduleEditor: View {
    let editor: Editor
    let now: Date
    var onPaper = false
    private var plan: Schedule { editor.schedule }
    private var future: Date {
        let next = now.addingTimeInterval(600)
        return Calendar.current.dateInterval(of: .minute, for: next)?.start ?? next
    }
    private var dueTime: Date { plan.displayedDeadline ?? future.addingTimeInterval(3600) }
    private var note: String {
        if let alarm = plan.reminder {
            if alarm <= now { return L("这个提醒时间已到，请检查是否需要改期。") }
            if let due = plan.deadline, alarm > due {
                return L("提醒比截止晚 %@。", Stamp.distance(alarm.timeIntervalSince(due)))
            }
            if let repeatName = plan.repeatingLabel {
                let days = plan.repetition == .weekdays ? L("周一至周五") : L(repeatName)
                return L("%@重复，下一次在 %@。", days, Stamp.name(alarm, now: now, today: true))
            }
            let en = AppLanguage.shared.current == .english
            return L("%@ 提醒一次", Stamp.name(alarm, now: now, today: true))
                + (Stamp.lead(plan, now: now).map { (en ? ", " : "，") + $0 } ?? "") + (en ? "." : "。")
        }
        if plan.deadline != nil { return L("仅设截止，便签会变色，系统不发通知。") }
        return L("两个时间都可留空。")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            timeRow(L("提醒我"), symbol: "bell", isOn: Binding(get: { plan.reminder != nil }, set: {
                editor.setReminder($0 ? future : nil)
            }), date: Binding(get: { plan.reminder ?? future }, set: { editor.setReminder($0) }),
                weekdaysOnly: plan.repetition == .weekdays)
            if plan.reminder != nil {
                let compact = onPaper && AppLanguage.shared.current == .english
                HStack(spacing: onPaper ? 8 : 18) {
                    if compact {
                        Image(systemName: "repeat").foregroundStyle(Ink.muted).hoverHelp(L("重复提醒"))
                    } else {
                        Label(L("重复"), systemImage: "repeat").foregroundStyle(Ink.muted).fixedSize().hoverHelp(L("重复规则"))
                    }
                    Picker(L("重复提醒"), selection: Binding<RepeatRule?>(
                        get: { plan.repetition }, set: { editor.setRepeat($0, now: now) })) {
                        Text(L("仅一次")).tag(nil as RepeatRule?)
                        ForEach(RepeatRule.allCases, id: \.self) { rule in
                            Text(compact && rule == .weekdays ? L("周一至周五") : L(rule.name)).tag(Optional(rule))
                        }
                    }.labelsHidden().pickerStyle(.segmented)
                        .controlSize(onPaper || AppLanguage.shared.current == .english ? .small : .regular)
                        .accessibilityLabel(L("重复提醒"))
                }
            }
            timeRow(L("最晚完成"), symbol: "flag", isOn: Binding(get: { plan.deadline != nil }, set: {
                editor.setDeadline($0 ? dueTime : nil, allDay: false)
            }), date: Binding(get: { dueTime }, set: { editor.setDeadline($0, allDay: plan.allDay) }), allDay: plan.allDay)
            if plan.deadline != nil {
                HStack {
                    Spacer()
                    Toggle(L("只设日期"), isOn: Binding(get: { plan.allDay }, set: { allDay in
                        let date = allDay ? dueTime :
                            Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: dueTime) ?? dueTime
                        editor.setDeadline(date, allDay: allDay)
                    })).toggleStyle(.checkbox).font(.system(size: 12))
                }
            }
            HStack(spacing: 6) {
                Button(L("10 分钟后")) { editor.setReminder(Date().addingTimeInterval(600)) }
                    .hoverHelp(L("从现在起 10 分钟后提醒"))
                if let deadline = plan.deadline, !plan.allDay {
                    if deadline.timeIntervalSince(now) > 900 {
                        Button(L("提前 15 分钟")) { editor.setReminder(deadline.addingTimeInterval(-900)) }
                    }
                    if deadline > now {
                        Button(L("截止时提醒")) { editor.setReminder(deadline) }
                    }
                } else if onPaper {
                    Button(L("1 天后")) { editor.setReminder(Calendar.current.date(byAdding: .day, value: 1, to: Date())) }
                    Button(L("1 周后")) { editor.setReminder(Calendar.current.date(byAdding: .day, value: 7, to: Date())) }
                }
                Spacer(minLength: 0)
                if !onPaper {
                    Button(L("取消")) { editor.cancelTiming() }.buttonStyle(KeyStyle(kind: .quiet, compact: true))
                }
            }
            .buttonStyle(KeyStyle(compact: true))
            Text(note).font(.system(size: 12)).foregroundStyle(Ink.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 3)
    }

    private func timeRow(_ text: String, symbol: String, isOn: Binding<Bool>,
                         date: Binding<Date>, allDay: Bool = false, weekdaysOnly: Bool = false) -> some View {
        HStack(spacing: 8) {
            Toggle(isOn: isOn) {
                Label(text, systemImage: symbol).labelStyle(.titleAndIcon)
            }.toggleStyle(.checkbox).fixedSize()
                .hoverHelp(symbol == "bell" ? L("到点弹出提醒卡") : L("只改变颜色，不弹出提醒"))
            Spacer(minLength: 4)
            if isOn.wrappedValue {
                ScheduleField(title: text, date: date, allDay: allDay, small: onPaper, weekdaysOnly: weekdaysOnly)
            } else {
                Button(L("设置时间")) { isOn.wrappedValue = true }.buttonStyle(.plain)
                    .foregroundStyle(Ink.muted).font(.system(size: 12))
            }
        }.frame(minHeight: 25)
    }
}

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
            if alarm <= now { return "这个提醒时间已到，请检查是否需要改期。" }
            if let due = plan.deadline, alarm > due {
                return "提醒比截止晚 " + Schedule.distance(alarm.timeIntervalSince(due)) + "。"
            }
            if let repeatName = plan.repeatingLabel {
                let days = plan.repetition == .weekdays ? "周一至周五" : repeatName
                return "\(days)重复，下一次在 \(Stamp.name(alarm, now: now, today: true))。"
            }
            return Stamp.name(alarm, now: now, today: true) + " 提醒一次"
                + (Stamp.lead(plan, now: now).map { "，" + $0 } ?? "") + "。"
        }
        if plan.deadline != nil { return "仅设截止，便签会变色，系统不发通知。" }
        return "两个时间都可留空。"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            timeRow("提醒我", symbol: "bell", isOn: Binding(get: { plan.reminder != nil }, set: {
                editor.setReminder($0 ? future : nil)
            }), date: Binding(get: { plan.reminder ?? future }, set: { editor.setReminder($0) }))
            if plan.reminder != nil {
                HStack(spacing: onPaper ? 8 : 18) {
                    Label("重复", systemImage: "repeat").foregroundStyle(Ink.muted)
                    Picker("重复提醒", selection: Binding<RepeatRule?>(
                        get: { plan.repetition }, set: { editor.setRepeat($0, now: now) })) {
                        Text("仅一次").tag(nil as RepeatRule?)
                        ForEach(RepeatRule.allCases, id: \.self) { rule in
                            Text(rule.name).tag(Optional(rule))
                        }
                    }.labelsHidden().pickerStyle(.segmented).controlSize(onPaper ? .small : .regular)
                }
            }
            timeRow("最晚完成", symbol: "flag", isOn: Binding(get: { plan.deadline != nil }, set: {
                editor.setDeadline($0 ? dueTime : nil, allDay: false)
            }), date: Binding(get: { dueTime }, set: { editor.setDeadline($0, allDay: plan.allDay) }), allDay: plan.allDay)
            if plan.deadline != nil {
                HStack {
                    Spacer()
                    Toggle("只设日期", isOn: Binding(get: { plan.allDay }, set: { allDay in
                        let date = allDay ? dueTime :
                            Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: dueTime) ?? dueTime
                        editor.setDeadline(date, allDay: allDay)
                    })).toggleStyle(.checkbox).font(.system(size: 12))
                }
            }
            HStack(spacing: 6) {
                Button("10 分钟后") { editor.setReminder(Date().addingTimeInterval(600)) }
                    .help("从现在起 10 分钟后提醒")
                if let deadline = plan.deadline, !plan.allDay {
                    if deadline.timeIntervalSince(now) > 900 {
                        Button("提前 15 分钟") { editor.setReminder(deadline.addingTimeInterval(-900)) }
                    }
                    if deadline > now {
                        Button("到点提醒") { editor.setReminder(deadline) }
                    }
                } else if onPaper {
                    Button("1 天后") { editor.setReminder(Calendar.current.date(byAdding: .day, value: 1, to: Date())) }
                    Button("1 周后") { editor.setReminder(Calendar.current.date(byAdding: .day, value: 7, to: Date())) }
                }
                Spacer(minLength: 0)
                if !onPaper {
                    Button("取消") { editor.cancelTiming() }.buttonStyle(KeyStyle(kind: .quiet, compact: true))
                }
            }
            .buttonStyle(KeyStyle(compact: true))
            Text(note).font(.system(size: 12)).foregroundStyle(Ink.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 3)
    }

    private func timeRow(_ text: String, symbol: String, isOn: Binding<Bool>,
                         date: Binding<Date>, allDay: Bool = false) -> some View {
        HStack(spacing: 8) {
            Toggle(isOn: isOn) {
                Label(text, systemImage: symbol).labelStyle(.titleAndIcon)
            }.toggleStyle(.checkbox).fixedSize()
            Spacer(minLength: 4)
            if isOn.wrappedValue {
                DatePicker(text, selection: date, displayedComponents: allDay ? [.date] : [.date, .hourAndMinute])
                    .labelsHidden().datePickerStyle(.field).fixedSize()
                    .controlSize(onPaper ? .small : .regular)
                    .environment(\.locale, Locale(identifier: "zh_CN@hours=h23"))
            } else {
                Button("设置时间") { isOn.wrappedValue = true }.buttonStyle(.plain)
                    .foregroundStyle(Ink.muted).font(.system(size: 12))
            }
        }.frame(minHeight: 25)
    }
}

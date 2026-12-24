import Foundation
import Testing
@testable import VotelyCore

private let origin = Date(timeIntervalSince1970: 1_800_000_000)

@Test func commonTimeScaleOnNewAndOldPaper() throws {
    for (seconds, fraction, label, ink) in [
        (604800.0, 0.94, "7 天", Schedule.Urgency.distant), (86400, 0.64, "1 天", .today),
        (3600, 0.32, "1 小时", .soon), (600, 0.14, "10 分钟", .soon),
        (60, 0.04, "1 分钟", .soon), (15, 0.01, "15 秒", .soon), (0, 0, "已到点", .expired)
    ] {
        let plan = Schedule(reminder: origin.addingTimeInterval(seconds))
        for created in [origin, origin.addingTimeInterval(-3000000)] {
            let item = Note(text: "试一下", schedule: plan, now: created)
            let value = try #require(Countdown(note: item, at: origin))
            #expect(abs(value.fraction - fraction) < 1e-9)
            #expect(value.label == label)
            #expect(value.isReminder)
            #expect(item.edgeSignal(at: origin) == ink)
        }
    }
    #expect(Countdown(note: Note(text: "一张纸"), at: origin) == nil)
    var previous = 0.0
    for interval in 1...604800 {
        let now = Countdown.fraction(remaining: Double(interval))
        guard previous < now && now <= 1 else {
            Issue.record("scale discontinuity at \(interval) s")
            return
        }
        previous = now
    }
    #expect(Countdown.fraction(remaining: 864000) > previous)
    #expect(Countdown.fraction(remaining: 31536000) < 1)
    #expect(Countdown.fraction(remaining: -1) == 0)
}

@Test func expandingNeverPicksTheNeighbouringDisplay() {
    let main = CGRect(x: 0, y: 56, width: 3360, height: 1803)
    let side = CGRect(x: -2056, y: 392, width: 2056, height: 1291)
    let top = CGPoint(x: -5, y: 398)
    for height in [180, 320, 446] {
        let size = CGSize(width: 348, height: height)
        let panel = Placement.frame(top: top, size: size, screens: [main, side], preferAnchor: true)
        #expect(side.contains(panel))
        #expect(panel.minY == side.minY && panel.maxX == side.maxX)
        #expect(main.contains(Placement.frame(top: top, size: size, screens: [main, side])))
        #expect(main.contains(Placement.frame(top: top, size: size, screens: [main], preferAnchor: true)))
    }
}

@Test func nextVisibleTimeMovesAfterAcknowledgement() throws {
    let wake = origin.addingTimeInterval(600)
    let due = origin.addingTimeInterval(86400)
    var item = Note(text: "交稿", schedule: Schedule(reminder: wake, deadline: due))
    #expect(Countdown(note: item, at: origin)?.event == wake)
    #expect(Countdown(note: item, at: wake)?.label == "已到点")
    item.acknowledgedReminder = wake
    #expect(Countdown(note: item, at: wake)?.event == due)
    #expect(Countdown(note: item, at: wake)?.isReminder == false)
    #expect(Countdown(note: item, at: due)?.label == "已截止")
    #expect(Countdown(note: item, at: due.addingTimeInterval(60))?.label == "已逾期")
    item.schedule.reminder = due.addingTimeInterval(600)
    #expect(Countdown(note: item, at: origin)?.event == due)
}

@Test func oneDeliberateShakePerHold() {
    func count(_ values: [CGFloat], spacing: Double = 0.08, vertical: Bool = false) -> Int {
        var input = StackShake(start: .zero, at: 0)
        var triggers = 0
        for (index, v) in values.enumerated() {
            let p = vertical ? CGPoint(x: 4, y: v) : CGPoint(x: v, y: 4)
            if input.sample(p, at: Double(index + 1) * spacing) { triggers += 1 }
        }
        return triggers
    }
    #expect(count([40, -20, 28, -25, 43, -19, 42, -20]) == 1)
    #expect(count([100, 145, 168, 101, 172, 112], vertical: true) == 1)
    #expect(count([10, 20, 30, 22, 14, 6, -2, 6, 14, 22, 30, 23, 15, 7, -1], spacing: 0.012) == 1)
    #expect(count([40, -20, 28, -25], spacing: 0.32) == 0)
    #expect(count([100, -90, 80]) == 0)
    #expect(count([6, -5, 9, -6, 11, -9, 8, -7]) == 0)
    #expect(count([49, 88, 145, 188, 250, 226, 258]) == 0)
}

private func makeStack() -> (Board, [UUID]) {
    var board = Board()
    let ids = ["Ａ", "Ｂ", "Ｃ", "Ｄ", "其他"].map { title in
        var draft = Draft(now: origin)
        draft.text = title
        draft.customSchedule = Schedule(reminder: origin.addingTimeInterval(600))
        return board.save(draft, position: CGPoint(x: 450, y: 800), now: origin)!
    }
    board.join(ids[1], onto: ids[2])
    board.join(ids[0], onto: ids[1])
    board.join(ids[3], onto: ids[0])
    return (board, ids)
}

private let points = [CGPoint(x: 450, y: 800), CGPoint(x: 825, y: 800),
                      CGPoint(x: 75, y: 800), CGPoint(x: 450, y: 600)]

@Test func spreadGatherRoundTripAfterTurnAndRestart() throws {
    var (board, ids) = makeStack()
    board.cycle(ids[3])
    var draft = Draft(note: board.note(ids[1]), now: origin)
    draft.text = "待保存"
    board.drafts[draft.key] = draft
    let before = board
    board.spread(ids[1], positions: points)
    board.spread(ids[0], positions: Array(points.prefix(2)))
    #expect(board == before)
    board.spread(ids[0], positions: points)
    #expect(board.visible.count == 5)
    #expect(board.looseSheets(for: ids[1]).map(\.position) == points)
    #expect(board.looseSheets(for: ids[1]).map(\.id) == Array(ids.prefix(4)))
    var restored = try JSONDecoder().decode(Board.self, from: JSONEncoder().encode(board))
    restored.gather(ids[0])
    #expect(restored == before)
    board.gather(ids[2])
    #expect(board.members(of: board.note(ids[0])!).allSatisfy { $0.position == points[2] })
    #expect(board.note(ids[4]) == before.note(ids[4]))
}

@Test func stackingFollowsHandsInsteadOfCreationOrder() {
    var (board, ids) = makeStack()
    board.spread(ids[3], positions: points)
    board.join(ids[1], onto: ids[3])
    board.join(ids[0], onto: ids[2])
    board.join(ids[0], onto: ids[1])
    let first = board.note(ids[0])!
    #expect(board.members(of: first).map(\.id) == [ids[0], ids[2], ids[1], ids[3]])
    #expect(board.members(of: first).map(\.stackOrder) == [1, 2, 3, 4])
    #expect(board.looseSheets(for: ids[3]).isEmpty)
    #expect(board.visible.count == 2)
}

@Test func gatheringNeverReclaimsOtherStacksOrFinishedWork() {
    var (board, ids) = makeStack()
    board.spread(ids[3], positions: points)
    board.join(ids[0], onto: ids[4])
    board.complete(ids[3], at: origin)
    board.gather(ids[2])
    #expect(board.visible.count == 2)
    #expect(board.members(of: board.note(ids[2])!).map(\.id) == [ids[1], ids[2]])
    #expect(board.members(of: board.note(ids[0])!).map(\.id) == [ids[0], ids[4]])
    #expect(board.completed.map(\.id) == [ids[3]])
}

@Test func keepSpreadInsideTheCurrentScreen() {
    let screen = CGRect(x: -1440, y: 86, width: 1440, height: 876)
    let obstacle = CGRect(x: -1440, y: 170, width: 348, height: 225)
    let sizes = [210, 175, 192, 157, 162].map { CGSize(width: 348, height: $0) }
    for hand in [CGPoint(x: -750, y: 720), CGPoint(x: -1450, y: 990), CGPoint(x: -55, y: 100)] {
        let spread = Placement.spread(top: hand, sizes: sizes, screen: screen, occupied: [obstacle])
        #expect(spread.count == sizes.count)
        var taken = [obstacle]
        for (point, size) in zip(spread, sizes) {
            let box = CGRect(x: point.x, y: point.y - size.height, width: size.width, height: size.height)
            #expect(screen.contains(box))
            #expect(!taken.contains { $0.intersects(box) })
            taken.append(box)
        }
    }
}

@Test func oneWeekDayAndTenMinutesSpokenCountdown() throws {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 28800)!
    for (words, delta) in [("1周后提醒我整理照片", 604800), ("一周之后提醒我整理照片", 604800),
                           ("整理照片，一个星期后提醒我", 604800), ("过一个礼拜提醒我整理照片", 604800),
                           ("整理照片，2 周后提醒我", 1209600), ("一天后提醒我整理照片", 86400),
                           ("整理照片，10分钟后提醒我", 600)] {
        var draft = Draft(now: origin)
        draft.appendSpeech(words, now: origin, calendar: cal)
        let result = draft.resolved(calendar: cal)
        #expect(result.text == "整理照片")
        #expect(result.schedule.reminder == origin.addingTimeInterval(Double(delta)))
        #expect(result.schedule.repetition == nil)
        #expect(result.schedule.deadline == nil)
    }
    for words in ["一周后再说", "别在一周后提醒我", "每隔一周提醒我", "0周后提醒我整理照片"] {
        #expect(MandarinTime.parse(words, now: origin).schedule.reminder == nil)
    }
    cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    let reference = cal.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 9, minute: 12))!
    let alarm = try #require(MandarinTime.parse("一周后提醒我写周报", now: reference, calendar: cal).schedule.reminder)
    #expect(cal.component(.hour, from: alarm) == 9)
    #expect(alarm.timeIntervalSince(reference) == 604800 - 3600)
}

@Test func proportionalPaperCornerUsesOneBaseline() {
    let original = CGSize(width: 348, height: 224)
    let bigger = PaperScale.dragged(from: 1, size: original, dx: 69.6, dy: -44.8)
    #expect(abs(bigger - 1.20) < 1e-6)
    #expect(PaperScale.size(original, at: bigger) == CGSize(width: 418, height: 269))
    #expect(PaperScale.dragged(from: 1, size: original, dx: 460, dy: -300) == 1.5)
    #expect(PaperScale.dragged(from: 1, size: original, dx: -700, dy: 310) == 0.8)
    #expect(PaperScale.dragged(from: 1, size: original, dx: 2, dy: -1) == 1)
    #expect(PaperScale.dragged(from: 1, size: original, dx: 0, dy: -110) > 1)
    #expect(PaperScale.dragged(from: 1, size: original, dx: -40, dy: 0) < 1)
    #expect(PaperScale.bounded(.nan) == 1)
    #expect(PaperScale.bounded(0) == 1)
}

@Test func collectValidatesEveryTargetAndAppendsStacksInHandOrder() throws {
    var (board, ids) = makeStack()
    board.spread(ids[3], positions: points)
    board.join(ids[1], onto: ids[2])
    board.toggleFloat(ids[4], separatePosition: points[3])
    let before = board
    for targets in [[ids[1], ids[4]], [ids[1], ids[0]], [ids[1], UUID()], [ids[1], ids[2]], []] {
        board.collect(ids[0], targets: targets, at: points[0])
        #expect(board == before)
    }
    board.collect(ids[0], targets: [ids[3], ids[1]], at: points[2])
    let restored = try JSONDecoder().decode(Board.self, from: JSONEncoder().encode(board))
    let pages = restored.members(of: restored.note(ids[0])!)
    #expect(pages.map(\.id) == [ids[0], ids[3], ids[1], ids[2]])
    #expect(pages.map(\.stackOrder) == [1, 2, 3, 4])
    #expect(pages.allSatisfy { $0.position == points[2] && $0.schedule == before.note($0.id)?.schedule })
    #expect(restored.note(ids[4]) == before.note(ids[4]))
}

@Test func globalPinWithSinglePageExceptions() throws {
    var (board, ids) = makeStack()
    let original = board
    let order = board.active.map(\.id)
    #expect(board.active.allSatisfy { $0.isOnTop(allPinned: true) && !$0.isOnTop(allPinned: false) })
    board.toggleFloat(ids[1], separatePosition: points[1], allPinned: true)
    let page = try #require(board.note(ids[1]))
    #expect(page.hasOwnLevel && !page.isOnTop(allPinned: true) && page.position == points[1])
    #expect(board.active.filter { $0.isOnTop(allPinned: true) }.count == 4)
    #expect(board.visible.count == 3 && board.pinExceptions == 1)
    #expect(board.active.map(\.id) == order)
    let reopened = try JSONDecoder().decode(Board.self, from: JSONEncoder().encode(board))
    #expect(reopened == board)
    board.join(ids[1], onto: ids[4])
    #expect(board == reopened)
    board.toggleFloat(ids[1], separatePosition: .zero, allPinned: true)
    #expect(board == original)
    board.toggleFloat(ids[1], separatePosition: points[1], allPinned: true)
    board.toggleFloat(ids[3], separatePosition: points[2], allPinned: true)
    board.move(ids[0], to: points[3])
    board.clearPinExceptions()
    #expect(board.pinExceptions == 0 && board.visible.count == 2)
    #expect(board.active.map(\.id) == order)
    #expect(board.active.filter { $0.id != ids[4] }.allSatisfy { $0.position == points[3] })
}

@Test func manualPinCanBeTurnedOffUnderGlobalPin() throws {
    var (board, ids) = makeStack()
    board.toggleFloat(ids[0], separatePosition: points[1])
    let legacy = try JSONEncoder().encode(board)
    #expect(!String(decoding: legacy, as: UTF8.self).contains("desktopOnly"))
    board = try JSONDecoder().decode(Board.self, from: legacy)
    #expect(board.note(ids[0])?.isOnTop(allPinned: false) == true)
    board.toggleFloat(ids[1], separatePosition: points[2], allPinned: true)
    board.clearPinExceptions()
    #expect(board.note(ids[0])?.isOnTop(allPinned: false) == true)
    board.toggleFloat(ids[0], separatePosition: .zero, allPinned: true)
    let page = try #require(board.note(ids[0]))
    #expect(!page.isOnTop(allPinned: true) && !page.isOnTop(allPinned: false) && page.position == points[1])
    board.clearPinExceptions()
    #expect(board.visible.count == 2)
    #expect(board.active.allSatisfy { !$0.isOnTop(allPinned: false) })
}

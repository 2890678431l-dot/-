import Foundation
import UIKit
import WidgetKit

struct CubeTaskItem: Codable {
    var id: String
    var title: String
    var category: String
    var due: String?
    var completed: Bool
    var completedAt: String?
    var createdAt: Double
    var priority: String? = nil
    var note: String? = nil
    var repeatRule: String? = nil
    enum CodingKeys: String, CodingKey {
        case id, title, category, due, completed, completedAt, createdAt, priority, note
        case repeatRule = "repeat"
    }
}

struct CubeCountdown: Codable {
    var id: String
    var name: String
    var date: String // yyyy-MM-dd
}

struct CubeNote: Codable {
    var id: String
    var text: String
    var updatedAt: Double
}

struct CubeSharedState: Codable {
    var tasks: [CubeTaskItem]
    var updatedAt: Double
    var catColors: [String: String]? = nil
    var countdowns: [CubeCountdown]? = nil
    var lockStyle: String? = nil
    var cardToday: Bool? = nil
    var cardWeek: Bool? = nil
    var cardCountdown: Bool? = nil
    var cardStats: Bool? = nil
    var showCompleted: Bool? = nil
    var perGroupLimit: Int? = nil
    var glassBorder: Bool? = nil
    var glassOpacity: Int? = nil // 玻璃不透明度0-100默认20，0全透明100不透明
    var borderWidth: Int? = nil // 边框宽度百分比 80-110，默认 100
    var borderScale: Int? = nil // 整体缩放百分比 80-110，默认 100
    var fontScale: Int? = nil // 待办字体大小百分比 85-130，默认 100
    var fontColor: String? = nil // 待办字体颜色 #RRGGBB，nil/default 锁屏默认白色
    var fontDepth: Int? = nil // 字体颜色深浅 50-150，默认100，<100变浅 >100变深
    var notes: [CubeNote]? = nil
    var lockNoteId: String? = nil
    var cardNote: Bool? = nil
    var wallpaperPreset: String? = nil // custom/none/内置可爱壁纸 id
}

enum CubeStore {
    static let suite = "group.com.zhilingmofang.ios"
    static let key = "cube.state"

    static func load() -> CubeSharedState {
        if let d = UserDefaults(suiteName: suite),
           let raw = d.string(forKey: key),
           let data = raw.data(using: .utf8),
           let state = try? JSONDecoder().decode(CubeSharedState.self, from: data) {
            return state
        }
        // migrate old tasks-only format
        if let d = UserDefaults(suiteName: suite),
           let raw = d.string(forKey: "cube.tasks"),
           let data = raw.data(using: .utf8),
           let tasks = try? JSONDecoder().decode([CubeTaskItem].self, from: data) {
            return CubeSharedState(tasks: tasks, updatedAt: Date().timeIntervalSince1970 * 1000)
        }
        return CubeSharedState(tasks: [], updatedAt: 0)
    }

    static func save(_ state: CubeSharedState) {
        var s = state
        s.updatedAt = Date().timeIntervalSince1970 * 1000
        if let d = UserDefaults(suiteName: suite),
           let data = try? JSONEncoder().encode(s),
           let raw = String(data: data, encoding: .utf8) {
            d.set(raw, forKey: key)
            // keep widget format in sync
            if let tdata = try? JSONEncoder().encode(s.tasks),
               let traw = String(data: tdata, encoding: .utf8) {
                d.set(traw, forKey: "cube.tasks")
            }
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func rawJSON() -> String? {
        UserDefaults(suiteName: suite)?.string(forKey: key)
    }

    // Parse lines like "明天早上10:30小组开会#工作"
    static func parseAndAdd(_ text: String, group: String? = nil) -> Int {
        var state = load()
        var added = 0
        let lines = text.split(whereSeparator: { $0 == "\n" || $0 == "；" || $0 == ";" })
        for rawLine in lines {
            var line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            var category = "其他"
            if let hashRange = line.range(of: "#") {
                category = String(line[hashRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                line = String(line[..<hashRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                if category.isEmpty { category = "其他" }
            if let g = group?.trimmingCharacters(in: .whitespaces), !g.isEmpty { category = g }
            }
            if !line.contains("#"), let g = group?.trimmingCharacters(in: .whitespaces), !g.isEmpty { category = g }
            let parsed = parseDue(line)
            let due = parsed.due
            let repeatRule = parsed.repeatRule
            var title = parsed.title
            if title.isEmpty { title = line }
            let iso = ISO8601DateFormatter()
            state.tasks.append(CubeTaskItem(
                id: "t-\(Int(Date().timeIntervalSince1970 * 1000))-\(added)",
                title: title, category: category,
                due: due.map { iso.string(from: $0) },
                completed: false, completedAt: nil,
                createdAt: Date().timeIntervalSince1970 * 1000, repeatRule: repeatRule))
            added += 1
        }
        if added > 0 { save(state) }
        return added
    }


    // 今天及以前到期（或无日期）的任务才上锁屏；未来安排到了当天经每日刷新自然出现
    static func isVisibleToday(_ task: CubeTaskItem) -> Bool {
        guard let dueStr = task.due else { return true }
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()
        guard let due = iso.date(from: dueStr) ?? iso2.date(from: dueStr) else { return true }
        return Calendar.current.startOfDay(for: due) <= Calendar.current.startOfDay(for: Date())
    }

    // 解析「下周三下午3点 开会」「周五 交报告」「12月25日 ...」「明天10:30 ...」
    static func parseDue(_ line: String) -> (due: Date?, title: String, repeatRule: String?) {
        let cal = Calendar.current
        let now = Date()
        let today = cal.startOfDay(for: now)
        var title = line
        var day: Date? = nil
        var weekdayPrefix: String? = nil

        func firstMatch(_ pattern: String, in text: String) -> (match: String, groups: [String])? {
            guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
            let ns = text as NSString
            guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
            var groups: [String] = []
            for i in 0..<m.numberOfRanges {
                let r = m.range(at: i)
                groups.append(r.location == NSNotFound ? "" : ns.substring(with: r))
            }
            return (groups[0], groups)
        }
        func strip(_ token: String) {
            if !token.isEmpty { title = title.replacingOccurrences(of: token, with: " ") }
        }

        // 重复：每周X / 每月N号 / 每天
        var repeatRule: String? = nil
        var repeatWeekday: String? = nil
        var repeatMonthDay: Int? = nil
        if let m = firstMatch(#"每(?:周|星期)([一二三四五六日天])"#, in: title) {
            repeatRule = "weekly"; repeatWeekday = m.groups[1]; strip(m.match)
        } else if let m = firstMatch(#"每月\s*(\d{1,2})[号日]"#, in: title) {
            repeatRule = "monthly"; repeatMonthDay = Int(m.groups[1]); strip(m.match)
        } else if title.contains("每天") || title.contains("每日") {
            repeatRule = "daily"; strip("每天"); strip("每日")
        } else if title.contains("每周") || title.contains("每星期") {
            repeatRule = "weekly"; strip("每星期"); strip("每周")
        } else if title.contains("每月") {
            repeatRule = "monthly"; strip("每月")
        }
        // 具体日期 M月d日 / yyyy年M月d日
        if let m = firstMatch(#"(?:(\d{4})年)?(\d{1,2})月(\d{1,2})[日号]"#, in: title),
           let month = Int(m.groups[2]), let dom = Int(m.groups[3]) {
            var year = Int(m.groups[1]) ?? cal.component(.year, from: now)
            var comps = DateComponents(year: year, month: month, day: dom)
            if let d = cal.date(from: comps), cal.component(.month, from: d) == month, cal.component(.day, from: d) == dom {
                var dd = cal.startOfDay(for: d)
                if m.groups[1].isEmpty && dd < today {
                    year += 1; comps.year = year
                    if let d2 = cal.date(from: comps) { dd = cal.startOfDay(for: d2) }
                }
                day = dd; strip(m.match)
            }
        }
        // 只写日子：「20号去体检」「下个月5号交房租」；只认句首 N号，避免误伤「买20号电池」
        if day == nil, let m = firstMatch(#"下个?月\s*(\d{1,2})[号日]"#, in: title), let dom = Int(m.groups[1]) {
            let next = cal.date(byAdding: .month, value: 1, to: today) ?? today
            let y = cal.component(.year, from: next), mo = cal.component(.month, from: next)
            if let d = cal.date(from: DateComponents(year: y, month: mo, day: dom)),
               cal.component(.month, from: d) == mo, cal.component(.day, from: d) == dom {
                day = cal.startOfDay(for: d); strip(m.match)
            }
        }
        if day == nil, let m = firstMatch(#"^\s*(\d{1,2})号"#, in: title), let dom = Int(m.groups[1]), dom >= 1, dom <= 31 {
            for k in 0..<3 where day == nil {
                guard let base = cal.date(byAdding: .month, value: k, to: today) else { continue }
                let y = cal.component(.year, from: base), mo = cal.component(.month, from: base)
                guard let d = cal.date(from: DateComponents(year: y, month: mo, day: dom)),
                      cal.component(.month, from: d) == mo, cal.component(.day, from: d) == dom else { continue }
                let dd = cal.startOfDay(for: d)
                if dd >= today { day = dd; strip(m.match) }
            }
        }
        if day == nil, repeatRule == "weekly", let rw = repeatWeekday {
            let wdMap: [String: Int] = ["日": 0, "天": 0, "一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6]
            if let wd = wdMap[rw] {
                let cur = cal.component(.weekday, from: today) - 1
                day = cal.date(byAdding: .day, value: (wd - cur + 7) % 7, to: today)
            }
        }
        if day == nil, repeatRule == "monthly", let dom = repeatMonthDay {
            for k in 0..<3 where day == nil {
                guard let base = cal.date(byAdding: .month, value: k, to: today) else { continue }
                let y = cal.component(.year, from: base), mo = cal.component(.month, from: base)
                guard let d = cal.date(from: DateComponents(year: y, month: mo, day: dom)),
                      cal.component(.month, from: d) == mo, cal.component(.day, from: d) == dom else { continue }
                let dd = cal.startOfDay(for: d)
                if dd >= today { day = dd }
            }
        }
        if day == nil, repeatRule != nil { day = today }
        // 星期：下下周三 / 下周三 / 本周三 / 周三 / 星期三
        if day == nil, let m = firstMatch(#"(下下周|下周|本周|这周|下下星期|下星期|本星期|这星期|星期|周)([一二三四五六日天])"#, in: title) {
            let wdMap: [String: Int] = ["日": 0, "天": 0, "一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6]
            if let wd = wdMap[m.groups[2]] {
                let prefix = m.groups[1]
                weekdayPrefix = prefix
                let cur = cal.component(.weekday, from: today) - 1 // 0=周日
                let delta: Int
                if prefix.hasPrefix("下下") {
                    let toMonday = ((8 - cur) % 7) == 0 ? 7 : (8 - cur) % 7
                    delta = toMonday + 7 + ((wd + 6) % 7)
                } else if prefix.hasPrefix("下") {
                    let toMonday = ((8 - cur) % 7) == 0 ? 7 : (8 - cur) % 7
                    delta = toMonday + ((wd + 6) % 7)
                } else {
                    delta = (wd - cur + 7) % 7
                }
                day = cal.date(byAdding: .day, value: delta, to: today)
                strip(m.match)
            }
        }
        // 相对日
        if day == nil {
            let rel: [(String, Int)] = [("大后天", 3), ("后天", 2), ("明天", 1), ("明日", 1), ("今天", 0), ("今日", 0)]
            for (word, offset) in rel where title.contains(word) {
                day = cal.date(byAdding: .day, value: offset, to: today)
                strip(word)
                break
            }
        }
        if day == nil { day = today }

        // 时间 HH:MM 或 X点 / X点半 / X点Y分，带时段词
        var hour = 9, minute = 0
        var hasClock = false
        if let m = firstMatch(#"(\d{1,2})[:：](\d{2})"#, in: title) {
            hour = Int(m.groups[1]) ?? 9; minute = Int(m.groups[2]) ?? 0; hasClock = true; strip(m.match)
        } else if let m = firstMatch(#"(\d{1,2})点(半|(\d{1,2})分?)?"#, in: title) {
            hour = Int(m.groups[1]) ?? 9
            if m.groups[2] == "半" { minute = 30 } else if let mm = Int(m.groups[3]) { minute = mm }
            hasClock = true; strip(m.match)
        }
        if title.contains("下午") || title.contains("傍晚") || title.contains("晚上") {
            if hour < 12 { hour += 12 }
            if !hasClock { hour = title.contains("下午") ? 15 : 20 }
        } else if title.contains("中午") {
            if !hasClock { hour = 12 } else if hour < 11 { hour += 12 }
        } else if (title.contains("早上") || title.contains("上午")) && !hasClock {
            hour = 9
        }
        for w in ["早上", "上午", "中午", "下午", "傍晚", "晚上"] { strip(w) }
        if hour > 23 { hour = 23 }
        if minute > 59 { minute = 0 }
        var due = cal.date(bySettingHour: hour, minute: minute, second: 0, of: day ?? today)
        // 只写「周五」且今天就是周五、时间已过，顺延到下周五（与 JS 解析器一致）
        if let prefix = weekdayPrefix, !prefix.hasPrefix("下"), let d = due, d <= now {
            due = cal.date(byAdding: .day, value: 7, to: d)
        }
        if let r = repeatRule, let d = due, d <= now {
            if r == "daily" { due = cal.date(byAdding: .day, value: 1, to: d) }
            else if r == "weekly" { due = cal.date(byAdding: .day, value: 7, to: d) }
            else if r == "monthly" { due = cal.date(byAdding: .month, value: 1, to: d) }
        }
        title = title.trimmingCharacters(in: .whitespaces)
        while title.contains("  ") { title = title.replacingOccurrences(of: "  ", with: " ") }
        return (due, title, repeatRule)
    }

    static func toggle(title: String, delete: Bool = false) -> Bool {
        var state = load()
        let key = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let idx = state.tasks.firstIndex(where: { !$0.completed && isVisibleToday($0) && ($0.title == key || key.contains($0.title) || $0.title.contains(key)) }) else { return false }
        let task = state.tasks[idx]
        if delete {
            state.tasks.remove(at: idx)
        } else {
            state.tasks[idx].completed = true
            state.tasks[idx].completedAt = ISO8601DateFormatter().string(from: Date())
        }
        spawnNext(in: &state, from: task)
        save(state)
        return true
    }

    // 每日刷新：删掉昨天及更早勾选完成的，没完成的保留；今天完成的先留着
    static func cleanupYesterdayCompleted() {
        var state = load()
        let startToday = Calendar.current.startOfDay(for: Date())
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()
        let before = state.tasks.count
        state.tasks.removeAll { t in
            guard t.completed, let ca = t.completedAt, let d = iso.date(from: ca) ?? iso2.date(from: ca) else { return false }
            return d < startToday
        }
        if state.tasks.count != before { save(state) }
    }

    static func spawnNext(in state: inout CubeSharedState, from task: CubeTaskItem) {
        guard let rule = task.repeatRule, let dueStr = task.due else { return }
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()
        guard let due = iso.date(from: dueStr) ?? iso2.date(from: dueStr) else { return }
        let cal = Calendar.current
        var next: Date? = nil
        if rule == "daily" { next = cal.date(byAdding: .day, value: 1, to: due) }
        else if rule == "weekly" { next = cal.date(byAdding: .day, value: 7, to: due) }
        else if rule == "monthly" { next = cal.date(byAdding: .month, value: 1, to: due) }
        guard let nd = next else { return }
        var clone = task
        clone.id = "t-\(Int(Date().timeIntervalSince1970 * 1000))-next"
        clone.due = ISO8601DateFormatter().string(from: nd)
        clone.completed = false
        clone.completedAt = nil
        clone.createdAt = Date().timeIntervalSince1970 * 1000
        state.tasks.append(clone)
    }

    static func pendingTitles() -> [String] {
        load().tasks.filter { !$0.completed && isVisibleToday($0) }.map { $0.title }
    }

    // MARK: - 锁屏壁纸渲染（五种主题 + 液态玻璃边框开关）

    static func dueDate(_ task: CubeTaskItem) -> Date? {
        guard let dueStr = task.due else { return nil }
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()
        return iso.date(from: dueStr) ?? iso2.date(from: dueStr)
    }

    static func catColor(_ state: CubeSharedState, _ cat: String) -> UIColor {
        if let hex = state.catColors?[cat], let c = UIColor(hex: hex) { return c }
        let presets: [String: UIColor] = [
            "工作": UIColor(red: 1, green: 0.42, blue: 0.42, alpha: 1),
            "学习": UIColor(red: 0.35, green: 0.65, blue: 1, alpha: 1),
            "生活": UIColor(red: 1, green: 0.75, blue: 0.35, alpha: 1),
            "运动": UIColor(red: 0.35, green: 0.9, blue: 0.55, alpha: 1),
            "其他": UIColor(red: 0.66, green: 0.55, blue: 1, alpha: 1)]
        if let c = presets[cat] { return c }
        let extra: [UIColor] = [.systemOrange, .systemTeal, .systemPurple, .systemYellow, .systemIndigo, .systemGreen]
        var h = 0; for u in cat.unicodeScalars { h = (h * 31 + Int(u.value)) & 0x7fffffff }
        return extra[h % extra.count]
    }

    static func sortedTasks(_ tasks: [CubeTaskItem]) -> [CubeTaskItem] {
        tasks.sorted {
            let pa = $0.priority == "high" ? 0 : ($0.priority == "low" ? 2 : 1)
            let pb = $1.priority == "high" ? 0 : ($1.priority == "low" ? 2 : 1)
            if pa != pb { return pa < pb }
            if $0.completed != $1.completed { return !$0.completed }
            return ($0.due ?? "") < ($1.due ?? "")
        }
    }

    static func countdownItems(_ state: CubeSharedState) -> [(name: String, days: Int)] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"; df.timeZone = TimeZone.current
        var out: [(String, Int)] = []
        for c in state.countdowns ?? [] {
            guard let d = df.date(from: c.date) else { continue }
            let days = cal.dateComponents([.day], from: today, to: cal.startOfDay(for: d)).day ?? 0
            if days >= -7 { out.append((c.name, days)) }
        }
        return out.sorted { $0.1 < $1.1 }.prefix(3).map { (name: $0.0, days: $0.1) }
    }

    static func countdownLabel(_ days: Int) -> String {
        if days == 0 { return "就是今天" }
        if days == 1 { return "明天" }
        if days > 1 { return "还有 \(days) 天" }
        return "已过 \(-days) 天"
    }

    static func wallpaperImage() -> UIImage {
        let size = CGSize(width: 1290, height: 2796)
        let state = load()
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            drawBackground(ctx: ctx, size: size, state: state)
            drawTaskLayer(ctx: ctx, size: size, state: state)
        }
    }

    // 只绘待办层（透明底）：Live 动图逐帧合成时叠在每一帧上，主题/玻璃/字体/位置设置照常
    static func taskLayerImage(size: CGSize = CGSize(width: 1290, height: 2796)) -> UIImage {
        let state = load()
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            drawTaskLayer(ctx: ctx, size: size, state: state)
        }
    }

    // 动图一帧 + 暗罩 + 待办层，合成一帧完整壁纸
    static func liveFrameImage(frame: UIImage, overlay: UIImage, size: CGSize) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let scale = max(size.width / frame.size.width, size.height / frame.size.height)
            let w = frame.size.width * scale, h = frame.size.height * scale
            frame.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
            drawPhotoDarkGradient(ctx: ctx, size: size)
            overlay.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    // 照片/动图背景上的下半部暗罩，保证白色文字和玻璃卡看得清
    static func drawPhotoDarkGradient(ctx: UIGraphicsImageRendererContext, size: CGSize) {
        let colors = [UIColor(white: 0, alpha: 0).cgColor,
                      UIColor(white: 0, alpha: 0.18).cgColor,
                      UIColor(white: 0, alpha: 0.45).cgColor]
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.55, 1])!
        ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
    }

    static func drawTaskLayer(ctx: UIGraphicsImageRendererContext, size: CGSize, state: CubeSharedState) {
            let glass = state.glassBorder ?? true
            if isPresetWallpaper(state) {
                // 亮色预设壁纸：文字加柔和阴影保证可读
                ctx.cgContext.setShadow(offset: CGSize(width: 0, height: 3), blur: 12, color: UIColor(red: 0.25, green: 0.15, blue: 0.4, alpha: 0.55).cgColor)
            }
            if !glass {
                // 纯文字模式：文字阴影保证在照片上可读
                ctx.cgContext.setShadow(offset: CGSize(width: 0, height: 4), blur: 14, color: UIColor(white: 0, alpha: 0.65).cgColor)
            }
            // 边框大小：宽度百分比控制左右边距（框/文字区域宽窄），缩放百分比控制整体大小；
            // 调位置快捷指令的偏移照常叠加。纯文字模式同样生效（控制文字区域宽度和字号缩放）。
            let widthPct = CGFloat(min(max(state.borderWidth ?? 100, 80), 110)) / 100
            let contentW = min((size.width - 180) * widthPct, size.width - 60)
            let margin: CGFloat = (size.width - contentW) / 2 + CGFloat(UserDefaults(suiteName: suite)?.double(forKey: "cube.offsetX") ?? 0)
            let top: CGFloat = 1080 + CGFloat(UserDefaults(suiteName: suite)?.double(forKey: "cube.offsetY") ?? 0)
            let bottom: CGFloat = size.height - 400
            let scalePct = CGFloat(min(max(state.borderScale ?? 100, 80), 110)) / 100
            if scalePct != 1 {
                // 以内容区顶部中心为锚点整体缩放（框、文字一起），背景图不受影响
                ctx.cgContext.translateBy(x: size.width / 2, y: top)
                ctx.cgContext.scaleBy(x: scalePct, y: scalePct)
                ctx.cgContext.translateBy(x: -size.width / 2, y: -top)
            }
            switch state.lockStyle ?? "classic" {
            case "week": drawWeek(ctx: ctx, state: state, size: size, margin: margin, top: top, bottom: bottom, glass: glass)
            case "month": drawMonth(ctx: ctx, state: state, size: size, margin: margin, top: top, bottom: bottom, glass: glass)
            case "timeline": drawTimeline(ctx: ctx, state: state, size: size, margin: margin, top: top, bottom: bottom, glass: glass)
            case "cards": drawCards(ctx: ctx, state: state, size: size, margin: margin, top: top, bottom: bottom, glass: glass)
            default: drawClassic(ctx: ctx, state: state, size: size, margin: margin, top: top, bottom: bottom, glass: glass)
            }
    }

    static func isPresetWallpaper(_ state: CubeSharedState) -> Bool {
        ["pinkSheep","blueSky","mint","peach","lavender","lemon"].contains(state.wallpaperPreset ?? "")
    }
    static func drawBackground(ctx: UIGraphicsImageRendererContext, size: CGSize, state: CubeSharedState) {
        let preset = state.wallpaperPreset ?? "custom"
        if isPresetWallpaper(state) {
            drawPresetWallpaper(ctx: ctx, size: size, preset: preset)
            // 亮背景可读性：下半部柔和暗罩，白色文字/玻璃卡才看得清（取舍：底部略暗，顶部保持亮可爱）
            let colors = [UIColor(white: 0, alpha: 0).cgColor,
                          UIColor(red: 0.16, green: 0.10, blue: 0.30, alpha: 0.16).cgColor,
                          UIColor(red: 0.16, green: 0.10, blue: 0.30, alpha: 0.42).cgColor]
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0.3, 0.62, 1])!
            ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            return
        }
        if preset != "none", let bg = backgroundImage() {
            let scale = max(size.width / bg.size.width, size.height / bg.size.height)
            let w = bg.size.width * scale, h = bg.size.height * scale
            bg.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
            drawPhotoDarkGradient(ctx: ctx, size: size)
        } else {
            let colors = [UIColor(red: 0.05, green: 0.06, blue: 0.10, alpha: 1).cgColor,
                          UIColor(red: 0.10, green: 0.08, blue: 0.16, alpha: 1).cgColor]
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1])!
            ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }
    }

    // 红帽子小羊（老大发的图，压缩后 base64 内嵌，约 48KB）
    static let sheepBase64 = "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"
    static func sheepImage() -> UIImage? {
        guard let data = Data(base64Encoded: sheepBase64) else { return nil }
        return UIImage(data: data)
    }

    // 内置可爱壁纸：渐变 + 云朵/星星/山丘；粉粉小羊以红帽子小羊图为主角
    static func drawPresetWallpaper(ctx: UIGraphicsImageRendererContext, size: CGSize, preset: String) {
        let palettes: [String: [(CGFloat, CGFloat, CGFloat)]] = [
            "pinkSheep": [(1.0, 0.89, 0.94), (1.0, 0.78, 0.87), (1.0, 0.72, 0.84)],
            "blueSky": [(0.75, 0.89, 1.0), (0.56, 0.79, 1.0), (0.79, 0.94, 1.0)],
            "mint": [(0.85, 0.96, 0.91), (0.66, 0.91, 0.78), (0.56, 0.85, 0.68)],
            "peach": [(1.0, 0.91, 0.84), (1.0, 0.79, 0.66), (1.0, 0.72, 0.77)],
            "lavender": [(0.90, 0.86, 1.0), (0.79, 0.72, 1.0), (0.66, 0.55, 1.0)],
            "lemon": [(1.0, 0.96, 0.79), (1.0, 0.91, 0.60), (1.0, 0.82, 0.40)]
        ]
        let pal = palettes[preset] ?? palettes["pinkSheep"]!
        let colors = pal.map { UIColor(red: $0.0, green: $0.1, blue: $0.2, alpha: 1).cgColor }
        let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.55, 1])!
        ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width * 0.4, y: size.height), options: [])
        if preset == "pinkSheep", let sheep = sheepImage() {
            // 小羊图占上半部（锁屏时钟下方、待办面板上方），底部渐隐到粉色底
            let h = size.height * 0.58
            let scale = max(size.width / sheep.size.width, h / sheep.size.height)
            let w = sheep.size.width * scale, hh = sheep.size.height * scale
            sheep.draw(in: CGRect(x: (size.width - w) / 2, y: -hh * 0.04, width: w, height: hh))
            let fade = [UIColor(red: 1.0, green: 0.78, blue: 0.87, alpha: 0).cgColor,
                        UIColor(red: 1.0, green: 0.74, blue: 0.85, alpha: 1).cgColor]
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: fade as CFArray, locations: [0, 1]) {
                ctx.cgContext.drawLinearGradient(g, start: CGPoint(x: 0, y: h * 0.72),
                                                 end: CGPoint(x: 0, y: h * 1.02), options: [])
            }
        }
        // 云朵
        func cloud(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ alpha: CGFloat) {
            UIColor(white: 1, alpha: alpha).setFill()
            for (dx, dy, rr) in [(-1.6, 0.25, 0.75), (-0.7, -0.25, 1.0), (0.35, -0.45, 1.15), (1.35, 0.05, 0.85), (0.2, 0.3, 1.0)] as [(CGFloat, CGFloat, CGFloat)] {
                ctx.cgContext.fillEllipse(in: CGRect(x: cx + dx * r - rr * r, y: cy + dy * r - rr * r * 0.72,
                                                      width: rr * r * 2, height: rr * r * 1.44))
            }
        }
        cloud(size.width * 0.24, size.height * 0.16, 95, 0.85)
        cloud(size.width * 0.82, size.height * 0.24, 75, 0.7)
        cloud(size.width * 0.62, size.height * 0.10, 60, 0.6)
        cloud(size.width * 0.15, size.height * 0.34, 55, 0.45)
        // 小星星/闪光
        func sparkle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) {
            let path = UIBezierPath()
            path.move(to: CGPoint(x: cx, y: cy - r))
            path.addQuadCurve(to: CGPoint(x: cx + r, y: cy), controlPoint: CGPoint(x: cx + r * 0.18, y: cy - r * 0.18))
            path.addQuadCurve(to: CGPoint(x: cx, y: cy + r), controlPoint: CGPoint(x: cx + r * 0.18, y: cy + r * 0.18))
            path.addQuadCurve(to: CGPoint(x: cx - r, y: cy), controlPoint: CGPoint(x: cx - r * 0.18, y: cy + r * 0.18))
            path.addQuadCurve(to: CGPoint(x: cx, y: cy - r), controlPoint: CGPoint(x: cx - r * 0.18, y: cy - r * 0.18))
            UIColor(white: 1, alpha: 0.9).setFill(); path.fill()
        }
        for (fx, fy, r) in [(0.12, 0.07, 34), (0.88, 0.08, 28), (0.45, 0.05, 24), (0.72, 0.33, 26), (0.08, 0.45, 22), (0.93, 0.5, 24)] as [(CGFloat, CGFloat, CGFloat)] {
            sparkle(size.width * fx, size.height * fy, r)
        }
        // 底部山丘
        UIColor(white: 1, alpha: 0.35).setFill()
        ctx.cgContext.fillEllipse(in: CGRect(x: -size.width * 0.35, y: size.height * 0.90, width: size.width * 1.05, height: size.height * 0.22))
        UIColor(white: 1, alpha: 0.5).setFill()
        ctx.cgContext.fillEllipse(in: CGRect(x: size.width * 0.35, y: size.height * 0.93, width: size.width * 1.0, height: size.height * 0.2))
        // 小羊（云朵身子+脸+耳朵，纯图形）
        if preset == "mint" || preset == "lemon" {
            let cx = size.width * 0.78, cy = size.height * 0.845
            UIColor(red: 0.98, green: 0.80, blue: 0.72, alpha: 1).setFill() // 耳朵
            ctx.cgContext.fillEllipse(in: CGRect(x: cx - 150, y: cy - 95, width: 95, height: 55))
            ctx.cgContext.fillEllipse(in: CGRect(x: cx + 55, y: cy - 95, width: 95, height: 55))
            UIColor(white: 1, alpha: 0.97).setFill() // 蓬蓬毛
            for (dx, dy, r) in [(-95, -40, 78), (-45, -85, 88), (30, -90, 92), (95, -45, 80), (0, -30, 105)] as [(CGFloat, CGFloat, CGFloat)] {
                ctx.cgContext.fillEllipse(in: CGRect(x: cx + dx - r, y: cy + dy - r, width: r * 2, height: r * 2))
            }
            UIColor(red: 0.99, green: 0.87, blue: 0.80, alpha: 1).setFill() // 脸
            ctx.cgContext.fillEllipse(in: CGRect(x: cx - 72, y: cy - 68, width: 144, height: 132))
            UIColor(red: 0.25, green: 0.18, blue: 0.22, alpha: 1).setFill() // 眼睛
            ctx.cgContext.fillEllipse(in: CGRect(x: cx - 42, y: cy - 18, width: 17, height: 24))
            ctx.cgContext.fillEllipse(in: CGRect(x: cx + 25, y: cy - 18, width: 17, height: 24))
            UIColor(red: 1.0, green: 0.62, blue: 0.72, alpha: 0.85).setFill() // 腮红
            ctx.cgContext.fillEllipse(in: CGRect(x: cx - 66, y: cy + 12, width: 34, height: 20))
            ctx.cgContext.fillEllipse(in: CGRect(x: cx + 32, y: cy + 12, width: 34, height: 20))
        }
    }

    // 液态玻璃面板：半透明填充 + 亮边描边 + 顶部高光；glass=false 时不画
    static func glassOpacity(_ state: CubeSharedState) -> CGFloat { CGFloat(min(max(state.glassOpacity ?? 20, 0), 100)) / 100 }
    static func drawPanel(ctx: UIGraphicsImageRendererContext, rect: CGRect, glass: Bool, radius: CGFloat = 56, opacity: CGFloat = 0.2) {
        guard glass else { return }
        let path = UIBezierPath(roundedRect: rect, cornerRadius: radius)
        ctx.cgContext.saveGState()
        ctx.cgContext.setShadow(offset: CGSize(width: 0, height: 18), blur: 48, color: UIColor(white: 0, alpha: 0.35).cgColor)
        UIColor(white: 1, alpha: opacity * 0.8).setFill()
        path.fill()
        ctx.cgContext.restoreGState()
        // 顶部高光渐变
        ctx.cgContext.saveGState()
        path.addClip()
        let colors = [UIColor(white: 1, alpha: min(opacity, 1)).cgColor, UIColor(white: 1, alpha: 0).cgColor]
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1]) {
            ctx.cgContext.drawLinearGradient(g, start: CGPoint(x: rect.minX, y: rect.minY),
                                             end: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.45), options: [])
        }
        ctx.cgContext.restoreGState()
        UIColor(white: 1, alpha: min(opacity * 2.25, 0.95)).setStroke()
        path.lineWidth = 2.5
        path.stroke()
        let inner = UIBezierPath(roundedRect: rect.insetBy(dx: 3, dy: 3), cornerRadius: max(radius - 3, 8))
        UIColor(white: 1, alpha: opacity * 0.7).setStroke()
        inner.lineWidth = 1.5
        inner.stroke()
    }

    static func drawText(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat, font: UIFont, color: UIColor, align: NSTextAlignment = .left) {
        let para = NSMutableParagraphStyle()
        para.alignment = align
        para.lineBreakMode = .byTruncatingTail
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: para]
        (text as NSString).draw(in: CGRect(x: x, y: y, width: width, height: font.pointSize * 1.45), withAttributes: attrs)
    }

    // 待办字体大小（85%-130%）：锁屏五种主题的待办文字与行高一起缩放，面板高度随之计算
    static func fontScale(_ state: CubeSharedState) -> CGFloat {
        CGFloat(min(max(state.fontScale ?? 100, 85), 130)) / 100
    }
    static func scaled(_ state: CubeSharedState, _ value: CGFloat) -> CGFloat { value * fontScale(state) }
    static func taskFont(_ state: CubeSharedState, _ size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        UIFont.systemFont(ofSize: size * fontScale(state), weight: weight)
    }
    // 待办字体颜色：默认白色；自定义时按所选颜色，次要文字用透明度区分
    static func taskColor(_ state: CubeSharedState, alpha: CGFloat = 1) -> UIColor {
        guard let hex = state.fontColor, hex.hasPrefix("#"), hex.count == 7,
              let v = UInt32(hex.dropFirst(), radix: 16) else {
            return UIColor(white: 1, alpha: alpha)
        }
        var r = CGFloat((v >> 16) & 0xFF) / 255
        var g = CGFloat((v >> 8) & 0xFF) / 255
        var b = CGFloat(v & 0xFF) / 255
        let depth = min(max(state.fontDepth ?? 100, 50), 150)
        if depth != 100 {
            let target: CGFloat = depth < 100 ? 1 : 0
            let k = CGFloat(abs(depth - 100)) / 100
            r += (target - r) * k; g += (target - g) * k; b += (target - b) * k
        }
        return UIColor(red: r, green: g, blue: b, alpha: alpha)
    }

    static func timeLabel(_ task: CubeTaskItem) -> String {
        guard let due = dueDate(task) else { return "" }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return f.string(from: due)
    }

    static func drawTaskRow(ctx: UIGraphicsImageRendererContext, state: CubeSharedState, task: CubeTaskItem,
                            x: CGFloat, y: CGFloat, width: CGFloat, showDate: Bool = false) {
        let color = catColor(state, task.category)
        let alpha: CGFloat = task.completed ? 0.4 : 0.95
        let f = fontScale(state)
        let circleD = 52 * f
        let circleRect = CGRect(x: x, y: y + 8 * f, width: circleD, height: circleD)
        if task.completed {
            ctx.cgContext.setFillColor(color.withAlphaComponent(0.85).cgColor)
            ctx.cgContext.fillEllipse(in: circleRect)
            drawText("✓", x: circleRect.minX, y: circleRect.minY + 2 * f, width: circleD,
                     font: taskFont(state, 40, weight: .bold), color: .white, align: .center)
        } else {
            ctx.cgContext.setStrokeColor(color.cgColor)
            ctx.cgContext.setLineWidth(5 * f)
            ctx.cgContext.strokeEllipse(in: circleRect.insetBy(dx: 3, dy: 3))
        }
        let title = (task.priority == "high" && !task.completed) ? "● " + task.title : task.title
        let timeW = 250 * f
        drawText(title, x: x + 90 * f, y: y, width: width - 90 * f - timeW,
                 font: taskFont(state, 54, weight: .medium), color: taskColor(state, alpha: alpha))
        if let due = dueDate(task) {
            let fmt = DateFormatter(); fmt.dateFormat = "HH:mm"
            var label = fmt.string(from: due)
            if showDate {
                let d2 = DateFormatter(); d2.dateFormat = "M月d日"
                label = d2.string(from: due) + " " + label
            } else if !Calendar.current.isDateInToday(due) {
                let d2 = DateFormatter(); d2.dateFormat = "M月d日"
                label = d2.string(from: due) + " " + label
            }
            drawText(label, x: x + width - timeW, y: y + 8 * f, width: timeW,
                     font: taskFont(state, 42), color: taskColor(state, alpha: 0.55), align: .right)
        }
    }

    static func lockNoteText(_ state: CubeSharedState) -> String? {
        guard state.cardNote ?? true, let id = state.lockNoteId, !id.isEmpty,
              let note = (state.notes ?? []).first(where: { $0.id == id }) else { return nil }
        let t = note.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
    static func drawNoteLine(state: CubeSharedState, margin: CGFloat, y: CGFloat, width: CGFloat) {
        guard let t = lockNoteText(state) else { return }
        let oneLine = t.replacingOccurrences(of: "\n", with: " ")
        drawText("📝 " + oneLine, x: margin, y: y, width: width,
                 font: taskFont(state, 46, weight: .medium),
                 color: UIColor(red: 1, green: 0.93, blue: 0.75, alpha: 0.97))
    }

    // 倒数日 + 统计条（非经典主题底部共用），返回新 y
    static func drawExtras(ctx: UIGraphicsImageRendererContext, state: CubeSharedState, size: CGSize,
                           margin: CGFloat, y: CGFloat, bottom: CGFloat) -> CGFloat {
        var y = y
        let f = fontScale(state)
        if lockNoteText(state) != nil && y <= bottom - 70 * f {
            drawNoteLine(state: state, margin: margin, y: y, width: size.width - margin * 2)
            y += 80 * f
        }
        if state.cardCountdown ?? true {
            for item in countdownItems(state) {
                if y > bottom - 70 * f { break }
                drawText("◷ \(item.name)", x: margin, y: y, width: 640,
                         font: taskFont(state, 46, weight: .semibold), color: UIColor(red: 1, green: 0.85, blue: 0.63, alpha: 0.95))
                drawText(countdownLabel(item.days), x: size.width - margin - 400, y: y, width: 400,
                         font: taskFont(state, 46, weight: .bold), color: .white, align: .right)
                y += 76 * f
            }
        }
        if state.cardStats ?? true {
            if y <= bottom - 60 * f {
                let visible = state.tasks.filter { isVisibleToday($0) }
                let done = visible.filter { $0.completed }.count
                let rate = visible.isEmpty ? 100 : Int(Double(done) / Double(visible.count) * 100)
                drawText("今日已完成 \(done)/\(visible.count) · \(rate)%", x: margin, y: y, width: size.width - margin * 2,
                         font: taskFont(state, 42), color: taskColor(state, alpha: 0.65), align: .center)
                y += 70 * f
            }
        }
        return y
    }

    // MARK: 经典卡片（卡片拼搭：倒数日 / 今日待办 / 本周安排 / 统计）
    static func drawClassic(ctx: UIGraphicsImageRendererContext, state: CubeSharedState, size: CGSize,
                            margin: CGFloat, top: CGFloat, bottom: CGFloat, glass: Bool) {
        let f = fontScale(state)
        let showDone = state.showCompleted ?? true
        let limit = state.perGroupLimit ?? 0
        let visible = state.tasks.filter { isVisibleToday($0) && (showDone || !$0.completed) }
        var cats: [String] = []
        for t in visible where !cats.contains(t.category) { cats.append(t.category) }
        let cds = (state.cardCountdown ?? true) ? countdownItems(state) : []
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let weekTasks = (state.cardWeek ?? true) ? sortedTasks(state.tasks.filter {
            guard !$0.completed, let d = dueDate($0) else { return false }
            let day = cal.startOfDay(for: d)
            return day > today && day <= (cal.date(byAdding: .day, value: 7, to: today) ?? today)
        }) : []
        let weekShown = Array(weekTasks.prefix(5))

        var panelH: CGFloat = 90
        panelH += CGFloat(cds.count) * 76 * f
        if lockNoteText(state) != nil { panelH += 80 * f }
        if state.cardToday ?? true {
            for cat in cats {
                let n = visible.filter { $0.category == cat }.count
                let shown = limit > 0 ? min(n, limit) : n
                panelH += 84 * f + CGFloat(shown) * 96 * f + (shown < n ? 60 * f : 0) + 36
            }
            if cats.isEmpty { panelH += 96 * f }
        }
        if !weekShown.isEmpty { panelH += 84 * f + CGFloat(weekShown.count) * 84 * f + (weekTasks.count > weekShown.count ? 60 * f : 0) + 20 }
        // 统计行文字高约 61 + 底部留白 30；无统计时只留底部留白
        panelH += (state.cardStats ?? true) ? 61 * f + 30 : 30
        let panelRect = CGRect(x: margin - 40, y: top - 36, width: size.width - (margin - 40) * 2,
                               height: min(panelH + 36, bottom - top + 60))
        drawPanel(ctx: ctx, rect: panelRect, glass: glass, opacity: glassOpacity(state))

        var y = top
        let df = DateFormatter(); df.locale = Locale(identifier: "zh_CN"); df.dateFormat = "M月d日 EEEE"
        drawText(df.string(from: Date()), x: margin, y: y, width: 700,
                 font: taskFont(state, 44, weight: .medium), color: taskColor(state, alpha: 0.75))
        let pending = visible.filter { !$0.completed }.count
        drawText("还有 \(pending) 项", x: size.width - margin - 400, y: y, width: 400,
                 font: taskFont(state, 44, weight: .medium), color: taskColor(state, alpha: 0.75), align: .right)
        y += 90

        for item in cds {
            if y > bottom - 70 * f { break }
            drawText("◷ \(item.name)", x: margin, y: y, width: 640,
                     font: taskFont(state, 46, weight: .semibold), color: UIColor(red: 1, green: 0.85, blue: 0.63, alpha: 0.95))
            drawText(countdownLabel(item.days), x: size.width - margin - 400, y: y, width: 400,
                     font: taskFont(state, 46, weight: .bold), color: .white, align: .right)
            y += 76 * f
        }

        if lockNoteText(state) != nil && y <= bottom - 70 * f {
            drawNoteLine(state: state, margin: margin, y: y, width: size.width - margin * 2)
            y += 80 * f
        }
        if state.cardToday ?? true {
            if cats.isEmpty {
                drawText("今天没有待办，休息一下", x: margin, y: y, width: size.width - margin * 2,
                         font: taskFont(state, 50, weight: .medium), color: taskColor(state, alpha: 0.8), align: .center)
                y += 96 * f
            }
            for cat in cats {
                if y > bottom - 160 * f { break }
                let items = sortedTasks(visible.filter { $0.category == cat })
                let shown = limit > 0 ? Array(items.prefix(limit)) : items
                let color = catColor(state, cat)
                ctx.cgContext.setFillColor(color.cgColor)
                ctx.cgContext.fillEllipse(in: CGRect(x: margin, y: y + 16 * f, width: 22 * f, height: 22 * f))
                drawText(cat, x: margin + 44 * f, y: y, width: 600,
                         font: taskFont(state, 46, weight: .semibold), color: taskColor(state, alpha: 0.9))
                let done = items.filter { $0.completed }.count
                drawText("\(done)/\(items.count)", x: size.width - margin - 300, y: y + 4 * f, width: 300,
                         font: taskFont(state, 42), color: taskColor(state, alpha: 0.6), align: .right)
                y += 84 * f
                for task in shown {
                    if y > bottom - 90 * f { break }
                    drawTaskRow(ctx: ctx, state: state, task: task, x: margin, y: y, width: size.width - margin * 2)
                    y += 96 * f
                }
                if shown.count < items.count {
                    drawText("另有 \(items.count - shown.count) 项", x: margin + 90 * f, y: y, width: 600,
                             font: taskFont(state, 40), color: taskColor(state, alpha: 0.5))
                    y += 60 * f
                }
                y += 36
            }
        }

        if !weekShown.isEmpty && y <= bottom - 160 * f {
            drawText("本周安排", x: margin, y: y, width: 600,
                     font: taskFont(state, 46, weight: .semibold), color: taskColor(state, alpha: 0.95))
            y += 84 * f
            let wd = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
            for task in weekShown {
                if y > bottom - 80 * f { break }
                var label = ""
                if let d = dueDate(task) {
                    let fmt = DateFormatter(); fmt.dateFormat = "M月d日"
                    label = wd[cal.component(.weekday, from: d) - 1] + " " + fmt.string(from: d)
                }
                drawText(label, x: margin, y: y + 4 * f, width: 300,
                         font: taskFont(state, 40), color: taskColor(state, alpha: 0.6))
                drawText(task.title, x: margin + 320 * f, y: y, width: size.width - margin * 2 - 320 * f,
                         font: taskFont(state, 48, weight: .medium), color: taskColor(state, alpha: 0.92))
                y += 84 * f
            }
            if weekTasks.count > weekShown.count {
                drawText("另有 \(weekTasks.count - weekShown.count) 项", x: margin + 320 * f, y: y, width: 600,
                         font: taskFont(state, 40), color: taskColor(state, alpha: 0.5))
                y += 60 * f
            }
            y += 20
        }

        if state.cardStats ?? true {
            let allVisible = state.tasks.filter { isVisibleToday($0) }
            let done = allVisible.filter { $0.completed }.count
            let rate = allVisible.isEmpty ? 100 : Int(Double(done) / Double(allVisible.count) * 100)
            if y <= bottom - 50 * f {
                drawText("今日已完成 \(done)/\(allVisible.count) · \(rate)%", x: margin, y: y, width: size.width - margin * 2,
                         font: taskFont(state, 42), color: taskColor(state, alpha: 0.6), align: .center)
            }
        }
    }

    // MARK: 周视图
    static func drawWeek(ctx: UIGraphicsImageRendererContext, state: CubeSharedState, size: CGSize,
                         margin: CGFloat, top: CGFloat, bottom: CGFloat, glass: Bool) {
        let f = fontScale(state)
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let monday = cal.date(byAdding: .day, value: -((cal.component(.weekday, from: today) + 5) % 7), to: today) ?? today
        let colGap: CGFloat = 14
        let colW = (size.width - margin * 2 - colGap * 6) / 7
        // 按实际内容算高度：星期头 140 + 最多彩色块行数（每块 104 + 间距 12）+「+N」行
        let weekDayTasks: [[CubeTaskItem]] = (0..<7).map { i in
            guard let day = cal.date(byAdding: .day, value: i, to: monday) else { return [] }
            return sortedTasks(state.tasks.filter {
                guard let d = dueDate($0) else { return false }
                return cal.isDate(d, inSameDayAs: day)
            })
        }
        let blockRows = weekDayTasks.map { min($0.count, 4) }.max() ?? 0
        let hasMore = weekDayTasks.contains { $0.count > 4 }
        let gridH: CGFloat = 140 * f + (blockRows > 0 ? CGFloat(blockRows) * 104 * f + CGFloat(blockRows - 1) * 12 : 0) + (hasMore ? 52 * f : 0)
        let panelRect = CGRect(x: margin - 40, y: top - 36, width: size.width - (margin - 40) * 2, height: gridH + 72)
        drawPanel(ctx: ctx, rect: panelRect, glass: glass, opacity: glassOpacity(state))
        let wdNames = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]
        for i in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: i, to: monday) else { continue }
            let x = margin + CGFloat(i) * (colW + colGap)
            let isToday = cal.isDate(day, inSameDayAs: today)
            if isToday {
                // 高亮列只包住今天实际内容（星期头+今天的彩色块），不拉长条；
                // 纯文字模式更收紧、更淡，只起标记作用
                let todayRows = min(weekDayTasks[i].count, 4)
                let hlH: CGFloat = 140 * f + (todayRows > 0 ? CGFloat(todayRows) * 104 * f + CGFloat(todayRows - 1) * 12 : 0) + (weekDayTasks[i].count > 4 ? 52 * f : 0)
                let pad: CGFloat = glass ? 12 : 6
                let hl = UIBezierPath(roundedRect: CGRect(x: x - 6, y: top - pad, width: colW + 12, height: hlH + pad * 2), cornerRadius: 28)
                UIColor(white: 1, alpha: glass ? 0.20 : 0.10).setFill()
                hl.fill()
            }
            drawText(wdNames[i], x: x, y: top, width: colW,
                     font: taskFont(state, 34, weight: .semibold),
                     color: UIColor(white: 1, alpha: isToday ? 1 : 0.65), align: .center)
            drawText("\(cal.component(.day, from: day))", x: x, y: top + 48 * f, width: colW,
                     font: taskFont(state, 52, weight: .bold),
                     color: isToday ? UIColor(red: 1, green: 0.85, blue: 0.4, alpha: 1) : .white, align: .center)
            let dayTasks = weekDayTasks[i]
            var by = top + 140 * f
            for task in dayTasks.prefix(4) {
                let blockH: CGFloat = 104 * f
                let rect = CGRect(x: x, y: by, width: colW, height: blockH)
                let path = UIBezierPath(roundedRect: rect, cornerRadius: 18)
                catColor(state, task.category).withAlphaComponent(task.completed ? 0.35 : 0.82).setFill()
                path.fill()
                drawText(timeLabel(task), x: x + 10, y: by + 8 * f, width: colW - 20,
                         font: taskFont(state, 27, weight: .semibold), color: taskColor(state, alpha: 0.9))
                drawText(task.title, x: x + 10, y: by + 44 * f, width: colW - 20,
                         font: taskFont(state, 32, weight: .bold), color: taskColor(state))
                by += blockH + 12
            }
            if dayTasks.count > 4 {
                drawText("+\(dayTasks.count - 4)", x: x, y: by, width: colW,
                         font: taskFont(state, 32, weight: .semibold), color: taskColor(state, alpha: 0.7), align: .center)
            }
        }
        var y = top + gridH + 80
        let todayTasks = sortedTasks(state.tasks.filter { isVisibleToday($0) && ((state.showCompleted ?? true) || !$0.completed) })
        if state.cardToday ?? true {
            for task in todayTasks.prefix(6) {
                if y > bottom - 160 * f { break }
                let color = catColor(state, task.category)
                ctx.cgContext.setFillColor(color.cgColor)
                ctx.cgContext.fill(CGRect(x: margin, y: y + 6 * f, width: 7, height: 84 * f))
                drawText(task.title, x: margin + 36, y: y, width: size.width - margin * 2 - 36,
                         font: taskFont(state, 54, weight: .semibold),
                         color: taskColor(state, alpha: task.completed ? 0.45 : 0.96))
                drawText(timeLabel(task), x: margin + 36, y: y + 72 * f, width: 500,
                         font: taskFont(state, 40), color: taskColor(state, alpha: 0.6))
                y += 136 * f
            }
            if todayTasks.count > 6 {
                drawText("另有 \(todayTasks.count - 6) 项", x: margin + 36, y: y, width: 600,
                         font: taskFont(state, 40), color: taskColor(state, alpha: 0.55))
                y += 70 * f
            }
        }
        _ = drawExtras(ctx: ctx, state: state, size: size, margin: margin, y: y + 10, bottom: bottom)
    }

    // MARK: 本月月历
    static func drawMonth(ctx: UIGraphicsImageRendererContext, state: CubeSharedState, size: CGSize,
                          margin: CGFloat, top: CGFloat, bottom: CGFloat, glass: Bool) {
        let f = fontScale(state)
        let cal = Calendar.current
        let now = Date()
        let today = cal.startOfDay(for: now)
        let first = cal.date(from: cal.dateComponents([.year, .month], from: now)) ?? today
        let daysInMonth = cal.range(of: .day, in: .month, for: now)?.count ?? 30
        let lead = (cal.component(.weekday, from: first) + 5) % 7
        let rows = Int(ceil(Double(lead + daysInMonth) / 7.0))
        let cellW = (size.width - margin * 2) / 7
        let cellH: CGFloat = 106
        let gridH = CGFloat(rows) * cellH + 156
        drawPanel(ctx: ctx, rect: CGRect(x: margin - 40, y: top - 36, width: size.width - (margin - 40) * 2, height: gridH + 60), glass: glass, opacity: glassOpacity(state))
        let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        drawText(monthNames[cal.component(.month, from: now) - 1], x: margin, y: top, width: size.width - margin * 2,
                 font: UIFont(name: "Georgia-Italic", size: 76) ?? UIFont.systemFont(ofSize: 76, weight: .semibold),
                 color: .white, align: .center)
        let wd = ["M", "T", "W", "T", "F", "S", "S"]
        for i in 0..<7 {
            drawText(wd[i], x: margin + CGFloat(i) * cellW, y: top + 104, width: cellW,
                     font: UIFont.systemFont(ofSize: 34, weight: .medium), color: UIColor(white: 1, alpha: 0.55), align: .center)
        }
        for d in 1...daysInMonth {
            let idx = lead + d - 1
            let col = idx % 7, row = idx / 7
            let x = margin + CGFloat(col) * cellW
            let y = top + 156 + CGFloat(row) * cellH
            let isToday = d == cal.component(.day, from: now)
            if isToday {
                ctx.cgContext.setFillColor(UIColor(red: 1, green: 0.8, blue: 0.25, alpha: 1).cgColor)
                ctx.cgContext.fillEllipse(in: CGRect(x: x + cellW / 2 - 40, y: y - 4, width: 80, height: 80))
            }
            drawText("\(d)", x: x, y: y + 8, width: cellW,
                     font: UIFont.systemFont(ofSize: 50, weight: isToday ? .bold : .medium),
                     color: isToday ? UIColor(white: 0.1, alpha: 1) : UIColor(white: 1, alpha: 0.92), align: .center)
            guard let day = cal.date(byAdding: .day, value: d - 1, to: first) else { continue }
            let dayTasks = state.tasks.filter { t in
                guard !t.completed, let due = dueDate(t) else { return false }
                return cal.isDate(due, inSameDayAs: day)
            }
            for (j, t) in dayTasks.prefix(3).enumerated() {
                let dotX = x + cellW / 2 + CGFloat(j - min(dayTasks.count, 3) / 2) * 26 - 8
                ctx.cgContext.setFillColor(catColor(state, t.category).cgColor)
                ctx.cgContext.fillEllipse(in: CGRect(x: dotX, y: y + 76, width: 15, height: 15))
            }
        }
        var y = top + gridH + 64
        // 底部预留：倒数日/统计行 + 本年进度块，分行排布不重叠
        let cdCount = (state.cardCountdown ?? true) ? countdownItems(state).count : 0
        let extrasH = CGFloat(cdCount) * 76 * f + ((state.cardStats ?? true) ? 70 * f : 0) + (lockNoteText(state) != nil ? 80 * f : 0)
        let yearH: CGFloat = 150
        let listBottom = bottom - yearH - extrasH - 24
        let todayTasks = sortedTasks(state.tasks.filter { isVisibleToday($0) && ((state.showCompleted ?? true) || !$0.completed) })
        if state.cardToday ?? true {
            var shown = min(todayTasks.count, 5)
            while shown > 0 && y + CGFloat(shown) * 80 * f + (todayTasks.count > shown ? 56 * f : 0) > listBottom { shown -= 1 }
            for task in todayTasks.prefix(shown) {
                drawTaskRow(ctx: ctx, state: state, task: task, x: margin, y: y, width: size.width - margin * 2)
                y += 80 * f
            }
            if todayTasks.count > shown {
                drawText("另有 \(todayTasks.count - shown) 项", x: margin + 90 * f, y: y, width: 600,
                         font: taskFont(state, 40), color: taskColor(state, alpha: 0.55))
                y += 56 * f
            }
        }
        y = drawExtras(ctx: ctx, state: state, size: size, margin: margin, y: y + 6, bottom: bottom - yearH - 10)
        // 本年进度（固定在底部，与上方统计行分开）
        let year = cal.component(.year, from: now)
        let yearStart = cal.date(from: DateComponents(year: year, month: 1, day: 1)) ?? today
        let nextYear = cal.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? today
        let totalDays = max(cal.dateComponents([.day], from: yearStart, to: nextYear).day ?? 365, 1)
        let passed = cal.dateComponents([.day], from: yearStart, to: today).day ?? 0
        let pct = Int(Double(passed) / Double(totalDays) * 100)
        let labelY = max(y + 18, bottom - yearH)
        let barY = labelY + 66
        drawText("\(year)", x: margin, y: labelY, width: 300,
                 font: UIFont.systemFont(ofSize: 44, weight: .bold), color: .white)
        drawText("\(pct)%", x: size.width - margin - 300, y: labelY, width: 300,
                 font: UIFont.systemFont(ofSize: 44, weight: .bold), color: .white, align: .right)
        let barW = size.width - margin * 2
        let bgPath = UIBezierPath(roundedRect: CGRect(x: margin, y: barY, width: barW, height: 8), cornerRadius: 4)
        UIColor(white: 1, alpha: 0.3).setFill(); bgPath.fill()
        let fgPath = UIBezierPath(roundedRect: CGRect(x: margin, y: barY, width: barW * CGFloat(pct) / 100, height: 8), cornerRadius: 4)
        UIColor.white.setFill(); fgPath.fill()
        drawText("本年已过 \(pct)%", x: margin, y: barY + 20, width: 500,
                 font: UIFont.systemFont(ofSize: 36), color: UIColor(white: 1, alpha: 0.65))
        drawText("剩余 \(totalDays - passed) 天", x: size.width - margin - 500, y: barY + 20, width: 500,
                 font: UIFont.systemFont(ofSize: 36), color: UIColor(white: 1, alpha: 0.65), align: .right)
    }

    // MARK: 任务日程时间线
    static func drawTimeline(ctx: UIGraphicsImageRendererContext, state: CubeSharedState, size: CGSize,
                             margin: CGFloat, top: CGFloat, bottom: CGFloat, glass: Bool) {
        let f = fontScale(state)
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        // 今后 7 天（含逾期未完成归到今天）
        var entries: [(day: Date, task: CubeTaskItem)] = []
        for t in state.tasks where !t.completed || (state.showCompleted ?? true) {
            guard let d = dueDate(t) else {
                entries.append((today, t)); continue
            }
            let day = cal.startOfDay(for: d)
            if day < today {
                if !t.completed { entries.append((today, t)) }
            } else if day <= (cal.date(byAdding: .day, value: 6, to: today) ?? today) {
                entries.append((day, t))
            }
        }
        entries.sort {
            if $0.day != $1.day { return $0.day < $1.day }
            if $0.task.completed != $1.task.completed { return !$0.task.completed }
            return ($0.task.due ?? "") < ($1.task.due ?? "")
        }
        let maxRows = max(5, Int((9 / f).rounded()))
        let shown = Array(entries.prefix(maxRows))
        // 内容：标题区 190 + 每行 138（卡片高 124）+「另有 N 条」70 + 底部留白 36
        let panelH = 190 + CGFloat(shown.count) * 138 * f + (entries.count > maxRows ? 70 * f : 0) + 36
        let panelBottom = top - 36 + min(panelH, bottom - top + 40)
        drawPanel(ctx: ctx, rect: CGRect(x: margin - 40, y: top - 36, width: size.width - (margin - 40) * 2,
                                         height: min(panelH, bottom - top + 40)), glass: glass, opacity: glassOpacity(state))
        drawText("任务日程", x: margin, y: top, width: size.width - margin * 2,
                 font: UIFont.systemFont(ofSize: 72, weight: .bold), color: .white, align: .center)
        drawText("一天一天来，不慌", x: margin, y: top + 96, width: size.width - margin * 2,
                 font: UIFont(name: "Georgia-Italic", size: 38) ?? UIFont.systemFont(ofSize: 38),
                 color: UIColor(white: 1, alpha: 0.6), align: .center)
        var y = top + 190
        let lineX = margin + 190
        // 竖线
        ctx.cgContext.setStrokeColor(UIColor(white: 1, alpha: 0.4).cgColor)
        ctx.cgContext.setLineWidth(3)
        ctx.cgContext.move(to: CGPoint(x: lineX, y: y + 10))
        ctx.cgContext.addLine(to: CGPoint(x: lineX, y: y + CGFloat(max(shown.count - 1, 0)) * 138 * f + 40 * f))
        ctx.cgContext.strokePath()
        let wd = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        var lastDay: Date? = nil
        for entry in shown {
            if y > bottom - 130 * f { break }
            if lastDay == nil || !cal.isDate(entry.day, inSameDayAs: lastDay!) {
                drawText(wd[cal.component(.weekday, from: entry.day) - 1], x: margin, y: y + 6 * f, width: 150,
                         font: taskFont(state, 42, weight: .semibold), color: taskColor(state, alpha: 0.85), align: .right)
                drawText("\(cal.component(.day, from: entry.day))", x: margin, y: y + 58 * f, width: 150,
                         font: taskFont(state, 44, weight: .bold), color: taskColor(state), align: .right)
                lastDay = entry.day
            }
            ctx.cgContext.setFillColor(UIColor.white.cgColor)
            ctx.cgContext.fillEllipse(in: CGRect(x: lineX - 15 * f, y: y + 24 * f, width: 30 * f, height: 30 * f))
            let cardX = lineX + 56
            let cardW = size.width - margin - cardX
            if glass {
                let card = UIBezierPath(roundedRect: CGRect(x: cardX - 24, y: y - 6, width: cardW + 24, height: 124 * f), cornerRadius: 28)
                UIColor(white: 0, alpha: 0.22).setFill()
                card.fill()
            }
            let alpha: CGFloat = entry.task.completed ? 0.45 : 0.97
            drawText(entry.task.title, x: cardX, y: y + 2 * f, width: cardW - 10,
                     font: taskFont(state, 52, weight: .semibold), color: taskColor(state, alpha: alpha))
            let cat = entry.task.category
            let tl = timeLabel(entry.task)
            drawText(tl.isEmpty ? "全天 · \(cat)" : "◷ \(tl)  ·  \(cat)", x: cardX, y: y + 70 * f, width: cardW - 10,
                     font: taskFont(state, 38), color: taskColor(state, alpha: 0.6))
            y += 138 * f
        }
        if entries.count > maxRows {
            drawText("另有 \(entries.count - maxRows) 条任务", x: margin, y: y + 4 * f, width: size.width - margin * 2,
                     font: taskFont(state, 40), color: taskColor(state, alpha: 0.6), align: .center)
            y += 70 * f
        }
        _ = drawExtras(ctx: ctx, state: state, size: size, margin: margin, y: max(y + 16, panelBottom + 36), bottom: bottom)
    }

    // MARK: 分组卡片
    static func drawCards(ctx: UIGraphicsImageRendererContext, state: CubeSharedState, size: CGSize,
                          margin: CGFloat, top: CGFloat, bottom: CGFloat, glass: Bool) {
        let f = fontScale(state)
        let showDone = state.showCompleted ?? true
        let limit = state.perGroupLimit ?? 0
        var y = top
        // 倒数日卡
        let cds = (state.cardCountdown ?? true) ? countdownItems(state) : []
        if !cds.isEmpty {
            let h = 84 * f + CGFloat(cds.count) * 76 * f + 30
            drawPanel(ctx: ctx, rect: CGRect(x: margin - 40, y: y - 30, width: size.width - (margin - 40) * 2, height: h), glass: glass, opacity: glassOpacity(state))
            drawText("倒数日", x: margin, y: y, width: 600,
                     font: taskFont(state, 48, weight: .bold), color: UIColor(red: 1, green: 0.85, blue: 0.63, alpha: 1))
            y += 84 * f
            for item in cds {
                drawText(item.name, x: margin, y: y, width: 640,
                         font: taskFont(state, 48, weight: .medium), color: .white)
                drawText(countdownLabel(item.days), x: size.width - margin - 400, y: y, width: 400,
                         font: taskFont(state, 48, weight: .bold), color: .white, align: .right)
                y += 76 * f
            }
            y += 56
        }
        if state.cardToday ?? true {
            let visible = state.tasks.filter { isVisibleToday($0) && (showDone || !$0.completed) }
            var cats: [String] = []
            for t in visible where !cats.contains(t.category) { cats.append(t.category) }
            if cats.isEmpty {
                drawPanel(ctx: ctx, rect: CGRect(x: margin - 40, y: y - 30, width: size.width - (margin - 40) * 2, height: 180 * f), glass: glass, opacity: glassOpacity(state))
                drawText("今天没有待办，休息一下", x: margin, y: y + 28 * f, width: size.width - margin * 2,
                         font: taskFont(state, 52, weight: .medium), color: taskColor(state, alpha: 0.85), align: .center)
                y += 200 * f
            }
            for cat in cats {
                if y > bottom - 220 * f { break }
                let items = sortedTasks(visible.filter { $0.category == cat })
                let shown = limit > 0 ? Array(items.prefix(limit)) : items
                let h = 92 * f + CGFloat(shown.count) * 96 * f + (shown.count < items.count ? 60 * f : 0) + 36
                drawPanel(ctx: ctx, rect: CGRect(x: margin - 40, y: y - 30, width: size.width - (margin - 40) * 2,
                                                 height: min(h, bottom - y + 30)), glass: glass, opacity: glassOpacity(state))
                let color = catColor(state, cat)
                ctx.cgContext.setFillColor(color.cgColor)
                ctx.cgContext.fillEllipse(in: CGRect(x: margin, y: y + 18 * f, width: 24 * f, height: 24 * f))
                drawText(cat, x: margin + 48 * f, y: y, width: 700,
                         font: taskFont(state, 54, weight: .bold), color: taskColor(state))
                let done = items.filter { $0.completed }.count
                drawText("\(done)/\(items.count)", x: size.width - margin - 300, y: y + 8 * f, width: 300,
                         font: taskFont(state, 44), color: taskColor(state, alpha: 0.65), align: .right)
                y += 92 * f
                for task in shown {
                    if y > bottom - 90 * f { break }
                    drawTaskRow(ctx: ctx, state: state, task: task, x: margin, y: y, width: size.width - margin * 2)
                    y += 96 * f
                }
                if shown.count < items.count {
                    drawText("另有 \(items.count - shown.count) 项", x: margin + 90 * f, y: y, width: 600,
                             font: taskFont(state, 40), color: taskColor(state, alpha: 0.5))
                    y += 60 * f
                }
                y += 62
            }
        }
        // 本周安排卡
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let weekTasks = (state.cardWeek ?? true) ? sortedTasks(state.tasks.filter {
            guard !$0.completed, let d = dueDate($0) else { return false }
            let day = cal.startOfDay(for: d)
            return day > today && day <= (cal.date(byAdding: .day, value: 7, to: today) ?? today)
        }) : []
        if !weekTasks.isEmpty && y <= bottom - 220 * f {
            let shown = Array(weekTasks.prefix(5))
            let h = 92 * f + CGFloat(shown.count) * 84 * f + 36
            drawPanel(ctx: ctx, rect: CGRect(x: margin - 40, y: y - 30, width: size.width - (margin - 40) * 2,
                                             height: min(h, bottom - y + 30)), glass: glass, opacity: glassOpacity(state))
            drawText("本周安排", x: margin, y: y, width: 700,
                     font: taskFont(state, 54, weight: .bold), color: taskColor(state))
            y += 92 * f
            let wd = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
            for task in shown {
                if y > bottom - 80 * f { break }
                var label = ""
                if let d = dueDate(task) {
                    let fmt = DateFormatter(); fmt.dateFormat = "M月d日"
                    label = wd[cal.component(.weekday, from: d) - 1] + " " + fmt.string(from: d)
                }
                drawText(label, x: margin, y: y + 4 * f, width: 320 * f,
                         font: taskFont(state, 40), color: taskColor(state, alpha: 0.6))
                drawText(task.title, x: margin + 320 * f, y: y, width: size.width - margin * 2 - 320 * f,
                         font: taskFont(state, 48, weight: .medium), color: taskColor(state, alpha: 0.92))
                y += 84 * f
            }
            y += 62
        }
        if lockNoteText(state) != nil && y <= bottom - 200 * f {
            drawPanel(ctx: ctx, rect: CGRect(x: margin - 40, y: y - 30, width: size.width - (margin - 40) * 2, height: 170 * f), glass: glass, opacity: glassOpacity(state))
            drawText("便签", x: margin, y: y, width: 600,
                     font: taskFont(state, 48, weight: .bold), color: UIColor(red: 1, green: 0.93, blue: 0.75, alpha: 1))
            drawNoteLine(state: state, margin: margin, y: y + 76 * f, width: size.width - margin * 2)
            y += 200 * f
        }
        if state.cardStats ?? true {
            let allVisible = state.tasks.filter { isVisibleToday($0) }
            let done = allVisible.filter { $0.completed }.count
            let rate = allVisible.isEmpty ? 100 : Int(Double(done) / Double(allVisible.count) * 100)
            if y <= bottom - 50 * f {
                drawText("今日已完成 \(done)/\(allVisible.count) · \(rate)%", x: margin, y: y, width: size.width - margin * 2,
                         font: taskFont(state, 44), color: taskColor(state, alpha: 0.7), align: .center)
            }
        }
    }

    static func backgroundURL() -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suite)?.appendingPathComponent("cube-bg.jpg")
    }
    static func backgroundImage() -> UIImage? {
        if let data = UserDefaults(suiteName: suite)?.data(forKey: "cube.bg"), let img = UIImage(data: data) { return img }
        guard let url = backgroundURL(), let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }
    // Small thumbnail of the custom photo so the Discover theme previews can show the real wallpaper.
    static func backgroundThumbnailDataURI() -> String? {
        guard let img = backgroundImage() else { return nil }
        let targetW: CGFloat = 360
        var thumb = img
        if img.size.width > targetW {
            let scale = targetW / img.size.width
            let size = CGSize(width: targetW, height: img.size.height * scale)
            thumb = UIGraphicsImageRenderer(size: size).image { _ in img.draw(in: CGRect(origin: .zero, size: size)) }
        }
        guard let data = thumb.jpegData(compressionQuality: 0.6) else { return nil }
        return "data:image/jpeg;base64," + data.base64EncodedString()
    }
    static func setBackground(_ image: UIImage) -> Bool {
        // downscale to wallpaper width to keep storage small
        let targetW: CGFloat = 1290
        var img = image
        if image.size.width > targetW {
            let scale = targetW / image.size.width
            let size = CGSize(width: targetW, height: image.size.height * scale)
            img = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        }
        guard let data = img.jpegData(compressionQuality: 0.85) else { return false }
        if let d = UserDefaults(suiteName: suite) { d.set(data, forKey: "cube.bg"); return true }
        guard let url = backgroundURL() else { return false }
        do { try data.write(to: url); return true } catch { return false }
    }

    static func wallpaperFile() -> URL? {
        cleanupYesterdayCompleted()
        let img = wallpaperImage()
        guard let data = img.pngData() else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cube-wallpaper.png")
        do { try data.write(to: url); return url } catch { return nil }
    }
}

extension UIColor {
    convenience init?(hex: String) {
        var t = hex.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.count == 6, let v = UInt64(t, radix: 16) else { return nil }
        self.init(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}

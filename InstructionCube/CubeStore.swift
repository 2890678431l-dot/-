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
    var borderWidth: Int? = nil // 边框宽度百分比 80-110，默认 100
    var borderScale: Int? = nil // 整体缩放百分比 80-110，默认 100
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

    static func toggle(title: String) -> Bool {
        var state = load()
        let key = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let idx = state.tasks.firstIndex(where: { !$0.completed && isVisibleToday($0) && ($0.title == key || key.contains($0.title) || $0.title.contains(key)) }) else { return false }
        state.tasks[idx].completed = true
        state.tasks[idx].completedAt = ISO8601DateFormatter().string(from: Date())
        spawnNext(in: &state, from: state.tasks[idx])
        save(state)
        return true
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
            drawBackground(ctx: ctx, size: size)
            let glass = state.glassBorder ?? true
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
    }

    static func drawBackground(ctx: UIGraphicsImageRendererContext, size: CGSize) {
        if let bg = backgroundImage() {
            let scale = max(size.width / bg.size.width, size.height / bg.size.height)
            let w = bg.size.width * scale, h = bg.size.height * scale
            bg.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
            let colors = [UIColor(white: 0, alpha: 0).cgColor,
                          UIColor(white: 0, alpha: 0.18).cgColor,
                          UIColor(white: 0, alpha: 0.45).cgColor]
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.55, 1])!
            ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        } else {
            let colors = [UIColor(red: 0.05, green: 0.06, blue: 0.10, alpha: 1).cgColor,
                          UIColor(red: 0.10, green: 0.08, blue: 0.16, alpha: 1).cgColor]
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1])!
            ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }
    }

    // 液态玻璃面板：半透明填充 + 亮边描边 + 顶部高光；glass=false 时不画
    static func drawPanel(ctx: UIGraphicsImageRendererContext, rect: CGRect, glass: Bool, radius: CGFloat = 56) {
        guard glass else { return }
        let path = UIBezierPath(roundedRect: rect, cornerRadius: radius)
        ctx.cgContext.saveGState()
        ctx.cgContext.setShadow(offset: CGSize(width: 0, height: 18), blur: 48, color: UIColor(white: 0, alpha: 0.35).cgColor)
        UIColor(white: 1, alpha: 0.16).setFill()
        path.fill()
        ctx.cgContext.restoreGState()
        // 顶部高光渐变
        ctx.cgContext.saveGState()
        path.addClip()
        let colors = [UIColor(white: 1, alpha: 0.20).cgColor, UIColor(white: 1, alpha: 0).cgColor]
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1]) {
            ctx.cgContext.drawLinearGradient(g, start: CGPoint(x: rect.minX, y: rect.minY),
                                             end: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.45), options: [])
        }
        ctx.cgContext.restoreGState()
        UIColor(white: 1, alpha: 0.45).setStroke()
        path.lineWidth = 2.5
        path.stroke()
        let inner = UIBezierPath(roundedRect: rect.insetBy(dx: 3, dy: 3), cornerRadius: max(radius - 3, 8))
        UIColor(white: 1, alpha: 0.14).setStroke()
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

    static func timeLabel(_ task: CubeTaskItem) -> String {
        guard let due = dueDate(task) else { return "" }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return f.string(from: due)
    }

    static func drawTaskRow(ctx: UIGraphicsImageRendererContext, state: CubeSharedState, task: CubeTaskItem,
                            x: CGFloat, y: CGFloat, width: CGFloat, showDate: Bool = false) {
        let color = catColor(state, task.category)
        let alpha: CGFloat = task.completed ? 0.4 : 0.95
        let circleRect = CGRect(x: x, y: y + 8, width: 52, height: 52)
        if task.completed {
            ctx.cgContext.setFillColor(color.withAlphaComponent(0.85).cgColor)
            ctx.cgContext.fillEllipse(in: circleRect)
            drawText("✓", x: circleRect.minX, y: circleRect.minY + 2, width: 52,
                     font: UIFont.systemFont(ofSize: 40, weight: .bold), color: .white, align: .center)
        } else {
            ctx.cgContext.setStrokeColor(color.cgColor)
            ctx.cgContext.setLineWidth(5)
            ctx.cgContext.strokeEllipse(in: circleRect.insetBy(dx: 3, dy: 3))
        }
        let title = (task.priority == "high" && !task.completed) ? "● " + task.title : task.title
        drawText(title, x: x + 90, y: y, width: width - 90 - 250,
                 font: UIFont.systemFont(ofSize: 54, weight: .medium), color: UIColor(white: 1, alpha: alpha))
        if let due = dueDate(task) {
            let f = DateFormatter(); f.dateFormat = "HH:mm"
            var label = f.string(from: due)
            if showDate {
                let d2 = DateFormatter(); d2.dateFormat = "M月d日"
                label = d2.string(from: due) + " " + label
            } else if !Calendar.current.isDateInToday(due) {
                let d2 = DateFormatter(); d2.dateFormat = "M月d日"
                label = d2.string(from: due) + " " + label
            }
            drawText(label, x: x + width - 250, y: y + 8, width: 250,
                     font: UIFont.systemFont(ofSize: 42), color: UIColor(white: 1, alpha: 0.55), align: .right)
        }
    }

    // 倒数日 + 统计条（非经典主题底部共用），返回新 y
    static func drawExtras(ctx: UIGraphicsImageRendererContext, state: CubeSharedState, size: CGSize,
                           margin: CGFloat, y: CGFloat, bottom: CGFloat) -> CGFloat {
        var y = y
        if state.cardCountdown ?? true {
            for item in countdownItems(state) {
                if y > bottom - 70 { break }
                drawText("◷ \(item.name)", x: margin, y: y, width: 640,
                         font: UIFont.systemFont(ofSize: 46, weight: .semibold), color: UIColor(red: 1, green: 0.85, blue: 0.63, alpha: 0.95))
                drawText(countdownLabel(item.days), x: size.width - margin - 400, y: y, width: 400,
                         font: UIFont.systemFont(ofSize: 46, weight: .bold), color: .white, align: .right)
                y += 76
            }
        }
        if state.cardStats ?? true {
            if y <= bottom - 60 {
                let visible = state.tasks.filter { isVisibleToday($0) }
                let done = visible.filter { $0.completed }.count
                let rate = visible.isEmpty ? 100 : Int(Double(done) / Double(visible.count) * 100)
                drawText("今日已完成 \(done)/\(visible.count) · \(rate)%", x: margin, y: y, width: size.width - margin * 2,
                         font: UIFont.systemFont(ofSize: 42), color: UIColor(white: 1, alpha: 0.65), align: .center)
                y += 70
            }
        }
        return y
    }

    // MARK: 经典卡片（卡片拼搭：倒数日 / 今日待办 / 本周安排 / 统计）
    static func drawClassic(ctx: UIGraphicsImageRendererContext, state: CubeSharedState, size: CGSize,
                            margin: CGFloat, top: CGFloat, bottom: CGFloat, glass: Bool) {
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
        panelH += CGFloat(cds.count) * 76
        if state.cardToday ?? true {
            for cat in cats {
                let n = visible.filter { $0.category == cat }.count
                let shown = limit > 0 ? min(n, limit) : n
                panelH += 84 + CGFloat(shown) * 96 + (shown < n ? 60 : 0) + 36
            }
            if cats.isEmpty { panelH += 96 }
        }
        if !weekShown.isEmpty { panelH += 84 + CGFloat(weekShown.count) * 84 + (weekTasks.count > weekShown.count ? 60 : 0) + 20 }
        // 统计行文字高约 61 + 底部留白 30；无统计时只留底部留白
        panelH += (state.cardStats ?? true) ? 91 : 30
        let panelRect = CGRect(x: margin - 40, y: top - 36, width: size.width - (margin - 40) * 2,
                               height: min(panelH + 36, bottom - top + 60))
        drawPanel(ctx: ctx, rect: panelRect, glass: glass)

        var y = top
        let df = DateFormatter(); df.locale = Locale(identifier: "zh_CN"); df.dateFormat = "M月d日 EEEE"
        drawText(df.string(from: Date()), x: margin, y: y, width: 700,
                 font: UIFont.systemFont(ofSize: 44, weight: .medium), color: UIColor(white: 1, alpha: 0.75))
        let pending = visible.filter { !$0.completed }.count
        drawText("还有 \(pending) 项", x: size.width - margin - 400, y: y, width: 400,
                 font: UIFont.systemFont(ofSize: 44, weight: .medium), color: UIColor(white: 1, alpha: 0.75), align: .right)
        y += 90

        for item in cds {
            if y > bottom - 70 { break }
            drawText("◷ \(item.name)", x: margin, y: y, width: 640,
                     font: UIFont.systemFont(ofSize: 46, weight: .semibold), color: UIColor(red: 1, green: 0.85, blue: 0.63, alpha: 0.95))
            drawText(countdownLabel(item.days), x: size.width - margin - 400, y: y, width: 400,
                     font: UIFont.systemFont(ofSize: 46, weight: .bold), color: .white, align: .right)
            y += 76
        }

        if state.cardToday ?? true {
            if cats.isEmpty {
                drawText("今天没有待办，休息一下", x: margin, y: y, width: size.width - margin * 2,
                         font: UIFont.systemFont(ofSize: 50, weight: .medium), color: UIColor(white: 1, alpha: 0.8), align: .center)
                y += 96
            }
            for cat in cats {
                if y > bottom - 160 { break }
                let items = sortedTasks(visible.filter { $0.category == cat })
                let shown = limit > 0 ? Array(items.prefix(limit)) : items
                let color = catColor(state, cat)
                ctx.cgContext.setFillColor(color.cgColor)
                ctx.cgContext.fillEllipse(in: CGRect(x: margin, y: y + 16, width: 22, height: 22))
                drawText(cat, x: margin + 44, y: y, width: 600,
                         font: UIFont.systemFont(ofSize: 46, weight: .semibold), color: UIColor(white: 1, alpha: 0.9))
                let done = items.filter { $0.completed }.count
                drawText("\(done)/\(items.count)", x: size.width - margin - 300, y: y + 4, width: 300,
                         font: UIFont.systemFont(ofSize: 42), color: UIColor(white: 1, alpha: 0.6), align: .right)
                y += 84
                for task in shown {
                    if y > bottom - 90 { break }
                    drawTaskRow(ctx: ctx, state: state, task: task, x: margin, y: y, width: size.width - margin * 2)
                    y += 96
                }
                if shown.count < items.count {
                    drawText("另有 \(items.count - shown.count) 项", x: margin + 90, y: y, width: 600,
                             font: UIFont.systemFont(ofSize: 40), color: UIColor(white: 1, alpha: 0.5))
                    y += 60
                }
                y += 36
            }
        }

        if !weekShown.isEmpty && y <= bottom - 160 {
            drawText("本周安排", x: margin, y: y, width: 600,
                     font: UIFont.systemFont(ofSize: 46, weight: .semibold), color: UIColor(red: 0.49, green: 0.91, blue: 0.76, alpha: 0.95))
            y += 84
            let wd = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
            for task in weekShown {
                if y > bottom - 80 { break }
                var label = ""
                if let d = dueDate(task) {
                    let f = DateFormatter(); f.dateFormat = "M月d日"
                    label = wd[cal.component(.weekday, from: d) - 1] + " " + f.string(from: d)
                }
                drawText(label, x: margin, y: y + 4, width: 300,
                         font: UIFont.systemFont(ofSize: 40), color: UIColor(white: 1, alpha: 0.6))
                drawText(task.title, x: margin + 320, y: y, width: size.width - margin * 2 - 320,
                         font: UIFont.systemFont(ofSize: 48, weight: .medium), color: UIColor(white: 1, alpha: 0.92))
                y += 84
            }
            if weekTasks.count > weekShown.count {
                drawText("另有 \(weekTasks.count - weekShown.count) 项", x: margin + 320, y: y, width: 600,
                         font: UIFont.systemFont(ofSize: 40), color: UIColor(white: 1, alpha: 0.5))
                y += 60
            }
            y += 20
        }

        if state.cardStats ?? true {
            let allVisible = state.tasks.filter { isVisibleToday($0) }
            let done = allVisible.filter { $0.completed }.count
            let rate = allVisible.isEmpty ? 100 : Int(Double(done) / Double(allVisible.count) * 100)
            if y <= bottom - 50 {
                drawText("今日已完成 \(done)/\(allVisible.count) · \(rate)%", x: margin, y: y, width: size.width - margin * 2,
                         font: UIFont.systemFont(ofSize: 42), color: UIColor(white: 1, alpha: 0.6), align: .center)
            }
        }
    }

    // MARK: 周视图
    static func drawWeek(ctx: UIGraphicsImageRendererContext, state: CubeSharedState, size: CGSize,
                         margin: CGFloat, top: CGFloat, bottom: CGFloat, glass: Bool) {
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
        let gridH: CGFloat = 140 + (blockRows > 0 ? CGFloat(blockRows) * 104 + CGFloat(blockRows - 1) * 12 : 0) + (hasMore ? 52 : 0)
        let panelRect = CGRect(x: margin - 40, y: top - 36, width: size.width - (margin - 40) * 2, height: gridH + 72)
        drawPanel(ctx: ctx, rect: panelRect, glass: glass)
        let wdNames = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"]
        for i in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: i, to: monday) else { continue }
            let x = margin + CGFloat(i) * (colW + colGap)
            let isToday = cal.isDate(day, inSameDayAs: today)
            if isToday {
                // 高亮列只包住今天实际内容（星期头+今天的彩色块），不拉长条；
                // 纯文字模式更收紧、更淡，只起标记作用
                let todayRows = min(weekDayTasks[i].count, 4)
                let hlH: CGFloat = 140 + (todayRows > 0 ? CGFloat(todayRows) * 104 + CGFloat(todayRows - 1) * 12 : 0) + (weekDayTasks[i].count > 4 ? 52 : 0)
                let pad: CGFloat = glass ? 12 : 6
                let hl = UIBezierPath(roundedRect: CGRect(x: x - 6, y: top - pad, width: colW + 12, height: hlH + pad * 2), cornerRadius: 28)
                UIColor(white: 1, alpha: glass ? 0.20 : 0.10).setFill()
                hl.fill()
            }
            drawText(wdNames[i], x: x, y: top, width: colW,
                     font: UIFont.systemFont(ofSize: 34, weight: .semibold),
                     color: UIColor(white: 1, alpha: isToday ? 1 : 0.65), align: .center)
            drawText("\(cal.component(.day, from: day))", x: x, y: top + 48, width: colW,
                     font: UIFont.systemFont(ofSize: 52, weight: .bold),
                     color: isToday ? UIColor(red: 1, green: 0.85, blue: 0.4, alpha: 1) : .white, align: .center)
            let dayTasks = weekDayTasks[i]
            var by = top + 140
            for task in dayTasks.prefix(4) {
                let blockH: CGFloat = 104
                let rect = CGRect(x: x, y: by, width: colW, height: blockH)
                let path = UIBezierPath(roundedRect: rect, cornerRadius: 18)
                catColor(state, task.category).withAlphaComponent(task.completed ? 0.35 : 0.82).setFill()
                path.fill()
                drawText(timeLabel(task), x: x + 10, y: by + 8, width: colW - 20,
                         font: UIFont.systemFont(ofSize: 27, weight: .semibold), color: UIColor(white: 1, alpha: 0.9))
                drawText(task.title, x: x + 10, y: by + 44, width: colW - 20,
                         font: UIFont.systemFont(ofSize: 32, weight: .bold), color: .white)
                by += blockH + 12
            }
            if dayTasks.count > 4 {
                drawText("+\(dayTasks.count - 4)", x: x, y: by, width: colW,
                         font: UIFont.systemFont(ofSize: 32, weight: .semibold), color: UIColor(white: 1, alpha: 0.7), align: .center)
            }
        }
        var y = top + gridH + 80
        let todayTasks = sortedTasks(state.tasks.filter { isVisibleToday($0) && ((state.showCompleted ?? true) || !$0.completed) })
        if state.cardToday ?? true {
            for task in todayTasks.prefix(6) {
                if y > bottom - 160 { break }
                let color = catColor(state, task.category)
                ctx.cgContext.setFillColor(color.cgColor)
                ctx.cgContext.fill(CGRect(x: margin, y: y + 6, width: 7, height: 84))
                drawText(task.title, x: margin + 36, y: y, width: size.width - margin * 2 - 36,
                         font: UIFont.systemFont(ofSize: 54, weight: .semibold),
                         color: UIColor(white: 1, alpha: task.completed ? 0.45 : 0.96))
                drawText(timeLabel(task), x: margin + 36, y: y + 72, width: 500,
                         font: UIFont.systemFont(ofSize: 40), color: UIColor(white: 1, alpha: 0.6))
                y += 136
            }
            if todayTasks.count > 6 {
                drawText("另有 \(todayTasks.count - 6) 项", x: margin + 36, y: y, width: 600,
                         font: UIFont.systemFont(ofSize: 40), color: UIColor(white: 1, alpha: 0.55))
                y += 70
            }
        }
        _ = drawExtras(ctx: ctx, state: state, size: size, margin: margin, y: y + 10, bottom: bottom)
    }

    // MARK: 本月月历
    static func drawMonth(ctx: UIGraphicsImageRendererContext, state: CubeSharedState, size: CGSize,
                          margin: CGFloat, top: CGFloat, bottom: CGFloat, glass: Bool) {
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
        drawPanel(ctx: ctx, rect: CGRect(x: margin - 40, y: top - 36, width: size.width - (margin - 40) * 2, height: gridH + 60), glass: glass)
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
        let extrasH = CGFloat(cdCount) * 76 + ((state.cardStats ?? true) ? 70 : 0)
        let yearH: CGFloat = 150
        let listBottom = bottom - yearH - extrasH - 24
        let todayTasks = sortedTasks(state.tasks.filter { isVisibleToday($0) && ((state.showCompleted ?? true) || !$0.completed) })
        if state.cardToday ?? true {
            var shown = min(todayTasks.count, 5)
            while shown > 0 && y + CGFloat(shown) * 80 + (todayTasks.count > shown ? 56 : 0) > listBottom { shown -= 1 }
            for task in todayTasks.prefix(shown) {
                drawTaskRow(ctx: ctx, state: state, task: task, x: margin, y: y, width: size.width - margin * 2)
                y += 80
            }
            if todayTasks.count > shown {
                drawText("另有 \(todayTasks.count - shown) 项", x: margin + 90, y: y, width: 600,
                         font: UIFont.systemFont(ofSize: 40), color: UIColor(white: 1, alpha: 0.55))
                y += 56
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
        let maxRows = 9
        let shown = Array(entries.prefix(maxRows))
        // 内容：标题区 190 + 每行 138（卡片高 124）+「另有 N 条」70 + 底部留白 36
        let panelH = 190 + CGFloat(shown.count) * 138 + (entries.count > maxRows ? 70 : 0) + 36
        let panelBottom = top - 36 + min(panelH, bottom - top + 40)
        drawPanel(ctx: ctx, rect: CGRect(x: margin - 40, y: top - 36, width: size.width - (margin - 40) * 2,
                                         height: min(panelH, bottom - top + 40)), glass: glass)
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
        ctx.cgContext.addLine(to: CGPoint(x: lineX, y: y + CGFloat(max(shown.count - 1, 0)) * 138 + 40))
        ctx.cgContext.strokePath()
        let wd = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        var lastDay: Date? = nil
        for entry in shown {
            if y > bottom - 130 { break }
            if lastDay == nil || !cal.isDate(entry.day, inSameDayAs: lastDay!) {
                drawText(wd[cal.component(.weekday, from: entry.day) - 1], x: margin, y: y + 6, width: 150,
                         font: UIFont.systemFont(ofSize: 42, weight: .semibold), color: UIColor(white: 1, alpha: 0.85), align: .right)
                drawText("\(cal.component(.day, from: entry.day))", x: margin, y: y + 58, width: 150,
                         font: UIFont.systemFont(ofSize: 44, weight: .bold), color: .white, align: .right)
                lastDay = entry.day
            }
            ctx.cgContext.setFillColor(UIColor.white.cgColor)
            ctx.cgContext.fillEllipse(in: CGRect(x: lineX - 15, y: y + 24, width: 30, height: 30))
            let cardX = lineX + 56
            let cardW = size.width - margin - cardX
            if glass {
                let card = UIBezierPath(roundedRect: CGRect(x: cardX - 24, y: y - 6, width: cardW + 24, height: 124), cornerRadius: 28)
                UIColor(white: 0, alpha: 0.22).setFill()
                card.fill()
            }
            let alpha: CGFloat = entry.task.completed ? 0.45 : 0.97
            drawText(entry.task.title, x: cardX, y: y + 2, width: cardW - 10,
                     font: UIFont.systemFont(ofSize: 52, weight: .semibold), color: UIColor(white: 1, alpha: alpha))
            let cat = entry.task.category
            let tl = timeLabel(entry.task)
            drawText(tl.isEmpty ? "全天 · \(cat)" : "◷ \(tl)  ·  \(cat)", x: cardX, y: y + 70, width: cardW - 10,
                     font: UIFont.systemFont(ofSize: 38), color: UIColor(white: 1, alpha: 0.6))
            y += 138
        }
        if entries.count > maxRows {
            drawText("另有 \(entries.count - maxRows) 条任务", x: margin, y: y + 4, width: size.width - margin * 2,
                     font: UIFont.systemFont(ofSize: 40), color: UIColor(white: 1, alpha: 0.6), align: .center)
            y += 70
        }
        _ = drawExtras(ctx: ctx, state: state, size: size, margin: margin, y: max(y + 16, panelBottom + 36), bottom: bottom)
    }

    // MARK: 分组卡片
    static func drawCards(ctx: UIGraphicsImageRendererContext, state: CubeSharedState, size: CGSize,
                          margin: CGFloat, top: CGFloat, bottom: CGFloat, glass: Bool) {
        let showDone = state.showCompleted ?? true
        let limit = state.perGroupLimit ?? 0
        var y = top
        // 倒数日卡
        let cds = (state.cardCountdown ?? true) ? countdownItems(state) : []
        if !cds.isEmpty {
            let h = 84 + CGFloat(cds.count) * 76 + 30
            drawPanel(ctx: ctx, rect: CGRect(x: margin - 40, y: y - 30, width: size.width - (margin - 40) * 2, height: h), glass: glass)
            drawText("倒数日", x: margin, y: y, width: 600,
                     font: UIFont.systemFont(ofSize: 48, weight: .bold), color: UIColor(red: 1, green: 0.85, blue: 0.63, alpha: 1))
            y += 84
            for item in cds {
                drawText(item.name, x: margin, y: y, width: 640,
                         font: UIFont.systemFont(ofSize: 48, weight: .medium), color: .white)
                drawText(countdownLabel(item.days), x: size.width - margin - 400, y: y, width: 400,
                         font: UIFont.systemFont(ofSize: 48, weight: .bold), color: .white, align: .right)
                y += 76
            }
            y += 56
        }
        if state.cardToday ?? true {
            let visible = state.tasks.filter { isVisibleToday($0) && (showDone || !$0.completed) }
            var cats: [String] = []
            for t in visible where !cats.contains(t.category) { cats.append(t.category) }
            if cats.isEmpty {
                drawPanel(ctx: ctx, rect: CGRect(x: margin - 40, y: y - 30, width: size.width - (margin - 40) * 2, height: 180), glass: glass)
                drawText("今天没有待办，休息一下", x: margin, y: y + 28, width: size.width - margin * 2,
                         font: UIFont.systemFont(ofSize: 52, weight: .medium), color: UIColor(white: 1, alpha: 0.85), align: .center)
                y += 200
            }
            for cat in cats {
                if y > bottom - 220 { break }
                let items = sortedTasks(visible.filter { $0.category == cat })
                let shown = limit > 0 ? Array(items.prefix(limit)) : items
                let h = 92 + CGFloat(shown.count) * 96 + (shown.count < items.count ? 60 : 0) + 36
                drawPanel(ctx: ctx, rect: CGRect(x: margin - 40, y: y - 30, width: size.width - (margin - 40) * 2,
                                                 height: min(h, bottom - y + 30)), glass: glass)
                let color = catColor(state, cat)
                ctx.cgContext.setFillColor(color.cgColor)
                ctx.cgContext.fillEllipse(in: CGRect(x: margin, y: y + 18, width: 24, height: 24))
                drawText(cat, x: margin + 48, y: y, width: 700,
                         font: UIFont.systemFont(ofSize: 54, weight: .bold), color: .white)
                let done = items.filter { $0.completed }.count
                drawText("\(done)/\(items.count)", x: size.width - margin - 300, y: y + 8, width: 300,
                         font: UIFont.systemFont(ofSize: 44), color: UIColor(white: 1, alpha: 0.65), align: .right)
                y += 92
                for task in shown {
                    if y > bottom - 90 { break }
                    drawTaskRow(ctx: ctx, state: state, task: task, x: margin, y: y, width: size.width - margin * 2)
                    y += 96
                }
                if shown.count < items.count {
                    drawText("另有 \(items.count - shown.count) 项", x: margin + 90, y: y, width: 600,
                             font: UIFont.systemFont(ofSize: 40), color: UIColor(white: 1, alpha: 0.5))
                    y += 60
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
        if !weekTasks.isEmpty && y <= bottom - 220 {
            let shown = Array(weekTasks.prefix(5))
            let h = 92 + CGFloat(shown.count) * 84 + 36
            drawPanel(ctx: ctx, rect: CGRect(x: margin - 40, y: y - 30, width: size.width - (margin - 40) * 2,
                                             height: min(h, bottom - y + 30)), glass: glass)
            drawText("本周安排", x: margin, y: y, width: 700,
                     font: UIFont.systemFont(ofSize: 54, weight: .bold), color: UIColor(red: 0.49, green: 0.91, blue: 0.76, alpha: 1))
            y += 92
            let wd = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
            for task in shown {
                if y > bottom - 80 { break }
                var label = ""
                if let d = dueDate(task) {
                    let f = DateFormatter(); f.dateFormat = "M月d日"
                    label = wd[cal.component(.weekday, from: d) - 1] + " " + f.string(from: d)
                }
                drawText(label, x: margin, y: y + 4, width: 300,
                         font: UIFont.systemFont(ofSize: 40), color: UIColor(white: 1, alpha: 0.6))
                drawText(task.title, x: margin + 320, y: y, width: size.width - margin * 2 - 320,
                         font: UIFont.systemFont(ofSize: 48, weight: .medium), color: UIColor(white: 1, alpha: 0.92))
                y += 84
            }
            y += 62
        }
        if state.cardStats ?? true {
            let allVisible = state.tasks.filter { isVisibleToday($0) }
            let done = allVisible.filter { $0.completed }.count
            let rate = allVisible.isEmpty ? 100 : Int(Double(done) / Double(allVisible.count) * 100)
            if y <= bottom - 50 {
                drawText("今日已完成 \(done)/\(allVisible.count) · \(rate)%", x: margin, y: y, width: size.width - margin * 2,
                         font: UIFont.systemFont(ofSize: 44), color: UIColor(white: 1, alpha: 0.7), align: .center)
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

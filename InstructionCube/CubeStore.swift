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
}

struct CubeSharedState: Codable {
    var tasks: [CubeTaskItem]
    var updatedAt: Double
    var catColors: [String: String]? = nil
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
            var due: Date? = nil
            let cal = Calendar.current
            var dayOffset = 0
            if line.contains("明天") { dayOffset = 1 }
            if line.contains("后天") { dayOffset = 2 }
            var hour = 9, minute = 0
            if let m = line.range(of: #"(\d{1,2})[:：](\d{2})"#, options: .regularExpression) {
                let parts = line[m].split(whereSeparator: { $0 == ":" || $0 == "：" })
                if parts.count == 2 {
                    hour = Int(parts[0]) ?? 9
                    minute = Int(parts[1]) ?? 0
                }
            }
            if line.contains("下午") && hour < 12 { hour += 12 }
            if line.contains("晚上") && hour < 12 { hour += 12 }
            let base = cal.date(byAdding: .day, value: dayOffset, to: Date()) ?? Date()
            due = cal.date(bySettingHour: hour, minute: minute, second: 0, of: base)
            // strip time words from title
            var title = line
            for w in ["明天早上", "明天上午", "明天下午", "明天晚上", "明天", "后天", "今天", "早上", "上午", "下午", "晚上"] {
                title = title.replacingOccurrences(of: w, with: "")
            }
            title = title.replacingOccurrences(of: #"(\d{1,2})[:：](\d{2})"#, with: "", options: .regularExpression)
            title = title.trimmingCharacters(in: .whitespaces)
            if title.isEmpty { title = line }
            let iso = ISO8601DateFormatter()
            state.tasks.append(CubeTaskItem(
                id: "t-\(Int(Date().timeIntervalSince1970 * 1000))-\(added)",
                title: title, category: category,
                due: due.map { iso.string(from: $0) },
                completed: false, completedAt: nil,
                createdAt: Date().timeIntervalSince1970 * 1000))
            added += 1
        }
        if added > 0 { save(state) }
        return added
    }

    static func toggle(title: String) -> Bool {
        var state = load()
        let key = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let idx = state.tasks.firstIndex(where: { !$0.completed && ($0.title == key || key.contains($0.title) || $0.title.contains(key)) }) else { return false }
        state.tasks[idx].completed = true
        state.tasks[idx].completedAt = ISO8601DateFormatter().string(from: Date())
        save(state)
        return true
    }

    static func pendingTitles() -> [String] {
        load().tasks.filter { !$0.completed }.map { $0.title }
    }

    // Render lock-screen wallpaper with todo list below clock area
    static func wallpaperImage() -> UIImage {
        let size = CGSize(width: 1290, height: 2796)
        let state = load()
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            // background: user photo if set, else gradient
            if let bg = backgroundImage() {
                let scale = max(size.width / bg.size.width, size.height / bg.size.height)
                let w = bg.size.width * scale, h = bg.size.height * scale
                bg.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
                // dark overlay for readability, stronger at bottom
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

            let margin: CGFloat = 90 + CGFloat(UserDefaults(suiteName: suite)?.double(forKey: "cube.offsetX") ?? 0)
            // glass panel anchored to bottom, above lock-screen buttons
            var catsPresent: [String] = []
            for t in state.tasks where !catsPresent.contains(t.category) { catsPresent.append(t.category) }
            var panelH: CGFloat = 90 + 80
            for cat in catsPresent { panelH += 84 + CGFloat(state.tasks.filter { $0.category == cat }.count) * 96 + 36 }
            var y: CGFloat = max(1080, size.height - 400 - panelH) + CGFloat(UserDefaults(suiteName: suite)?.double(forKey: "cube.offsetY") ?? 0)
            let panelRect = CGRect(x: margin - 40, y: y - 36, width: size.width - (margin - 40) * 2, height: panelH + 36)
            let panelPath = UIBezierPath(roundedRect: panelRect, cornerRadius: 56)
            ctx.cgContext.saveGState()
            ctx.cgContext.setShadow(offset: CGSize(width: 0, height: 18), blur: 48, color: UIColor(white: 0, alpha: 0.35).cgColor)
            UIColor(white: 1, alpha: 0.16).setFill()
            panelPath.fill()
            ctx.cgContext.restoreGState()
            UIColor(white: 1, alpha: 0.38).setStroke()
            panelPath.lineWidth = 2.5
            panelPath.stroke()
            let df = DateFormatter()
            df.locale = Locale(identifier: "zh_CN")
            df.dateFormat = "M月d日 EEEE"
            let pending = state.tasks.filter { !$0.completed }
            let header = "\(df.string(from: Date()))"
            let right = "还有 \(pending.count) 项"
            let headerAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 44, weight: .medium),
                .foregroundColor: UIColor(white: 1, alpha: 0.75)]
            header.draw(at: CGPoint(x: margin, y: y), withAttributes: headerAttrs)
            let rightSize = right.size(withAttributes: headerAttrs)
            right.draw(at: CGPoint(x: size.width - margin - rightSize.width, y: y), withAttributes: headerAttrs)
            y += 90

            let categories = catsPresent
            let catColors: [String: UIColor] = [
                "工作": UIColor(red: 1, green: 0.42, blue: 0.42, alpha: 1),
                "学习": UIColor(red: 0.35, green: 0.65, blue: 1, alpha: 1),
                "生活": UIColor(red: 1, green: 0.75, blue: 0.35, alpha: 1),
                "运动": UIColor(red: 0.35, green: 0.9, blue: 0.55, alpha: 1),
                "其他": UIColor(white: 0.8, alpha: 1)]
            let timeFmt = DateFormatter()
            timeFmt.dateFormat = "HH:mm"
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let iso2 = ISO8601DateFormatter()

            for cat in categories {
                let items = state.tasks.filter { $0.category == cat }
                if items.isEmpty { continue }
                if y > size.height - 420 { break }
                let done = items.filter { $0.completed }.count
                let color: UIColor = {
                    if let hex = state.catColors?[cat], let c = UIColor(hex: hex) { return c }
                    if let c = catColors[cat] { return c }
                    let extra: [UIColor] = [.systemOrange, .systemTeal, .systemPurple, .systemYellow, .systemIndigo, .systemGreen]
                    var h = 0; for u in cat.unicodeScalars { h = (h * 31 + Int(u.value)) & 0x7fffffff }
                    return extra[h % extra.count]
                }()
                // category dot + name + progress
                ctx.cgContext.setFillColor(color.cgColor)
                ctx.cgContext.fillEllipse(in: CGRect(x: margin, y: y + 16, width: 22, height: 22))
                let catAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 46, weight: .semibold),
                    .foregroundColor: UIColor(white: 1, alpha: 0.9)]
                cat.draw(at: CGPoint(x: margin + 44, y: y), withAttributes: catAttrs)
                let prog = "\(done)/\(items.count)"
                let progAttrs: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: 42),
                    .foregroundColor: UIColor(white: 1, alpha: 0.6)]
                let progSize = prog.size(withAttributes: progAttrs)
                prog.draw(at: CGPoint(x: size.width - margin - progSize.width, y: y + 4), withAttributes: progAttrs)
                y += 84
                for task in items {
                    if y > size.height - 420 { break }
                    let alpha: CGFloat = task.completed ? 0.4 : 0.95
                    // circle / check
                    let circleRect = CGRect(x: margin, y: y + 8, width: 52, height: 52)
                    if task.completed {
                        ctx.cgContext.setFillColor(color.withAlphaComponent(0.85).cgColor)
                        ctx.cgContext.fillEllipse(in: circleRect)
                        let check = "✓"
                        let checkAttrs: [NSAttributedString.Key: Any] = [
                            .font: UIFont.systemFont(ofSize: 40, weight: .bold),
                            .foregroundColor: UIColor.white]
                        let cs = check.size(withAttributes: checkAttrs)
                        check.draw(at: CGPoint(x: circleRect.midX - cs.width / 2, y: circleRect.midY - cs.height / 2), withAttributes: checkAttrs)
                    } else {
                        ctx.cgContext.setStrokeColor(color.cgColor)
                        ctx.cgContext.setLineWidth(5)
                        ctx.cgContext.strokeEllipse(in: circleRect.insetBy(dx: 3, dy: 3))
                    }
                    let titleAttrs: [NSAttributedString.Key: Any] = [
                        .font: UIFont.systemFont(ofSize: 54, weight: .medium),
                        .foregroundColor: UIColor(white: 1, alpha: alpha)]
                    let maxW = size.width - margin * 2 - 90 - 260
                    let title = task.title as NSString
                    title.draw(in: CGRect(x: margin + 90, y: y, width: maxW, height: 70),
                               withAttributes: titleAttrs)
                    if let dueStr = task.due, let due = iso.date(from: dueStr) ?? iso2.date(from: dueStr) {
                        var label = timeFmt.string(from: due)
                        if Calendar.current.isDateInTomorrow(due) { label = "明天 " + label }
                        else if !Calendar.current.isDateInToday(due) {
                            let d2 = DateFormatter(); d2.dateFormat = "M月d日"
                            label = d2.string(from: due) + " " + label
                        }
                        let dueAttrs: [NSAttributedString.Key: Any] = [
                            .font: UIFont.systemFont(ofSize: 42),
                            .foregroundColor: UIColor(white: 1, alpha: 0.55)]
                        let ds = label.size(withAttributes: dueAttrs)
                        label.draw(at: CGPoint(x: size.width - margin - ds.width, y: y + 8), withAttributes: dueAttrs)
                    }
                    y += 96
                }
                y += 36
            }
            let footer = "已完成 \(state.tasks.filter { $0.completed }.count) / \(state.tasks.count)"
            let footerAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 40),
                .foregroundColor: UIColor(white: 1, alpha: 0.55)]
            let fs = footer.size(withAttributes: footerAttrs)
            footer.draw(at: CGPoint(x: (size.width - fs.width) / 2, y: y + 6), withAttributes: footerAttrs)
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

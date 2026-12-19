import WidgetKit
import SwiftUI

struct CubeTask: Decodable {
    let title: String
    let category: String?
    let due: String?
    let completed: Bool
}

struct CubeEntry: TimelineEntry {
    let date: Date
    let pending: [CubeTask]
    let doneCount: Int
    let totalCount: Int
}

struct CubeProvider: TimelineProvider {
    func placeholder(in context: Context) -> CubeEntry {
        CubeEntry(date: Date(), pending: [CubeTask(title: "去拿快递", category: "工作", due: nil, completed: false)], doneCount: 0, totalCount: 1)
    }
    func getSnapshot(in context: Context, completion: @escaping (CubeEntry) -> Void) {
        completion(loadEntry())
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<CubeEntry>) -> Void) {
        let entry = loadEntry()
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: Date()) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
    private func loadEntry() -> CubeEntry {
        var tasks: [CubeTask] = []
        if let defaults = UserDefaults(suiteName: "group.com.zhilingmofang.ios"),
           let raw = defaults.string(forKey: "cube.tasks"),
           let data = raw.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([CubeTask].self, from: data) {
            tasks = decoded
        }
        // 未来安排不上小组件，到了当天自然出现
        let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let iso2 = ISO8601DateFormatter()
        let today = Calendar.current.startOfDay(for: Date())
        let visible = tasks.filter { t in
            guard let dueStr = t.due, let due = iso.date(from: dueStr) ?? iso2.date(from: dueStr) else { return true }
            return Calendar.current.startOfDay(for: due) <= today
        }
        let pending = visible.filter { !$0.completed }
        return CubeEntry(date: Date(), pending: pending, doneCount: visible.count - pending.count, totalCount: visible.count)
    }
}

struct CubeWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: CubeEntry

    var body: some View {
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("羊羊指令 · 还有 \(entry.pending.count) 项")
                    .font(.caption2).fontWeight(.semibold)
                ForEach(Array(entry.pending.prefix(2).enumerated()), id: \.offset) { _, task in
                    Text("○ \(task.title)").font(.caption).lineLimit(1)
                }
                if entry.pending.isEmpty {
                    Text("全部完成").font(.caption)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Text("\(entry.pending.count)").font(.title3).fontWeight(.bold)
                    Text("待办").font(.caption2)
                }
            }
        case .accessoryInline:
            Text("羊羊指令 还有 \(entry.pending.count) 项")
        default:
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("羊羊指令").font(.headline)
                    Spacer()
                    Text("还有 \(entry.pending.count) 项").font(.caption).foregroundColor(.secondary)
                }
                ForEach(Array(entry.pending.prefix(family == .systemSmall ? 4 : 6).enumerated()), id: \.offset) { _, task in
                    HStack(spacing: 6) {
                        Image(systemName: "circle").font(.caption)
                        Text(task.title).font(.subheadline).lineLimit(1)
                    }
                }
                if entry.pending.isEmpty {
                    Text("全部完成 🎉").font(.subheadline)
                }
                Spacer(minLength: 0)
                Text("已完成 \(entry.doneCount) / \(entry.totalCount)")
                    .font(.caption2).foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(12)
        }
    }
}

@main
struct CubeWidget: Widget {
    let kind: String = "CubeWidget"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: CubeProvider()) { entry in
            if #available(iOS 17.0, *) {
                CubeWidgetView(entry: entry)
                    .containerBackground(.fill.tertiary, for: .widget)
            } else {
                CubeWidgetView(entry: entry)
            }
        }
        .configurationDisplayName("羊羊指令")
        .description("在锁屏和桌面看待办")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryInline, .systemSmall, .systemMedium])
    }
}

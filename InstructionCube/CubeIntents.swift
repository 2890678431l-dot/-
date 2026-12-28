import AppIntents
import Foundation
import UIKit
import UniformTypeIdentifiers

struct GroupOptions: DynamicOptionsProvider {
    func results() async throws -> [String] {
        var groups = ["工作", "生活", "学习", "其他"]
        for t in CubeStore.load().tasks where !groups.contains(t.category) { groups.append(t.category) }
        groups.append("自定义分组")
        return groups
    }
}

struct CubeAddIntent: AppIntent {
    static var title: LocalizedStringResource = "羊羊待办·添加"
    static var description = IntentDescription("添加待办并返回锁屏壁纸图，后接「设定墙纸」动作")
    @Parameter(title: "要添加什么", description: "可以写「明天下午3点 写周报 #工作」，每行一项")
    var text: String
    @Parameter(title: "放进哪个分组", description: "选工作/生活/学习/其他，或选自定义分组再输入", optionsProvider: GroupOptions())
    var group: String
    @Parameter(title: "自定义分组名", description: "选了自定义分组时填这里", default: "")
    var customGroup: String
    static var parameterSummary: some ParameterSummary {
        Summary("添加待办 \(\.$text) 到 \(\.$group)")
    }
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> & ProvidesDialog {
        var g = group.trimmingCharacters(in: .whitespacesAndNewlines)
        if g == "自定义分组" {
            let c = customGroup.trimmingCharacters(in: .whitespacesAndNewlines)
            if c.isEmpty { throw $customGroup.needsValueError("输入自定义分组名") }
            g = c
        }
        let n = CubeStore.parseAndAdd(text, group: g)
        let url = CubeStore.wallpaperFile() ?? FileManager.default.temporaryDirectory.appendingPathComponent("cube-wallpaper.png")
        return .result(value: IntentFile(fileURL: url), dialog: "已添加 \(n) 项")
    }
}

struct PendingOptions: DynamicOptionsProvider {
    func results() async throws -> [String] { CubeStore.pendingTitles() }
}

enum CheckMode: String, AppEnum {
    case check = "勾选完成"
    case delete = "删除完成项"
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "处理方式"
    static var caseDisplayRepresentations: [CheckMode: DisplayRepresentation] = [
        .check: "勾选完成",
        .delete: "删除完成项"
    ]
}

struct CubeCheckIntent: AppIntent {
    static var title: LocalizedStringResource = "羊羊待办·勾选"
    static var description = IntentDescription("勾选完成一项并返回锁屏壁纸图，后接「设定墙纸」动作")
    @Parameter(title: "完成哪一项", optionsProvider: PendingOptions())
    var taskTitle: String
    @Parameter(title: "处理方式", default: .check)
    var mode: CheckMode
    static var parameterSummary: some ParameterSummary {
        Summary("勾选 \(\.$taskTitle)，\(\.$mode)")
    }
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> & ProvidesDialog {
        let ok = CubeStore.toggle(title: taskTitle, delete: mode == .delete)
        let url = CubeStore.wallpaperFile() ?? FileManager.default.temporaryDirectory.appendingPathComponent("cube-wallpaper.png")
        return .result(value: IntentFile(fileURL: url), dialog: ok ? (mode == .delete ? "已删除：\(taskTitle)" : "已完成：\(taskTitle)") : "没找到这一项")
    }
}

struct CubePendingIntent: AppIntent {
    static var title: LocalizedStringResource = "羊羊待办·待办列表"
    static var description = IntentDescription("返回未完成待办标题列表，配合「从列表中选取」用")
    func perform() async throws -> some IntentResult & ReturnsValue<[String]> {
        .result(value: CubeStore.pendingTitles())
    }
}

struct CubeRefreshIntent: AppIntent {
    static var title: LocalizedStringResource = "羊羊待办·刷新"
    static var description = IntentDescription("返回最新锁屏壁纸图，后接「设定墙纸」动作")
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let url = CubeStore.wallpaperFile() ?? FileManager.default.temporaryDirectory.appendingPathComponent("cube-wallpaper.png")
        return .result(value: IntentFile(fileURL: url))
    }
}

struct CubeBackgroundIntent: AppIntent {
    static var title: LocalizedStringResource = "羊羊待办·设背景"
    static var description = IntentDescription("把传入的照片设为待办壁纸背景，并返回新壁纸图，后接「设定墙纸」")
    @Parameter(title: "背景照片")
    var photo: IntentFile
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> & ProvidesDialog {
        var ok = false
        let data = photo.data
        if let img = UIImage(data: data) { ok = CubeStore.setBackground(img) }
        let url = CubeStore.wallpaperFile() ?? FileManager.default.temporaryDirectory.appendingPathComponent("cube-wallpaper.png")
        return .result(value: IntentFile(fileURL: url), dialog: ok ? "背景已换" : "这张图读不了")
    }
}

struct CubePositionIntent: AppIntent {
    static var title: LocalizedStringResource = "羊羊待办·位置"
    static var description = IntentDescription("调节清单位置，上下负数往上正数往下，左右负数往左正数往右，单位像素，返回新壁纸图")
    @Parameter(title: "上下") var offsetY: Double
    @Parameter(title: "左右") var offsetX: Double
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> & ProvidesDialog {
        let d = UserDefaults(suiteName: CubeStore.suite)
        d?.set(offsetY, forKey: "cube.offsetY")
        d?.set(offsetX, forKey: "cube.offsetX")
        let url = CubeStore.wallpaperFile() ?? FileManager.default.temporaryDirectory.appendingPathComponent("cube-wallpaper.png")
        return .result(value: IntentFile(fileURL: url), dialog: "位置已调")
    }
}

struct CubeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CubeAddIntent(), phrases: ["用\(.applicationName)添加待办"], shortTitle: "羊羊待办·添加", systemImageName: "pencil")
        AppShortcut(intent: CubeRefreshIntent(), phrases: ["用\(.applicationName)刷新待办"], shortTitle: "羊羊待办·刷新", systemImageName: "arrow.clockwise")
    }
}

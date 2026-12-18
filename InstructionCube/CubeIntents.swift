import AppIntents
import Foundation
import UIKit
import UniformTypeIdentifiers

struct CubeAddIntent: AppIntent {
    static var title: LocalizedStringResource = "魔方待办·添加"
    static var description = IntentDescription("添加待办并返回锁屏壁纸图，后接「设定墙纸」动作")
    @Parameter(title: "要添加什么", description: "可以写「明天下午3点 写周报 #工作」，每行一项")
    var text: String
    static var parameterSummary: some ParameterSummary {
        Summary("添加待办 \(\.$text)")
    }
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> & ProvidesDialog {
        let n = CubeStore.parseAndAdd(text)
        let url = CubeStore.wallpaperFile() ?? FileManager.default.temporaryDirectory.appendingPathComponent("cube-wallpaper.png")
        return .result(value: IntentFile(fileURL: url), dialog: "已添加 \(n) 项")
    }
}

struct CubeCheckIntent: AppIntent {
    static var title: LocalizedStringResource = "魔方待办·勾选"
    static var description = IntentDescription("勾选完成一项并返回锁屏壁纸图，后接「设定墙纸」动作")
    @Parameter(title: "完成哪一项")
    var taskTitle: String
    static var parameterSummary: some ParameterSummary {
        Summary("勾选 \(\.$taskTitle)")
    }
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> & ProvidesDialog {
        let ok = CubeStore.toggle(title: taskTitle)
        let url = CubeStore.wallpaperFile() ?? FileManager.default.temporaryDirectory.appendingPathComponent("cube-wallpaper.png")
        return .result(value: IntentFile(fileURL: url), dialog: ok ? "已完成：\(taskTitle)" : "没找到这一项")
    }
}

struct CubePendingIntent: AppIntent {
    static var title: LocalizedStringResource = "魔方待办·待办列表"
    static var description = IntentDescription("返回未完成待办标题列表，配合「从列表中选取」用")
    func perform() async throws -> some IntentResult & ReturnsValue<[String]> {
        .result(value: CubeStore.pendingTitles())
    }
}

struct CubeRefreshIntent: AppIntent {
    static var title: LocalizedStringResource = "魔方待办·刷新"
    static var description = IntentDescription("返回最新锁屏壁纸图，后接「设定墙纸」动作")
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let url = CubeStore.wallpaperFile() ?? FileManager.default.temporaryDirectory.appendingPathComponent("cube-wallpaper.png")
        return .result(value: IntentFile(fileURL: url))
    }
}

struct CubeBackgroundIntent: AppIntent {
    static var title: LocalizedStringResource = "魔方待办·设背景"
    static var description = IntentDescription("把传入的照片设为待办壁纸背景，并返回新壁纸图，后接「设定墙纸」")
    @Parameter(title: "背景照片", supportedContentTypes: [.jpeg, .png, .heic, .image])
    var photo: IntentFile
    static var parameterSummary: some ParameterSummary {
        Summary("设背景为 \(\.$photo)")
    }
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> & ProvidesDialog {
        var ok = false
        if let img = UIImage(data: photo.data) { ok = CubeStore.setBackground(img) }
        let url = CubeStore.wallpaperFile() ?? FileManager.default.temporaryDirectory.appendingPathComponent("cube-wallpaper.png")
        return .result(value: IntentFile(fileURL: url), dialog: ok ? "背景已换" : "这张图读不了")
    }
}

struct CubeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CubeAddIntent(), phrases: ["用\(.applicationName)添加待办"], shortTitle: "魔方待办·添加", systemImageName: "pencil")
        AppShortcut(intent: CubeRefreshIntent(), phrases: ["用\(.applicationName)刷新待办"], shortTitle: "魔方待办·刷新", systemImageName: "arrow.clockwise")
    }
}

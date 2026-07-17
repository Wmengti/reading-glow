import AppKit
import SwiftUI

@main
struct ReadingGlowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra("Reading Glow", systemImage: "character.book.closed") {
            MenuContent(controller: appDelegate.controller)
        }
    }
}

private struct MenuContent: View {
    @ObservedObject var controller: TranslationController

    var body: some View {
        Text("划选英文，松开鼠标后自动翻译")
        Text("⌥⌘T 仍可作为备用")
            .foregroundStyle(.secondary)

        Divider()

        Button("显示上一次结果") {
            controller.showLastResult()
        }
        .disabled(controller.sourceText.isEmpty)

        Button("打开辅助功能授权") {
            controller.openAccessibilityPermission()
        }

        Button("退出 Reading Glow") {
            NSApp.terminate(nil)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let controller = TranslationController()
    private let hotKey = GlobalHotKey()
    private let selectionWatcher = SelectionWatcher()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        hotKey.register { [weak self] in
            self?.controller.translateCurrentSelection()
        }
        selectionWatcher.onSelectedText = { [weak self] text in
            self?.controller.translateSelectedText(text)
        }
        selectionWatcher.onMouseDown = { [weak self] point in
            self?.controller.handleMouseDown(at: point)
        }
        selectionWatcher.start()

        DispatchQueue.main.async { [weak self] in
            self?.controller.requestAccessibilityPermissionOnFirstLaunch()
        }
    }
}

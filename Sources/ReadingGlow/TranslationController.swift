import AppKit
import ApplicationServices
import Combine
import SwiftUI

@MainActor
final class TranslationController: ObservableObject {
    enum State: Equatable {
        case idle
        case needsAccessibilityPermission
        case needsOfflineEngineDownload
        case installingOfflineEngine
        case translating
        case translated
        case failed(String)
    }

    @Published private(set) var sourceText = ""
    @Published private(set) var translatedText = ""
    @Published private(set) var state: State = .idle

    private var resultPanel: ResultPanel?
    private let offlineTranslation = OfflineTranslationService()
    private let hasShownAccessibilityRequestKey = "hasShownAccessibilityRequest"

    /// The selection watcher needs Accessibility. This is deliberately asked at
    /// most once, so declining it never causes a launch-time alert loop.
    func requestAccessibilityPermissionOnFirstLaunch() {
        guard !accessibilityIsTrusted() else { return }
        guard !UserDefaults.standard.bool(forKey: hasShownAccessibilityRequestKey) else { return }

        UserDefaults.standard.set(true, forKey: hasShownAccessibilityRequestKey)
        showSystemAccessibilityPrompt()
    }

    /// Kept in the menu bar for the rare case where the person wants to revisit
    /// the macOS permission after declining or removing it.
    func openAccessibilityPermission() {
        guard !accessibilityIsTrusted() else { return }
        showSystemAccessibilityPrompt()
    }

    func translateCurrentSelection() {
        guard accessibilityIsTrusted() else {
            state = .needsAccessibilityPermission
            sourceText = "需要允许 Reading Glow 读取你已选中的文字"
            translatedText = "系统设置打开后，请在“辅助功能”中开启 Reading Glow，再回到文章重新划选。"
            presentPanel()
            return
        }

        SelectionReader.readSelection { [weak self] text in
            guard let self else { return }
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                self.state = .failed("没有读到选中的文字")
                self.sourceText = "先在文章里划选一个英文单词、句子或段落。"
                self.translatedText = "请重新划选；如果仍未读到，可按 ⌥⌘T 备用读取。"
                self.presentPanel()
                return
            }

            self.sourceText = String(text.prefix(5_000))
            self.translateCurrentText()
        }
    }

    /// Called shortly after the person finishes dragging over English text.
    /// Translation begins immediately, avoiding a fragile cross-app icon click.
    func translateSelectedText(_ text: String) {
        guard looksLikeEnglish(text) else { return }

        sourceText = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(5_000))
        translateCurrentText()
    }

    func installOfflineEngine() {
        guard !sourceText.isEmpty else { return }

        state = .installingOfflineEngine
        translatedText = "首次正在下载离线运行组件和英译简中包（约 67 MB）。完成后会自动翻译这段文字；之后不再联网。"
        presentPanel()

        let text = sourceText
        Task { [weak self] in
            guard let self else { return }
            do {
                try await offlineTranslation.install()
                guard self.sourceText == text else { return }
                self.translate(text)
            } catch {
                guard self.sourceText == text else { return }
                self.showOfflineError(error)
            }
        }
    }

    func showLastResult() {
        guard !sourceText.isEmpty else { return }
        presentPanel()
    }

    func dismissPanel() {
        resultPanel?.orderOut(nil)
    }

    private func translateCurrentText() {
        let text = sourceText
        state = .translating
        translatedText = "正在检查本机离线翻译包…"
        presentPanel()

        Task { [weak self] in
            guard let self else { return }
            let availability = await offlineTranslation.availability()
            guard self.sourceText == text else { return }

            switch availability {
            case .ready:
                self.translate(text)
            case .needsInstallation:
                self.state = .needsOfflineEngineDownload
                self.translatedText = "离线英译简中包尚未安装。首次下载约 67 MB；下载完成后，选中的文字只会在这台 Mac 上翻译，不会发送给任何在线翻译服务。"
                self.presentPanel()
            case .pythonUnavailable:
                self.state = .failed("未找到可用的 Python 3")
                self.translatedText = "离线翻译需要本机有 Python 3。请安装 Command Line Tools 或 Python 3 后重新打开 Reading Glow；具体命令写在 README。"
                self.presentPanel()
            case .unavailable(let reason):
                self.state = .failed(reason)
                self.translatedText = "离线翻译包无法启动。请从菜单退出并重新打开 Reading Glow；如果仍然出现，请按 README 的“离线翻译”说明处理。"
                self.presentPanel()
            }
        }
    }

    private func translate(_ text: String) {
        state = .translating
        translatedText = "正在用本机离线包翻译…"
        presentPanel()

        Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await offlineTranslation.translate(text)
                guard self.sourceText == text else { return }
                self.translatedText = result
                self.state = .translated
            } catch {
                guard self.sourceText == text else { return }
                self.showOfflineError(error)
            }
        }
    }

    private func showOfflineError(_ error: Error) {
        state = .failed(error.localizedDescription)
        translatedText = "离线翻译暂时没有完成。\n\n\(error.localizedDescription)\n\n请确认网络没有拦截首次下载；已经下载成功后，之后翻译不需要网络。"
        presentPanel()
    }

    private func presentPanel() {
        if resultPanel == nil {
            resultPanel = ResultPanel(controller: self)
        }
        guard let resultPanel else { return }

        resultPanel.setContentSize(NSSize(width: 440, height: 306))
        position(resultPanel)
        resultPanel.orderFrontRegardless()
    }

    private func looksLikeEnglish(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (2...5_000).contains(trimmed.count) else { return false }

        let englishLetters = trimmed.unicodeScalars.filter { scalar in
            (65...90).contains(scalar.value) || (97...122).contains(scalar.value)
        }.count
        return englishLetters >= 2
    }

    func handleMouseDown(at point: NSPoint) {
        if let resultPanel, resultPanel.isVisible, !resultPanel.frame.contains(point) {
            resultPanel.orderOut(nil)
        }
    }

    private func position(_ panel: NSPanel) {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.visibleFrame.contains(pointer) }) ?? NSScreen.main
        guard let screen else { return }

        let visible = screen.visibleFrame
        let x = min(max(pointer.x + 16, visible.minX + 12), visible.maxX - panel.frame.width - 12)
        let y = max(visible.minY + 12, min(pointer.y - panel.frame.height - 18, visible.maxY - panel.frame.height - 12))
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func accessibilityIsTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    private func showSystemAccessibilityPrompt() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [promptKey: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
}

enum SelectionReader {
    /// Reads the selection created by a mouse drag. Accessibility is preferred
    /// so the normal path never depends on a user pressing a copy shortcut.
    /// Some embedded browser surfaces do not expose AXSelectedText, so the
    /// compatibility path briefly reads the selection through the pasteboard
    /// and restores the user's original clipboard immediately.
    static func readSelectionAfterDrag(completion: @escaping (String?) -> Void) {
        readAccessibilitySelection { text in
            if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                completion(text)
                return
            }

            readSelectionThroughClipboard(completion: completion)
        }
    }

    /// Used by the optional ⌥⌘T fallback path.
    static func readSelection(completion: @escaping (String?) -> Void) {
        readAccessibilitySelection { text in
            if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                completion(text)
                return
            }

            readSelectionThroughClipboard(completion: completion)
        }
    }

    private static func readAccessibilitySelection(completion: @escaping (String?) -> Void) {
        DispatchQueue.main.async {
            let systemWide = AXUIElementCreateSystemWide()
            var focusedElement: CFTypeRef?
            let focusedResult = AXUIElementCopyAttributeValue(
                systemWide,
                kAXFocusedUIElementAttribute as CFString,
                &focusedElement
            )

            guard focusedResult == .success,
                  let focusedElement,
                  CFGetTypeID(focusedElement) == AXUIElementGetTypeID()
            else {
                completion(nil)
                return
            }

            let element = unsafeBitCast(focusedElement, to: AXUIElement.self)
            var selectedValue: CFTypeRef?
            let selectedResult = AXUIElementCopyAttributeValue(
                element,
                kAXSelectedTextAttribute as CFString,
                &selectedValue
            )

            guard selectedResult == .success,
                  let selectedValue,
                  let selectedText = selectedValue as? String
            else {
                completion(nil)
                return
            }

            completion(selectedText)
        }
    }

    private static func readSelectionThroughClipboard(completion: @escaping (String?) -> Void) {
        let pasteboard = NSPasteboard.general
        let snapshot = ClipboardSnapshot(pasteboard: pasteboard)
        let previousChangeCount = pasteboard.changeCount

        sendCopyShortcut()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) {
            let selectedText: String?
            if pasteboard.changeCount != previousChangeCount {
                selectedText = pasteboard.string(forType: .string)
            } else {
                selectedText = nil
            }

            // Automatic selection lookup must not leave the user's clipboard changed.
            snapshot.restore(to: pasteboard)
            completion(selectedText)
        }
    }

    private static func sendCopyShortcut() {
        let source = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: 0x08, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
    }
}

private struct ClipboardSnapshot {
    private struct Item {
        let entries: [(NSPasteboard.PasteboardType, Data)]
    }

    private let items: [Item]

    init(pasteboard: NSPasteboard) {
        items = (pasteboard.pasteboardItems ?? []).map { item in
            Item(entries: item.types.compactMap { type in
                item.data(forType: type).map { data in (type, data) }
            })
        }
    }

    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        let restoredItems = items.map { snapshotItem -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in snapshotItem.entries {
                item.setData(data, forType: type)
            }
            return item
        }
        if !restoredItems.isEmpty {
            pasteboard.writeObjects(restoredItems)
        }
    }
}

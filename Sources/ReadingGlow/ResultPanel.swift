import AppKit
import SwiftUI

final class ResultPanel: NSPanel {
    init(controller: TranslationController) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 306),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let hostingView = TransparentHostingView(rootView: ResultCard(controller: controller))
        hostingView.wantsLayer = true
        hostingView.layer?.isOpaque = false
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.layer?.cornerRadius = 24
        hostingView.layer?.masksToBounds = true
        contentView = hostingView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// NSHostingView otherwise paints an opaque rectangular backing layer on some
/// macOS versions, which would leak outside the SwiftUI rounded glass shape.
private final class TransparentHostingView<Content: View>: NSHostingView<Content> {
    override var isOpaque: Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.cornerRadius = 24
        layer?.masksToBounds = true
    }
}

private struct ResultCard: View {
    @ObservedObject var controller: TranslationController

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 10) {
                Image(systemName: stateIcon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(stateColor)
                    .frame(width: 30, height: 30)
                    .background(stateColor.opacity(0.14), in: Circle())

                VStack(alignment: .leading, spacing: 1) {
                    Text(stateTitle)
                        .font(.system(.headline, design: .rounded).weight(.semibold))
                    Text(statusSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    controller.dismissPanel()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(.thinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭")
            }

            GlassTextSection(
                title: "原文",
                icon: "text.quote",
                text: controller.sourceText,
                accent: .secondary
            )

            GlassTextSection(
                title: "中文",
                icon: "character.book.closed",
                text: controller.translatedText,
                accent: controller.state == .translated ? .accentColor : .secondary,
                emphasizesText: controller.state == .translated
            )

            HStack {
                if controller.state == .needsOfflineEngineDownload {
                    Label("首次下载一次", systemImage: "arrow.down.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("下载离线包") {
                        controller.installOfflineEngine()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                } else if controller.state == .installingOfflineEngine {
                    ProgressView()
                        .controlSize(.small)
                    Text("首次准备中…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                } else {
                    Text("划选英文即可再查一个")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        controller.copyTranslation()
                    } label: {
                        Label("复制中文", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(controller.state != .translated)
                }
            }
        }
        .padding(18)
        .frame(width: 440, height: 306, alignment: .topLeading)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(.white.opacity(0.42), lineWidth: 1)
                .shadow(color: .white.opacity(0.14), radius: 1, y: 1)
        }
        .shadow(color: .black.opacity(0.24), radius: 30, y: 14)
    }

    private var stateTitle: String {
        switch controller.state {
        case .idle: "Reading Glow"
        case .needsAccessibilityPermission: "需要一次系统授权"
        case .needsOfflineEngineDownload: "下载离线翻译包"
        case .installingOfflineEngine: "正在准备离线翻译"
        case .translating: "正在翻译"
        case .translated: "翻译完成"
        case .failed: "暂时无法翻译"
        }
    }

    private var stateIcon: String {
        switch controller.state {
        case .translating: "text.magnifyingglass"
        case .translated: "checkmark.circle.fill"
        case .needsOfflineEngineDownload: "arrow.down.circle"
        case .installingOfflineEngine: "arrow.down.circle"
        case .needsAccessibilityPermission: "lock.circle"
        case .failed: "exclamationmark.triangle"
        case .idle: "character.book.closed"
        }
    }

    private var stateColor: Color {
        switch controller.state {
        case .translated: .green
        case .needsOfflineEngineDownload, .installingOfflineEngine: .blue
        case .failed, .needsAccessibilityPermission: .orange
        default: .accentColor
        }
    }

    private var statusSubtitle: String {
        switch controller.state {
        case .translated: "本机离线翻译"
        case .translating: "文字只会留在这台 Mac"
        case .needsOfflineEngineDownload: "约 67 MB，之后可离线使用"
        case .installingOfflineEngine: "只在首次准备"
        case .needsAccessibilityPermission: "需要允许读取已划选文字"
        case .failed: "可以重新划选后再试"
        case .idle: "划选英文即可翻译"
        }
    }
}

private struct GlassTextSection: View {
    let title: String
    let icon: String
    let text: String
    let accent: Color
    var emphasizesText = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.medium))
                .foregroundStyle(accent)

            ScrollView {
                Text(text)
                    .textSelection(.enabled)
                    .font(.system(.body, design: .rounded))
                    .fontWeight(emphasizesText ? .medium : .regular)
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 57)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 11)
        .background(accent.opacity(emphasizesText ? 0.085 : 0.055), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(.white.opacity(0.24), lineWidth: 1)
        }
    }
}

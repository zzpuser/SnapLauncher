import SwiftUI
import AppKit

struct LogWindowView: View {
    @Environment(RuntimeStore.self) private var runtime
    let project: Project
    @State private var follow: Bool = true
    @State private var filter: String = ""

    private var status: ProjectStatus { runtime.status(of: project.id) }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            LogTextView(lines: filteredLines(), follow: follow)
        }
        .frame(minWidth: 600, minHeight: 380)
        .navigationTitle("\(project.name) — \(status.label)")
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Circle().fill(status.color).frame(width: 10, height: 10)
            Text(status.label).font(.subheadline)
            Spacer()
            TextField("过滤", text: $filter)
                .textFieldStyle(.roundedBorder)
                .frame(width: 160)
            Toggle("跟随", isOn: $follow)
                .toggleStyle(.button)
            Button {
                copyAll()
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .help("复制全部")
            Button {
                exportLog()
            } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .help("导出…")
            Button {
                if status.isActive {
                    Task { await LaunchService.stopProject(project) }
                } else {
                    LaunchService.startProject(project)
                }
            } label: {
                Image(systemName: status.isActive ? "stop.fill" : "play.fill")
            }
            .disabled(status == .stopping)
            Button {
                Task { await LaunchService.restartProject(project) }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .disabled(!status.isActive || status == .stopping)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func filteredLines() -> [LogLine] {
        let all = runtime.logs(for: project.id)
        let q = filter.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return all }
        return all.filter { $0.text.localizedCaseInsensitiveContains(q) }
    }

    private func copyAll() {
        let text = filteredLines().map { $0.text }.joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func exportLog() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(project.name)-\(stamp).log"
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let lineFormatter = DateFormatter()
        lineFormatter.dateFormat = "HH:mm:ss.SSS"
        let body = filteredLines().map { line in
            "[\(lineFormatter.string(from: line.timestamp))] [\(line.stream.rawValue)] \(line.text)"
        }.joined(separator: "\n") + "\n"
        try? body.write(to: url, atomically: true, encoding: .utf8)
    }
}

private struct LogTextView: NSViewRepresentable {
    let lines: [LogLine]
    let follow: Bool

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        textView.isEditable = false
        textView.isSelectable = true
        textView.allowsUndo = false
        textView.isRichText = false
        textView.usesFontPanel = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        textView.textColor = .labelColor
        textView.smartInsertDeleteEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = true
        textView.linkTextAttributes = [
            .foregroundColor: NSColor.linkColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand
        ]
        textView.isHorizontallyResizable = false
        textView.textContainer?.widthTracksTextView = true
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView,
              let storage = textView.textStorage else { return }

        let attributed = Self.attributedString(for: lines)
        let wasSelectionEmpty = textView.selectedRange().length == 0
        let scroller = scrollView.verticalScroller
        let isAtBottom: Bool = {
            guard let s = scroller else { return true }
            return s.floatValue >= 0.98
        }()

        storage.beginEditing()
        storage.setAttributedString(attributed)
        storage.endEditing()

        if follow && wasSelectionEmpty && (isAtBottom || lines.count <= 1) {
            textView.scrollToEndOfDocument(nil)
        }
    }

    private static func attributedString(for lines: [LogLine]) -> NSAttributedString {
        let font = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let result = NSMutableAttributedString()
        for line in lines {
            let baseColor: NSColor
            switch line.stream {
            case .stdout: baseColor = .labelColor
            case .stderr: baseColor = .systemRed
            case .meta: baseColor = .secondaryLabelColor
            }
            result.append(ANSIRenderer.render(line.text, font: font, baseColor: baseColor))
            result.append(NSAttributedString(string: "\n", attributes: [.font: font, .foregroundColor: baseColor]))
        }
        return result
    }
}

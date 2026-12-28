import SwiftUI
import UIKit

func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

func copyToPasteboard(_ text: String) {
    UIPasteboard.general.string = text
}

// MARK: - Toast

final class ToastCenter: ObservableObject {
    static let shared = ToastCenter()
    @Published var message: String?
    private var dismissWork: DispatchWorkItem?

    func show(_ text: String) {
        DispatchQueue.main.async {
            self.message = text
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            self.dismissWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                withAnimation(.easeInOut(duration: 0.25)) { self?.message = nil }
            }
            self.dismissWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
        }
    }
}

struct ToastOverlay: ViewModifier {
    @ObservedObject private var center = ToastCenter.shared

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let message = center.message {
                Text(message)
                    .font(.footnote.weight(.medium))
                    .foregroundColor(Color(red: 0.05, green: 0.55, blue: 0.15))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color(red: 1.0, green: 0.97, blue: 0.75).opacity(0.82)))
                    .overlay(Capsule().stroke(Color.yellow.opacity(0.5), lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.10), radius: 8, y: 3)
                    .padding(.bottom, 96)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(10)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: center.message)
    }
}

extension View {
    func toastOverlay() -> some View { modifier(ToastOverlay()) }
}

/// One label/value row; tap to copy the value.
struct InfoRow: View {
    let label: String
    let value: String
    var mono: Bool = false

    var body: some View {
        Button {
            copyToPasteboard(value)
            ToastCenter.shared.show("已复制 \(label)")
        } label: {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .foregroundColor(.primary)
                Spacer()
                Text(value)
                    .font(mono ? .system(.footnote, design: .monospaced) : .footnote)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
            }
        }
        .buttonStyle(.plain)
    }
}

/// Recursive size of a directory (allocated size), skipping unreadable items.
func directorySize(_ url: URL) -> Int64 {
    let fm = FileManager.default
    guard let enumerator = fm.enumerator(
        at: url,
        includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey],
        options: []
    ) else { return 0 }
    var total: Int64 = 0
    for case let fileURL as URL in enumerator {
        guard let values = try? fileURL.resourceValues(
            forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey]
        ), values.isRegularFile == true else { continue }
        total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
    }
    return total
}

/// Recursive copy that skips items it cannot read instead of failing outright.
/// Returns (copied, skipped) file counts.
@discardableResult
func copyTreeSkippingErrors(from source: URL, to destination: URL) -> (copied: Int, skipped: Int) {
    let fm = FileManager.default
    var copied = 0
    var skipped = 0
    try? fm.createDirectory(at: destination, withIntermediateDirectories: true)
    guard let enumerator = fm.enumerator(
        at: source,
        includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
        options: []
    ) else { return (0, 1) }
    let sourcePath = source.standardizedFileURL.path
    for case let item as URL in enumerator {
        let relative = String(item.standardizedFileURL.path.dropFirst(sourcePath.count))
        let target = destination.appendingPathComponent(relative)
        let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        if values?.isDirectory == true {
            try? fm.createDirectory(at: target, withIntermediateDirectories: true)
            continue
        }
        if values?.isSymbolicLink == true {
            skipped += 1
            continue
        }
        do {
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: target.path) {
                try fm.removeItem(at: target)
            }
            try fm.copyItem(at: item, to: target)
            copied += 1
        } catch {
            skipped += 1
        }
    }
    return (copied, skipped)
}

/// UIActivityViewController wrapper for sharing a file/folder URL.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Human-readable rendering of plist-ish values.
func describeValue(_ value: Any?) -> String {
    switch value {
    case let number as NSNumber:
        return number.stringValue
    case let string as String:
        return string
    case let dict as [String: Any]:
        return dict.keys.sorted()
            .map { "\($0)=\(describeValue(dict[$0]))" }
            .joined(separator: ", ")
    case let array as [Any]:
        return array.map { describeValue($0) }.joined(separator: ", ")
    case let data as Data:
        return data.map { String(format: "%02x", $0) }.joined()
    case let date as Date:
        return date.formatted(date: .abbreviated, time: .standard)
    default:
        return String(describing: value ?? "nil")
    }
}

// MARK: - Glass UI

struct GlassBackground: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background {
                ZStack {
                    Color(scheme == .dark ? .black : .systemGroupedBackground)
                    LinearGradient(
                        colors: scheme == .dark
                            ? [Color.teal.opacity(0.25), Color.indigo.opacity(0.20), Color.clear]
                            : [Color.teal.opacity(0.18), Color.indigo.opacity(0.12), Color.clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Circle()
                        .fill(Color.teal.opacity(scheme == .dark ? 0.18 : 0.22))
                        .frame(width: 260, height: 260)
                        .blur(radius: 60)
                        .offset(x: -120, y: -260)
                    Circle()
                        .fill(Color.purple.opacity(scheme == .dark ? 0.15 : 0.18))
                        .frame(width: 240, height: 240)
                        .blur(radius: 60)
                        .offset(x: 140, y: 300)
                }
                .ignoresSafeArea()
            }
    }
}

extension View {
    func glassBackground() -> some View {
        modifier(GlassBackground())
    }
}

import SwiftUI
import UIKit

func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

func copyToPasteboard(_ text: String) {
    UIPasteboard.general.string = text
}

/// One label/value row; tap to copy the value.
struct InfoRow: View {
    let label: String
    let value: String
    var mono: Bool = false

    var body: some View {
        Button {
            copyToPasteboard(value)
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

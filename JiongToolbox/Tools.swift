import SwiftUI
import UIKit

struct ToolsView: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        CrashLogListView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("崩溃日志")
                                Text("CrashReporter 报告查看、导出与清理")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        } icon: {
                            Image(systemName: "doc.text.magnifyingglass")
                        }
                    }
                    NavigationLink {
                        SHSHView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("SHSH / 票据")
                                Text("ECID、Generator、apticket 查看与备份")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                }
                        } icon: {
                            Image(systemName: "ticket")
                        }
                    }
                }
            }
            .navigationTitle("工具")
        }
    }
}

// MARK: - Crash logs

struct CrashLogItem: Identifiable {
    let url: URL
    let size: Int64
    let modified: Date
    var id: String { url.path }
    var name: String { url.lastPathComponent }
}

struct CrashLogListView: View {
    @State private var logs: [CrashLogItem] = []
    @State private var search = ""
    @State private var confirmDeleteAll = false

    private static let directories = [
        "/var/mobile/Library/Logs/CrashReporter",
        "/var/mobile/Library/Logs/CrashReporter/Retired",
        "/Library/Logs/CrashReporter",
    ]

    private var filtered: [CrashLogItem] {
        if search.isEmpty { return logs }
        return logs.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        List(filtered) { log in
            NavigationLink {
                CrashLogDetailView(log: log)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(log.name)
                        .font(.system(.footnote, design: .monospaced))
                        .lineLimit(2)
                    Text("\(log.modified.formatted(date: .abbreviated, time: .standard)) · \(formatBytes(log.size))")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .navigationTitle("崩溃日志（\(logs.count)）")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "按进程名搜索")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        reload(showToast: true)
                    } label: {
                        Label("刷新", systemImage: "arrow.clockwise")
                    }
                    Button(role: .destructive) {
                        confirmDeleteAll = true
                    } label: {
                        Label("删除全部", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .overlay {
            if logs.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.circle")
                        .font(.largeTitle)
                        .foregroundColor(.green)
                    Text("没有崩溃日志")
                        .foregroundColor(.secondary)
                }
            }
        }
        .onAppear { reload(showToast: false) }
        .confirmationDialog("删除全部崩溃日志？", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
            Button("删除", role: .destructive) { deleteAll() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("共 \(logs.count) 个文件，删除后不可恢复。")
        }
    }

    private func reload(showToast: Bool) {
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            var items: [CrashLogItem] = []
            for dir in Self.directories {
                let url = URL(fileURLWithPath: dir)
                guard let files = try? fm.contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
                ) else { continue }
                for file in files {
                    let values = try? file.resourceValues(
                        forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
                    )
                    guard values?.isRegularFile == true else { continue }
                    items.append(CrashLogItem(
                        url: file,
                        size: Int64(values?.fileSize ?? 0),
                        modified: values?.contentModificationDate ?? .distantPast
                    ))
                }
            }
            items.sort { $0.modified > $1.modified }
            DispatchQueue.main.async {
                logs = items
                if showToast {
                    ToastCenter.shared.show("已刷新 · 共 \(items.count) 个日志")
                }
            }
        }
    }

    private func deleteAll() {
        var deleted = 0
        var failed = 0
        for log in logs {
            do {
                try FileManager.default.removeItem(at: log.url)
                deleted += 1
            } catch {
                failed += 1
            }
        }
        ToastCenter.shared.show(failed == 0 ? "已删除 \(deleted) 个日志" : "删除 \(deleted) 个，失败 \(failed) 个")
        reload(showToast: false)
    }
}

struct CrashLogDetailView: View {
    let log: CrashLogItem
    @State private var text = "加载中…"
    @State private var showShare = false

    var body: some View {
        ScrollView {
            Text(text)
                .font(.system(.caption2, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle(log.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 14) {
                    Button {
                        copyToPasteboard(text)
                        ToastCenter.shared.show("日志已复制")
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    Button {
                        showShare = true
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
        }
        .sheet(isPresented: $showShare) {
            ShareSheet(items: [log.url])
        }
        .onAppear {
            DispatchQueue.global(qos: .userInitiated).async {
                let limit = 512 * 1024
                var content = ""
                if let handle = try? FileHandle(forReadingFrom: log.url) {
                    let data = handle.readData(ofLength: limit)
                    content = String(data: data, encoding: .utf8) ?? "(无法以 UTF-8 解码)"
                    if log.size > limit {
                        content += "\n\n…（文件较大，仅显示前 512 KB，完整内容请导出分享）"
                    }
                    try? handle.close()
                } else {
                    content = "无法读取该文件（权限不足）"
                }
                DispatchQueue.main.async { text = content }
            }
        }
    }
}

// MARK: - SHSH / apticket

struct SHSHView: View {
    @State private var rows: [(String, String)] = []
    @State private var aptickets: [(path: String, size: Int64)] = []
    @State private var shareURL: URL?
    @State private var message: String?

    private static let apticketCandidates = [
        "/System/Library/Caches/apticket.der",
        "/usr/standalone/firmware/apticket.der",
        "/private/var/mobile/Library/Caches/apticket.der",
        "/var/mobile/Library/Caches/apticket.der",
    ]

    var body: some View {
        List {
            Section("设备标识（点按复制）") {
                ForEach(rows, id: \.0) { row in
                    InfoRow(label: row.0, value: row.1, mono: true)
                }
            }

            Section("apticket 票据文件") {
                if aptickets.isEmpty {
                    Text("未找到 apticket.der（候选路径均不存在或无权限）")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(aptickets, id: \.path) { ticket in
                        InfoRow(label: formatBytes(ticket.size), value: ticket.path, mono: true)
                    }
                    Button {
                        backupAptickets()
                    } label: {
                        Label("备份并导出", systemImage: "square.and.arrow.up")
                    }
                }
            }

            Section {
                Text("Generator 是当前 boot-nonce；在线向苹果服务器保存 SHSH 票据不在本版范围内。备份的 apticket 与 ECID、Generator 请妥善保管。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .navigationTitle("SHSH / 票据")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    reload()
                    ToastCenter.shared.show("已刷新")
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
        .onAppear { reload() }
        .alert("提示", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("好", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
        .sheet(item: Binding(
            get: { shareURL.map { SHSHShareItem(url: $0) } },
            set: { shareURL = $0?.url }
        )) { item in
            ShareSheet(items: [item.url])
        }
    }

    private func mg(_ key: String) -> String? {
        switch JTMobileGestaltValue(key) {
        case let string as String where !string.isEmpty:
            return string
        case let number as NSNumber:
            return number.stringValue
        case let data as Data:
            return data.map { String(format: "%02x", $0) }.joined()
        default:
            return nil
        }
    }

    private func reload() {
        var result: [(String, String)] = []
        if let raw = JTMobileGestaltValue("UniqueChipID") as? NSNumber {
            result.append(("ECID", String(format: "0x%llX (%lld)", raw.int64Value, raw.int64Value)))
        }
        if let value = mg("ProductType") { result.append(("ProductType", value)) }
        if let value = mg("HardwarePlatform") { result.append(("BoardConfig", value)) }
        if let value = mg("BoardId") { result.append(("Board ID", value)) }
        if let value = mg("ChipID") { result.append(("Chip ID", value)) }
        if let value = mg("SerialNumber") { result.append(("序列号", value)) }
        if let value = mg("UniqueDeviceID") { result.append(("UDID", value)) }
        result.append(("Generator (boot-nonce)", JTBootNonceHex() ?? "未能读取"))
        if let version = mg("ProductVersion"), let build = mg("BuildVersion") {
            result.append(("iOS", "\(version) (\(build))"))
        }
        rows = result

        let fm = FileManager.default
        aptickets = Self.apticketCandidates.compactMap { path in
            guard fm.fileExists(atPath: path),
                  let attrs = try? fm.attributesOfItem(atPath: path),
                  let size = attrs[.size] as? NSNumber
            else { return nil }
            return (path, size.int64Value)
        }
    }

    private func backupAptickets() {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let dir = docs.appendingPathComponent("SHSH")
            .appendingPathComponent(formatter.string(from: Date()))
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            for (index, ticket) in aptickets.enumerated() {
                let name = aptickets.count == 1 ? "apticket.der" : "apticket-\(index).der"
                try fm.copyItem(atPath: ticket.path, toPath: dir.appendingPathComponent(name).path)
            }
            let info = rows.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
            try info.write(to: dir.appendingPathComponent("info.txt"), atomically: true, encoding: .utf8)
            ToastCenter.shared.show("票据已备份")
            shareURL = dir
        } catch {
            message = "备份失败：\(error.localizedDescription)"
        }
    }
}

private struct SHSHShareItem: Identifiable {
    let url: URL
    var id: String { url.path }
}

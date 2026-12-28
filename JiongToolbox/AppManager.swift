import SwiftUI
import UIKit

// MARK: - Model + private API access (LSApplicationWorkspace / LSApplicationProxy)

struct InstalledApp: Identifiable, Hashable {
    let bundleID: String
    let name: String
    let version: String
    let build: String
    let type: String // User / System
    let bundleURL: URL?
    let dataContainerURL: URL?
    let vendor: String
    let teamID: String
    let minimumSystemVersion: String
    let sdkVersion: String

    var id: String { bundleID }
    var isSystem: Bool { type.lowercased() != "user" }
}

enum AppService {
    private static func workspace() -> NSObject? {
        guard let cls = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type else { return nil }
        let sel = NSSelectorFromString("defaultWorkspace")
        guard cls.responds(to: sel) else { return nil }
        return cls.perform(sel)?.takeUnretainedValue() as? NSObject
    }

    private static func value(_ object: NSObject, _ selectorName: String) -> Any? {
        let sel = NSSelectorFromString(selectorName)
        guard object.responds(to: sel) else { return nil }
        return object.perform(sel)?.takeUnretainedValue()
    }

    private static func string(_ object: NSObject, _ selectorName: String) -> String {
        (value(object, selectorName) as? String) ?? ""
    }

    static func installedApps() -> [InstalledApp] {
        guard let ws = workspace(),
              let proxies = value(ws, "allInstalledApplications") as? [NSObject]
        else { return [] }

        return proxies.compactMap { proxy in
            let bundleID = string(proxy, "bundleIdentifier")
            guard !bundleID.isEmpty else { return nil }
            var name = string(proxy, "localizedName")
            if name.isEmpty { name = string(proxy, "itemName") }
            if name.isEmpty { name = bundleID }
            return InstalledApp(
                bundleID: bundleID,
                name: name,
                version: string(proxy, "shortVersionString"),
                build: string(proxy, "bundleVersion"),
                type: string(proxy, "applicationType"),
                bundleURL: value(proxy, "bundleURL") as? URL,
                dataContainerURL: value(proxy, "dataContainerURL") as? URL,
                vendor: string(proxy, "vendorName"),
                teamID: string(proxy, "teamID"),
                minimumSystemVersion: string(proxy, "minimumSystemVersion"),
                sdkVersion: string(proxy, "sdkVersion")
            )
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func openApp(bundleID: String) -> Bool {
        guard let ws = workspace() else { return false }
        let sel = NSSelectorFromString("openApplicationWithBundleID:")
        guard ws.responds(to: sel) else { return false }
        let result = ws.perform(sel, with: bundleID)?.takeUnretainedValue()
        return (result as? NSNumber)?.boolValue ?? true
    }

    private static var iconCache: [String: UIImage] = [:]

    static func icon(bundleID: String) -> UIImage? {
        if let cached = iconCache[bundleID] { return cached }
        let sel = NSSelectorFromString("_applicationIconImageForBundleIdentifier:format:scale:")
        guard UIImage.responds(to: sel),
              let method = class_getClassMethod(UIImage.self, sel)
        else { return nil }
        typealias IconFunc = @convention(c) (AnyObject, Selector, NSString, Int32, CGFloat) -> UIImage?
        let imp = method_getImplementation(method)
        let fn = unsafeBitCast(imp, to: IconFunc.self)
        let image = fn(UIImage.self, sel, bundleID as NSString, 2, UIScreen.main.scale)
        if let image { iconCache[bundleID] = image }
        return image
    }

    /// Delete Library/Caches and tmp inside the app's data container.
    /// Returns bytes freed (measured before deletion).
    static func clearCache(app: InstalledApp) -> Int64 {
        guard let container = app.dataContainerURL else { return 0 }
        let fm = FileManager.default
        var freed: Int64 = 0
        for relative in ["Library/Caches", "tmp"] {
            let dir = container.appendingPathComponent(relative)
            freed += directorySize(dir)
            if let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for item in items {
                    try? fm.removeItem(at: item)
                }
            }
        }
        return freed
    }

    static func backupsDirectory(bundleID: String) -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("Backups").appendingPathComponent(bundleID)
    }

    static func listBackups(bundleID: String) -> [URL] {
        let dir = backupsDirectory(bundleID: bundleID)
        let items = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.creationDateKey]
        )) ?? []
        return items.sorted {
            let a = (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
            return a > b
        }
    }

    /// Copy the data container into Documents/Backups/<bundleID>/<timestamp>.
    static func backup(app: InstalledApp) -> (url: URL, copied: Int, skipped: Int)? {
        guard let container = app.dataContainerURL else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let destination = backupsDirectory(bundleID: app.bundleID)
            .appendingPathComponent(formatter.string(from: Date()))
        let result = copyTreeSkippingErrors(from: container, to: destination)
        return (destination, result.copied, result.skipped)
    }

    /// Merge a backup back over the live data container.
    static func restore(app: InstalledApp, backup: URL) -> (copied: Int, skipped: Int)? {
        guard let container = app.dataContainerURL else { return nil }
        return copyTreeSkippingErrors(from: backup, to: container)
    }
}

// MARK: - Views

struct AppManagerView: View {
    @State private var apps: [InstalledApp] = []
    @State private var search = ""
    @State private var filter: Filter = .user
    @State private var loading = true

    enum Filter: String, CaseIterable {
        case user = "用户"
        case system = "系统"
        case all = "全部"
    }

    private var filtered: [InstalledApp] {
        apps.filter { app in
            switch filter {
            case .user where app.isSystem: return false
            case .system where !app.isSystem: return false
            default: break
            }
            if search.isEmpty { return true }
            return app.name.localizedCaseInsensitiveContains(search)
                || app.bundleID.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { app in
                NavigationLink {
                    AppDetailView(app: app)
                } label: {
                    HStack(spacing: 12) {
                        if let icon = AppService.icon(bundleID: app.bundleID) {
                            Image(uiImage: icon)
                                .resizable()
                                .frame(width: 40, height: 40)
                                .clipShape(RoundedRectangle(cornerRadius: 9))
                        } else {
                            Image(systemName: "app.dashed")
                                .font(.title2)
                                .frame(width: 40, height: 40)
                                .foregroundColor(.secondary)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(app.name).lineLimit(1)
                            Text(app.bundleID)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(app.version)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("应用管理")
            .searchable(text: $search, prompt: "名称或 Bundle ID")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Picker("筛选", selection: $filter) {
                        ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 170)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .overlay {
                if loading {
                    ProgressView("读取已安装应用…")
                } else if apps.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.largeTitle)
                            .foregroundColor(.orange)
                        Text("读不到应用列表\n请确认已通过巨魔安装（需要特权 entitlements）")
                            .multilineTextAlignment(.center)
                            .foregroundColor(.secondary)
                    }
                    .padding()
                }
            }
            .onAppear { if apps.isEmpty { reload() } }
        }
    }

    private func reload() {
        loading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = AppService.installedApps()
            DispatchQueue.main.async {
                apps = result
                loading = false
            }
        }
    }
}

struct AppDetailView: View {
    let app: InstalledApp

    @State private var bundleSize: Int64?
    @State private var dataSize: Int64?
    @State private var backups: [URL] = []
    @State private var busy = false
    @State private var message: String?
    @State private var confirmClear = false
    @State private var restoreTarget: URL?
    @State private var shareURL: URL?

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    if let icon = AppService.icon(bundleID: app.bundleID) {
                        Image(uiImage: icon)
                            .resizable()
                            .frame(width: 60, height: 60)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(app.name).font(.headline)
                        Text("\(app.version) (\(app.build))")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                        Text(app.isSystem ? "系统应用" : "用户应用")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                Button {
                    if !AppService.openApp(bundleID: app.bundleID) {
                        message = "打开失败"
                    }
                } label: {
                    Label("打开应用", systemImage: "arrow.up.forward.app")
                }
            }

            Section("信息") {
                InfoRow(label: "Bundle ID", value: app.bundleID, mono: true)
                if !app.vendor.isEmpty { InfoRow(label: "开发者", value: app.vendor) }
                if !app.teamID.isEmpty { InfoRow(label: "Team ID", value: app.teamID, mono: true) }
                if !app.minimumSystemVersion.isEmpty {
                    InfoRow(label: "最低系统", value: "iOS \(app.minimumSystemVersion)")
                }
                if !app.sdkVersion.isEmpty { InfoRow(label: "SDK", value: app.sdkVersion) }
                InfoRow(label: "本体大小", value: bundleSize.map(formatBytes) ?? "计算中…")
                InfoRow(label: "数据大小", value: dataSize.map(formatBytes) ?? "计算中…")
            }

            Section("路径（点按复制）") {
                if let url = app.bundleURL {
                    InfoRow(label: "Bundle", value: url.path, mono: true)
                }
                if let url = app.dataContainerURL {
                    InfoRow(label: "数据容器", value: url.path, mono: true)
                }
            }

            Section("数据操作") {
                Button(role: .destructive) {
                    confirmClear = true
                } label: {
                    Label("清理缓存", systemImage: "trash")
                }
                .disabled(app.dataContainerURL == nil || busy)

                Button {
                    runBackup(shareAfter: false)
                } label: {
                    Label("备份数据容器", systemImage: "externaldrive.badge.plus")
                }
                .disabled(app.dataContainerURL == nil || busy)

                Button {
                    runBackup(shareAfter: true)
                } label: {
                    Label("备份并导出分享", systemImage: "square.and.arrow.up")
                }
                .disabled(app.dataContainerURL == nil || busy)

                if busy {
                    HStack {
                        ProgressView()
                        Text("处理中，大应用需要一些时间…")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
            }

            if !backups.isEmpty {
                Section("已有备份") {
                    ForEach(backups, id: \.self) { backup in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(backup.lastPathComponent)
                                    .font(.system(.footnote, design: .monospaced))
                                Text(formatBytes(directorySizeCached(backup)))
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            Button("分享") { shareURL = backup }
                                .font(.footnote)
                            Button("恢复") { restoreTarget = backup }
                                .font(.footnote)
                        }
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            try? FileManager.default.removeItem(at: backups[index])
                        }
                        backups = AppService.listBackups(bundleID: app.bundleID)
                    }
                }
            }
        }
        .navigationTitle(app.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            backups = AppService.listBackups(bundleID: app.bundleID)
            computeSizes()
        }
        .alert("清理缓存？", isPresented: $confirmClear) {
            Button("取消", role: .cancel) {}
            Button("清理", role: .destructive) { runClearCache() }
        } message: {
            Text("将删除 \(app.name) 的 Library/Caches 和 tmp。建议先在后台关闭该应用。")
        }
        .alert("恢复备份？", isPresented: Binding(
            get: { restoreTarget != nil },
            set: { if !$0 { restoreTarget = nil } }
        )) {
            Button("取消", role: .cancel) { restoreTarget = nil }
            Button("恢复", role: .destructive) {
                if let target = restoreTarget { runRestore(target) }
                restoreTarget = nil
            }
        } message: {
            Text("备份内容将覆盖 \(app.name) 当前数据。恢复前请确保该应用已在后台关闭。")
        }
        .alert("提示", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("好", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
        .sheet(item: Binding(
            get: { shareURL.map { ShareItem(url: $0) } },
            set: { shareURL = $0?.url }
        )) { item in
            ShareSheet(items: [item.url])
        }
    }

    private func directorySizeCached(_ url: URL) -> Int64 {
        // Small enough for backup folders in practice; computed on demand.
        directorySize(url)
    }

    private func computeSizes() {
        let bundle = app.bundleURL
        let data = app.dataContainerURL
        DispatchQueue.global(qos: .utility).async {
            let b = bundle.map(directorySize)
            let d = data.map(directorySize)
            DispatchQueue.main.async {
                bundleSize = b
                dataSize = d
            }
        }
    }

    private func runClearCache() {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let freed = AppService.clearCache(app: app)
            DispatchQueue.main.async {
                busy = false
                message = "缓存已清理，释放约 \(formatBytes(freed))"
                computeSizes()
            }
        }
    }

    private func runBackup(shareAfter: Bool) {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = AppService.backup(app: app)
            DispatchQueue.main.async {
                busy = false
                backups = AppService.listBackups(bundleID: app.bundleID)
                if let result {
                    message = "备份完成：\(result.copied) 个文件，跳过 \(result.skipped) 个\n\(result.url.path)"
                    if shareAfter { shareURL = result.url }
                } else {
                    message = "备份失败：找不到数据容器"
                }
            }
        }
    }

    private func runRestore(_ backup: URL) {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = AppService.restore(app: app, backup: backup)
            DispatchQueue.main.async {
                busy = false
                if let result {
                    message = "恢复完成：写入 \(result.copied) 个文件，跳过 \(result.skipped) 个"
                } else {
                    message = "恢复失败：找不到数据容器"
                }
                computeSizes()
            }
        }
    }
}

private struct ShareItem: Identifiable {
    let url: URL
    var id: String { url.path }
}

import SwiftUI
import UIKit

// MARK: - Model + private API access (LSApplicationWorkspace / LSApplicationProxy)

enum AppCategory: String {
    case user = "用户应用"
    case trollStore = "巨魔应用"
    case sideloaded = "侧载应用"
    case system = "系统应用"
}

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
    let dsid: String
    let signerIdentity: String

    var id: String { bundleID }
    var isSystem: Bool { type.lowercased() != "user" }

    /// TrollStore itself / this toolbox: never uninstall or clear.
    var isProtected: Bool {
        bundleID.hasPrefix("com.opa334.") || bundleID == Bundle.main.bundleIdentifier
    }

    var category: AppCategory {
        // TrollStore registers its apps as applicationType "System" with a
        // non-Apple bundle ID (same rule TrollFools uses). Apple preinstalled
        // apps like GarageBand are User type / com.apple.* and must not match.
        if isSystem {
            return bundleID.hasPrefix("com.apple.") ? .system : .trollStore
        }
        if dsid.isEmpty { return .sideloaded }
        return .user
    }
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

            var dsid = ""
            if let number = value(proxy, "applicationDSID") as? NSNumber, number.int64Value != 0 {
                dsid = number.stringValue
            }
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
                sdkVersion: string(proxy, "sdkVersion"),
                dsid: dsid,
                signerIdentity: string(proxy, "signerIdentity")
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

    /// System uninstall via LSApplicationWorkspace. Returns true if the API
    /// accepted the request; caller should verify the app is gone afterwards.
    /// TrollStore-style uninstall: delete data/group containers, try the
    /// system uninstall, and if that fails (it does for TrollStore apps and
    /// from our privilege level generally) delete the bundle container and
    /// unregister the app. Only ever touches /var/containers paths.
    static func uninstallApp(app: InstalledApp, groupContainers: [String: URL]) -> Bool {
        guard app.category != .system, !app.isProtected,
              let bundleURL = app.bundleURL,
              bundleURL.path.hasPrefix("/var/containers/Bundle/Application/")
        else { return false }
        // Root helper does the real work (bundle containers are owned by
        // _installd); fall back to in-process attempts if it is unavailable.
        var helperArgs = ["uninstall", app.bundleID, bundleURL.path,
                          app.dataContainerURL?.path ?? "-"]
        helperArgs += groupContainers.values.map(\.path)
        if JTSpawnRootHelper(helperArgs) == 0 {
            return true
        }

        let fm = FileManager.default

        if let data = app.dataContainerURL,
           data.path.hasPrefix("/var/mobile/Containers/Data/Application/") {
            try? fm.removeItem(at: data)
        }
        for url in groupContainers.values
        where url.path.hasPrefix("/var/mobile/Containers/Shared/AppGroup/") {
            try? fm.removeItem(at: url)
        }

        if systemUninstall(bundleID: app.bundleID) {
            return true
        }

        // Custom method: remove bundle container, then unregister.
        let container = bundleURL.deletingLastPathComponent()
        do {
            try fm.removeItem(at: container)
        } catch {
            return false
        }
        if let ws = workspace() {
            let sel = NSSelectorFromString("unregisterApplication:")
            if ws.responds(to: sel),
               let method = class_getInstanceMethod(type(of: ws), sel) {
                typealias UnregisterFunc = @convention(c) (AnyObject, Selector, NSURL) -> Bool
                let fn = unsafeBitCast(method_getImplementation(method), to: UnregisterFunc.self)
                _ = fn(ws, sel, bundleURL as NSURL)
            }
        }
        return true
    }

    private static func systemUninstall(bundleID: String) -> Bool {
        guard let ws = workspace() else { return false }
        let sel = NSSelectorFromString("uninstallApplication:withOptions:")
        guard ws.responds(to: sel),
              let method = class_getInstanceMethod(type(of: ws), sel)
        else { return false }
        typealias UninstallFunc = @convention(c) (AnyObject, Selector, NSString, NSDictionary?) -> Bool
        let imp = method_getImplementation(method)
        let fn = unsafeBitCast(imp, to: UninstallFunc.self)
        return fn(ws, sel, bundleID as NSString, nil)
    }

    /// Remove leftovers after uninstall: group containers, preferences, caches,
    /// and the data container if it survived. Returns (removed, skipped) paths.
    static func cleanupLeftovers(app: InstalledApp, groupContainers: [String: URL]) -> (removed: [String], skipped: [String]) {
        let fm = FileManager.default
        var candidates: [URL] = Array(groupContainers.values)
        candidates.append(URL(fileURLWithPath: "/var/mobile/Library/Preferences/\(app.bundleID).plist"))
        candidates.append(URL(fileURLWithPath: "/var/mobile/Library/Caches/\(app.bundleID)"))
        if let container = app.dataContainerURL {
            candidates.append(container)
        }
        var removed: [String] = []
        var skipped: [String] = []
        for url in candidates where fm.fileExists(atPath: url.path) {
            do {
                try fm.removeItem(at: url)
                removed.append(url.path)
            } catch {
                skipped.append(url.path)
            }
        }
        return (removed, skipped)
    }

    private static let iconCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 120
        cache.totalCostLimit = 8 * 1024 * 1024
        return cache
    }()

    static func icon(bundleID: String) -> UIImage? {
        if let cached = iconCache.object(forKey: bundleID as NSString) { return cached }
        let sel = NSSelectorFromString("_applicationIconImageForBundleIdentifier:format:scale:")
        guard UIImage.responds(to: sel),
              let method = class_getClassMethod(UIImage.self, sel)
        else { return nil }
        typealias IconFunc = @convention(c) (AnyObject, Selector, NSString, Int32, CGFloat) -> UIImage?
        let imp = method_getImplementation(method)
        let fn = unsafeBitCast(imp, to: IconFunc.self)
        let raw = fn(UIImage.self, sel, bundleID as NSString, 2, UIScreen.main.scale)
        guard let raw else { return nil }
        // Downscale before caching: list rows only need ~40pt.
        let target = CGSize(width: 96, height: 96)
        let renderer = UIGraphicsImageRenderer(size: target)
        let image = renderer.image { _ in
            raw.draw(in: CGRect(origin: .zero, size: target))
        }
        iconCache.setObject(image, forKey: bundleID as NSString, cost: 96 * 96 * 4)
        return image
    }

    /// Delete Library/Caches and tmp inside the app's data container.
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

    /// Delete everything inside the data container (fresh-install state).
    static func clearAllData(app: InstalledApp) -> Int64 {
        guard let container = app.dataContainerURL else { return 0 }
        let fm = FileManager.default
        let freed = directorySize(container)
        if let items = try? fm.contentsOfDirectory(at: container, includingPropertiesForKeys: nil) {
            for item in items {
                try? fm.removeItem(at: item)
            }
        }
        // Recreate the standard skeleton so the app launches cleanly.
        for relative in ["Documents", "Library/Caches", "Library/Preferences", "tmp"] {
            try? fm.createDirectory(
                at: container.appendingPathComponent(relative),
                withIntermediateDirectories: true
            )
        }
        return freed
    }

    /// Kill running processes whose executable lives inside this app bundle.
    static func killAppProcesses(app: InstalledApp) -> Int {
        guard let bundlePath = app.bundleURL?.path else { return 0 }
        var killed = 0
        for dict in JTProcessList() {
            guard let path = dict["path"] as? String,
                  path.hasPrefix(bundlePath),
                  let pid = (dict["pid"] as? NSNumber)?.int32Value,
                  pid != ProcessInfo.processInfo.processIdentifier
            else { continue }
            var error: NSString?
            if JTKillProcess(pid, 15, &error) { killed += 1 }
        }
        return killed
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

    static func backup(app: InstalledApp) -> (url: URL, copied: Int, skipped: Int)? {
        guard let container = app.dataContainerURL else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let destination = backupsDirectory(bundleID: app.bundleID)
            .appendingPathComponent(formatter.string(from: Date()))
        let result = copyTreeSkippingErrors(from: container, to: destination)
        return (destination, result.copied, result.skipped)
    }

    static func restore(app: InstalledApp, backup: URL) -> (copied: Int, skipped: Int)? {
        guard let container = app.dataContainerURL else { return nil }
        return copyTreeSkippingErrors(from: backup, to: container)
    }

    /// Entitlements + group containers for one app, fetched on demand so the
    /// list model stays light.
    static func detailExtras(bundleID: String) -> (entitlements: [String: String], groups: [String: URL]) {
        guard let ws = workspace(),
              let proxies = value(ws, "allInstalledApplications") as? [NSObject],
              let proxy = proxies.first(where: { string($0, "bundleIdentifier") == bundleID })
        else { return ([:], [:]) }
        var entitlements: [String: String] = [:]
        if let dict = value(proxy, "entitlements") as? [String: Any] {
            for (key, val) in dict { entitlements[key] = describeValue(val) }
        }
        let groups = value(proxy, "groupContainerURLs") as? [String: URL] ?? [:]
        return (entitlements, groups)
    }

    static func infoPlist(app: InstalledApp) -> [(String, String)] {
        guard let bundle = app.bundleURL,
              let dict = NSDictionary(contentsOf: bundle.appendingPathComponent("Info.plist"))
                as? [String: Any]
        else { return [] }
        return dict.keys.sorted().map { ($0, describeValue(dict[$0])) }
    }
}

// MARK: - List view

struct AppManagerView: View {
    @State private var apps: [InstalledApp] = []
    @State private var search = ""
    @State private var filter: Filter = .user
    @State private var loading = true
    @State private var counts: [Filter: Int] = [:]
    @State private var uninstallTarget: InstalledApp?
    @State private var uninstalling = false

    enum Filter: String, CaseIterable {
        case user = "用户"
        case troll = "巨魔"
        case system = "系统"
        case all = "全部"
    }

    private var filtered: [InstalledApp] {
        apps.filter { app in
            switch filter {
            case .user where app.category != .user && app.category != .sideloaded: return false
            case .troll where app.category != .trollStore: return false
            case .system where app.category != .system: return false
            default: break
            }
            if search.isEmpty { return true }
            return app.name.localizedCaseInsensitiveContains(search)
                || app.bundleID.localizedCaseInsensitiveContains(search)
        }
    }

    private func count(for filter: Filter) -> Int {
        counts[filter] ?? 0
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                filterPicker
                appList
            }
            .navigationTitle("应用管理")
            .searchable(text: $search, prompt: "名称或 Bundle ID")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        reload(showToast: true)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
            .overlay { emptyOverlay }
            .onAppear { reload(showToast: false) }
            .confirmationDialog(
                uninstallTarget.map { "彻底卸载「\($0.name)」？" } ?? "",
                isPresented: Binding(get: { uninstallTarget != nil },
                                     set: { if !$0 { uninstallTarget = nil } }),
                titleVisibility: .visible
            ) {
                Button("彻底卸载并清理", role: .destructive) {
                    if let app = uninstallTarget { performUninstall(app) }
                    uninstallTarget = nil
                }
                Button("取消", role: .cancel) { uninstallTarget = nil }
            } message: {
                Text("将卸载应用并清理 App Group 容器、偏好设置等残留，数据不可恢复。")
            }
        }
    }

    private func performUninstall(_ app: InstalledApp) {
        guard !uninstalling else { return }
        uninstalling = true
        DispatchQueue.global(qos: .userInitiated).async {
            _ = AppService.killAppProcesses(app: app)
            let groups = AppService.detailExtras(bundleID: app.bundleID).groups
            let accepted = AppService.uninstallApp(app: app, groupContainers: groups)
            Thread.sleep(forTimeInterval: 1.5)
            let stillThere = AppService.installedApps().contains { $0.bundleID == app.bundleID }
            let cleanup = AppService.cleanupLeftovers(app: app, groupContainers: groups)
            DispatchQueue.main.async {
                uninstalling = false
                if accepted && !stillThere {
                    ToastCenter.shared.show("已彻底卸载 \(app.name)")
                } else {
                    ToastCenter.shared.show("卸载未生效，已清理残留 \(cleanup.removed.count) 项")
                }
                reload(showToast: false)
            }
        }
    }

    private var filterPicker: some View {
        Picker("筛选", selection: $filter) {
            ForEach(Filter.allCases, id: \.self) { item in
                Text("\(item.rawValue) \(count(for: item))").tag(item)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private var appList: some View {
        List(filtered) { app in
            NavigationLink {
                AppDetailView(app: app)
            } label: {
                appRow(app)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if app.category != .system && !app.isProtected {
                    Button(role: .destructive) {
                        uninstallTarget = app
                    } label: {
                        Label("卸载", systemImage: "trash.slash")
                    }
                    .tint(.red)
                }
            }
        }
        .listStyle(.plain)
    }

    @ViewBuilder
    private var emptyOverlay: some View {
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

    @ViewBuilder
    private func appRow(_ app: InstalledApp) -> some View {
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
                        HStack(spacing: 6) {
                            Text(app.name).lineLimit(1)
                            if app.category == .trollStore {
                                badge("巨魔", color: .orange)
                            } else if app.category == .sideloaded {
                                badge("侧载", color: .gray)
                            }
                        }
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

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(color))
    }

    private func reload(showToast: Bool) {
        if apps.isEmpty { loading = true }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = AppService.installedApps()
            DispatchQueue.main.async {
                apps = result
                counts = [
                    .user: result.filter { $0.category == .user || $0.category == .sideloaded }.count,
                    .troll: result.filter { $0.category == .trollStore }.count,
                    .system: result.filter { $0.category == .system }.count,
                    .all: result.count,
                ]
                loading = false
                if showToast {
                    ToastCenter.shared.show("已刷新 · 共 \(result.count) 个应用")
                }
            }
        }
    }
}

// MARK: - Detail view

struct AppDetailView: View {
    let app: InstalledApp

    /// TrollStore itself and this toolbox: never clear/uninstall/kill.
    private var isProtectedApp: Bool {
        app.bundleID.hasPrefix("com.opa334.")
            || app.bundleID == Bundle.main.bundleIdentifier
    }

    @Environment(\.dismiss) private var dismiss
    @State private var bundleSize: Int64?
    @State private var dataSize: Int64?
    @State private var breakdown: [(String, Int64)] = []
    @State private var backups: [URL] = []
    @State private var busy = false
    @State private var message: String?
    @State private var confirmClearCache = false
    @State private var confirmClearData = false
    @State private var confirmUninstall = false
    @State private var restoreTarget: URL?
    @State private var shareURL: URL?
    @State private var entitlements: [String: String] = [:]
    @State private var groups: [String: URL] = [:]
    @State private var infoPlistRows: [(String, String)] = []
    @State private var backupSizes: [String: Int64] = [:]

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
                        Text(app.category.rawValue)
                            .font(.caption)
                            .foregroundColor(app.category == .trollStore ? .orange : .secondary)
                    }
                }
                Button {
                    if AppService.openApp(bundleID: app.bundleID) {
                        ToastCenter.shared.show("正在打开 \(app.name)")
                    } else {
                        message = "打开失败"
                    }
                } label: {
                    Label("打开应用", systemImage: "arrow.up.forward.app")
                }
                Button {
                    let killed = AppService.killAppProcesses(app: app)
                    ToastCenter.shared.show(killed > 0 ? "已结束 \(killed) 个进程" : "该应用没有运行中的进程")
                } label: {
                    Label("结束应用进程", systemImage: "stop.circle")
                }
            }

            Section("数据操作") {
                Button(role: .destructive) {
                    confirmClearCache = true
                } label: {
                    Label("清理缓存", systemImage: "trash")
                }
                .disabled(app.dataContainerURL == nil || busy || isProtectedApp)

                Button(role: .destructive) {
                    confirmClearData = true
                } label: {
                    Label("清除全部数据（恢复刚安装状态）", systemImage: "eraser")
                }
                .disabled(app.dataContainerURL == nil || busy || isProtectedApp)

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

                if app.category != .system && !isProtectedApp {
                    Button(role: .destructive) {
                        confirmUninstall = true
                    } label: {
                        Label("彻底删除应用（卸载并清理残留）", systemImage: "trash.slash")
                    }
                    .disabled(busy)
                }

                if busy {
                    HStack {
                        ProgressView()
                        Text("处理中，大应用需要一些时间…")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
            }

            Section("信息") {
                InfoRow(label: "Bundle ID", value: app.bundleID, mono: true)
                if !app.vendor.isEmpty { InfoRow(label: "开发者", value: app.vendor) }
                if !app.teamID.isEmpty { InfoRow(label: "Team ID", value: app.teamID, mono: true) }
                if !app.dsid.isEmpty { InfoRow(label: "App Store DSID", value: app.dsid, mono: true) }
                if !app.signerIdentity.isEmpty { InfoRow(label: "签名者", value: app.signerIdentity) }
                if !app.minimumSystemVersion.isEmpty {
                    InfoRow(label: "最低系统", value: "iOS \(app.minimumSystemVersion)")
                }
                if !app.sdkVersion.isEmpty { InfoRow(label: "SDK", value: app.sdkVersion) }
                InfoRow(label: "本体大小", value: bundleSize.map(formatBytes) ?? "计算中…")
                InfoRow(label: "数据大小", value: dataSize.map(formatBytes) ?? "计算中…")
            }

            if !breakdown.isEmpty {
                Section("数据分项") {
                    ForEach(breakdown, id: \.0) { item in
                        InfoRow(label: item.0, value: formatBytes(item.1))
                    }
                }
            }

            Section("路径（点按复制）") {
                if let url = app.bundleURL {
                    InfoRow(label: "Bundle", value: url.path, mono: true)
                }
                if let url = app.dataContainerURL {
                    InfoRow(label: "数据容器", value: url.path, mono: true)
                }
                ForEach(groups.keys.sorted(), id: \.self) { group in
                    if let url = groups[group] {
                        InfoRow(label: group, value: url.path, mono: true)
                    }
                }
            }

            if !entitlements.isEmpty {
                Section("Entitlements（\(entitlements.count)）") {
                    ForEach(entitlements.keys.sorted(), id: \.self) { key in
                        InfoRow(label: key, value: entitlements[key] ?? "", mono: true)
                    }
                }
            }

            Section("Info.plist") {
                DisclosureGroup("查看全部键值") {
                    ForEach(infoPlistRows, id: \.0) { item in
                        InfoRow(label: item.0, value: item.1, mono: true)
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
                                Text(backupSizes[backup.path].map(formatBytes) ?? "计算中…")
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
                        ToastCenter.shared.show("备份已删除")
                    }
                }
            }
        }
        .navigationTitle(app.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            backups = AppService.listBackups(bundleID: app.bundleID)
            computeSizes()
            let bundleID = app.bundleID
            let backupList = backups
            DispatchQueue.global(qos: .utility).async {
                let extras = AppService.detailExtras(bundleID: bundleID)
                let plist = AppService.infoPlist(app: app)
                var sizes: [String: Int64] = [:]
                for backup in backupList { sizes[backup.path] = directorySize(backup) }
                DispatchQueue.main.async {
                    entitlements = extras.entitlements
                    groups = extras.groups
                    infoPlistRows = plist
                    backupSizes = sizes
                }
            }
        }
        .confirmationDialog("清理缓存？", isPresented: $confirmClearCache, titleVisibility: .visible) {
            Button("清理", role: .destructive) { runClearCache() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将删除 \(app.name) 的 Library/Caches 和 tmp。建议先在后台关闭该应用。")
        }
        .confirmationDialog("清除全部数据？", isPresented: $confirmClearData, titleVisibility: .visible) {
            Button("清除", role: .destructive) { runClearAllData() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("\(app.name) 的全部数据将被删除，恢复到刚安装状态。此操作不可恢复，建议先备份。")
        }
        .confirmationDialog("彻底卸载 \(app.name)？", isPresented: $confirmUninstall, titleVisibility: .visible) {
            Button("先备份数据再卸载") { runUninstall(backupFirst: true) }
            Button("直接卸载", role: .destructive) { runUninstall(backupFirst: false) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("应用本体和数据将被删除，并清理共享容器与偏好设置残留。")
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

    private func computeSizes() {
        let bundle = app.bundleURL
        let data = app.dataContainerURL
        DispatchQueue.global(qos: .utility).async {
            let b = bundle.map(directorySize)
            let d = data.map(directorySize)
            var parts: [(String, Int64)] = []
            if let data {
                for (label, relative) in [
                    ("Documents", "Documents"),
                    ("Library", "Library"),
                    ("Library/Caches", "Library/Caches"),
                    ("tmp", "tmp"),
                ] {
                    let size = directorySize(data.appendingPathComponent(relative))
                    if size > 0 { parts.append((label, size)) }
                }
            }
            DispatchQueue.main.async {
                bundleSize = b
                dataSize = d
                breakdown = parts
            }
        }
    }

    private func runClearCache() {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let freed = AppService.clearCache(app: app)
            DispatchQueue.main.async {
                busy = false
                ToastCenter.shared.show("缓存已清理 · 释放 \(formatBytes(freed))")
                computeSizes()
            }
        }
    }

    private func runClearAllData() {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            _ = AppService.killAppProcesses(app: app)
            let freed = AppService.clearAllData(app: app)
            DispatchQueue.main.async {
                busy = false
                ToastCenter.shared.show("数据已清除 · 释放 \(formatBytes(freed))")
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
                    ToastCenter.shared.show("备份完成 · \(result.copied) 个文件")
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
                    ToastCenter.shared.show("恢复完成 · 写入 \(result.copied) 个文件")
                } else {
                    message = "恢复失败：找不到数据容器"
                }
                computeSizes()
            }
        }
    }

    private func runUninstall(backupFirst: Bool) {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            if backupFirst {
                _ = AppService.backup(app: app)
            }
            _ = AppService.killAppProcesses(app: app)
            let accepted = AppService.uninstallApp(app: app, groupContainers: groups)
            // Give installd a moment, then verify and clean leftovers.
            Thread.sleep(forTimeInterval: 1.5)
            let stillInstalled = AppService.installedApps().contains { $0.bundleID == app.bundleID }
            let cleanup = AppService.cleanupLeftovers(app: app, groupContainers: groups)
            DispatchQueue.main.async {
                busy = false
                if accepted && !stillInstalled {
                    ToastCenter.shared.show("已彻底卸载 \(app.name)")
                    dismiss()
                } else if !stillInstalled {
                    ToastCenter.shared.show("\(app.name) 已卸载")
                    dismiss()
                } else {
                    message = "卸载未生效（接口返回 \(accepted ? "成功" : "失败")，应用仍在）。残留清理：删除 \(cleanup.removed.count) 项，跳过 \(cleanup.skipped.count) 项。"
                }
            }
        }
    }
}

private struct ShareItem: Identifiable {
    let url: URL
    var id: String { url.path }
}

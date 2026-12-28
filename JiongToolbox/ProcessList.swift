import SwiftUI

/// Critical system processes that must never be killed/frozen from the
/// process list or batch actions (quick actions handle SpringBoard etc.
/// explicitly, with confirmation).
let protectedProcessNames: Set<String> = [
    "launchd", "SpringBoard", "backboardd", "mediaserverd",
    "installd", "lsd", "runningboardd", "FrontBoard", "kernel_task",
]

struct OwnerInfo: Hashable {
    let bundleID: String
    let name: String
    let category: AppCategory
}

struct ProcessInfoItem: Identifiable {
    let pid: Int32
    let ppid: Int32
    let uid: UInt32
    let status: Int32
    let name: String
    let path: String
    let residentSize: Int64
    let cpuTime: UInt64 // nanoseconds user+system
    let startTime: Date
    var cpuPercent: Double = 0
    var ownerApp: OwnerInfo?
    var systemNote: String?

    var id: Int32 { pid }
    var isAppProcess: Bool { ownerApp != nil }

    var ownerText: String {
        if let app = ownerApp {
            return app.category == .trollStore ? "\(app.name) · 巨魔" : app.name
        }
        if let note = systemNote {
            return "系统 · \(note)"
        }
        return uid == 0 ? "系统 · root" : "系统"
    }

    var statusText: String {
        switch status {
        case 1: return "空闲"
        case 2: return "运行"
        case 3: return "睡眠"
        case 4: return "已冻结"
        case 5: return "僵尸"
        default: return "状态 \(status)"
        }
    }

    var userText: String {
        switch uid {
        case 0: return "root"
        case 501: return "mobile"
        default: return "uid \(uid)"
        }
    }
}

/// Well-known system daemons with a short Chinese description.
let systemDaemonNotes: [String: String] = [
    "launchd": "系统启动与服务管理",
    "SpringBoard": "桌面与主屏幕",
    "backboardd": "触摸与显示合成",
    "mediaserverd": "音频服务",
    "audiomxd": "音频路由",
    "locationd": "定位服务",
    "CommCenter": "基带与蜂窝",
    "securityd": "钥匙串与安全",
    "installd": "应用安装",
    "lsd": "LaunchServices 数据库",
    "nsurlsessiond": "后台网络传输",
    "nsurlstoraged": "网络缓存",
    "apsd": "推送通知",
    "notificationd": "通知中心",
    "usernotificationsd": "通知投递",
    "cloudd": "iCloud 同步",
    "bird": "iCloud Drive",
    "fileproviderd": "文件提供者",
    "photoanalysisd": "照片分析",
    "mediaanalysisd": "媒体分析",
    "searchd": "Spotlight 索引",
    "spotlightd": "Spotlight",
    "duetexpertd": "智能调度",
    "dasd": "后台任务调度",
    "powerd": "电源管理",
    "thermalmonitord": "温度监控",
    "bluetoothd": "蓝牙",
    "wifid": "Wi-Fi",
    "mDNSResponder": "Bonjour / DNS",
    "configd": "网络配置",
    "symptomsd": "网络诊断",
    "networkserviceproxy": "网络代理",
    "trustd": "证书信任",
    "ocspd": "证书状态",
    "keybagd": "数据保护密钥",
    "MobileGestaltHelper": "设备信息",
    "lockdownd": "设备配对与激活",
    "usbmuxd": "USB 多路复用",
    "debugserver": "调试服务",
    "amfid": "代码签名校验",
    "sandboxd": "沙盒日志",
    "tccd": "隐私权限",
    "runningboardd": "应用生命周期",
    "assertiond": "后台断言",
    "frontboardd": "前台应用管理",
    "siriknowledged": "Siri 知识",
    "assistantd": "Siri",
    "parsecd": "搜索建议",
    "suggestd": "建议服务",
    "healthd": "健康数据",
    "mediasetupd": "媒体设置",
    "itunesstored": "App Store 购买",
    "appstored": "App Store",
    "storekitd": "StoreKit",
    "PassbookUIService": "钱包界面",
    "walletd": "钱包",
    "nfcd": "NFC",
    "identityservicesd": "iMessage 身份",
    "imagent": "iMessage",
    "callservicesd": "通话服务",
    "telephonyutilities": "电话工具",
    "voiced": "语音",
    "geod": "地图服务",
    "routined": "常去地点",
    "contextstored": "上下文存储",
    "biomesyncd": "Biome 同步",
    "gamecontrollerd": "游戏手柄",
    "accessoryd": "配件",
    "iapd": "外设协议",
    "kernel_task": "内核",
]

final class ProcessViewModel: ObservableObject {
    @Published var processes: [ProcessInfoItem] = []
    @Published var autoRefresh = true
    @Published var systemCPUPercent: Double = 0
    @Published var memoryUsed: Int64 = 0
    @Published var memoryTotal: Int64 = Int64(ProcessInfo.processInfo.physicalMemory)

    private var previousSystemTicks: (busy: UInt64, total: UInt64)?

    private var previousCPU: [Int32: UInt64] = [:]
    private var previousDate: Date?
    private var timer: Timer?
    private var appsByBundlePath: [(path: String, app: OwnerInfo)] = []

    func start() {
        DispatchQueue.global(qos: .userInitiated).async {
            let apps = AppService.installedApps()
            let pairs = apps.compactMap { app -> (String, OwnerInfo)? in
                guard let path = app.bundleURL?.path else { return nil }
                return (path, OwnerInfo(bundleID: app.bundleID, name: app.name, category: app.category))
            }
            .sorted { $0.0.count > $1.0.count }
            DispatchQueue.main.async {
                self.appsByBundlePath = pairs
                self.refresh()
                // Second sample shortly after so CPU% is meaningful immediately.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self.refresh() }
            }
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            guard let self, self.autoRefresh else { return }
            self.refresh()
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func updateSystemStats(_ stats: [String: NSNumber]) {
        let user = stats["cpuUser"]?.uint64Value ?? 0
        let system = stats["cpuSystem"]?.uint64Value ?? 0
        let idle = stats["cpuIdle"]?.uint64Value ?? 0
        let nice = stats["cpuNice"]?.uint64Value ?? 0
        let busy = user + system + nice
        let total = busy + idle
        if let prev = previousSystemTicks, total > prev.total {
            systemCPUPercent = Double(busy - prev.busy) / Double(total - prev.total) * 100
        }
        previousSystemTicks = (busy, total)
        if let used = stats["memUsed"]?.int64Value { memoryUsed = used }
        if let totalMem = stats["memTotal"]?.int64Value, totalMem > 0 { memoryTotal = totalMem }
    }

    func refresh(showToast: Bool = false) {
        DispatchQueue.global(qos: .userInitiated).async {
            let raw = JTProcessList()
            let stats = JTSystemStats()
            let now = Date()
            DispatchQueue.main.async {
                let elapsed = self.previousDate.map { now.timeIntervalSince($0) } ?? 0
                var items: [ProcessInfoItem] = raw.compactMap { dict in
                    guard let pid = (dict["pid"] as? NSNumber)?.int32Value else { return nil }
                    let cpuTime = (dict["cpuTime"] as? NSNumber)?.uint64Value ?? 0
                    var percent = 0.0
                    if elapsed > 0, let prev = self.previousCPU[pid], cpuTime >= prev {
                        percent = Double(cpuTime - prev) / 1_000_000_000.0 / elapsed * 100.0
                    }
                    let name = dict["name"] as? String ?? ""
                    let path = dict["path"] as? String ?? ""
                    let owner = self.appsByBundlePath.first { path.hasPrefix($0.path) }?.app
                    return ProcessInfoItem(
                        pid: pid,
                        ppid: (dict["ppid"] as? NSNumber)?.int32Value ?? 0,
                        uid: (dict["uid"] as? NSNumber)?.uint32Value ?? 0,
                        status: (dict["status"] as? NSNumber)?.int32Value ?? 0,
                        name: name,
                        path: path,
                        residentSize: (dict["residentSize"] as? NSNumber)?.int64Value ?? 0,
                        cpuTime: cpuTime,
                        startTime: Date(timeIntervalSince1970: (dict["startTime"] as? NSNumber)?.doubleValue ?? 0),
                        cpuPercent: min(percent, 999),
                        ownerApp: owner,
                        systemNote: owner == nil ? systemDaemonNotes[name] : nil
                    )
                }
                items.sort { $0.cpuPercent > $1.cpuPercent }
                self.updateSystemStats(stats)
                self.previousCPU = Dictionary(uniqueKeysWithValues: items.map { ($0.pid, $0.cpuTime) })
                self.previousDate = now
                self.processes = items
                if showToast {
                    ToastCenter.shared.show("已刷新 · 共 \(items.count) 个进程")
                }
            }
        }
    }
}

struct ProcessListView: View {
    @StateObject private var model = ProcessViewModel()
    @State private var search = ""
    @State private var sort: Sort = .cpu
    @State private var filter: Filter = .all
    @State private var selected: ProcessInfoItem?
    @State private var selecting = false
    @State private var selectedPIDs: Set<Int32> = []
    @State private var confirmBatchKill = false
    @State private var confirmCleanup = false

    enum Sort: String, CaseIterable {
        case cpu = "CPU↓"
        case memory = "内存↓"
    }

    enum Filter: String, CaseIterable {
        case all = "全部"
        case apps = "应用"
        case system = "系统"
    }

    private var filtered: [ProcessInfoItem] {
        var list = model.processes
        switch filter {
        case .apps: list = list.filter { $0.isAppProcess }
        case .system: list = list.filter { !$0.isAppProcess }
        case .all: break
        }
        if !search.isEmpty {
            list = list.filter {
                $0.name.localizedCaseInsensitiveContains(search)
                    || String($0.pid) == search
                    || $0.path.localizedCaseInsensitiveContains(search)
                    || $0.ownerText.localizedCaseInsensitiveContains(search)
            }
        }
        switch sort {
        case .cpu: list.sort { $0.cpuPercent > $1.cpuPercent }
        case .memory: list.sort { $0.residentSize > $1.residentSize }
        }
        return list
    }

    private var appCount: Int { model.processes.filter { $0.isAppProcess }.count }

    private var systemOverview: some View {
        VStack(spacing: 8) {
            UsageBar(
                label: "CPU",
                fraction: min(model.systemCPUPercent / 100, 1),
                text: String(format: "整机 %.1f%%", model.systemCPUPercent),
                color: model.systemCPUPercent > 80 ? .red : .teal,
                textWidth: 92
            )
            UsageBar(
                label: "内存",
                fraction: model.memoryTotal > 0 ? Double(model.memoryUsed) / Double(model.memoryTotal) : 0,
                text: "\(formatBytes(model.memoryUsed)) / \(formatBytes(model.memoryTotal))",
                color: .indigo,
                textWidth: 150
            )
        }
        .padding(.horizontal)
        .padding(.top, 10)
        .padding(.bottom, 2)
    }

    private var totalMemory: Int64 {
        Int64(ProcessInfo.processInfo.physicalMemory)
    }

    private var backgroundAppProcesses: [ProcessInfoItem] {
        model.processes.filter {
            $0.isAppProcess
                && $0.pid != ProcessInfo.processInfo.processIdentifier
                && !($0.ownerApp?.bundleID.hasPrefix("com.opa334.") ?? false)
        }
    }

    private var backgroundAppMemory: Int64 {
        backgroundAppProcesses.reduce(0) { $0 + $1.residentSize }
    }

    private var selectedMemory: Int64 {
        model.processes.filter { selectedPIDs.contains($0.pid) }.reduce(0) { $0 + $1.residentSize }
    }

    private var batchBar: some View {
        HStack(spacing: 14) {
            Text("已选 \(selectedPIDs.count) · \(formatBytes(selectedMemory))")
                .font(.footnote.weight(.medium))
            Spacer()
            Button("冻结") { batchSignal(17, verb: "冻结") }
                .disabled(selectedPIDs.isEmpty)
            Button("解冻") { batchSignal(19, verb: "解冻") }
                .disabled(selectedPIDs.isEmpty)
            Button("结束", role: .destructive) { confirmBatchKill = true }
                .disabled(selectedPIDs.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial)
    }

    private func batchSignal(_ signal: Int32, verb: String) {
        var done = 0
        var failed = 0
        let protectedPIDs = Set(model.processes.filter {
            protectedProcessNames.contains($0.name)
                || ($0.ownerApp?.bundleID.hasPrefix("com.opa334.") ?? false)
        }.map(\.pid))
        for pid in selectedPIDs where pid > 1
            && pid != ProcessInfo.processInfo.processIdentifier
            && !protectedPIDs.contains(pid) {
            var error: NSString?
            if JTKillProcess(pid, signal, &error) { done += 1 } else { failed += 1 }
        }
        ToastCenter.shared.show(failed == 0 ? "已\(verb) \(done) 个进程" : "\(verb) \(done) 个，失败 \(failed) 个")
        if signal == 15 {
            selectedPIDs.removeAll()
            selecting = false
        }
        model.refresh()
    }

    private func cleanupBackgroundApps() {
        var done = 0
        var failed = 0
        for proc in backgroundAppProcesses {
            var error: NSString?
            if JTKillProcess(proc.pid, 15, &error) { done += 1 } else { failed += 1 }
        }
        ToastCenter.shared.show(failed == 0 ? "已清理 \(done) 个后台应用" : "清理 \(done) 个，失败 \(failed) 个")
        model.refresh()
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                systemOverview
                Picker("筛选", selection: $filter) {
                    Text("全部 \(model.processes.count)").tag(Filter.all)
                    Text("应用 \(appCount)").tag(Filter.apps)
                    Text("系统 \(model.processes.count - appCount)").tag(Filter.system)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)

                List(filtered) { proc in
                    Button {
                        if selecting {
                            if selectedPIDs.contains(proc.pid) {
                                selectedPIDs.remove(proc.pid)
                            } else {
                                selectedPIDs.insert(proc.pid)
                            }
                        } else {
                            selected = proc
                        }
                    } label: {
                        HStack(spacing: 10) {
                            if selecting {
                                Image(systemName: selectedPIDs.contains(proc.pid) ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(selectedPIDs.contains(proc.pid) ? .teal : .secondary)
                                    .font(.title3)
                            }
                            ownerIcon(proc)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(proc.name.isEmpty ? "(无名)" : proc.name)
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    if proc.status == 4 {
                                        Text("已冻结")
                                            .font(.caption2.weight(.medium))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1)
                                            .background(Color.blue.opacity(0.15))
                                            .foregroundColor(.blue)
                                            .clipShape(Capsule())
                                    }
                                }
                                Text("\(proc.ownerText) · PID \(proc.pid)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(String(format: "%.1f%%", proc.cpuPercent))
                                    .font(.system(.footnote, design: .monospaced))
                                    .foregroundColor(proc.cpuPercent > 50 ? .red : .primary)
                                Text(proc.residentSize > 0 ? formatBytes(proc.residentSize) : "—")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.plain)
                .glassBackground()
                .safeAreaInset(edge: .bottom) {
                    if selecting {
                        batchBar
                    }
                }
            }
            .navigationTitle("进程")
            .searchable(text: $search, prompt: "名称、PID、应用或路径")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Picker("排序", selection: $sort) {
                        ForEach(Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 140)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 12) {
                        Menu {
                            Button {
                                model.refresh(showToast: true)
                            } label: {
                                Label("刷新", systemImage: "arrow.clockwise")
                            }
                            Button {
                                model.autoRefresh.toggle()
                                ToastCenter.shared.show(model.autoRefresh ? "自动刷新已开启（3 秒）" : "自动刷新已关闭")
                            } label: {
                                Label(model.autoRefresh ? "关闭自动刷新" : "开启自动刷新（3 秒）",
                                      systemImage: model.autoRefresh ? "pause.circle" : "arrow.triangle.2.circlepath")
                            }
                            Divider()
                            Button {
                                confirmCleanup = true
                            } label: {
                                Label("一键清理后台应用", systemImage: "wind")
                            }
                            Button {
                                selecting.toggle()
                                if !selecting { selectedPIDs.removeAll() }
                            } label: {
                                Label(selecting ? "退出多选" : "多选处理", systemImage: "checklist")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
            }
            .confirmationDialog("结束选中的 \(selectedPIDs.count) 个进程？", isPresented: $confirmBatchKill, titleVisibility: .visible) {
                Button("结束", role: .destructive) { batchSignal(15, verb: "结束") }
                Button("取消", role: .cancel) {}
            }
            .confirmationDialog("一键清理后台应用？", isPresented: $confirmCleanup, titleVisibility: .visible) {
                Button("清理", role: .destructive) { cleanupBackgroundApps() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("将结束除本应用外的全部应用进程（\(backgroundAppProcesses.count) 个，占用约 \(formatBytes(backgroundAppMemory))）。说明：iOS 后台应用内存多为挂起缓存，系统内存紧张时会自动回收，清理后重新打开应用会稍慢。")
            }
            .onAppear { model.start() }
            .onDisappear { model.stop() }
            .sheet(item: $selected) { proc in
                ProcessDetailView(proc: proc) {
                    model.refresh()
                }
            }
        }
    }

    @ViewBuilder
    private func ownerIcon(_ proc: ProcessInfoItem) -> some View {
        if let app = proc.ownerApp, let icon = AppService.icon(bundleID: app.bundleID) {
            Image(uiImage: icon)
                .resizable()
                .frame(width: 32, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 7))
        } else {
            Image(systemName: proc.isAppProcess ? "app" : "gearshape")
                .font(.title3)
                .frame(width: 32, height: 32)
                .foregroundColor(.secondary)
        }
    }
}

struct ProcessDetailView: View {
    let proc: ProcessInfoItem
    let onKilled: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var message: String?
    @State private var confirmSignal: Int32?

    private var isProtected: Bool {
        proc.pid <= 1
            || proc.pid == ProcessInfo.processInfo.processIdentifier
            || protectedProcessNames.contains(proc.name)
            || (proc.ownerApp?.bundleID.hasPrefix("com.opa334.") ?? false)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("信息") {
                    InfoRow(label: "名称", value: proc.name)
                    InfoRow(label: "归属", value: proc.ownerText)
                    if let app = proc.ownerApp {
                        InfoRow(label: "Bundle ID", value: app.bundleID, mono: true)
                    }
                    InfoRow(label: "PID", value: String(proc.pid), mono: true)
                    InfoRow(label: "父进程 PPID", value: String(proc.ppid), mono: true)
                    InfoRow(label: "用户", value: proc.userText)
                    InfoRow(label: "状态", value: proc.statusText)
                    InfoRow(label: "CPU 占用", value: String(format: "%.1f%%", proc.cpuPercent))
                    InfoRow(label: "内存", value: proc.residentSize > 0 ? formatBytes(proc.residentSize) : "不可读")
                    InfoRow(label: "启动时间", value: proc.startTime.formatted(date: .abbreviated, time: .standard))
                    if !proc.path.isEmpty {
                        InfoRow(label: "可执行路径", value: proc.path, mono: true)
                    }
                }

                Section {
                    Button {
                        signalDirect(17, verb: "冻结")
                    } label: {
                        Label("冻结进程（SIGSTOP）", systemImage: "pause.circle")
                    }
                    .disabled(isProtected || proc.status == 4)

                    Button {
                        signalDirect(19, verb: "解冻")
                    } label: {
                        Label("解冻进程（SIGCONT）", systemImage: "play.circle")
                    }
                    .disabled(isProtected || proc.status != 4)

                    Button {
                        confirmSignal = 15 // SIGTERM
                    } label: {
                        Label("结束进程（SIGTERM）", systemImage: "stop.circle")
                    }
                    .disabled(isProtected)

                    Button(role: .destructive) {
                        confirmSignal = 9 // SIGKILL
                    } label: {
                        Label("强制结束（SIGKILL）", systemImage: "xmark.octagon")
                    }
                    .disabled(isProtected)

                    if isProtected {
                        Text("该进程受保护，不可结束。")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    } else if proc.uid == 0 {
                        Text("root 进程可能因权限不足无法结束，失败时会显示原因。")
                            .font(.footnote)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle(proc.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .alert("确认结束进程？", isPresented: Binding(
                get: { confirmSignal != nil },
                set: { if !$0 { confirmSignal = nil } }
            )) {
                Button("取消", role: .cancel) { confirmSignal = nil }
                Button("结束", role: .destructive) {
                    if let signal = confirmSignal { kill(signal) }
                    confirmSignal = nil
                }
            } message: {
                Text("\(proc.name)（PID \(proc.pid)）将被结束。系统关键进程被结束后可能触发注销或重启。")
            }
            .alert("提示", isPresented: Binding(
                get: { message != nil },
                set: { if !$0 { message = nil } }
            )) {
                Button("好", role: .cancel) { message = nil }
            } message: {
                Text(message ?? "")
            }
        }
    }

    private func signalDirect(_ signal: Int32, verb: String) {
        var error: NSString?
        if JTKillProcess(proc.pid, signal, &error) {
            ToastCenter.shared.show("已\(verb) \(proc.name)")
            onKilled()
            dismiss()
        } else {
            message = "\(verb)失败：\(error as String? ?? "未知错误")"
        }
    }

    private func kill(_ signal: Int32) {
        var error: NSString?
        if JTKillProcess(proc.pid, signal, &error) {
            ToastCenter.shared.show("已结束 \(proc.name)（PID \(proc.pid)）")
            onKilled()
            dismiss()
        } else {
            message = "结束失败：\(error as String? ?? "未知错误")"
        }
    }
}


struct UsageBar: View {
    let label: String
    let fraction: Double
    let text: String
    let color: Color
    var textWidth: CGFloat = 62

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption2)
                .foregroundColor(.secondary)
                .frame(width: 28, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.15))
                    Capsule()
                        .fill(color)
                        .frame(width: max(geo.size.width * CGFloat(min(max(fraction, 0), 1)), fraction > 0 ? 3 : 0))
                }
            }
            .frame(height: 5)
            Text(text)
                .font(.system(.caption2, design: .monospaced))
                .foregroundColor(.secondary)
                .frame(width: textWidth, alignment: .trailing)
        }
    }
}

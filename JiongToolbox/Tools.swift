import SwiftUI
import UIKit
import UserNotifications

struct ToolsView: View {
    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        BatteryView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("电池详情")
                                Text("健康度、循环次数、电压电流与原始数据")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        } icon: {
                            Image(systemName: "battery.75")
                        }
                    }
                    NavigationLink {
                        QuickActionsView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("快捷操作")
                                Text("Respring、注销、重启用户空间、清角标等")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        } icon: {
                            Image(systemName: "bolt")
                        }
                    }
                }
            }
            .navigationTitle("工具")
        }
    }
}

// MARK: - Quick actions

enum QuickAction {
    static func killProcess(named name: String, signal: Int32 = 15) -> Bool {
        for dict in JTProcessList() {
            guard (dict["name"] as? String) == name,
                  let pid = (dict["pid"] as? NSNumber)?.int32Value
            else { continue }
            var error: NSString?
            return JTKillProcess(pid, signal, &error)
        }
        return false
    }

    static func rebuildIconCache() -> Bool {
        guard let cls = NSClassFromString("LSApplicationWorkspace") as? NSObject.Type else { return false }
        let defaultSel = NSSelectorFromString("defaultWorkspace")
        guard cls.responds(to: defaultSel),
              let ws = cls.perform(defaultSel)?.takeUnretainedValue() as? NSObject
        else { return false }
        let sel = NSSelectorFromString("_LSPrivateRebuildApplicationDatabasesForSystemApps:internal:user:")
        guard ws.responds(to: sel),
              let method = class_getInstanceMethod(type(of: ws), sel)
        else { return false }
        typealias RebuildFunc = @convention(c) (AnyObject, Selector, Bool, Bool, Bool) -> Void
        let imp = method_getImplementation(method)
        let fn = unsafeBitCast(imp, to: RebuildFunc.self)
        fn(ws, sel, true, true, true)
        return true
    }
}

struct QuickActionsView: View {
    @State private var confirm: Action?
    @State private var message: String?
    @State private var busy = false

    enum Action: String, Identifiable {
        case respring = "Respring"
        case logout = "注销"
        case userspace = "重启用户空间"
        case audio = "重启音频服务"
        var id: String { rawValue }

        var detail: String {
            switch self {
            case .respring:
                return "重启 SpringBoard 桌面，屏幕会黑一下回到锁屏，未保存的内容可能丢失。"
            case .logout:
                return "重启 backboardd（触摸与显示服务），效果类似注销后重新登录，屏幕会黑一下。"
            case .userspace:
                return "通过 launchctl 重启全部用户空间服务，比 Respring 更彻底。无 root 时可能因权限不足失败，失败会如实提示。"
            case .audio:
                return "重启 mediaserverd，解决无声、音频路由异常等问题，正在播放的声音会中断。"
            }
        }
    }

    var body: some View {
        List {
            Section("桌面与系统") {
                actionRow(.respring, icon: "arrow.triangle.2.circlepath",
                          subtitle: "重启 SpringBoard 桌面")
                actionRow(.logout, icon: "rectangle.portrait.and.arrow.right",
                          subtitle: "重启 backboardd，回到锁屏")
                actionRow(.userspace, icon: "power",
                          subtitle: "launchctl reboot userspace")
                Button {
                    runRebuildIconCache()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("刷新图标缓存").foregroundColor(.primary)
                            Text("重建 LaunchServices 数据库，之后建议 Respring")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    } icon: {
                        Image(systemName: "app.badge")
                    }
                }
                .disabled(busy)
            }

            Section("清理") {
                Button {
                    clearBadge()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("一键清角标").foregroundColor(.primary)
                            Text("清除本应用角标与已送达通知（系统不允许清其他应用角标）")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    } icon: {
                        Image(systemName: "bell.slash")
                    }
                }
                Button {
                    clearOwnCache()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("清理本应用缓存").foregroundColor(.primary)
                            Text("删除系统工具箱自身的缓存与临时文件")
                                .font(.caption).foregroundColor(.secondary)
                        }
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
                actionRow(.audio, icon: "speaker.wave.2",
                          subtitle: "重启 mediaserverd 音频服务")
            }

            if busy {
                Section {
                    HStack {
                        ProgressView()
                        Text("执行中…").foregroundColor(.secondary)
                    }
                }
            }
        }
        .navigationTitle("快捷操作")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            confirm.map { "确认\($0.rawValue)？" } ?? "",
            isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }),
            titleVisibility: .visible
        ) {
            Button("执行", role: .destructive) {
                if let action = confirm { run(action) }
                confirm = nil
            }
            Button("取消", role: .cancel) { confirm = nil }
        } message: {
            Text(confirm?.detail ?? "")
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

    private func actionRow(_ action: Action, icon: String, subtitle: String) -> some View {
        Button {
            confirm = action
        } label: {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(action.rawValue).foregroundColor(.primary)
                    Text(subtitle).font(.caption).foregroundColor(.secondary)
                }
            } icon: {
                Image(systemName: icon)
            }
        }
        .disabled(busy)
    }

    private func run(_ action: Action) {
        switch action {
        case .respring:
            if QuickAction.killProcess(named: "SpringBoard") {
                ToastCenter.shared.show("正在 Respring…")
            } else {
                message = "Respring 失败：找不到 SpringBoard 或权限不足"
            }
        case .logout:
            if QuickAction.killProcess(named: "backboardd") {
                ToastCenter.shared.show("正在注销…")
            } else {
                message = "注销失败：找不到 backboardd 或权限不足"
            }
        case .audio:
            if QuickAction.killProcess(named: "mediaserverd") {
                ToastCenter.shared.show("音频服务已重启")
            } else {
                message = "重启音频失败：找不到 mediaserverd 或权限不足"
            }
        case .userspace:
            busy = true
            DispatchQueue.global(qos: .userInitiated).async {
                let code = JTSpawnAndWait("/bin/launchctl", ["reboot", "userspace"])
                DispatchQueue.main.async {
                    busy = false
                    if code == 0 {
                        ToastCenter.shared.show("正在重启用户空间…")
                    } else {
                        message = "重启用户空间失败（launchctl 退出码 \(code)），无 root 时通常权限不足。可以改用 Respring 或注销。"
                    }
                }
            }
        }
    }

    private func runRebuildIconCache() {
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let ok = QuickAction.rebuildIconCache()
            DispatchQueue.main.async {
                busy = false
                if ok {
                    ToastCenter.shared.show("图标缓存已刷新，建议 Respring 生效")
                } else {
                    message = "刷新图标缓存失败：接口不可用"
                }
            }
        }
    }

    private func clearBadge() {
        UIApplication.shared.applicationIconBadgeNumber = 0
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        center.setBadgeCount(0) { _ in }
        ToastCenter.shared.show("角标已清除")
    }

    private func clearOwnCache() {
        let fm = FileManager.default
        var freed: Int64 = 0
        if let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first {
            freed += directorySize(caches)
            if let items = try? fm.contentsOfDirectory(at: caches, includingPropertiesForKeys: nil) {
                for item in items { try? fm.removeItem(at: item) }
            }
        }
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
        freed += directorySize(tmp)
        if let items = try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) {
            for item in items { try? fm.removeItem(at: item) }
        }
        ToastCenter.shared.show("缓存已清理 · 释放 \(formatBytes(freed))")
    }
}

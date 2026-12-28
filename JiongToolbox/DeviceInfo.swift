import SwiftUI
import UIKit

struct DeviceInfoView: View {
    @State private var rows: [(section: String, items: [(String, String)])] = []

    var body: some View {
        NavigationStack {
            List {
                ForEach(rows, id: \.section) { group in
                    Section(group.section) {
                        ForEach(group.items, id: \.0) { item in
                            InfoRow(label: item.0, value: item.1, mono: true)
                        }
                    }
                }
            }
            .glassBackground()
            .navigationTitle("设备信息")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        copyToPasteboard(allText)
                        ToastCenter.shared.show("全部设备信息已复制")
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                }
            }
            .onAppear { if rows.isEmpty { rows = Self.collect() } }
        }
    }

    private var allText: String {
        rows.map { group in
            ([group.section] + group.items.map { "\($0.0): \($0.1)" }).joined(separator: "\n")
        }
        .joined(separator: "\n\n")
    }

    // MARK: - Collection

    private static func mg(_ key: String) -> String? {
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

    private static func collect() -> [(String, [(String, String)])] {
        let device = UIDevice.current
        var result: [(String, [(String, String)])] = []

        func section(_ title: String, _ candidates: [(String, String?)]) {
            let items = candidates.compactMap { pair -> (String, String)? in
                guard let value = pair.1, !value.isEmpty else { return nil }
                return (pair.0, value)
            }
            if !items.isEmpty { result.append((title, items)) }
        }

        let productType = mg("ProductType") ?? JTSysctlString("hw.machine")
        section("机型", [
            ("设备名称", device.name),
            ("型号", productType.flatMap { modelName(for: $0) } ?? productType),
            ("ProductType", productType),
            ("型号号码", mg("ModelNumber")),
            ("销售地区", mg("RegionInfo")),
            ("机身颜色", mg("DeviceColor") ?? mg("HWModelStr")),
            ("主板型号", mg("HardwarePlatform")),
            ("Board ID", mg("BoardId")),
            ("Chip ID", mg("ChipID")),
            ("CPU 架构", mg("CPUArchitecture")),
        ])

        var ecid: String?
        if let raw = JTMobileGestaltValue("UniqueChipID") as? NSNumber {
            ecid = String(format: "0x%llX (%lld)", raw.int64Value, raw.int64Value)
        }
        section("标识（点按复制）", [
            ("序列号", mg("SerialNumber")),
            ("UDID", mg("UniqueDeviceID")),
            ("ECID", ecid),
            ("IMEI", mg("InternationalMobileEquipmentIdentity")),
            ("IMEI 2", mg("InternationalMobileEquipmentIdentity2")),
            ("ICCID", mg("IntegratedCircuitCardIdentity")),
            ("MEID", mg("MobileEquipmentIdentifier")),
            ("Wi-Fi MAC", mg("WifiAddress")),
            ("蓝牙 MAC", mg("BluetoothAddress")),
            ("以太网 MAC", mg("EthernetMacAddress")),
            ("MLB 序列号", mg("MLBSerialNumber")),
            ("IDFV", device.identifierForVendor?.uuidString),
        ])

        let uptime = ProcessInfo.processInfo.systemUptime
        let bootDate = Date().addingTimeInterval(-uptime)
        section("系统", [
            ("iOS 版本", "\(device.systemVersion) (\(mg("BuildVersion") ?? "?"))"),
            ("内核", JTSysctlString("kern.osrelease")),
            ("内核版本", JTSysctlString("kern.version")?.components(separatedBy: "\n").first),
            ("主机名", ProcessInfo.processInfo.hostName),
            ("开机时间", bootDate.formatted(date: .abbreviated, time: .standard)),
            ("已运行", formatUptime(uptime)),
            ("时区", TimeZone.current.identifier),
            ("语言", Locale.current.identifier),
        ])

        let screen = UIScreen.main
        let pixelWidth = Int(screen.bounds.width * screen.scale)
        let pixelHeight = Int(screen.bounds.height * screen.scale)
        section("硬件", [
            ("物理内存", formatBytes(Int64(ProcessInfo.processInfo.physicalMemory))),
            ("CPU 核心", "\(ProcessInfo.processInfo.processorCount)（活跃 \(ProcessInfo.processInfo.activeProcessorCount)）"),
            ("屏幕", "\(pixelWidth)×\(pixelHeight) @\(Int(screen.scale))x"),
            ("最大刷新率", "\(screen.maximumFramesPerSecond) Hz"),
            ("存储总量", storageText(total: true)),
            ("存储可用", storageText(total: false)),
            ("基带版本", mg("BasebandVersion")),
            ("基带序列号", mg("BasebandSerialNumber")),
        ])

        return result
    }

    private static func storageText(total: Bool) -> String? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        guard let values = try? url.resourceValues(
            forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        ) else { return nil }
        if total {
            return values.volumeTotalCapacity.map { formatBytes(Int64($0)) }
        }
        return values.volumeAvailableCapacityForImportantUsage.map { formatBytes($0) }
    }

    private static func formatUptime(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        return "\(total / 86400) 天 \((total % 86400) / 3600) 小时 \((total % 3600) / 60) 分"
    }

    private static func modelName(for productType: String) -> String? {
        let map: [String: String] = [
            "iPhone10,3": "iPhone X", "iPhone10,6": "iPhone X",
            "iPhone11,2": "iPhone XS", "iPhone11,4": "iPhone XS Max",
            "iPhone11,6": "iPhone XS Max", "iPhone11,8": "iPhone XR",
            "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro",
            "iPhone12,5": "iPhone 11 Pro Max", "iPhone12,8": "iPhone SE (2nd)",
            "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12",
            "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
            "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
            "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13",
            "iPhone14,6": "iPhone SE (3rd)",
            "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus",
            "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
            "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus",
            "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
            "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max",
            "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus",
        ]
        return map[productType]
    }
}

# 系统工具箱 (Tool-Box)

TrollStore 特权工具 App，iOS 16+，SwiftUI。

## 功能

- **应用管理**：已装应用列表（用户/系统筛选、搜索、图标、版本），详情含 Bundle ID、Team ID、本体/数据大小、Bundle 与数据容器路径；打开应用、清理缓存（Library/Caches + tmp）、备份数据容器、备份导出分享、从备份恢复。
- **进程管理**：全部进程列表，CPU% / 内存 / 名称 / PID 排序，3 秒自动刷新；详情含 PPID、用户、状态、启动时间、可执行路径；SIGTERM / SIGKILL 结束进程（root 进程可能权限不足）。
- **电池详情**：电量环、健康度、循环次数、设计/满充/当前容量、电压、电流、功率、温度、充电器功率、预计充满/剩余时间，以及 AppleSmartBattery 全部原始数据。
- **设备信息**：机型、序列号、UDID、ECID、IMEI、ICCID、Wi-Fi/蓝牙 MAC、MLB 序列号、iOS/内核版本、开机时间、内存、CPU、屏幕、存储、基带。点按任意一行复制，右上角复制全部。

## 构建

GitHub Actions（macos-14）自动构建：XcodeGen 生成工程 → xcodebuild 未签名编译 →
ldid 以 `JiongToolbox/Entitlements.plist` 伪签名 → 打包 `ToolBox.ipa` 并发布 Release。

App Icon 以 base64 存在 `scripts/icon-1024.png.b64`（构建时还原），
源图由 `scripts/make_icon.py` 生成。

## 安装

下载 Release 里的 `ToolBox.ipa`，用巨魔商店安装。普通侧载无特权 entitlements，
应用列表、电池原始数据、设备标识等功能将不可用。

## License

MITNC-1.1 (MIT + No Capture) — see [LICENSE](LICENSE).

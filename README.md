# Tool-Box

<p align="center"><strong>简体中文</strong> | <a href="README.en.md">English</a></p>


一款面向 iOS 16、为 [TrollStore（巨魔商店）](https://github.com/opa334/TrollStore)
打造的系统工具箱。借助私有 API 与巨魔权限，提供应用管理、进程查看、
电池与设备信息、网络工具等普通 App Store 应用无法实现的功能。

## 功能

- **应用管理** — 用户 / 巨魔 / 系统分类与识别、搜索、应用详情
  （本体与数据大小、路径、权限、Info.plist）、清缓存 / 清全部数据、
  数据备份与恢复（巨魔本体与本应用受保护，不可清数据）。
- **进程管理** — 顶部整机 CPU / 内存进度条，进程按内存降序，归属标签
  （应用 / 巨魔 / 系统守护进程中文说明），多选冻结 / 解冻 / 结束，
  一键清理后台应用。关键系统进程受保护。
- **设备信息** — 型号、芯片、序列号、UDID、存储、网络接口等。
- **电池** — 健康度、循环次数、设计容量与当前容量、温度、电压、
  充电状态，以及每 30 分钟采样的历史曲线。
- **网络工具箱** — 批量 TCP 连接延迟测试、DNS 查询（IPv4/IPv6）、
  HTTP 延迟测试。
- **存储分析** — 已安装应用按总大小排行，本体 / 数据分开显示。
- **快捷操作** — Respring、注销、重启用户空间。
- **外观** — 默认深色模式，可在工具页切换浅色 / 跟随系统；
  悬浮胶囊底部菜单。

## 安装

从最新 [Release](https://github.com/Jiong-Vip/TrollStore-Tool-Box/releases)
下载 `ToolBox.ipa`，用巨魔商店安装。普通侧载没有所需权限，
大部分功能无法工作。

## 构建

GitHub Actions（`.github/workflows/build-ipa.yml`）在 macOS runner 上
构建：XcodeGen 由 `project.yml` 生成工程，无签名编译后用 ldid 以
`JiongToolbox/Entitlements.plist` 伪签名，打包为 `ToolBox.ipa`
并发布 Release。

## 联系方式

问题与反馈可通过 Telegram 双向机器人联系：[@Drzo_Talk_Bot](https://t.me/Drzo_Talk_Bot)
（消息会转发给我本人；请勿发送密码、Token 等敏感信息。回复不保证时效。）

## 免责声明

- 本项目**与 Apple Inc. 无任何关联，未获其认可或赞助**。
  Apple、iOS、iPhone 为 Apple Inc. 的商标。
- 本软件使用私有 API 与提升权限，仅供个人学习与研究使用。
- 清数据、结束进程、Respring、重启用户空间等操作可能造成
  数据丢失或系统不稳定。**使用风险自负**，作者不对设备、数据或
  巨魔安装的任何损坏负责。
- 请勿使用本软件违反 Apple 条款、当地法律或他人权益。

## 协议

[MITNC-1.1](LICENSE)（MIT + No Capture）。源码可见，非 OSI 开源协议。

# OnAgents 架构基建核查

2026-12-28 · 0.6.0 · 基线 `90df5aa` · 核查范围为生产代码、独立源码包和可重复的故障测试

**结论**　独立 Harness 和 Linux 局域网一对一协作已跑通。[M3 分布式](validation.md#m3-分布式)尚未完成。三台 Host 能关联、直接发件、经本机批准推理并回传结果。它们各自拥有工作区，另一台设备还不能接续同一个群任务。六端共享 Rust 核心已编译，六端应用的交付进度不同。

## 最影响产品目标的缺口

| 优先级 | 现在会遇到什么 | 缺少的基础能力与验收标准 |
| --- | --- | --- |
| 先做 | 用户需要在特定设备上打开本机工作台。安装在另一台设备上的纯客户端不能接入 | 为独立客户端建立单独的配对身份、权限和会话恢复。先允许一台无本地 Harness 的客户端读取获准的设备状态，验证断线重连、撤销即拒绝、未授权时无内容。保留本机 IPC 的调用者限制 |
| 先做 | 成员、私信和本机小组有各自的身份与历史，无法将同一个群任务分派到另一台 Host | 区分长期成员身份与临时开放地址。实现固定群协调器持久化、事件序号、命令去重、版本检查和断线补齐。用两台 Host 和一个纯客户端验证只提交一次、各端顺序一致、旧身份重连不复活 |
| 跨设备开放资料前 | 目前只有本机可以批准本机文件，远端文本推理无文件能力 | 由资料源核验发起身份、清单版本、范围、用途、有效期和撤销。测试离线期间撤销、权限重新授予、旧队列回放和过期证据不外发。详见[审批与撤销](protocol.md) |
| 承载真实个人数据前 | 管理设备离线会暂停新协作，丢失私钥可能需要重建空间 | 接入系统密钥库，演练受保护的备份、恢复、轮换和遗失设备撤销。证明旧身份无法重连。补齐不含正文或密钥的诊断及跨系统发布验证 |

建议下一轮保持业务功能暂停。用同一个最小场景检查基础层，A 管理空间，B 执行，C 只运行客户端。先证明 C 的身份和授权边界，然后验证 B 的执行记录在 A 或 C 重连后可查，最后开放跨设备资料。当前实测的 C 仍是带有自己 Harness 的完整 Linux 节点。

## 实际运行路径

```mermaid
flowchart TB
    UI["Flutter 工作台"] --> SDK["纯 Dart 客户端 SDK"]
    SDK --> P["平台适配器"]
    P -->|Linux 本机套接字| H["Linux Host 进程"]
    P -->|Android Binder| M["私有 :harness 服务进程"]
    M -->|JNI 与 C ABI| BR["本机协议桥"]
    H --> BR
    BR --> R["Rust Harness"]
    R --> S["调度、会话、权限与模型调用约定"]
    S -->|仓库接口| W[("本机工作区")]
    H -->|仅提交获准调用| I["隔离推理进程"]
    H --> N["可选 QUIC 适配器"]
    N --> K["集群规则与收件箱"]
    K -->|独立仓库接口| D[("本机信任库")]
    N <-->|身份、目录与在线状态| A["管理 Host"]
    N <-->|授权文本、回执与已分享结果| B["另一台 Host"]
```

同名模块在各进程内分别装配，图中共享的是库代码。每台设备有自己的数据目录和写入者。Linux 上的 Host 负责启动和取消推理进程。网络层只能交出已记录为获准的文本任务，执行入口在[受信宿主](../apps/host/src/desktop/service.rs)。这条路径不携带本机工具、资料、历史或动态表单。

| 领域 | 实现证据 | 当前边界 |
| --- | --- | --- |
| 运行时独立性 | [runtime](../crates/runtime/src/lib.rs)、[仓库接口](../crates/scheduler/src/repository.rs)、[无界面接入测试](../tests/embedded/harness.rs) | 运行时、桥和集群规则可单独构建。SQLite、网络、推理后端由宿主装配。启动无 Bun、TypeScript、Wasm 或第三方智能体依赖 |
| 进程与单例 | [Linux 入口](../apps/host/src/desktop/mod.rs)、[客户端唤回](../apps/client/linux/runner/my_application.cc)、[Android 生命周期](mobile.md) | 以同一操作系统用户为范围。Linux 同用户 IPC、独占写锁、自动连接或启动，关闭 UI 后可继续执行。Android 服务受系统回收约束 |
| 运行循环 | [调度决策](../crates/scheduler/src/agent_loop.rs)、[执行凭据](../crates/runtime/src/run.rs)、[单次文本执行](../crates/runtime/src/isolated.rs) | 本机与远端共用一个执行位置。本机任务累计最多 12 次调用和 15 分钟执行时间。支持等待用户、恢复、取消、拒绝迟到回调。当前只支持受限流程 |
| 会话与压缩 | [事件存储](../crates/storage/src/sessions.rs)、[上下文选取](../crates/memory/src/lib.rs) | 按完整问答对选取近期内容和较早节选，可从原文重建。节选可能丢细节。远端收件箱没有写入本机群史的权限 |
| 自定义交互 | [UI 协议](../protocols/agent_ui.proto)、[校验](../crates/core/src/agent_ui.rs)、[渲染](../packages/chat/lib/src/surface.dart) | 6 类字段，每次最多 6 个字段和 3 个动作。校验表单身份和回答，文件审批走独立路径。模型不能下发任意代码，结构合法也不保证提问合理 |
| 智能体与群 | [成员映射](../crates/core/src/agents.rs)、[Team 结构](../protocols/local.proto)、[本机协作](../crates/scheduler/src/collaboration.rs) | 一个主成员和小组内固定的资料、审校、编辑职责。每台最多同时开放 4 位。任意编组、跨组复用和跨设备群尚未接入 |
| 身份与发现 | [本机设备](../crates/storage/src/device.rs)、[发现](../crates/network/src/lib.rs)、[成员身份](../crates/cluster/src/lib.rs) | 本机设备 ID、临时发现标识与配对证书指纹用途不同。UDP 47718 限时发现不能授予信任。加入空间要核对指纹并由管理设备确认 |
| 多 Host 与投递 | [QUIC](../crates/network/src/links)、[邮箱](../crates/cluster/src/mailbox)、[协议](../protocols/hosts.proto) | 每空间最多 16 台，含管理设备。可信 IPv4 局域网内 UDP 47719 直连，管理设备提供认证目录。按投递 ID 在有效期内去重，崩溃中的推理不自动重跑。没有跨机原子提交保证 |
| 存储与隐私 | [工作区](../crates/storage/src/lib.rs)、[独立信任库](../crates/storage/src/hosts.rs) | 事务、迁移、历史和独占写锁已实现。Linux 用私有目录和 `0600` 文件权限保护信任库。私钥和正文无额外静态加密，复制该库可能同时复制设备身份 |

**无公网时**　用户自己的任意一台合适的 Linux Host 可以承担管理职责，B 和 C 间的正文不经 A 转发。A 不可达时本机工作可继续，已经开始的计算可在本机收尾。缓存目录不能授权新的投递或领取。跨公网穿透、中继和管理权自动切换没有交付。生产工作台不接入[模拟 WSS](../examples/demo/README.md)。

## 六端证据

本轮用 [check_portable.sh](../tool/check_portable.sh) 构建六个目标上的 `runtime`、`bridge` 和 `cluster`。表中分别列出已取得的更高层证据。客户端实际选择传输方式的入口在 [foreground.dart](../packages/platform/lib/src/foreground.dart) 和 [native.dart](../packages/platform/lib/native.dart)。

| 平台 | 已核验 | 未覆盖 |
| --- | --- | --- |
| Linux x86-64 | 重新打包 Flutter 工作台和独立 Host。X11 有无 D-Bus、8 次并发启动、唤回、冻结、强退、恢复和真实推理通过。三个独立网络命名空间完成互联 | 多台物理机、Wayland 唤回、不同路由器、多网卡和长期休眠 |
| Android ARM64 | 网络适配器与存储交叉编译，NDK 28.2 链接 ARM64 测试程序。本轮复核现有三种 ABI 的 APK、编译后通道和独立服务清单。[此前两台 x86-64 模拟器](mobile.md#060-双进程验证记录)验证进程故障与单写入者 | [后续 x64 模拟器](mobile.md#手机连接两台电脑)已控制两台 Linux Host，本地推理、ARM64 真机网络和系统回收仍待验证 |
| Windows x64 | [Wine 下的 Windows 实测](windows.md)覆盖 Flutter 窗口、命名管道、独立进程、DPAPI、崩溃恢复和两台 Linux Host 联测 | Visual Studio 构建、跨会话、Windows 真机登录、签名与升级 |
| macOS ARM64 | ARM64 和 x86-64 完整 Host 交叉类型检查，长路径 IPC 在 Linux 实测，签名顺序、通用包与权限脚本测试通过 | Mac 沙箱内服务启动、系统浏览器、签名安装与运行 |
| iOS ARM64 | [Swift 生产队列](mobile.md#ios-构建和验收)在 Linux 连接 Rust，设备和模拟器静态库的 C ABI 导出及调用已核验 | Xcode 链接、签名、真机授权、系统挂起与恢复 |
| 鸿蒙 ARM64 | [OpenHarmony 未签名 HAP](ohos.md) 包含 ArkTS、Flutter AOT、N-API、Rust 与 SQLite。生产桥接在 Linux 联测两台 Host | 商业 SDK、真机系统存储和回环授权、进程约束、应用签名 |

## 本轮修复和回归

| 基线可复现的问题 | 修复后的行为 | 证据 |
| --- | --- | --- |
| 已核验撤销，但 SQLite 拒绝事务时旧推理继续 | 立即停止对应推理，拒绝迟到回调和新协作，保留最后提交的目录。继续轮询，存储恢复后补写并重新核验 | `1e2038e` · [独立状态测试](../crates/network/src/links/tests/delivery/retirement.rs)和[实际进程故障注入](../tests/integration/host_faults.dart) |
| 收到有效撤回或任务已到期，写入失败时仍显示运行中 | 先停止计算。发送方在接收端补写前仍显示撤回中，补写后才收到确认。到期情况通过推进测试时钟验证 | `bfcf8f7` · [失效处理](../crates/network/src/links/reconcile.rs)和[三机撤回测试](../tests/integration/delivery_smoke.dart) |
| 开放中的成员换到无路由地址后等待超过 15 秒，再试仍被拒 | 先检查出站网卡，保留现有监听。已发起的探测有 7 秒上限，失败后回退，恢复原地址的认证 | `8ad4b7f` · [超时和恢复测试](../crates/network/src/links/tests/delivery/listener.rs) |
| UDP 端口被占时显示开放成功，目录连接随后丢失 | 首次开放先取得监听再提交，失败保留原连接。重启时已开放的成员在端口可用后恢复 | `8ad4b7f` · [隔离网络占用真实端口](../tests/integration/delivery_smoke.dart) |
| 6 项同秒批准，原领取顺序为 1、2、6、5、4、3 | 按接收端本地批准顺序领取可达请求，重启保留。旧库中无批准序号的记录先按原规则处理 | `be9434b` · [顺序、升级和损坏校验](../crates/cluster/src/mailbox/tests.rs) |
| 新增排序字段后，原始 0.6.0 程序拒绝读取排队记录 | 排序信息与旧版收件箱分表保存，旧版仍可读取和写入。拒绝写入排序记录时，批准操作一并回滚 | `733a7e1` · [兼容存储](../crates/storage/src/hosts.rs)和[新旧程序交替读写](../tests/integration/delivery_smoke.dart) |

**仍有边界**　本机与网络协议未变化。原始 0.6.0 程序写回收件箱后无法保留新排序，沿用[旧记录的顺序](delivery.md#收件箱升级)。已核验的撤销在内存中先行生效。若补写成功前整个 Host 崩溃，未提交的成员变更仍要重新从管理设备取得。

## 怎么复核

| 入口 | 本轮结果 |
| --- | --- |
| [主检查](../tool/check.sh) | Rust 130 项、Dart 和 Flutter 133 项、[架构反例](../tool/test_architecture.py) 5 项通过。另行运行默认跳过的组播回环 1 项。核对 Protobuf 生成结果和 Rust 与 Dart 的互操作 |
| [架构边界](../tool/check_architecture.py) | `81611dd` 增加未登记 Rust 和 Dart 模块、聊天层直接创建原生通道、Android 多任务和 UI 直接构造服务端点的检查。临时副本中的 5 个违规样例在修复前均漏过，修复后逐项拒绝 |
| [独立打包](../tool/build_harness.py) | 两个全新工作区分别通过 68 和 95 项测试，后者含可选网络适配器。两者都通过移动 C ABI 测试。与主检查存在重复，不累计 |
| [Linux 本机](../apps/host/README.md) | 启用推理特性的 release 测试 8 项通过。隔离网络、导入 Qwen3-1.7B 后进行四轮验收，一轮压缩，重启后保留 20 条事件和首轮原文 |
| [三机直连](delivery.md#如何复验) | 0.5 逐台升级后身份保持。阻断 B 到 C 时没有经 A 转发。接收端 UI 冻结时推理完成，强退后仍能收件。结果经审核后才向 B 公开。写入故障时停止实际推理子进程，恢复并重启后撤销仍有效 |
| [移动接口](../tool/check_mobile_targets.sh) | 设备和模拟器符号匹配与 Android 通道测试见上表。没有将交叉编译、模拟器或测试引擎记作真机验收 |

基线 `90df5aa` 只提供本地检查脚本。后续版本已增加 [macOS 持续集成](../.github/workflows/check.yml)，最新证据见[七阶段记录](roadmap.md)。静态检查依赖清单、解析后的依赖图和典型源码写法，不能证明任意代码都遵守进程隔离。应保留运行时故障测试，并按[分布式与发布标准](validation.md)补齐跨物理设备、身份恢复和原生应用验收。

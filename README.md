# OnAgents

用自己的电脑和手机，组建一支个人智能体团队。在群里说出目标，成员之间可以提问、分工、互相审阅，最后交付一份可追溯的成果。

查看[七阶段图文手册](docs/progress.html)、[复验步骤](docs/roadmap.md)和[签名升级记录](docs/release.md)。运行 `python3 tool/build_progress.py` 可将截图和清单打包为独立的 `dist/OnAgents-Seven-Stages.html`。修改待办或客户端版本后，使用 `python3 tool/build_progress.py --sync` 一并更新两份 HTML 的计数、版本和「更新记录」。点击版本可查看对应阶段的验证方法与实测截图。点击手册首页数字可按状态查看事项，阶段链接可直接定位对应待办。勾选后，手册会同步显示本机进度，随时可切回构建时的验收数字。切回构建进度后，点数字进入只读清单，选择「我的勾选」可继续更新自己的记录。安装 Playwright 与 Chromium 后可用 `python3 tool/check_progress_ui.py` 验证离线操作与跨窗口同步。

下载[开发待办与验收清单](docs/todo.html)，用浏览器打开即可按阶段、优先级、模块和状态筛选。勾选进度保存在本机，换设备时可用「保存副本」导出完整清单。

**打开 OnAgents，使用 GitHub 登录。** 启动页显示本机 Harness 状态。登录后，在 Agents 下按设备查看智能体和在线状态，点击智能体进入私聊，或从 Groups 选择不同设备上的智能体建群。右上角齿轮打开智能体设置，左下角可以管理账户、设备和模型。查看[工作台截图和使用说明](docs/workspace.md)。

![GitHub 登录与本机 Harness 状态](docs/screenshots/github-login.png)

同账号设备和智能体会直接出现在日常工作台；私聊和群聊无需另开跨设备页面。若要允许已配对设备发起额外的协作请求，可在「设置 → 数据与隐私 → 资料与授权」管理开放范围。任务执行、资料读取和结果回传仍保留各自的确认边界。GitHub 登录与恢复需要联网，Linux 设备之间的局域网投递不需要额外中转服务器。

![三台独立 Host 的智能体与在线状态](docs/screenshots/workspace-hosts.png)

## 下载客户端构建

[Build clients](https://github.com/looopmax/OnAgents/actions/workflows/packages.yml) 在推送到 `main`、推送 `v*` 标签或手动运行时并行构建。打开对应运行，在 **Artifacts** 下载成功任务的产物，保留 7 天。下载后先解开 Actions 外层压缩包。

| 目标 | 产物与用途 |
| --- | --- |
| macos | 临时签名的 Mac 应用 ZIP |
| windows | x64 ZIP，解压后保留相邻的 Host 和运行库 |
| linux | x64 tar.gz，解压后运行 `OnAgents/onagents` |
| android | 临时开发签名的预览 APK，通常选择 arm64-v8a。不同运行的证书可能不同，不能保证覆盖升级 |
| ios-simulator | Debug 模拟器包，解压后通过 Xcode 模拟器安装 |
| ios | 未签名的设备 Release 构建，只供检查，不能直接安装 |

### iOS 自动发布

候选包构建不使用分发密钥。[TestFlight 发布](https://github.com/looopmax/OnAgents/actions/workflows/testflight.yml) 单独运行。启用后，推送到 `main` 的最新提交通过 OnAgents checks 时，Xcode 自动归档、签名并上传 App Store Connect。其他平台的构建互不阻塞。手动运行默认仅导出验证，勾选 `upload` 才上传。Apple 处理完成后，在 [TestFlight](https://developer.apple.com/testflight/) 查看构建和测试组。此流程不提交 App Store 审核。

将 GitHub 环境 `testflight` 限定在 `main`，配置环境密钥 `APPLE_TEAM_ID`、`ASC_KEY_ID`、`ASC_ISSUER_ID` 和 `ASC_PRIVATE_KEY`（原始多行 p8）。确认团队拥有 `dev.looopmax.onagents`、应用记录、自动签名与上传权限。手动验证成功后，将仓库变量 `TESTFLIGHT_ENABLED` 设置为 `true`。设成 `false` 可暂停自动上传。

## 从本地启动

本轮由 macOS 执行任务，iPhone 与 iPad 作为前台控制端。安装 Xcode 27（上传 App Store 时最低要求）、Rust 1.88 或更高版本、protoc 和 Flutter 3.50.4 后，在仓库根目录运行下面的命令。客户端已内置公开登录配置。

```sh
./tool/build_macos.sh
open apps/client/build/macos/Build/Products/Debug/OnAgents.app
```

用 `./tool/check_macos_local.sh` 验证桌面 Host。移动端见 [iOS 构建和验收](docs/mobile.md#ios-构建和验收)，桥接测试使用 `./tool/check_ios_bridge.sh`。

桌面 Harness 支持 [ACP v1 和 v2 预览版](docs/acp.md)。同账号设备和会话自动出现。需要改名或查看已授权设备的服务信息时，打开「设置 → 设备与 Harness」。

在仓库根目录运行以下命令，即可用浏览器打开 [本机实况](http://127.0.0.1:4381/) 和 [验收清单](http://127.0.0.1:4381/todo.html)。服务只监听回环接口，按清单统计状态，保留浏览器中的个人勾选。没有本轮状态文件时显示已保存的快照。

```sh
python3 tool/build_progress.py --sync
bun tool/serve_progress.ts 4381
```

### 其他桌面环境

Linux x64 在仓库根目录运行以下命令。先安装 [Rust、Flutter 和 Linux 构建依赖](apps/host/README.md)，准备只含 `supabase_url` 和 `anon_key` 的[公开登录配置](docs/supabase-account.md#4-配置-github-登录)。本地运行无需管理令牌或数据库密码。

```sh
python3 tool/build_linux.py --auth-config "$HOME/.config/onagents/supabase.json"
mkdir -p dist/preview
tar -xzf dist/OnAgents-0.6.0-linux-x64.tar.gz -C dist/preview
./dist/preview/OnAgents/onagents
```

客户端会连接或启动同包的独立 Harness。其他平台见[客户端构建指南](apps/client/README.md)。从旧版升级时，请在每台设备同时更换 Client 与 Harness。旧服务忙碌时等待它完成。新版迁移前会在本机备份工作区，迁移后旧版不能打开新版数据库。

## 自动发现同账号设备

在两台运行新版桌面 Host 的设备上登录同一 GitHub 账号。各自从工作台创建一个智能体，等待一次设备同步后，即可在对方的 Agents 树下看到设备和智能体名称。当前每 15 秒同步一次，在线状态随心跳过期。发现同账号设备不会自动授予文件或模型管理权限。详见[七阶段验收记录](docs/roadmap.md)。

## 可选的 Linux 直连配对

下面三步用于独立的局域网个人空间。同账号工作台中的私聊、群组和目标可以直接使用设备目录，不需要这次配对。

1. 在常用电脑 A 打开「我的设备」，选择「邀请设备」并复制一次性邀请。
2. 在 B 选择「加入空间」，粘贴邀请。核对两台设备屏幕上显示的两组指纹，在 A 确认。
3. 重新邀请 C。三台都能看到另外两台的在线状态。关闭窗口后 Linux Host 继续工作，可以单独暂停、更新管理地址或撤销成员。

![三台真实 Linux Host 的 Flutter 设备目录](docs/screenshots/hosts-manager.png)

只用两台也可以，管理设备可以同时收发消息。当前最多关联 16 台设备。每台都有自己的身份、Rust Harness 和工作区。A 管理设备身份与在线目录，需要保持在线。各成员断网时仍能独立完成本机任务。

## 让 B 直接联系 C

在 B、C 上分别登录同一 GitHub 账号后，同账号设备和可见智能体会直接出现在工作台。选择对方的智能体即可进入日常会话，不需要先打开独立的协作页面。目录可见和会话使用不会自动授予文件读取或任务执行权限；涉及资料的任务仍须逐次授权。

设备目录默认名称也会对同账号设备可见。远端修改只改变 OnAgents 显示名称，需要双方在线并通过身份与版本核验，不会更改操作系统的设备名。详情见[设备名称与状态](docs/devices.md)。

## 与另一台设备的 Agent 私聊

在 Agents 下选择设备和智能体。同账号的 Mac、iPhone 或 iPad 都能发起会话，接收设备使用自己的模型和指令。双方在线时加密实时转发。已知设备暂时离线时，点发送会在本机排队，5 分钟后超时。草稿始终需要手动发送。手工配对的任务仍需接收端审核。

点击左上角的放大镜，按设备、发言人、时间和会话查找[本机聊天记录](docs/memory.md#search)。打开原文不会清除未读提示。桌面端与本机智能体私聊时，用书签[保存和核对记忆](docs/memory.md#facts)。每次发送可以选择最多三条，所选内容会传给本次使用的模型。

## 把不同设备的 Agent 拉进群组

点击 Groups 旁的加号，按设备选择成员，指定一位负责人。建群设备负责排序和保存成员名单，也可以[转交调度](docs/workspace.md#转交群调度)给其他在线设备。成员设备能看到群、发言和 @ 其他在线成员。重新上线后可补收群消息。把本机群组共享给其他设备时，只从共享之后开始投递。详情见[群组与跨设备协作](docs/workspace.md#群组与跨设备协作)。

包含至少两位智能体的群可以「提交目标」。负责人分工，位于不同设备且互不依赖的步骤可以同时执行。负责人汇总成果后，群成员可以提出修订或确认验收。启动前核对参与设备、模型调用次数和时限。可在调度设备暂停、调整或停止。见[一次目标如何执行](docs/workspace.md#提交协作目标)。

在调度设备还可以让本机成员先提问、回顾同一批成员最近完成的目标，或选择最多 3 份文本资料。开始前可以核对接收者和资料清单。文件只能在你确认本次读取后打开，模型生成的按钮不能授权。详见[群目标的资料与权限](docs/workspace.md#群目标的资料与权限)。

## 在另一台桌面设备上继续任务

先在所有桌面设备上停止旧版 Harness，再启动新版。+20 及更早的桌面包可能仍在自动同步旧任务。自 +21 起，同步默认关闭，旧任务不补传。[升级注意事项](docs/harness.md)说明数据迁移与回退边界。

同账号设备目录和日常会话会直接出现在工作台。任务数据同步与普通私聊、群聊分开授权：在「设置 → 数据与隐私 → 资料与授权」开启「同步本机新任务」后，新建任务的目标、已验收答复与进度才会按授权范围共享；关闭同步不会删除其他设备已经收到的记录。

从 `0.6.0+26` 起，同账号私聊、群任务和会话接续只在设备间传递。桌面新任务共享默认关闭，双方都开启后，原设备才会分享新任务的目标、已验收答复与进度。服务器不提供离线邮箱。旧版仍可能上传，升级不会删除以前保存的副本。可在设置中[核对并删除旧任务副本](docs/workspace.md#管理云端任务副本)。外部模型仍会收到推理所需的上下文。参见[数据边界](docs/data-boundaries.md)。

**Android 内测版**可用手机查看同账号电脑上的智能体、发起私聊、跨设备建群和提交协作目标。Flutter 工作台连接独立的 `:harness` 服务进程。服务持有 [Rust Harness](docs/engineering.md) 和工作区写锁。手机创建的群由手机调度，请在协作期间保持前台。退到后台会暂停投递，返回时重新同步。已经送达电脑的推理可独立完成。模型、资料授权和附近发现仍由桌面端提供。详见[移动端构建、生命周期与验证](docs/mobile.md)。

[共享成员规则](crates/cluster)和运行时已通过六个 Rust 目标的编译检查。[macOS](apps/client/README.md#macos-桌面体验) 在 Apple 芯片上验证了工作台、独立桌面 Host、沙箱继承与临时签名。Intel 仅有交叉检查。[iOS](docs/mobile.md#ios-构建和验收) 已通过 Xcode 原生测试和本机 iPhone、iPad 模拟器前台控制联测。真机和生产账号跨端授权待验。Linux 有局域网配对与账号中继两条通路。Android 和 [Windows](docs/windows.md) 使用账号中继，Windows 已在 Wine 中运行 Flutter 窗口和独立 Harness。[鸿蒙](docs/ohos.md) 已构建 OpenHarmony ARM64 未签名 HAP，后续工作暂缓。

## 本机任务

![Linux 工作台。左侧显示设备，中央为本机模型生成的问题，右侧记录执行位置](docs/screenshots/agent-surface.png)

1. 在 Linux x86-64 上解压完整包，打开 `OnAgents/onagents`。使用 GitHub 登录后进入工作台。设备名称可在「我的设备」查看或编辑；改名只影响 OnAgents 显示，不会修改系统电脑名称。重复打开只唤回原窗口。
2. 创建一位成员，设定名字和职责。下载或导入 [Qwen3-1.7B](docs/models.md)，约 1.03 GiB。模型权重不随安装包分发。
3. 输入任意目标。可以直接发起，也可以打开「让 AI 先提问」，由成员设计问题、选项和提交动作。请勿提交密码。若任务带有资料，需要另外核对文件并批准本次读取。
4. 结果可修改、对比版本、复制或导出 Markdown。个人无附件任务验收后可以[继续对话](docs/screenshots/agent-continue.png)。早期对话会按完整问答对压缩为节选，任务原文仍可打开。「新任务」从独立会话开始。
5. 需要多位成员时，在「我的小组」创建小组。当前支持资料员、审校和编辑三种职责，从 1–3 份 UTF-8 文本或 Markdown 中选取依据，保留问答和来源行号。

| [Linux 局域网发现实测](docs/devices.md) | [多设备分工示例](docs/screenshots/devices-offline.png) |
| --- | --- |
| ![隔离网络中两个独立服务互相发现，附近的客厅电脑标为未配对](docs/screenshots/devices-nearby.png) | ![模拟的工作站、手机、笔记本、平板](docs/screenshots/devices-preview.png) |

「附近设备」是独立的两分钟临时发现功能，收到名称不会建立信任。空间关联可在无组播的局域网内使用。独立演示中的[手机端多设备示例](docs/screenshots/devices-android.png)带有模拟标识。跨网和后续调度见[互联方案](docs/connectivity.md)。

在 Linux 上关闭窗口后，已启动的工作和本次发现仍由本机服务管理。升级前先等任务结束，在「设置 → 设备与 Harness」停止旧服务并关闭窗口。当前使用本机协议 v3 和工作区数据库 v7。v1 至 v6 工作区会在迁移前自动备份。详见[启动与升级](docs/harness.md#工作区升级到-v7)。

独立的设备信任库含私钥与跨设备收发记录，由本机文件权限保护，切勿复制给其他设备。本机数据库和备份未加密，包含已提交回答、任务原文、文件路径和可能的引用摘录。小模型可能理解错误或遗漏事实，请在验收前核对。

## 从工作台到执行服务

- [架构基建核查](docs/foundation-audit.md)对照产品目标梳理实际运行边界、六端证据、故障回归和下一步验收条件。
- [多 Host 独立源码包](crates/README.md)可用 `python3 tool/build_harness.py --with-hosts` 生成。自带成员规则、可选的 QUIC 适配器、存储和多实例测试，可脱离客户端运行。
- [独立 Harness 源码包](crates/README.md)可用 `python3 tool/build_harness.py` 生成。解压后直接运行 `cargo test --locked -p onagents-embedded`，不需要客户端、Flutter 或模型。
- [工程目录、依赖方向与新宿主接入](docs/engineering.md)说明哪些代码在各端共用，以及如何在没有 Flutter 的环境测试。
- [Harness 源码调研与取舍](docs/harness-research.md)覆盖运行循环、会话、暂停恢复、压缩与声明式界面。
- [运行循环和会话存储](docs/agent-loop.md)解释本机实现、事务、用量和恢复边界。
- [0.4.0 历史验证](docs/foundation-results.md)汇总真实推理、旧库迁移、发现及测试限制。
- [完整包构建与离线测试](apps/host/README.md)和[本机协议](protocols/README.md)面向开发者。

## 体验模拟群聊

模拟群聊已移至独立的 [examples/demo](examples/demo/README.md)。生产客户端缺少服务时会说明原因，不会进入模拟群聊。可在此体验成员交流、待办、审批、离线和多设备角色。模拟数据在内存里，不会读取项目原件或调用模型。开发者可使用独立 WSS 服务让两台客户端观察同一个模拟任务。

- [手机布局与视觉取舍](docs/design.md)
- [不租服务器，设备如何互联](docs/connectivity.md)
- [Host 选型与 Android、iOS 实验](docs/host-stack.md)
- [生产客户端](apps/client/README.md)和[模拟客户端与 WSS 服务](examples/demo/README.md)
- [Protobuf 样例与 Dart/Rust 互测](protocols/README.md)
- [M0 验证记录与平台限制](docs/m0-results.md)
- [六端手工验证清单](docs/m0-platforms.md)

## 产品和技术设计

| 阅读顺序 | 要回答的问题 |
| --- | --- |
| [产品需求](docs/product.md) | 为谁解决什么问题，首版做到哪里？ |
| [交互设计](docs/ux.md) | 用户怎样组队、授权、处理离线和验收？ |
| [六端客户端方案](docs/clients.md) | 如何统一六端能力、跨端续接并扩展到新平台？ |
| [技术架构](docs/architecture.md) | 消息如何跨设备传递，谁负责执行和保存？ |
| [智能体运行时](docs/runtime.md) | 谁能唤醒成员，如何防止循环和重复执行？ |
| [智能体通信协议](docs/protocol.md) | 如何定向提问、验证身份和安全重连？ |
| [记忆与上下文](docs/memory.md) | 哪些信息能进入下一次推理？ |
| [模型网关](docs/models.md) | 首次安装后怎样获得可用的本地推理能力？ |
| [交付与验收](docs/validation.md) | 如何证明协作有效、权限受控、故障可恢复？ |

架构目标是 Flutter 六端客户端、可嵌入的 Rust Harness 和 Host 间的 P2P 通信。Linux Host 通过本机 Unix 套接字连接客户端，Android 通过应用私有的 Binder 接口连接服务。两端共用 SQLite 持久化。[独立移动端实验](experiments/mobile-host/README.md)用 Bun、TypeScript 与 Wasm 验证规则执行，与桌面工作台分开构建。Linux 已打通多设备组网、跨 Host 私聊、群聊和有界目标协作。真机及公网验收进展见[七阶段验收记录](docs/roadmap.md)。

## 实施顺序

统一在 `main` 上开发。按[七个阶段](docs/roadmap.md)推进账号与设备、跨 Host 私聊、跨 Host 群聊、自主协作、Harness 增强、跨端交付和正式发布。完整包、模拟器、隔离服务与真实账号分别记录验收结果。

[早期里程碑](docs/validation.md)保留 M0 到 M4 的实验与退出条件。六端仍是产品目标，鸿蒙适配暂缓。当前双端实测优先使用 Linux x64 与 Android。

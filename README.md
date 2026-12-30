# OnAgents

用自己的电脑和手机，组建一支个人智能体团队。在群里说出目标，成员之间可以提问、分工、互相审阅，最后交付一份可追溯的成果。

查看[七阶段图文手册](docs/progress.html)、[复验步骤](docs/roadmap.md)和[签名升级记录](docs/release.md)。运行 `python3 tool/build_progress.py` 可将截图和清单打包为独立的 `dist/OnAgents-Seven-Stages.html`。修改待办或客户端版本后，使用 `python3 tool/build_progress.py --sync` 一并更新两份 HTML 的计数、版本和「更新记录」。点击版本可查看对应阶段的验证方法与实测截图。点击手册首页数字可按状态查看事项，阶段链接可直接定位对应待办。勾选后，手册会同步显示本机进度，随时可切回构建时的验收数字。切回构建进度后，点数字进入只读清单，选择「我的勾选」可继续更新自己的记录。安装 Playwright 与 Chromium 后可用 `python3 tool/check_progress_ui.py` 验证离线操作与跨窗口同步。

下载[开发待办与验收清单](docs/todo.html)，用浏览器打开即可按阶段、优先级、模块和状态筛选。勾选进度保存在本机，换设备时可用「保存副本」导出完整清单。

**打开 OnAgents，使用 GitHub 登录。** 启动页显示本机 Harness 状态。登录后，在 Agents 下按设备查看智能体和在线状态，点击智能体进入私聊，或从 Groups 选择不同设备上的智能体建群。右上角齿轮打开智能体设置，左下角可以管理账户、设备和模型。查看[工作台截图和使用说明](docs/workspace.md)。

![GitHub 登录与本机 Harness 状态](docs/screenshots/github-login.png)

在[个人空间](docs/hosts.md)里选择开放哪些智能体，给另一台设备上的成员留言或发起文本任务。对方允许后在接收设备运行模型，检查草稿后再回传。GitHub 登录与恢复需要联网，Linux 设备之间的局域网投递不需要额外中转服务器。

![三台独立 Host 的智能体与在线状态](docs/screenshots/workspace-hosts.png)

## 从本地启动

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

1. 在 B、C 上分别创建成员，进入「跨设备协作」→「选择开放」。每台可以开放最多 4 位智能体。A 只做管理时，无需开放成员或安装模型。
2. 在 B 选择 C 上的智能体，用「仅发消息」传一段文字。也可以用「请求处理」发起一次任务，只有执行端需要准备本地模型。
3. 在 C 查看请求，选择「允许本机处理」。结果先作为本机草稿保存。检查内容后点「确认回传」，B 就能取回结果。

![Flutter 跨设备协作工作台](docs/screenshots/direct-inbox.png)

B、C 在核验身份后通过 QUIC 直连，这条链路上的正文和结果不经过 A。消息在有效期内断线重试，已经开始的推理遇到崩溃不会自动重跑。当前直连限一对一文本。公网打洞已通过本机网络测试，两台设备分处不同公网时的成功率仍待验证。详见[投递、调度与故障验证](docs/delivery.md)。

## 与另一台设备的 Agent 私聊

在 Agents 下选择设备，再点击智能体。接收设备使用自己的模型和指令，发起端可以是桌面客户端或 Android 前台控制端。双方在线时加密实时转发。已知设备暂时离线时，点发送会在本机排队，5 分钟后超时。草稿永远需要自己点发送。手工配对的任务仍需接收端审核。

点击左上角的放大镜，按设备、发言人、时间和会话查找[本机聊天记录](docs/memory.md#search)。打开原文不会清除未读提示。桌面端与本机智能体私聊时，用书签[保存和核对记忆](docs/memory.md#facts)。每次发送可以选择最多三条，所选内容会传给本次使用的模型。

## 把不同设备的 Agent 拉进群组

点击 Groups 旁的加号，按设备选择成员，指定一位负责人。建群设备负责排序和保存成员名单，也可以[转交调度](docs/workspace.md#转交群调度)给其他在线设备。成员设备能看到群、发言和 @ 其他在线成员。重新上线后可补收群消息。把本机群组共享给其他设备时，只从共享之后开始投递。详情见[群组与跨设备协作](docs/workspace.md#群组与跨设备协作)。

包含至少两位智能体的群可以「提交目标」。负责人分工，位于不同设备且互不依赖的步骤可以同时执行。负责人汇总成果后，群成员可以提出修订或确认验收。启动前核对参与设备、模型调用次数和时限。可在调度设备暂停、调整或停止。见[一次目标如何执行](docs/workspace.md#提交协作目标)。

在调度设备还可以让本机成员先提问、回顾同一批成员最近完成的目标，或选择最多 3 份文本资料。开始前可以核对接收者和资料清单。文件只能在你确认本次读取后打开，模型生成的按钮不能授权。详见[群目标的资料与权限](docs/workspace.md#群目标的资料与权限)。

## 在另一台桌面设备上继续任务

先在所有桌面设备上停止旧版 Harness，再启动新版。+20 及更早的桌面包可能仍在自动同步旧任务。自 +21 起，同步默认关闭，旧任务不补传。[升级注意事项](docs/harness.md)说明数据迁移与回退边界。

两台桌面设备使用同一 GitHub 账号登录。在「设置 → 会话与同步」分别开启「同步本机新任务」。开启后再创建任务。在侧栏打开「跨设备会话」，选择已同步的任务会话并发送下一条指令。原设备上的 Harness 负责接续执行，回复随会话更新同步回来。原设备需要运行且能联网。历史漫游与草稿同步仍待接入。

从 `0.6.0+26` 起，同账号私聊、群任务和会话接续只在设备间传递。桌面新任务共享默认关闭，双方都开启后，原设备才会分享新任务的目标、已验收答复与进度。服务器不提供离线邮箱。旧版仍可能上传，升级不会删除以前保存的副本。可在设置中[核对并删除旧任务副本](docs/workspace.md#管理云端任务副本)。外部模型仍会收到推理所需的上下文。参见[数据边界](docs/data-boundaries.md)。

**Android 内测版**可用手机查看同账号电脑上的智能体、发起私聊、跨设备建群和提交协作目标。Flutter 工作台连接独立的 `:harness` 服务进程。服务持有 [Rust Harness](docs/engineering.md) 和工作区写锁。手机创建的群由手机调度，请在协作期间保持前台。退到后台会暂停投递，返回时重新同步。已经送达电脑的推理可独立完成。模型、资料授权和附近发现仍由桌面端提供。详见[移动端构建、生命周期与验证](docs/mobile.md)。

[共享成员规则](crates/cluster)已和运行时一起通过六个 Rust 目标的编译检查。Linux 有局域网配对与账号中继两条通路。[macOS](apps/client/README.md#macos-桌面体验) 同用独立桌面 Host，ARM64 和 Intel 通过交叉检查。Android 和 [Windows](docs/windows.md) 使用账号中继，Windows 已在 Wine 中运行 Flutter 窗口和独立 Harness。iOS 已接入前台控制端及系统钥匙串，Swift 队列在 Linux 上通过回归，待 Xcode 与真机验收。[鸿蒙](docs/ohos.md) 已构建 OpenHarmony ARM64 未签名 HAP，后续工作暂缓。

## 任务与记录

![Linux 工作台。左侧显示设备，中央为本机模型生成的问题，右侧记录执行位置](docs/screenshots/agent-surface.png)

1. 在 Linux x86-64 上解压完整包，打开 `OnAgents/onagents`。使用 GitHub 登录后，点击设备名称为电脑起名。从左下角「任务与记录」进入任务工作台。重复打开只唤回原窗口。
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

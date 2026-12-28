# OnAgents

用自己的电脑和手机，组建一支个人智能体团队。在群里说出目标，成员之间可以提问、分工、互相审阅，最后交付一份可追溯的成果。

**0.4.2 的 Linux 完整包**带有 Flutter 工作台和自研 Rust Harness。打开客户端会自动启动或连接本机服务。模型安装好后可以断网工作。当前可用能力包括个人会话、按目标生成交互、小组核对资料、本机任务追溯和临时发现附近设备。日常使用无需命令行。

**Android 内测版**已将同一套 [Rust Harness](docs/engineering.md) 嵌入正式 Flutter 客户端。打开应用即可在手机上保存成员和小组、查看或重命名本机。退到后台释放写锁，返回时自动恢复。主动停止后，同一进程内需手动重启。当前只在 Linux 完整包提供模型推理、文件授权和附近发现。详见[移动端构建、生命周期与验证](docs/mobile.md)。

本轮继续暂停业务扩展，优先保证每台设备的客户端和 Harness 单例，以及跨平台复用。iOS 和鸿蒙已完成移动静态库的接口编译检查，仍待原生应用接入。

## 先看设备，再交给成员

![Linux 工作台。左侧显示设备，中央为本机模型生成的问题，右侧记录执行位置](docs/screenshots/agent-surface.png)

1. 在 Linux x86-64 上解压完整包，打开 `OnAgents/onagents`。从「我的设备」给这台电脑起名。任务详情会记录执行位置。重复打开只唤回原窗口。
2. 创建一位成员，设定名字和职责。下载或导入 [Qwen3-1.7B](docs/models.md)，约 1.03 GiB。模型权重不随安装包分发。
3. 输入任意目标。可以直接发起，也可以打开「让 AI 先提问」，由成员设计问题、选项和提交动作。请勿提交密码。若任务带有资料，需要另外核对文件并批准本次读取。
4. 结果可修改、对比版本、复制或导出 Markdown。个人无附件任务验收后可以[继续对话](docs/screenshots/agent-continue.png)。早期对话会按完整问答对压缩为节选，任务原文仍可打开。「新任务」从独立会话开始。
5. 需要多位成员时，在「我的小组」创建小组。当前支持资料员、审校和编辑三种职责，从 1–3 份 UTF-8 文本或 Markdown 中选取依据，保留问答和来源行号。

| [Linux 局域网发现实测](docs/devices.md) | [多设备分工示例](docs/screenshots/devices-offline.png) |
| --- | --- |
| ![隔离网络中两个独立服务互相发现，附近的客厅电脑标为未配对](docs/screenshots/devices-nearby.png) | ![模拟的工作站、手机、笔记本、平板](docs/screenshots/devices-preview.png) |

在可信局域网内，两台 Linux 电脑都开启 2 分钟发现后可查看附近设备。**发现到的设备未配对，当前不能跨设备派工。** 独立演示中的[手机端多设备示例](docs/screenshots/devices-android.png)可从群聊顶部打开，带有独立的模拟标识。真实配对、授权同步与 P2P 传输见[后续设计](docs/connectivity.md)。

在 Linux 上关闭窗口后，已启动的工作和本次发现仍由本机服务管理。右上角电源按钮可停止服务。从 0.4.0 或 0.4.1 切换时，先等任务结束，停止旧服务并关闭旧窗口。这些版本共用 v3 协议和数据格式。更早的 v1、v2 数据库会在迁移前自动备份。详见[启动与升级](docs/harness.md)。

本机数据库和备份未加密，包含已提交回答、任务原文、文件路径和可能的引用摘录。小模型可能理解错误或遗漏事实，请在验收前核对。

## 从工作台到执行服务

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

架构目标是 Flutter 六端客户端、可嵌入的 Rust Harness 和 Host 间的 P2P 通信。Linux Host 通过本机 Unix 套接字连接客户端，Android 通过原生通道在进程内调用。两端共用 SQLite 持久化。[独立移动端实验](experiments/mobile-host/README.md)用 Bun、TypeScript 与 Wasm 验证规则执行，与桌面工作台分开构建。设备配对和分布式调度仍待实现。

## 实施顺序

M0 六端模拟 → M1 单机单成员 → M2 单机多成员 → M3 局域网多设备 → M4 六端发布评审。详细退出条件以[验收计划](docs/validation.md)为准。当前按本地推理、局域网直连、固定群协调器规划。异地组网和自动故障切换仍待产品决策，不计入首版承诺。

六端均须单独验证。鸿蒙引擎或插件不兼容时记录阻塞项，评估原生适配成本，保留六端门槛。M0 不依赖模型下载或真实 Host。

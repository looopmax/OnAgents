# OnAgents 线协议

## Host 间的成员目录与点对点投递 v1

[hosts.proto](hosts.proto) 只用于设备间 QUIC，命名空间 `onagents.hosts.v1`，ALPN 为 `onagents/hosts/1`。每条双向流收发一次 Protobuf 正文，以流结束为边界，请求最多 16 KiB，回执最多 32 KiB。`Claim` 在固定管理证书的 TLS 连接中领取邀请。`Presence` 必须在双向认证后逐次校验身份、空间和接纳代次。只有 `ADMITTED` 才带目录。普通设备目录不包含同级设备的私网地址或证书。详见[成员规则](../docs/hosts.md)。

`Roster.delivery_version = 1` 表示管理端支持直连协作。只有主动报告开放智能体及端口的成员才能获得含接纳标识和直连路由的目录。`Exchange` 只在参与方间直传。`DELIVER` 携带文字，`POLL` 和 `WITHDRAW` 只携带同一头部。投递 ID 为固定字段头部的 Protobuf 编码摘要，包含正文摘要、双方地址、用途、空间、创建时间及随机量。`Receipt` 只在 `SHARED` 时允许带结果。协议未开放传送本机命令、提示词配置或文件的字段。见[任务状态与重试](../docs/delivery.md)。

本机 `onagents.local.v3` 新增可选 `Snapshot.hosts` 与 `MANAGE_HOSTS`。旧服务缺少该字段时客户端隐藏关联入口。`HostControl.expected_change` 必须来自用户看到的视图。确认和移除要求完整目标指纹，只有加入可以附邀请，只有改址可以附 IPv4。管理操作不写入工作区命令回执，重放时旧版本失效。丢失回执后先刷新，禁止自动重复操作。

支持接任的 Host 通过 `HostDirectory.supports_manager_recovery` 声明能力。管理端用 `SET_RECOVERY_MANAGER` 指定一位已配对成员，以 `CLEAR_RECOVERY_MANAGER` 取消，两次操作都核对完整目标指纹并提升信任版本。成员只接受已认证名册的 `Roster.recovery_manager_id`。同版本不能替换指派。名册未携带该字段时，本机没有接任资格。

只有收到指派并已暂停的成员可发送 `RECOVER_MANAGEMENT`，其中 `host_id` 必须是原管理端完整指纹。事务保留空间编号，停用旧指纹，清除既有成员绑定和临时连接，接任后仍暂停。其余参与者在原空间内执行 `RETIRE_LOST_MANAGER` 后，重新加入同一编号时必须命中最后同步的指派，还需新邀请和双向确认。离线设备可能保留旧名册，详见[管理端遗失处置](../docs/hosts.md)。

`HostAction.COLLABORATE` 只允许附带对应的 `CollaborationControl`。发送使用完整地址，处理已有请求另需所见修订号。普通同步的 `HostDirectory.collaboration` 仅提供本机候选、可达伙伴和收发摘要。客户端通过 `READ_DELIVERY` 获取单条正文，旧版服务没有该能力时隐藏协作操作。

## 同账号设备状态

`INSPECT_HOST` 是独立的本机 IPC 操作。只接受 `InspectionCommand` 与命令 ID。回执只能包含 `InspectionResult` 或错误。发起查询前核对 `HostCapabilities.host_inspection`。`CHECK_HOST_STATUS` 只查本机临时状态，`REQUEST_HOST_STATUS` 创建一个最长等待 40 秒的查询，使用请求 ID 关联回应。状态查询不触发会话选择或模型推理。

`SHARE_HOST_STATUS` 在执行设备上向当前账号内指定的在线设备签发 5 分钟只读授权，绑定双方设备 ID 和查询端证书指纹。`STOP_SHARING_HOST_STATUS` 允许在目录暂停时撤销。移动控制端不签发。查验 `host-status-v1` 的签名、目标、目录时效和权限后，执行端才构造 `HostReport`。报告白名单仅含默认模型显示名、接口与本机推理状态以及工作类型。接收端仅显示对应查询的结果，最长 30 秒。账号切换、退出或重新启动会清理临时状态和待发记录。

## 设备的 Harness 与智能体

`MANAGE_HARNESSES` 由 `HostCapabilities.harness_management` 声明支持，命令、回执与其他操作互斥。内置服务的目录 ID 是 `onagents`，旧版 `ChatAgent.harness_id` 空值也指向此服务。普通保存智能体的命令不能改绑。当前目录的版本和成员版本都由执行端核对。设备上的多份安装、忙闲和连接状态保留在本机，详情由明确发起的管理请求获得。

同账号管理使用独立的 `device-harness-v1` 加密消息。执行端向指定设备签发 300 秒管理权限，绑定当前登录、双方 ID 及对方证书指纹。控制端请求只能使用允许的动作。重新授权会替换旧凭据和远端成员标识。写操作携带授权和已显示的目录版本。首个请求有 30 秒有效期，后续查询仅轮询本地回执。执行端每次重新核对权限、指纹、成员可见性与编辑范围。iOS 只接收回执，不能授权或运行第三方程序。挂接、改绑和撤销步骤见[设备管理](../docs/acp.md)。

## 本机私聊与群组

[local.proto](local.proto) 的 `HostCapabilities.conversations` 表示当前 Harness 支持 `Operation.CONVERSATION = 19`。命令只通过本机通道提交，不能和文件、任务或配对控制字段混用，也不能转发到对等设备。`owner` 使用当前账户 ID 划分记录，不能用来证明身份。客户端与服务必须先保护好本机通道。

`agent/<id>` 和 `group/<id>` 分别标识私聊和群组。在独立的 `conversations.sqlite3` 中，变更和命令回执一起提交。重复提交相同账户、命令 ID 与原始内容不会触发第二次推理。同 ID 使用不同内容会被拒绝。读取以 `before` 为不包含在内的消息序号上界，每次最多返回 16 条。

当 `ConversationView.supports_account_visibility` 为真，智能体编辑器可以提交 `ChatAgent.hidden_from_account`。缺省创建的智能体保持可见，旧版客户端编辑时遗漏该字段会保留存储值。关闭后，执行端立即拒绝新的账号请求，并在下次目录同步时将已有登记标记为 `retired`。重新开放沿用稳定标识，不会恢复已拒绝的请求。已拒绝的群邀请仅保留版本和投递位置，重新加入需要新的成员版本。该字段不授予或撤销手工配对权限。

当 `ConversationView.supports_remote_settings` 为真时，目录成员可通过 `FETCH_AGENT_SETTINGS` 和 `UPDATE_AGENT_SETTINGS` 在 `remote/<id>` 上获取和提交 `AgentSettings`。只接受版本号、名称及回复风格。`remote_settings.request_id` 必须匹配本次命令 ID。客户端仅轮询选中的会话，不自动重新提交写入。`SETTINGS_SAVED` 表示所属 Host 已落库，超时需重新读取核对结果。

`agent-settings-v1` 沿用账号消息的签名、加密与目录校验，单次信封有效期 40 秒。执行端仅接受自己当前可见且 `ChatAgent.allow_remote_settings` 已明确开启的成员。读取后，所属设备在当前会话中按账号、双方设备和公开成员 ID 记录最长 5 分钟的单次编辑许可。写入还需核对授权请求 ID 和最新版本。权限撤销返回只读，版本冲突及无效授权不返回私有资料。账号切换或重启清理临时许可。手工配对协议没有此能力。

普通群消息只保存正文。指定 `target` 后才请求成员回复。`CANCEL_REPLY` 必须带当前界面看到的 `pending` 序号，停止后该条回复使用 `ChatState.REPLY_STOPPED`。进程意外中断时恢复为 `REPLY_FAILED`。暂存中的 `partial` 不会进入后续上下文。

`AccountDevice.activity` 是同账号设备的状态提示。`ACTIVITY_UNKNOWN` 兼容旧 Host，不能当成休眠。只有 `online` 且目录可用时，才能经账号通路主动发消息。`ACTIVITY_BUSY` 表示执行端有工作，`ACTIVITY_SUSPENDING` 来自系统休眠通知。不能从超时推断休眠。显示规则和兼容性见[我的设备](../docs/devices.md#如何判断远端状态)。

### 群聊已读位置

- `ConversationView.group_tails`（字段 21）按群返回本机最新消息序号，空群为 0。它同时标识本机 Harness 支持按可见范围确认。其他设备先读完时，客户端也能据此更新已经没有未读角标的消息页。
- `ConversationCommand.visible_through`（可选字段 17）只接受 `READ_CHAT`、`group/<id>` 且 `before=0`。0 表示预览，非零表示客户端实际已显示的最后一条本机消息。必须与事务内最新序号一致且状态已定稿。字段缺省时沿用旧客户端的本机清零行为，不发跨端已读。旧 Harness 未提供 `group_tails` 时沿用原读取方式。
- `agent-group-v1` 的 `Frame.supports_reads`（字段 11）声明读取能力。`Read`（字段 10）走独立控制帧，`position=0`，含 `revision`、`through`、`confirm`。`through` 是对端已按序落库的那条群消息在该链路中的位置。`Ack` 只确认送达，已读不能推进投递确认，也不能填补消息缺口。旧端、拒收的邀请和已退出的设备不启用已读重试。
- 建群端把位置转为本机消息序号，再映射到每条已授权的参与链路。按账号、群和设备保存单调递增的位置。新进度覆盖旧进度，未收到确认时在线重试间隔为 45 秒。收到重复的已读可再次确认，收到确认无需回复。旧群版本、当前成员之外的来源和超出已提交范围的位置会被拒绝。同步不回填升级前缺乏对应关系的历史。

## M0 模拟协议

[demo.proto](demo.proto) 定义合成演练用的独立命名空间。线协议版本为 1。每个 WSS 二进制消息封装一个 ClientCommand 或 ServerFrame。当前服务只保留单个内存空间，限可信测试网络。关闭服务会丢弃数据。生产身份、持久化和跨 Host 权限仍以[协议设计](../docs/protocol.md)为准。

- 连接后发送 SYNC，收到完整快照后再开放操作。跨版本请求返回错误。接收方允许额外未知字段。
- 命令使用随机 ID。模拟引擎对最近 512 条命令去重。同 ID 不同载荷拒绝，重复命令返回当前快照。任务变更携带任务 ID 和修订号，修改与验收还需匹配当前成果版本。
- 资料编号从 1 开始。审批只允许非空、不重复的有效编号。拒绝后可以重新申请，或交付标明缺口的草稿。
- 临时片段按消息标识和从零开始的序号追加。缺片时等待最终快照，重连先取快照。没有离线提交队列。

## 本机协议和进程内调用

[local.proto](local.proto) 定义 `onagents.local.v3`，供本机客户端和嵌入式宿主提交命令。它和 `onagents.demo.v1` 是不同协议，消息类型、操作枚举及版本不能互换，也不承载 WSS 演练或生产网络协议。

[协议桥](../crates/bridge/src/lib.rs)处理命令正文和回执。Linux 进程先验证同一系统用户并移除长度前缀，进程内调用直接传入原始 Protobuf 字节。原始命令摘要包含未知字段，不可先解码、重编码再计算。调用方身份、消息帧和生命周期由外层管理。[进程内测试](../tests/embedded/harness.rs)复用相同入口。

从 0.2.1 起，Linux [主客户端](../docs/harness.md)固定连接 `$HOME/.local/share/onagents/host.sock`。`XDG_DATA_HOME` 只影响首次启动时选用的存储目录。每条 Unix 域套接字连接只传一条命令和一条回执，双方都以四字节大端长度前缀包住 Protobuf。命令上限为 64 KiB，回执上限为 1 MiB，Host 读写超时为 5 秒，客户端等待回执的超时为 6 秒。Host 仅接收当前用户 UID 的连接，并要求数据目录仅当前用户可访问。

`Command.version` 和 `Reply.version` 当前为 3。Host 拒绝其他命令版本，客户端校验回执与请求版本一致。仅当只读探测识别 v1 或 v2 服务并经用户确认升级时，客户端才会使用旧服务对应版本的 SYNC 检查空闲状态。确认空闲后，发送一次携带空 `expected_activity` 的同版本 STOP_HOST。升级过程不会向旧服务发送任务命令。Protobuf 解码保留兼容未知字段的能力，但新增字段不会让旧端理解新行为。除 SYNC 外的操作需提供随机命令 ID。新建独立任务无需修订号。续接和已有任务变更带所见任务修订号，修改或验收还要带当前草稿版本。SYNC 使用 `task_id` 选择任务，0 选择最近创建的任务，`offset` 是倒序历史的起始行。断线后客户端重新同步并核对状态，不会自动重发未确认操作。

历史每页最多 40 项，`task_id = 0` 默认选择本页首项。正在执行的生成或安装会在快照中带上 `activity_id`，空闲时为空。停止服务或取消安装必须把用户操作时看到的标识放回 `expected_activity`，后台工作发生变化后会拒绝旧操作。重复命令先检查已持久化的回执，完全匹配时返回最新状态，不再执行副作用。

### 每个智能体的本机模型参数

桌面端 `ConversationView.model_options` 提供当前模型的初值、范围、标识和展示名称。字段缺省时客户端不展示参数编辑。`ChatAgent.tuning` 仅保存到本机账号资料。`SAVE_AGENT` 必须显式设置 `edit_tuning=true` 才能提交新参数，此时缺少 `tuning` 表示清除。旧客户端遗漏开关并沿用相同后端时保留已有数值。更换后端时旧客户端无法确定绑定，原参数清除。

保存及执行时均核对模型、后端和范围。GGUF 采用固定文件摘要。兼容接口标识取规范化的请求地址与模型名的 SHA-256，排除 URL 用户名、密码、查询和片段，密钥轮换独立生效。该摘要仅用于比较配置。本机模型工作进程只需推理输入和数值，账号目录及远程设置协议都不提供参数读写。详见[参数范围与验证](../docs/models.md#agent-tuning)。

### 私聊记忆

仅桌面本机 `agent/<id>` 会话公开 `ConversationView.facts`。`SOURCE_FACT` 在当前账号和智能体范围内按消息编号返回来源，既不切换选中的会话，也不标记已读。`SAVE_FACT` 与 `REMOVE_FACT` 校验当前记忆版本和命令回执。相同命令重试不会重复写入。

`SEND_CHAT.fact_selection` 只携带一至三个编号、记忆版本、智能体版本与接收方标识。所属 Host 在本机数据库重新读取选中的内容。普通草稿、远端私聊、群消息、模型调用和设备目录都不能写入或扩大这个范围。具体语义见[私聊记忆](../docs/memory.md#facts)。

### 本机工具和模型接收方

`HostCapabilities.task_tools` 只表示当前服务实现了本机工具。`START.tools` 是单次个人任务的选择，缺省即关闭。`documents` 必须与资料列表是否非空一致。选择文件仍要等用户单独批准。改稿沿用工具范围，读取原件需要新批准。远端命令、表单和小组任务不能打开这个入口。

桌面 Host 在 `Snapshot.task_recipient` 返回接收方显示名、接口标记和本次配置标识。客户端把界面展示的标识放入 `Command.expected_recipient`，适用于 `START`、`APPROVE`、`SUBMIT_INPUT`、`RETRY` 和 `REVISE`。有标识时始终检查。启用工具或批准把资料交给 API 时必须携带有效标识。重启 Host 或修改配置都会让旧标识失效。它不能授予权限，也不包含接口密钥。

`REVIEW_TOOL` 的 `ToolAccessCommand.directory_bookmark` 是可选的临时 macOS 隐式目录书签，只随一次 `PREPARE` 传给 Harness。Runner 在用户完成 NSOpenPanel 选择后创建它；客户端不写入磁盘、不放入列表回执，也不附在后续按 receipt 操作中。用户改目录、换操作或离开当前成员时清空内存中的字节。空目录表示个人工作目录，Web 请求不携带书签。旧客户端与其他平台省略此字段；Harness 将其当作可选输入，并继续执行自己的授权与路径校验。仅有路径文本不代表已经取得子进程访问许可。

单文件选择使用 `ToolAccessCommand.file_bookmark = 13`，与目录书签互斥，限于 `PREPARE` 阶段的预览、计数和排序。文件名、路径和当前文件版本必须匹配，授权不扩展到父目录。写入和删除不能复用该书签。

导入本机模型时，`Command.model_bookmark = 280` 仅允许用于 `IMPORT_MODEL`，最多 16 KiB。Host 打开获准文件后立即释放临时授权，通过已打开的文件描述符校验和复制。重启后只使用私有副本。两个字段均不得出现在同步快照、持久化回执或其他命令里。复验见[macOS 临时授权演练](../tests/integration/macos_bookmark.md)。

`Task.tool_events` 是本地元数据，受每任务 12 次模型调用上限约束。它没有请求正文或结果字段，不作为设备间授权依据。执行规则及复测命令见[工具循环](../docs/agent-loop.md#tools)。

### 会话和动态交互

- `START` 默认开新会话。指定 `continue_from` 和 `revision` 时，Harness 检查所选任务是否为最新、是否允许继续。仅支持已验收的无附件个人对话，也可跳过已取消的追问继续。不能借续接添加资料或小组。
- `TaskRow.session_id` 标识会话，`Snapshot.session` 带最新任务、已验收轮数、退出完整上下文窗口的轮数、能否继续及最近 32 条有序事件。序号仅在一条会话内比较。实际存储与故障边界见[运行循环](../docs/agent-loop.md)。
- `START.request_input` 允许一次 `DESIGN` 调用。通过校验后进入 `NEEDS_INPUT`，保存 `Task.interaction.surface`。`SUBMIT_INPUT` 必须携带所见任务、修订号和事件。重复使用同一命令 ID 不会多启动一次推理。
- [agent_ui.proto](agent_ui.proto) 是独立的 `onagents.ui.v1`。表单、动作、控件和选项身份由 Harness 绑定。回答使用文本、选项编号或布尔值，无法携带命令、函数或读文件许可。界面回答不会替代 `APPROVE`。

### 设备

- `HostDirectory.link_issue` 只给本机工作台提供连接提示。离线、休眠、系统拒绝 UDP、打洞超时、身份验证失败、普通超时和缺少路由各有独立枚举。默认值无提示。界面只在 `supports_link_retry` 为真且成员未暂停、未连接时提供 `RETRY_LINK`。服务校验 `change` 并提前重试，不更换证书、成员关系或正在核验的地址。旧端忽略新字段。
- 移动控制端遇到 HTTP 连接中断或超时，用当前租约发送 `LINK_DIRECTORY_PAUSED`。保留只读目录、草稿与在途消息 ID，重新登记并核对身份后继续。明确的账号拒绝会清理旧目录。

- `Snapshot.capabilities` 分开声明 `inference`、`model_management`、`nearby_discovery` 三项平台集成。支持某项能力不代表模型已就绪、已获用户授权或正在发现。宿主必须在执行前检查实际可用性。0.4.2 以前的 v3 Linux 服务未发送此字段，客户端保留原有桌面入口。嵌入端缺省关闭三项能力。
- Android 主进程通过 [Binder](../apps/client/android/app/src/main/aidl/dev/looopmax/onagents/IHarness.aidl) 传递 v3 命令，并分块读取回执。独立服务进程使用 [C ABI v1](../crates/mobile/include/onagents_mobile.h) 连接 Rust。停止、前后台转换、错误码和缓冲区所有权见[移动宿主契约](../docs/mobile.md)。

- `Snapshot.device` 是当前本机资料。`Task.execution_device` 是任务创建时的快照，旧任务可能为空。`RENAME_DEVICE` 绑定所见 `device_id`、设备修订号和新名称，不能给附近设备改名。
- `DISCOVER_DEVICES` 也要核对本机资料。只在显式开启期间返回 `Snapshot.discovery`，包含倒计时和未认证的可见设备。`END_DISCOVERY` 使用 `discovery.activity_id` 作为 `expected_activity`，与任务活动分开。发现的活动 ID 取自发起命令的 ID。同一活动仍在进行时，重复命令返回当前快照。过期的启动和关闭命令都不能影响新的发现。详见[发现协议边界](../docs/devices.md)。

### 小组

- `SAVE_TEAM` 带完整三人配置。创建时 ID 和修订号均为零，编辑须匹配当前修订号。`START` 只携带小组 ID 和修订号。Host 从数据库解析并冻结小组配置，历史列表保留原组名。
- `Snapshot.pending_by_team` 跨页列出未完任务。每组只能有一项未完任务，验收或取消后解锁。重新进入小组直接打开这项任务。
- `Task.step` 表示当前调用。按 COLLECT、QUESTION、ANSWER、WRITE 顺序执行。前三步只公开已验证格式的记录，编辑阶段可显示临时正文。完成后 `Draft.turns` 按版本保留摘录与问答，`Citation.file`、`line` 从 1 开始计数。单人成果没有这些记录。
- `budget_exhausted` 由 Host 根据实际用量计算，用于禁用重试或改稿。授权、修改与验收仍由 Host 按修订和状态检查。

## 生成与核对

使用 protoc 3.21.12、Dart protoc_plugin 24.0.0 和 protobuf 5.1.0。在仓库根目录执行，先将 Pub 全局可执行目录加入 PATH。生产 Dart 生成文件提交在纯 Dart SDK 中，模拟协议留在模拟包内。共享 Rust 类型由 `crates/core/build.rs` 在 Cargo 构建时直接从 proto 生成。

```sh
dart pub global activate protoc_plugin 24.0.0
protoc -Iprotocols --dart_out=packages/demo/lib/src/generated protocols/demo.proto
protoc -Iprotocols --dart_out=packages/client_sdk/lib/src/generated protocols/agent_ui.proto protocols/local.proto
git diff -- packages/demo/lib/src/generated packages/client_sdk/lib/src/generated
./tool/check_protos.sh
./tool/check.sh
```

[生产协议互测](../tests/interop/src/local.rs)使用 [Dart SDK](../packages/client_sdk/tool/interop.dart) 编码一份 v3 表单回答，Rust 通过正式协议桥解码、验证 UI v1 并生成回执，再由 Dart 校验版本、回答和任务快照。

模拟协议验证程序让 Rust 编码一条批准命令，Dart 解码后检查字段，再把有中文修改意见的命令交给 Rust 解码。两次传输都附带一个未知字段，并单独断言拒绝主版本冲突。该程序只供工程测试，不是用户端 CLI。

`./tool/check.sh` 覆盖客户端、两种协议的 Rust/Dart 互测以及 Linux 上的 Host 测试。安装 protoc-gen-dart 后会自动在临时目录重新生成并比对两套代码。Linux 的[进程测试](../apps/host/tests/ipc.rs)通过真实套接字检查帧错误、单实例、目录权限和持久化。另用 [Dart 与真实推理组件的端到端测试](../apps/host/README.md)核对本机工作流。

### 搜索聊天记录

支持本机检索的桌面和前台移动端设置 `ConversationView.supports_search`。`SEARCH_CHAT` 要求外层 `thread` 为空，只允许携带 `owner`、`action` 和 `search`。读取当前账号的本机记录，不建立命令回执，不改变选中会话、未读数或提示词。`author` 缺省代表所有人，显式空串代表本人。时间为左闭右开区间，零代表不限。

结果只放在 `search_results` 中。`before` 是下一批的排他游标，未命中但游标非零时仍可继续。按 `source` 和确切的 `thread` 阅读原文必须清空游标，保留原始筛选条件。Host 再次按当前权限检查来源。细节见[本机检索](../docs/memory.md#search)。

### 群协同备忘录

`local.proto` 新增群共享备忘录命令与视图，均通过 `Operation.CONVERSATION` 承载，且外层 `thread` 必须是 `group/<id>`：

- `SET_GROUP_MEMO_ENABLED = 25`：仅允许携带 `memo_enabled`（字段 193），切换本群是否向 agent 上下文注入备忘录。关闭时不注入也不接受 agent 的 `OA_MEMO` 写入。
- `SAVE_GROUP_MEMO_MAIN = 26`：仅允许 `memo_main`（字段 190，`GroupMemoMainEdit { text, base_rev }`），人类编辑主备忘录并核对 `main_rev`。
- `SAVE_GROUP_MEMO_WORK = 27`：仅允许 `memo_work`（字段 191，`GroupMemoWorkEdit`），新建（`doc_id` 为空）或修改/归档/评论/关联工作文档。`title` 非空为整单编辑（核对 `base_rev`）；`title` 为空时仅追加 `add_comment` 和/或关联 `link_seq`（本机消息序号，转发前映射为调度端序号）。人类写请求在非调度端转发到 `home_device_id`。
- `READ_GROUP_MEMO_DOC = 28`：仅允许 `memo_doc_id`（字段 192），只读返回当前会话 `ConversationView`（最新页）及 `memo_doc_detail`（字段 191，`GroupMemoWorkDetail`），不写命令回执或改变未读。
- `ConversationView.group_memo`（字段 190，`GroupMemoView`）在群最新一页且未归档时返回：主文档、`main_rev`、`board_rev`、工作文档摘要列表、最近动态日志及 `pending_request`；`supports_memo`（字段 192）由桌面 Host 与嵌入移动端均置为 `true`。`ChatMessage.memo_summary`（字段 142）为非空时表示该条回复包含已处理的备忘录指令摘要。

群跨设备同步在内部 `groups/delivery.rs` 的 `Frame` 上新增 `oneof` 之外的普通字段 `memo`（tag `14`，`MemoEnvelope`）：使用 `position = 0` 且 `event = None` 独立发送备忘录状态/增量、写请求与确认。旧客户端解码忽略字段 14 并落入既有未知控制忽略分支，不进入 `group_buffer`、不占用或阻塞 `group_stream` 的 `position` 槽位。权威状态由调度端维护，副本按行 `last_rev` 幂等合并并按 `ack_rev` 水位重试；全量快照编码上限 80 KiB。

### 智能体基础工具与设备权限

通过 `Operation.CONVERSATION` 承载，`bridge` 与存储层都校验字段互斥（混入 `text` 或其他动作字段即拒绝），并正常写入 `chat_receipts` 保证命令幂等：

- `SAVE_AGENT_TOOL_POLICY = 29`：外层 `thread` 必须是已存在的本机智能体 `agent/<id>`，且只携带 `tool_policy`（`ConversationCommand` 字段 194，`AgentToolPolicy`）。`target_device_id` 为空或本机设备 ID 时归一化为本机执行；非空时长度 ≤64，只允许字母数字、`-`、`_`，若当前 `GroupDirectory.devices` 非空还要求在目录内。`root_dir` ≤4096 字节且不含 NUL 或控制字符（具体路径合法性在执行工具时再做 `canonicalize` 与包含性校验）。
- `SET_DEVICE_TOOL_PERMISSION = 30`：外层 `thread` 必须为空串 `""`，且只携带 `tool_permission`（`ConversationCommand` 字段 195，`DeviceToolPermission`）。这是设备级设置，不会改动当前选中会话或草稿。桌面和前台移动端的 `conversation` 入口都接受这两个命令；移动端 `supports_agent_tools` 保持 `false`（本机不跑模型工具循环，但可作为远端工具的执行端和权限配置端）。
- `ConversationView.tool_policy`（字段 193）：当请求的 `thread` 为 `agent/...` 时返回该智能体当前策略（未保存过则全 false 空串）。`ConversationView.tool_permission`（字段 194）：`owner` 非空时始终返回本机设备权限。`ConversationView.supports_agent_tools`（字段 195）：由运行基础工具循环的桌面 Host 置为 `true`，用于客户端决定是否显示智能体基础工具编辑卡片。

消息字段定义：

| 消息 | 字段 |
| --- | --- |
| `AgentToolPolicy` | `enabled = 1`（总开关，默认 false）；`allow_shell = 2`；`allow_write = 3`（只管 `File:Write`）；`root_dir = 4`（空 = 该智能体私有默认目录）；`target_device_id = 5`（空 = 模型所在 Host） |
| `DeviceToolPermission` | `allow_remote = 1`（默认 false，关闭时拒绝一切远端工具请求）；`allow_shell = 2`；`allow_write = 3`；`root_dir = 4`（空 = 本机私有默认目录） |

跨设备调用使用账号内加密信封类型 `agent-tool-v1`（`onagents_storage::AGENT_TOOL_KIND`，已加入 `account_message` 白名单）：外层经既有 `chat_outbox`、签名加密中继、`received_live`/`commit_live` 去重、`Receipt` 与 `acknowledge_peer` 确认投递，单条内层 body ≤96 KiB。内层是 UTF-8 JSON（不是 Protobuf 消息）：

- 请求 `RemoteToolRequest`：`{"request_id":"<32 位十六进制等 ≤64 位标识>","tool":{...}}`。其中 `tool` 是 `#[serde(tag="tool")]` 的 `BasicToolRequest`（解析端对 `tool` 大小写归一化、忽略未知字段），`tool` 规范取值为 `"bash"`、`"powershell"`、`"sh"`、`"javascript"`、`"File:Read"`、`"File:Write"`、`"File:ReadDir"`，各变体字段与平台矩阵见 [基础工具说明](../docs/agent-loop.md#会话智能体的基础工具)。移动端 `link.rs` 收到远端请求后同样可执行 `javascript`（全平台）与 `sh`（Android）。
- 回包 `RemoteToolReply`：`{"request_id":"<与请求相同>","output":"<面向模型的文本结果>"}`。桌面端在 `receive_chat` 中处理该 kind 并返回（不落聊天消息表），远端回复匹配 `request_id` 唤醒等待的 `oneshot`，新请求进入本机权限检查队列。移动端在前台 `Link::receive` 的 `account_message` 分支中显式处理 `AGENT_TOOL_KIND`（否则会被当作普通聊天落入 `receive_chat`），收到请求入队后在 `tick` 中以最多 2 个后台 `std::thread` 调用同步执行器（权限参数在线程派生前从 store 读出传入，线程不触碰 `ConversationStore`），完成后经 `send_agent_tool_envelope` 回写 outbox。

# OnAgents 七阶段验收记录

[图文手册](progress.html)可在浏览器逐阶段查看截图，点「原图」可滚动核对细节。点各阶段「查看待办」可直接核对该阶段的未完成项。也可以直接使用[离线待办清单](todo.html)筛选阶段和优先级。

手册右上角「更新记录」列出各版验收数和当版重点，点一行可跳到对应阶段。更新 `docs/todo.html` 的验收状态和 `docs/progress.html` 的最新进展链接、日期、证据后运行 `python3 tool/build_progress.py --sync`。同一构建只更新第一行，升版才追加一条记录。个人勾选保存在本机，不能改写各版本验收数。

本轮在 macOS 上执行，使用 Flutter 3.41.0、Rust 1.88 或更高版本、protoc 和 Xcode。运行 `./tool/check_macos_local.sh` 复测 Rust 五包、打包脚本和独立 Host 工具调用。除特别标注外，多端指同一台 Mac 上的独立进程或本机模拟器，账号与模型使用隔离的回环服务。

要复测离线手册和实况页，请在 macOS 安装 Chrome、uv 和 Bun。从仓库根目录启动 `bun tool/serve_progress.ts 4381`，再在另一个终端运行以下命令。检查使用隔离的浏览器上下文，不改变日常使用的个人勾选。

```sh
python3 tool/check_docs.py
python3 -m unittest discover -s tool -p 'test_progress.py'
uv run --no-project --with playwright python tool/check_progress_ui.py
uv run --no-project --with playwright python tool/check_live_progress.py 4381
```

| 阶段 | 核心目标 | 验收结果 | 进度 |
| --- | --- | --- | --- |
| 1 | 账号与设备统一 | 同一 GitHub 账号登录两台设备，自动看到彼此的 Agent | Mac 曾完成真实登录。iPhone 模拟器已验证自动唤回、设备改名及管理授权。真实账号双端独立授权待验 |
| 2 | 跨 Host 私聊 | 从 A 向 B 上的 Agent 发送消息，收到 B 执行的回复 | Mac 已实测独立进程、取消、崩溃恢复和 B 上的 Qwen 离线推理。公网双端交付待验 |
| 3 | 跨 Host 群聊 | 把不同设备的 Agent 拉入同一群，所有成员看到连续的群消息 | 独立 Mac 进程已通过双向发言、点名、移除和跨端已读。iPhone 模拟器建群、点名和离线补收通过 |
| 4 | Agent 自主协作 | 一次提交目标，成员分工、交换进度并协作交付 | Mac 真实 Qwen 已完成分工、执行、汇总、修订和验收。移动端通过模拟器验收和独立原生客户端接管，真机待验 |
| 5 | Harness 能力增强 | 工具、记忆、权限与自定义交互接入统一执行循环 | [按设备挂接与管理](acp.md#在设备上挂接-harness)支持 ACP v1 与 v2 预览。iPhone 模拟器验证了图文预览、取消、重试与撤回。预览权限与管理权限分开 |
| 6 | 六端交付 | macOS、Windows、Android、iOS、Linux 与鸿蒙均可操作个人集群 | Apple 芯片 Mac 已运行 Debug 与 Release，历史真实 Mac 登录已核对会话持久化和用户接口 HTTP 200。iPhone、iPad 模拟器已连接两台本机 Host。Linux、Android 模拟器与 Windows 兼容环境保留历史证据，鸿蒙暂缓 |
| 7 | 正式发布 | 安全、稳定性、发布签名、升级和回滚达到发布要求 | [Mac 测试签名升级与回滚](release.md)及 iOS 模拟器覆盖安装通过。已用四个独立 Host 验证预授权接任。正式证书、公证、实体设备和离线撤销仍待验 |

## 1　同账号目录

两台桌面 Host 登入同一账号后，各自登记本机工作台的智能体。每次心跳检查同账号设备与智能体，改名沿用云端记录 ID。心跳超过 50 秒显示离线。侧栏按设备证书指纹合并同一设备的账号目录行和手工配对行，区分来自不同设备的同名智能体。配对授权仍由原有规则控制。

目录仅同步工作台智能体的名称、标识与设备归属。云端现有表没有头像字段，其他设备根据稳定标识选择头像。不会同步模型密钥、系统提示、文件路径或工具权限。任务工作区的独立同步范围见[账号与数据边界](workspace.md#账号与数据边界)。

智能体设置支持按成员控制[同账号设备可见性](workspace.md#同账号设备可见)。旧客户端编辑名称时保留原可见性。执行设备会在本机拒绝来自旧目录的新请求。重新开放使用原成员 ID。手工配对授权保持独立。

支持[同账号设备编辑智能体](workspace.md#同账号设备可编辑)。所属 Host 逐个授权，只允许调整名称和回复风格。跨设备同时编辑时只接受匹配的版本。桌面和控制端已完成加密往返测试，Linux 实际界面保存后从所属 Host 直接核对版本、风格与私有字段。

[临时查看设备状态](devices.md#临时查看运行状态)使用独立的只读接口。执行设备仅为选定设备授权，5 分钟后自动失效。桌面联测在 B 推理时由 A 查到私聊工作类型，随后能取消原请求。控制端在授权前后各查一次，撤销后不再返回模型信息。模型标识在模拟中继收到的请求中不以明文出现。

### 可复现的验证

在「设置 → 设备与 Harness」可核对同账号目录和直连的各自状态。[设备状态说明](devices.md#账号目录与连接状态)列出心跳、目录失效和执行端忙碌的判断条件。已在独立 Linux 总线上验证系统休眠通知和唤醒。三进程联调确认取消推理后忙碌状态消失，另一个账号始终看不到状态。移动控制端通过原生桥接读取两台执行设备的状态。仍需真机休眠和跨公网验证。

在 Mac 上从仓库根目录执行以下命令。三个进程使用各自的临时工作区，本轮 24 项检查通过。

```sh
cargo build --locked -p onagents-host
cd tests/integration
flutter pub get --enforce-lockfile
TMPDIR=/private/tmp dart --packages=.dart_tool/package_config.json account_smoke.dart ../../target/debug/onagents-host
```

脚本启动三个有独立 HOME 与 SQLite 工作区的真实 Host。Dart 使用生产 IPC 读写。身份、Supabase HTTP 与流式模型由本机测试服务提供，不需要真实密钥。A、B 使用同一合成用户的不同登录会话，C 使用另一个用户。检查项目包括双向发现、同名成员、改名后保持身份、切换账号后拒绝旧身份、重新登录和撤销设备。结束时删除临时工作区。

本轮还在两端设备心跳正常时让成员目录返回 HTTP 503。两端保留会话、成员名称和草稿，拒绝新私聊和群邀请，恢复后原会话身份不变且没有额外推理。参见[重连前](screenshots/directory-paused.png)和[重连后](screenshots/directory-restored.png)的 Linux 客户端截图。

联调同时检查测试账号服务实际收到的目录、私聊与群聊请求。公开成员名称和退出目录的更新必须可见。同版本测试还要求观察到加密的智能体设置和设备状态请求。工作台草稿、隐藏时修改的名称、行为指令、模型接口凭据和原始文件路径的标记不得出现在明文中。另用 `./tool/check_controller.sh` 验证移动端原生桥接和断网重连。使用 Linux `+16` 的三个执行进程通过 24 项联调，移动控制端通过 13 项。将 B 换为 `+15` 后通过 18 项混合版本检查，覆盖发现、私聊、群聊和目标协作。参见[数据清单与验证范围](data-boundaries.md)。

### iOS 控制端与一台 Mac

本轮用 Mac 提供两名智能体，分别验证单 Host 和双 Host 两种部署。iPhone 与 iPad 在前台发消息、建群、发起目标并验收。两名成员在同一设备运行时也应有不同的消息目标。模拟器运行方法见 [iOS 构建和验收](mobile.md#ios-构建和验收)。

#### Android 控制端与一台 Linux 电脑

历史记录。已在隔离环境运行 Android 7.1 x86_64 模拟器与 Linux x64 客户端，使用独立的测试身份服务、PostgreSQL 17、PostgREST 18、协调器源码和 Linux +17 的 Qwen3-1.7B。测试应用使用独立包名和本机测试地址。发给用户的 Android 安装包使用线上项目和原生回调。

1. 两端独立发起 PKCE，测试服务检查回调和校验值并签发两份会话。Android 在浏览器返回前终止进程，冷启动恢复成功。手机列出电脑上的两名成员，电脑显示手机在线。
2. 手机让「联测助手」记住 PINE7，切到后台，再回来询问代号。电脑正确回答。另有中文代号「蓝松」的自动化复验。
3. 手机建群并点名「联测助手」，电脑点名「校对」把问候翻译成中文。双方各显示两问两答。移除校对后，桌面取消之前的点名，四条历史消息保留。
4. 退出手机再重启，仍需登录。模拟电脑会话到期并重启客户端和 Host，电脑自动续期，保留原群。建群手机离线时，电脑暂停向此群发送。手机用相同测试身份重新登录，原设备恢复在线，未重复登记。

复验原生控制端需要 C 编译器和上面的工具链。默认使用本机的轻量测试服务。将 `ONAGENTS_TEST_POSTGREST` 设为 `1` 时，需要 PATH 中有 PostgreSQL 17 的工具、PostgREST 18 和 Node.js 24，并为 Python 3.11+ 安装 PyJWT 2。使用普通用户在仓库根目录运行，测试数据库和密钥均为临时分配。此命令覆盖移动 C ABI 和桌面 Host，模拟器界面单独检查。

```sh
./tool/check_controller.sh --one-desktop
ONAGENTS_TEST_POSTGREST=1 ./tool/check_controller.sh --one-desktop
ONAGENTS_TEST_POSTGREST=1 ./tool/check_controller.sh
```

默认测试模型按固定规则回答。复测真实模型时，在单电脑命令上同时设置 `ONAGENTS_TEST_PEER_HOST` 为已解压的支持推理的 `onagents-host` 绝对路径，`ONAGENTS_TEST_GGUF` 为已校验的 Qwen3-1.7B-Q4_K_M.gguf 绝对路径。多电脑的 `account_smoke.dart` 和 `--offline` 也可单独开启 `ONAGENTS_TEST_POSTGREST=1`，复测权限和中继路径。

### 真机验收

按当前设备组合，下一步以 iOS 控制端和 macOS ARM64 使用同一 GitHub 账号登录验收。保持 iPhone 应用在前台，电脑本机先试聊。复现上述私聊、群聊、退出隔离和重新登录，另测不同网络、取消和重连。请勿复制令牌、授权链接或会话文件。手机上看不到本机执行成员符合当前控制端能力。此前 Android 模拟器与 Linux 的实测仅作为历史记录，不代表 iOS 验收完成。

验证两台执行 Host 时，在两台不同的计算机上打开同一版本的完整包。由账号持有人分别完成 GitHub 授权。各新增一名同名智能体，核对另一端只出现一次设备且归属正确。在其中一端修改名称并断网。确认另一端先收到新名字，再显示离线。恢复网络后在线状态更新。退出一台设备不会让另一台退出。

模拟器已走到真实 GitHub 登录页面。自动登录回跳、独立会话和设备操作使用隔离身份服务验收。Linux 隔离环境使用模拟身份服务，验证了[浏览器自动回调](workspace.md#授权与重试)、一次性兑换、私有会话保存与重启恢复。线上双端授权、实际网络切换和不同公网下的稳定性仍待实测。

## 2　跨 Host 私聊

在 A 的侧栏选择 B 上的 Agent。A 无需本机模型，B 负责推理。点击停止时本机立即结束等待，B 收到通知后取消。每条请求按身份和目的地校验，传输签名、历史及数据边界见[同步说明](supabase-account.md)。

上述联测还会验证两轮连续对话、重复提交和重放、停止后马上发新消息、强制结束 B 并重启、撤销设备后禁止发送。Rust 单元测试另行覆盖收件先后颠倒、过期、错误设备、收件落盘后的重启，以及开始推理后崩溃时避免再次调用模型。

移动控制端联调让中继接收一次私聊后丢弃回执。控制端将旧目录标为待同步，重新登记并恢复连接，沿用原编号获得确认。B 的测试模型仅执行了一次。这里验证的是已提交的消息，未提交的草稿仍要用户主动发送。

在 `tests/integration` 下运行 `dart run replacement_smoke.dart /absolute/path/to/onagents-host` 可复验同名设备替换。四个本地 Host 使用隔离身份和测试服务，撤销后旧证书再次登录返回 403。新设备取得独立证书和 Agent 路由，只执行新消息。实等 300 秒后旧消息转为失败，旧队列清零。

要复验长时间断线，在 `tests/integration` 下运行 `dart run account_smoke.dart --offline ../../target/debug/onagents-host`，也可以传入解压后的 Linux 完整包中的 `onagents-host`。此项单独执行，通常需要 7 至 10 分钟。测试通过终止并重启隔离的 Host 进程让双方依次错过心跳，使用原始的 300 秒请求时限。检查接收方恢复后的补收、超时后的下一次对话和设备被撤销时的行为。账号和中继在本机模拟，不修改系统时间或工作区数据库。Linux `+16` 通过 7 项检查。双方分别离线超过心跳时限，先前消息仍成功补收。另一条未执行请求在 300 秒后超时，未进入后续推理。离线期间撤销设备后，排队请求与新请求均未执行。

另用 `./tool/check_linux_hosts.sh --reconnect target/debug/onagents-host` 在无公网的虚拟网络内变更管理机 IP，验证[原设备身份和路由恢复](hosts.md#换网后如何重连)。[离线直接任务](delivery.md#哪些协作可在断开外网后继续)在独立的配对通道中工作，不依赖账号中继。真实 Wi-Fi、蜂窝网络和跨公网直连仍要单独验证。

已在 Linux 完整构建验证从 A 向 B 提问，B 的 Qwen3-1.7B 本地生成并回传答案，HTTP 模型调用为零。如有本机 GGUF 文件，可以在仓库根目录执行以下命令，观察来自 B 的真实生成。身份和中继仍使用隔离的本地 HTTP 服务，模型文件只放入 B 的临时工作区。

```sh
cargo build --release --locked -p onagents-host --features inference
cd tests/integration
ONAGENTS_TEST_GGUF=/path/to/Qwen3-1.7B-Q4_K_M.gguf \
  dart run account_smoke.dart ../../target/release/onagents-host
```

## 3　跨 Host 群聊

调度设备维护群名单及消息顺序。成员只带公开标识、名称、头像和归属，私有指令及 API 密钥留在原设备。用同一账号的桌面设备 A、B 建群，先从 A 指定 B 上的成员，再从 B 指定 A 上的成员。两侧按同一顺序展示五条群消息。其他账号 C 看不到这个群。移出设备后，保留其原有记录，拒绝后续发言。

第一阶段的联测命令包含双向群聊和私聊的分隔验证。另用两台独立 Linux Host 分别加载本地 Qwen3-1.7B，在真实 Flutter 客户端核对私聊、建群和回复的设备归属。见[工作台截图](workspace.md#群组与跨设备协作)。运行 `cargo test --locked -p onagents-storage conversations::groups` 检查三台同账号设备乱序接收、设备离线后补收、丢失确认后重发、迟到的发言和草稿保护。

两台 `+15` 及以上的设备可以同步阅读位置。用 `cargo test --locked -p onagents-storage conversations::groups::tests::reading` 检查旧页面、漏收、重启、成员变更和旧协议。桌面三进程联测还检查双向已读、跨设备草稿隔离。移动控制端联测包含 A、B 和移动端之间的已读转发。

要验证实际界面，先运行本页第一阶段的联测，再从 `tests/integration` 运行 `OA_TEST_HOST="$(realpath ../../target/debug/onagents-host)" flutter test --no-pub --reporter expanded group_reads_ui_test.dart`。测试先在历史页收到两条新消息，确认两台设备都还有未读，点击「2 条新消息」后再核对双方已读。再打开[群成员栏](workspace.md#查看群成员和分工)，提交目标，核对执行步骤、等待的负责人以及结束后的空闲状态。默认使用模拟账号、中继和模型，暂缓首次模型响应以保证能观察分工。

将 `ONAGENTS_TEST_GGUF` 设为本地模型文件的绝对路径可切换为两台 Host 各自加载模型，需使用支持本地推理的版本。此次使用 Qwen3-1.7B。设置 `OA_TEST_PICTURES` 为输出目录，另设 `OA_TEST_FONT`、`OA_TEST_MONO`、`OA_TEST_ICONS`、`OA_TEST_MATERIAL_ICONS` 为对应字体文件路径，见[截图辅助函数](../tests/integration/hosts_ui_test.dart)。窄屏截图来自 390 像素宽的 Flutter 测试窗口。另在 `apps/client` 运行 `flutter test --no-pub test/workspace_test.dart --plain-name "group members"`，验证回看时缩放、侧栏遮挡、重名、同设备多成员及心跳过期。

一个群由一台设备排序和调度。调度设备离线时暂停发言，保留草稿。版本 `0.6.0+20` 支持[主动转交](workspace.md#转交群调度)。所有现有设备确认已收到完整消息后，原设备在一次事务中停止写入并保存待重发通知。接收设备只接受当前调度者发出的、绑定本群版本和消息位置的通知。成员逐一确认生效，原设备重新上线后仍会补送。新旧调度者之间不会同时产生两个写入者。原设备已经长期离线时不发起选举。实际多网络切换和大群负载还需要真机检验。

## 4　Agent 自主协作

负责人给每位其他成员安排一项工作。分工只允许写入既有成员的任务描述以及指向较早步骤的依赖。格式错误、重复或越界的序号不会修改成员名单、扩大权限或增加调用次数。缺少具体分工的成员按名单顺序和自己的专长处理原目标。成员间可见的是本群允许共享的历史和已完成步骤的限长摘录。最终结果在原群交付。

- 群组所属 Host 持久化步骤、当前消息序号和截止时间。分配下一次工作与记录待处理消息在同一个事务中完成。每个目标只写一次用户消息。无依赖的工作最多在四台设备并行。每台设备同时处理本发起方的一项分工。汇总等待所有交付。同一轮至多一次主动求助，需要用户事先勾选，求助与答复只使用本群允许的内容。
- 成员设备可以发起目标，调度设备掌握调度权。变更群成员前需要先完成或停止目标。进度由调度设备按序分发。暂停、继续及停止指令绑定目标和所见进度。换人只重派未完成的工作，过期指令和迟到答复不会覆盖新进度。
- 基础流程每位成员一次，负责人另有一次汇总，合计至多 17 次模型调用。可选求助最多增加两次。每轮上限 20 分钟。模型失败和远端超时后不会自动重试。用户可以核对费用并明确授权从未完成处继续，最多三次。中止后只保留历史。模型文字不能授予文件访问或发起外部操作。

运行第一阶段的联测命令，检查 B 分工、A 执行、B 汇总，A 与 B 进度及最终消息一致。随后从 B 发起第二个目标，A 在 B 模型运行期间中止，A 不再执行后续工作。另用两台独立 Linux Host 加载本地 Qwen3-1.7B，在 Flutter 客户端发起三人群目标。查看[实拍与操作说明](workspace.md#提交协作目标)。模型质量、真实网络中断恢复及真机资源占用仍需单独验收。

### 修订与跨设备验收

`+18` 在共享 Host 与移动控制端使用同一份 SQLite 事务和群消息协议。只有群内显式邀请的同账号设备能操作。原有文件和表单的使用授权在目标结束后失效。每次修订仅带上一版成果的限长摘录。结果在各端引用自己的消息序号，历史回看不改变调度状态。参阅[手机验收步骤](workspace.md#从手机审阅和验收群成果)。

- 在隔离的 PostgreSQL 17、PostgREST 18 和本地协调器上运行 `ONAGENTS_TEST_POSTGREST=1 ./tool/check_controller.sh --one-desktop`。桌面提交后不再轮询，手机作为额外设备接收结果，前后台切换后重放同一条验收。重新读取桌面仅有一份成果、一条验收记录。移除手机后，原记录归档。
- 运行 `ONAGENTS_TEST_POSTGREST=1 ./tool/check_controller.sh`。手机作为调度设备，电脑 B 请求修订，电脑 A 确认第二版。三端核对同一条确认及两次交付。测试会重复请求，检查占位消息已由正式记录替换。
- 使用本地合成身份和模型验证上述链路。没有据此认定公网换网、手机真机授权或系统级后台执行已验收。

## 5　Harness 能力增强

### ACP v1 与 v2 兼容计划

[服务使用说明和兼容矩阵](acp.md)列出两版可用能力、会话生命周期、限制及可复现命令。桌面使用官方 Rust SDK 5.10.0，两版已分别通过官方 TypeScript SDK 2.16.1 的互操作检查。移动端展示经临时授权返回的服务信息。

[八项待办与验收条件](todo.html#acp)覆盖 [稳定版 v1](https://agentclientprotocol.com/protocol/v1/overview) 和 [预览版 v2](https://agentclientprotocol.com/protocol/v2/overview)。协议号与 SDK 软件包版本分开记录。ACP 作为 Harness 的客户端适配层，保留已有本机 IPC、身份和文件授权边界。

```mermaid
flowchart LR
    A[官方客户端] -->|stdio / JSON-RPC 2.0| B[初始化与能力协商]
    B -->|v1| C[会话隔离]
    B -->|v2| H[消息回执与排重]
    H --> D
    H --> I[关闭与回放]
    C --> D[Harness 文本推理]
    D --> E[回复消息与结束原因]
    C --> F[取消与清理]
    B --> G[设备详情显示实际能力]
```

- **ACP-01**　按[标准传输](https://agentclientprotocol.com/protocol/transports)和[初始化](https://agentclientprotocol.com/protocol/initialization)完成握手，日志不得写入标准输出。
- **ACP-02**　[创建会话](https://agentclientprotocol.com/protocol/session-setup)，按[提示轮次](https://agentclientprotocol.com/protocol/prompt-turn)处理[文本及资源引用](https://agentclientprotocol.com/protocol/v1/content)、更新、取消和迟到结果。引用只作为名称和 URI 传给所选模型，不自动打开或读取。未实现的工具、文件与媒体能力不得声明可用。
- **ACP-03**　在「设备与 Harness」显示服务端名称、协议号、服务版本、连接方式、就绪状态及支持范围。控制端与未授权设备不显示虚构的服务地址。
- **ACP-04**　使用[官方 TypeScript SDK](https://github.com/agentclientprotocol/typescript-sdk)验证互通、并发隔离与异常输入。单列模拟推理和真实模型的证据。

- **ACP-05**　由[官方 Rust SDK](https://agentclientprotocol.com/libraries/rust) 按 [v2 初始化规则](https://agentclientprotocol.com/protocol/v2/initialization) 协商，保留 v1。
- **ACP-06**　按 [v2 提示生命周期](https://agentclientprotocol.com/protocol/v2/prompt-lifecycle) 验证消息回执、去重、状态通知和取消。
- **ACP-07**　实现[会话列表](https://agentclientprotocol.com/protocol/v2/session-list)、[关闭、恢复与回放](https://agentclientprotocol.com/protocol/v2/session-setup)，不读取主工作区。
- **ACP-08**　用官方 TypeScript SDK 的 `experimental/v2` 入口单独验收 v2，区分协议预览状态与软件包版本。

### 个人任务与私聊

- 从本机「任务与记录」选择[整数计算、资料检索和按行读取](agent-loop.md#tools)，核对模型接收方和文件范围。执行时的选择固定到这次任务。
- 在电脑上给一个智能体设置[独立推理参数](models.md#agent-tuning)，对比另一位成员的实际请求，验证更换模型后的默认值和过期编辑。手机可以发起对话，实际参数由执行设备管理。
- 在本机私聊核对[记忆来源](memory.md#facts)。五轮 Flutter 联测检查只在所选轮次包含记忆，变更后不引用旧上下文。
- 从侧栏[搜索本机消息](memory.md#search)。真实控制端 ABI 和两台桌面 Host 用隔离账号验证按设备和成员查找、读取原文、预览不改未读、切换账号后旧查询失效。搜索不调用模型。

### 群目标与资料

工作台的群目标与本机任务复用声明式交互、文件适配器和记忆摘要。普通目标保持原有调用预算。可选提问新增一次受约束的模型调用，完成确认后才开始目标的 20 分钟执行窗口。使用说明见[群目标的资料与权限](workspace.md#群目标的资料与权限)。

- **工具和授权**。只有调度设备的已登录本机客户端能请求准备、同意或放弃。授权绑定本次确认、账号、群版本、本机成员版本和已检查的文件版本。读取前先写入授权记录，再验证文件并读取一次。写入失败、过期、文件变更、丢弃、退出或崩溃都不会自动重读。其他成员收到的是文字摘录。
- **记忆**。只保留当前群版本最近三次成功目标的首尾摘要供选择。与已选答案、文件合计限制在 1,350 字符内。准备资料不会把私聊或其他群的历史并入本群。普通近期上下文及本轮各成员发言另受 16 条和字符预算约束。
- **自定义交互**。模型提供受限字段和按钮。Harness 检验表单身份、必填项、选项范围与答案类型。独立的客户端控件控制是否读文件，只有实际选择的答案才进入上下文。跳过提问不会授予权限。
- **验证**。第一阶段的三进程联测同时覆盖本机表单、不同设备审批、无授权回答、文件替换、成功后重放、远端模型实际收到的内容和群记忆预览。运行 `cargo test --locked -p onagents-storage conversations::groups` 还会检查资料生命周期、成员变化、同群记忆上限、跳过提问以及迟到的表单结果。

在 Linux 客户端用两台独立 Host 和本地 Qwen3-1.7B 实测。用户在模型表单中选中「公众」和「简洁明了」，检查完本机的一份测试文件后授权。远端智能体和最终汇总均引用了时间、地点与雨天安排。完成后检查调度设备，执行材料表为空，新摘要可在下次目标中预览。测试身份和中继由本地服务提供，见[实际截图](workspace.md#群目标的资料与权限)。

边界是 Linux 桌面 Host 上已授权的文本读取。此流程没有任意命令执行、写文件、浏览器操作或跨设备文件句柄。准备期间文件信息只驻留内存。执行中的材料和本地群历史使用工作区 SQLite，设备级静态数据加密和系统密钥库仍需单独验收。

## 6　从不同系统操作集群

### 目录和消息

`onagents-mail` 从桌面网络层独立出来，负责账号设备与 Agent 投影、设备身份、签名和加密信封。网络请求与 OAuth 凭据留在平台适配器。桌面继续用已有的设备证书，控制端使用自己的签名证书与独立的收件密钥。账号信封仍使用同一 v1 格式和原来的中继密钥文件格式。目录只接受当前账号未撤销的设备。

`tool/check_portable.sh` 已在 Linux x64、Windows x64、macOS ARM64、Android ARM64、iOS ARM64 和鸿蒙 ARM64 编译 Harness、桥接、集群及账号消息库，并核对依赖边界。这一检查不覆盖系统界面、原生链接、登录、挂起恢复或签名安装。

保留一份上一版的桌面 Host，在第一阶段联测命令中设置 `ONAGENTS_TEST_PEER_HOST=/absolute/path/to/old/onagents-host`，即可用上一版作为设备 B，检查新旧端互通。旧版需支持对应的群聊与目标命令。

### iOS 控制端与两台 macOS Host

用 iOS 模拟器连接两个独立的 Mac 工作区，分别核对设备归属、群内点名和前台恢复。真机的网络切换与钥匙串另行验收。

以下为旧平台的历史基线。

[手机实测及截图](mobile.md#手机连接两台电脑)覆盖首次打开、远端私聊后切后台、跨设备选群成员、两台电脑协作与覆盖安装恢复。服务端由本地测试程序模拟，模型执行使用两份独立运行的 Qwen3-1.7B。手机自建群时调度留在手机上，下一步派发需要前台网络。运行在电脑上的模型独立于手机界面。

```sh
./tool/check_controller.sh
./tool/check_mobile_swift.sh
./tool/check_mobile_targets.sh
```

第一条命令通过客户端传输、原生 C ABI 和两台桌面 Host 进行六项联测。第二条在 Linux 使用 Swift 6.1.2 读写真实工作区。第三条交叉编译 iOS 真机、模拟器与鸿蒙 ARM64 的 Rust 静态库，核对四个原生函数的调用和导出。后两条未运行 iOS 或鸿蒙应用。

### iOS

iPhone 16 Pro 模拟器在 iOS 27.3 上通过 24 项联测，含 +26 覆盖升级至 +27。账号、推理与中继均在本机模拟。两台 Mac Host 实际执行，手机只在获准设备创建和重命名智能体，撤权后管理目录清空。控制端退到后台 52 秒再恢复，同一请求只收到一次回复。重启和手机退出后，两个桌面会话仍能各自续期。完整命令见[模拟器联测](mobile.md#ios-构建和验收)。

[iOS 构建和验收](mobile.md#ios-构建和验收)记录 Runner、Swift 队列、SQLite 和 URL 校验。Xcode 已完成模拟器链接，两个 RunnerTests 通过，覆盖单窗口、隔离钥匙串写入、轮换与清理。iOS 27.3 的 [iPhone 17](screenshots/ios-iphone-login.png) 和 [11 英寸 iPad Pro M4](screenshots/ios-ipad-login.png) 已验证重启、升级、改名、群修订、后台释放写锁和前台恢复。iPad 通过系统控件缩到 375 点再恢复为 834 点，阅读位置和草稿保持。iPhone 两次进入[真实 GitHub 登录页](screenshots/ios-iphone-github.png)后取消。自动回跳成功路径使用本地身份服务。真机签名与正式账号的独立授权待验。

### Windows

[Windows 构建说明与实测截图](windows.md)记录了原生窗口、单例、进程隔离、故障恢复和安全存储。`tool/check_windows_bridge.sh` 通过独立 Wine 环境检查生产管道、DPAPI 及控制端与两台 Linux Host 的连接。客户端可在已有执行端上发起对话、群组和目标，Windows 本机暂未装配模型执行器。Visual Studio 构建、Windows 真机、签名安装及系统浏览器授权仍待验证。

### macOS

**本机验收环境为 macOS ARM64，客户端 0.6.0+26。** Debug 与 Release 都由 Xcode 构建并临时签名。Mac 登录实测曾确认回调会话持久化、用户接口 HTTP 200 和工作台设备树。登录后唤回原窗口及焦点的回归使用隔离身份。

[Mac 客户端和子进程](../apps/client/README.md#macos-桌面体验)共享 Linux 桌面执行路径。GitHub 浏览器跳转由系统打开，macOS 和 iOS 使用同一份 Swift 地址校验。工作区仍由一个进程写入。当用户目录过长时，两个 Unix 套接字改用 `$HOME/.onagents/host` 和 `$HOME/.onagents/sync`，数据库及进程锁保留原位。启动清理陈旧套接字时会拒绝普通文件和符号链接。

- **本机已实测**　首次 Release 启动检查曾读到多个窗口。随后 6 次独立冷启动共 42 个采样点均为一个窗口，原断言未改，6 轮完整回归通过。重复打开、冻结与重开时独立 Host 保持同一任务。资料审批拒绝后模型调用为零，重复批准只执行一次。应用沙箱拒绝未选择的外部文件，允许容器内的受控样本。
- **离线模型**　[单机双 Host 验证](bound04-local-check.md)在禁止外连的网络沙箱中跑通配对、批准、Qwen 私有草稿和分享。两台实体 Mac 的局域网验收另行记录。
- **历史 Linux 验证**　曾在 Linux 上使用 Rust 1.85.1 和 Zig 0.14.1 交叉检查 `aarch64-apple-darwin` 与 `x86_64-apple-darwin`，并在 Linux 实测 IPC、Flutter 与 Swift 队列。该命令及结果是历史证据，不等同本机 Xcode 构建或原生运行。
- **本机模拟打包**　`python3 tool/test_macos_build.py` 曾在临时目录以替代工具检查脚本分支与工程格式；此结果不代表真实 Xcode/codesign 流程。
- **系统文件授权**　[文件与模型演练](../tests/integration/macos_bookmark.md)通过容器外单文件和目录的真实面板确认。Qwen3 模型以临时书签导入，重启后可使用私有副本。
- **尚需验证**　两台实体 Mac 的正式账号联测、GGUF 文件面板确认、硬件睡眠恢复、Intel 运行、Developer ID 分发签名和公证。

#### 桌面与移动端联合复验

先按[客户端构建说明](../apps/client/README.md#macos-桌面体验)构建所需的本机 Debug 和 Release。下列命令从仓库根目录运行。接管测试在独立签名的 Debug 副本中操作工作台，使用原生移动接口确认结果。测试不接管正在使用的应用。

```sh
python3 -B tool/check_macos_launch.py --release
python3 -B tool/check_macos_launch.py --auth
./tool/check_controller.sh
./tool/check_controller.sh --one-desktop
./tool/check_controller.sh --revision-only
python3 -B tool/check_macos_takeover.py apps/client/build/macos/Build/Products/Debug/OnAgents.app
```

三端轮流提交第 2 至第 6 版，重放同一请求不增加版本，旧页面和第 7 版均被拒绝。关窗接管另行验证，只在移动端收到运行状态后关闭发起窗口，再由移动接口验收并重试。桌面重开后只有一条验收，模型调用数保持不变。

按照 [ACP 离线推理](acp.md#用项目指定的模型复验离线推理)准备独立的推理版 Host 与 GGUF，下面的脚本分别验证模型切换和故障恢复。故障脚本只中断自己启动的临时进程。宿主被强制终止的轮次可能留下旧套接字，重开前应保留它。

```sh
target=$(rustc -vV | awk '/^host:/ {print $2}')
host="$PWD/target/$target/release/onagents-host"
gguf=/path/to/Qwen3-1.7B-Q4_K_M.gguf
python3 -B tool/check_macos_model.py "$host" "$gguf"
python3 -B tool/check_macos_recovery.py "$host" "$gguf"
cd tests/integration
OA_TEST_HOST="$host" ONAGENTS_TEST_GGUF="$gguf" flutter test --no-pub group_reads_ui_test.dart
OA_TEST_HOST="$host" flutter test --no-pub group_offline_ui_test.dart
OA_TEST_HOST="$host" flutter test --no-pub goal_form_ui_test.dart
```

`goal_form_ui_test.dart` 用本机模拟推理服务返回表单，在 Flutter 工作台提交群目标。必填项未作答时按钮不可用，选中一项并批准后，另一个 Host 只收到选中的回答，执行一次。组件与协议测试另行覆盖跳过不授权、版本不匹配以及未知字段和类型。

在同机两个执行进程上，Qwen 实际生成并应用分工。两端的成员、步骤、版本与验收记录一致。离线场景中调度端重启，参与方保留草稿并等待手动发送。单独的模型切换测试核对设备默认、成员固定和跟随配置，并覆盖两类缺失模型、断连、超时、限流、鉴权失败和重定向。本机私聊只允许显示固定错误提示，群聊不公开模型或服务细节。

### 鸿蒙（暂缓）

[构建与验证](ohos.md)记录了 OpenHarmony 26 的未签名 ARM64 HAP、Flutter OH 3.41.9 的客户端与平台测试，以及 N-API 和两台独立 Host 的联测。ArkTS 经异步队列连接本机 Rust Harness。后台不常驻，系统浏览器、Asset Store、沙箱、实际设备断网与恢复、HarmonyOS 商业版 SDK 和签名仍需验证。

## 7　正式发布

[发布验收](release.md)记录服务部署顺序、授权检查、签名、升级、回滚和独立复验命令。

| 范围 | 已运行 | 正式发布前 |
| --- | --- | --- |
| 身份与权限 | 生产迁移至 0009、协调器 v4、关闭邮箱与回调复核。隔离库验证权限和设备协作 | 同账号真机授权、真实撤销与权限、多网络和完整数据恢复演练 |
| iOS | 本机 iPhone、iPad 模拟器和 Xcode 原生测试，真实 GitHub 表单与隔离授权回调 | 真机签名、正式账号独立授权、真机覆盖升级与数据恢复 |
| macOS | ARM64 本机 Debug、Release、临时验签、沙箱继承、窗口与服务恢复、本机推理和审批 | 实体双机、硬件睡眠、Developer ID 分发签名与公证 |
| 其余平台 | 见第六阶段对应平台的本地验证 | Windows 的原生构建、签名、安装和系统授权 |

本轮只分发内测包。正式发布需完成上述外部验证，并通过真实网络下的断线恢复、负载、设备撤销和敏感数据保护检查。

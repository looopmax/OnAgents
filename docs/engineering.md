# 工程边界与 Harness 接入

[Flutter 客户端](../apps/client)共用纯 Dart SDK。macOS 和 Linux 通过[独立进程](../apps/host)持有 [Harness](../crates/runtime/src/lib.rs)。iOS 通过 Swift 队列驱动应用内的前台[移动宿主](../crates/mobile)，Android 通过私有 Binder 服务在独立进程中加载同一套移动宿主。桌面端另行装配[个人空间](hosts.md)的网络适配器。业务执行与 Host 关联共用本机入口，持久化和远端协议保持独立。

## 先确定代码归属

| 要改什么 | 入口 | 哪一层拥有决定权 |
| --- | --- | --- |
| GitHub 登录和会话恢复 | [登录页](../apps/client/lib/auth/login_page.dart)、[平台适配](../packages/platform/lib/src/auth) | 客户端拉起浏览器并验证 GitHub 身份。桌面端令牌由独立 Host 续期，iOS 通过 Keychain 保存会话，Android 凭据仅由客户端管理 |
| 按设备查看智能体、私聊和群组 | [工作台](../apps/client/lib/workspace)、[会话存储](../crates/storage/src/conversations.rs) | 客户端管理交互，Harness 通过本机协议管理记录、修订和模型调用，禁止从 P2P 直接提交本机会话命令 |
| 任务、设备、会话或控件的消息格式 | [protocols](../protocols/README.md) | Protobuf 定义是唯一来源。Rust 构建时生成，Dart 生成文件随源码提交 |
| 类型、交互定义和回答校验 | [core](../crates/core/src) | 校验控件与表单身份，拒绝未知行为 |
| 一次运行的开始、推进、取消、暂停和结束 | [runtime](../crates/runtime/src) | Harness 持有活动任务，验证每次模型回调的归属 |
| 任务状态、调用预算、授权和成员交接 | [scheduler](../crates/scheduler/src) | 事务内做决定，提交后交出可执行动作 |
| 已验收对话、私聊记忆建议与检索 | [memory](../crates/memory/src) 与 [会话库](../crates/storage/src/conversations) | memory 只处理文本与评分。会话库校验身份、聊天来源、群成员和记忆版本，控制只读预览和单次选用 |
| 同账号消息与群调度 | [mail](../crates/mail/src)、[群协议](../crates/storage/src/conversations/groups.rs) 和 [群目标](../crates/storage/src/conversations/goals.rs) | mail 校验目录身份和收件信封。设备平台层保管登录会话。群调度和任务提交由当前调度设备在本机事务内处理 |
| 提示词、调用类型、分词预算和模型返回值 | [models](../crates/models/src/lib.rs) | 共享调用约定与上下文裁剪。宿主选择实际推理后端 |
| 本机计算和资料查找 | [工具清单](../crates/tools/src/registry.rs) 与 [调度器](../crates/scheduler/src/tools.rs) | 工具接收有界的整数或本次批准的文本快照，调度器控制多轮回送，桌面宿主固定本轮的模型接收方。见[执行过程](agent-loop.md#tools) |
| 资料身份与读取 | [tools](../crates/tools/src/lib.rs) | 统一限制与 `FileAccess` 接口。Linux 的固定文件描述符实现需要显式启用 `linux-files` |
| 数据库、事务、备份与恢复 | [storage](../crates/storage/src) | 实现 `Repository` 和 `Journal`。SQLite 文件锁、迁移和 WAL 归适配器所有 |
| 空间成员关系、身份、控制版本与撤销 | [cluster](../crates/cluster/src) | 独立可移植库，只依赖共享类型和通用编解码、摘要库。`HostStore` 实现独立的持久化接口 |
| 开放与收发 | [agents](../crates/cluster/src/agents.rs) 和 [mailbox](../crates/cluster/src/mailbox) | 校验地址、投递去重、持久审批和任务领取。驱动接入见[独立装配](../crates/README.md) |
| 隔离推理 | [isolated](../crates/runtime/src/isolated.rs) | 一次纯文本调用，与本机工作互斥。网络层无法调用模型 |
| Host 间通信 | [network/links](../crates/network/src/links) | 可选 QUIC 适配器，负责认证连接、邀请、在线状态和直连传输。不能调用工作区调度器 |
| 附近设备发现 | [network](../crates/network/src/lib.rs) | 显式开启和限时收发，发现信息不授予执行权限 |
| 原始字节到命令、回执编码 | [bridge](../crates/bridge/src/lib.rs) | 校验大小与版本，绑定原始报文摘要，复用 Harness 入口 |
| 前台单例、原生凭据、C ABI | [mobile](../crates/mobile/src) | 组合运行时和 SQLite，校验当前持有者，关闭或重新打开工作区 |
| Android Client 与服务 | [Android 原生端](../apps/client/android/app/src/main) | 客户端串行处理 Binder 请求。独立服务取得私有目录、调用 JNI、维护写锁，详见[移动端接入](mobile.md) |
| 单例、进程、IPC、模型安装、子进程、定时器 | [apps/host/src/desktop](../apps/host/src/desktop) | Linux 进程负责系统资源与调用方身份，实际推理由隔离的工作进程执行 |
| 协议、命令、连接、重连和回执 | [client_sdk](../packages/client_sdk/lib) | 纯 Dart，向上提供状态流，向下依赖可注入的传输接口 |
| 系统通信、原生文件选择与导出 | [platform](../packages/platform/lib) | Linux Unix 套接字、相邻进程启动、移动通道和系统选择器。文件选择不代表读取许可 |
| 主题、插画、头像、通用面板 | [ui](../packages/ui/lib) | 只接收展示数据。设备分工示例有独立模拟标识，无法提交真实命令 |
| 动态表单、续接输入、交接时间线、版本对比 | [chat](../packages/chat/lib) | 使用 SDK 数据类型和回调，不持有传输或执行器 |
| 窗口、页面、任务入口、设备面板 | [apps/client](../apps/client/lib) | 创建会话并装配组件，用户操作绑定实际展示的版本 |

[模拟群聊](../examples/demo)和[内存模拟服务](../packages/demo)单独构建，使用独立协议。生产客户端没有模拟引擎依赖。缺少本机适配器时展示服务不可用状态。[移动端选型实验](../experiments/mobile-host)独立保留，Bun、TypeScript 和 Wasm 均不参与产品启动。

## 依赖方向

箭头表示编译期依赖。图中只画影响复用的主要边。

```mermaid
flowchart TB
  App[apps/client] --> Chat[chat]
  App --> Platform[platform]
  App --> SDK[client_sdk]
  Chat --> SDK
  Chat --> UI[ui]
  Platform --> SDK
  Example[examples/demo] --> Demo[demo]
  Example --> UI
  Host[apps/host Linux] --> Bridge[bridge]
  Embed[tests/embedded] --> Bridge
  Host --> SQL[storage]
  App --> IPC[Android IHarness.aidl]
  Service[Android HarnessService] --> IPC
  Service --> JNI[Android JNI]
  JNI --> Mobile[mobile]
  Mobile --> Bridge
  Mobile --> SQL
  Embed --> SQL
  Host --> Net[network]
  Net --> Cluster[cluster]
  SQL --> Cluster
  Cluster --> Core[core]
  Bridge --> R[runtime]
  R --> S[scheduler]
  SQL --> S
  S --> Model[models]
  S --> T[tools]
  S --> Core
  S --> Mem[memory]
  Model --> Mem
```

通过本机身份认证后，宿主调用 `Request::host_control` 区分设备管理和工作区命令。前者验证显示版本后进入 `Links`，后者进入 `Harness`。远端仅解码 [Host 消息](../protocols/hosts.proto)。任何生产网络入口都不持有 `Harness` 引用或资料授权。

[协作驱动](../crates/network/src/links/mesh)只向可信宿主交出持久化后的任务。宿主在本机执行位置空闲时调用 `Links::reserve`，用 `begin_text` 和 `end_text` 管理独立调用，并在每次轮询检查任务是否仍有效。宿主挂起后不得使用超出在线窗口的核验结果。见[脱离应用的并发示例](../crates/network/src/links/tests/delivery/embedded.rs)和[复验步骤](delivery.md#如何复验)。

运行时数据首先通过本机 IPC 或宿主提供的字节交换进入 `bridge`。SDK 和 Harness 两端各自按 [v3 协议](../protocols/local.proto)编码。进程间的长度头、同用户认证、系统生命周期均由外层处理。按默认特性构建的运行时与协议桥没有监听端口、进程启动、Tokio、SQLite、HTTP 客户端、llama.cpp 或 Flutter 依赖。

## 给新的宿主接入 Harness

可执行参考是 [进程内调用与回执](../tests/embedded/harness.rs)、[文档提供方与授权测试](../tests/embedded/grants.rs)和 [Linux 异步驱动](../apps/host/src/desktop/service.rs)。

1. 宿主在私有工作区打开一个写入器，接入 `Harness::new(repository, files)`。默认用 `NoFiles`，未接入权限机制时拒绝所有资料操作。每个工作区串行提交，禁止一个窗口或一个成员自行创建执行器。
2. 对已验证调用方的命令正文执行 `Request::decode`。将 `Environment` 和可变 Harness 交给 `request.submit`。进程内接入可从 `Environment::embedded` 开始，显式声明模型可用性。此配置关闭安装和附近发现。
3. 按返回的 `Dispatch.action` 分派。只有 `Infer` 产生一次新模型调用。提交成功前不得启动模型或读取正文。模型适配器用真实分词器调用 `Call::fit`，只返回本次文本与用量。输入上限为 6,144 个 token，输出按调用类型设上限。成员交接记录由 Harness 生成。
4. 宿主安排工作线程、超时和周期检查点。保持 `Invocation.ticket` 原值，正常结束和失败均调用 `advance`。若它返回下一次调用，表示下一角色的额度已独立提交。过期、跨实例和已取消的返回值会被忽略。检查点只记录活动耗时。
5. 通过 `snapshot` 查询所选任务和分页，按需传入当前调用凭据与流式内容。只有当前公开正文可进入预览。宿主附加模型安装、发现状态，再用 `encode_reply` 返回有界回执。
6. 收到取消、停止或超时时，宿主必须实际终止对应原生工作并回收资源。用户发出的停止请求须通过 `STOP_HOST` 校验当前活动。系统将挂起或关闭进程时，宿主先停止原生工作，再调用 `shutdown` 并释放实例。恢复时重新打开仓库，等待用户明确重试。

### 宿主必须遵守的约束

- **唯一写入者**　Linux 进程持有账户运行锁。SQLite 适配器在迁移和中断恢复前独占数据库旁的 `.writer` 文件，直到关闭连接。锁文件可以保留，禁止运行中删除。不同工作区或内存库仍须由应用生命周期管理单例。
- **事务**　替换存储时，任务、事件、会话游标、投影、用量和回执必须在同一事务内提交。出错时全部回滚。终态写入失败后停止受理工作，重新打开仓库进行恢复。随包 SQLite 保证迁移与 `RETURNING` 语法兼容，替换为系统 SQLite 须验证版本和锁语义。
- **副作用**　同一命令 ID 只允许相同的原始字节。命令回执用于防重复提交，安装和临时发现的实际状态以最新快照为准。启动安装或发现时保留动作给出的活动标识，后续在 `Environment` 中原样传回。提交后进程意外退出不自动补发副作用。失败或结束的发现需用户重新开启，旧命令不能恢复监听。
- **资料**　提供方的 `inspect` 只捕获元数据与不可变版本。用户看到的清单必须和绑定逐项一致。批准后由 `read_approved` 固定版本并验证读取前后身份，拒绝替换和内容变化。后续角色只接收受限的内存交接。系统选择器和模型表单无权代替用户批准。
- **边界**　`bridge` 提供 Rust API 和 Protobuf 正文编解码。移动端的 [C ABI v1](../crates/mobile/include/onagents_mobile.h) 单独封装在 `mobile`，JNI 只属于 Android 工程。移动端的配对与跨设备执行仍待接入。Rust 目标编译、原生链接、设备实跑和应用发布分别验收。

## 最小验证路径

[架构检查](../tool/check_architecture.py)要求生产 Rust 工作区成员、应用与 Dart 包先登记依赖方向。单独的网络适配器不能链接工作区执行器，平台通道由 `packages/platform` 创建，Android 只有独立服务可以构造 `HarnessEndpoint`。接入新平台或模块时，同步核对依赖表和[反例测试](../tool/test_architecture.py)。这些静态检查覆盖依赖图、清单和典型源码写法，进程与授权边界还需实际故障测试。

所有改动直接在 `main` 上开发。先用 `git status -sb` 检查本机改动，工作区干净时运行 `git pull --ff-only origin main`。推送前检查远端是否前进，保留已有提交和本机工作。日常构建和测试使用隔离环境，只有专门的管理命令才使用 Supabase 管理令牌。

在仓库根目录执行。桌面 Host、网络层与完整工作区构建需要 Rust 1.88 或更新版本。移动端独立构建仍以各包声明为准。请安装 Cargo 和 protoc。验证和打包脚本需要 Python 3.11+。构建 SQLite 适配器还需要 C 编译器。

```sh
cargo build --locked -p onagents-runtime -p onagents-bridge
cargo test --locked -p onagents-embedded -p onagents-mobile
./tool/check_mobile_abi.sh
./tool/check.sh --rust-only
```

要把库交给其他 Rust 宿主，在完整仓库中运行 `python3 tool/build_harness.py`。脚本在新的工作区验证嵌入测试，将源码、锁文件、协议和测试打成 `dist/OnAgents-0.6.0-harness.tar.gz`。解压后可直接运行上面的前两条 Cargo 命令。普通包没有应用工程、网络发现和推理引擎。加上 `--with-hosts` 生成 `OnAgents-0.6.0-harness-hosts.tar.gz`，包括可选网络适配器和可脱离 Linux 入口运行的 QUIC 集成测试。详见[独立源码包说明](../crates/README.md)。

[架构检查](../tool/check_architecture.py)检查 Cargo 本地依赖、传递依赖、共享库里的系统调用入口、Dart 包引用与示例隔离。完整检查另需 Flutter、Dart 和 OpenSSL。当前暂缓鸿蒙适配，运行 `./tool/check.sh --skip-ohos`。无参数时仍会覆盖原有全部平台检查。脚本在启动子进程前清除管理令牌、服务密钥、数据库连接串与真实账号会话。使用 `python3 tool/check_docs.py` 离线复核文档内的仓库链接和锚点。可选的 [代码生成比对](../tool/check_protos.sh)需要 [protoc_plugin](../protocols/README.md)。

```sh
rustup target add x86_64-unknown-linux-gnu x86_64-pc-windows-msvc aarch64-apple-darwin \
  aarch64-linux-android aarch64-apple-ios
./tool/check_portable.sh x86_64-unknown-linux-gnu x86_64-pc-windows-msvc aarch64-apple-darwin \
  aarch64-linux-android aarch64-apple-ios
```

[六目标脚本](../tool/check_portable.sh)逐一构建 Rust 库，也可只传一个目标。要运行 Android 测试，需 adb、NDK、API 24 以上的测试设备，并安装对应的 Rust 目标。示例采用 x86-64 模拟器，ARM64 设备使用 `aarch64-linux-android`。

```sh
rustup target add x86_64-linux-android
export ANDROID_NDK_HOME="$ANDROID_HOME/ndk/28.2.13676358"
ANDROID_SERIAL=emulator-5554 ./tool/check_embedded_android.sh
```

[设备脚本](../tool/check_embedded_android.sh)用 NDK 链接真实 SQLite，将测试程序复制到所选设备的临时目录。覆盖执行循环和移动宿主的单例状态。模型输出由测试提供，退出后清理。Android 生产入口另用 [APK 检查](../tool/check_android_client.py)验证。真实推理、单例和双端发现分别按 [Linux 运行说明](../apps/host/README.md)和 [Harness 生命周期](harness.md)验证。

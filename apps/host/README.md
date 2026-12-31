# OnAgents 本机 Host

这里是桌面进程适配器（[Linux 与 macOS](src/desktop)）。它持有一份 [Rust Harness](../../crates/runtime)，接入 Unix 套接字、计时器、SQLite、受约束文件读取、局域网发现和 llama.cpp 工作进程（macOS 默认构建未开启推理特性）。任务调度、授权、会话和恢复由共享库负责。其他平台接入时请从[工程边界](../../docs/engineering.md)开始。当前支持单独的本机成员和至多 16 个可编辑的三人组。每个小组同时只能有一项未完成任务。一个 Harness 同时只运行一个生成步骤。命令只通过同一用户的 Unix 套接字接收。可选的[设备发现](../../docs/devices.md)短时收发局域网组播，未配对设备没有远程调用权限。

## 连接 ACP 客户端

独立构建的 `onagents-host --acp` 使用官方 Rust SDK 协商 v1 或预览版 v2。服务使用标准输入输出，接受文本与资源链接。当前会话和回放记录只存在于进程内存。macOS 应用包内的辅助进程依赖沙箱继承，终端和编辑器应选择独立构建的可执行文件。见 [启动步骤、兼容范围与 SDK 复验](../../docs/acp.md)。

## 多 Host 互联

[个人空间](../../docs/hosts.md)由本机 Linux Host 持有一份 `Links`，通过独立的 `hosts.sqlite3` 保存设备证书、私钥、成员关系和已验证地址。信任库使用单独的写锁和 `0600` 权限，不做额外加密。普通单机启动不开空间监听。管理设备在已有成员或发出邀请时监听可信局域网 UDP 47719，暂停时释放。成员设备仅在主动开放智能体后监听同一端口。[直连投递](../../docs/delivery.md)仅接受有界文本，本机用户逐条授权执行并审核回传。消息、草稿与状态保存在同一信任库。对等端无法提交本机命令。

## 使用与打包

解压整个目录并打开 `onagents`。客户端自动连接或启动本机 Harness，登录页显示连接状态。通过 GitHub 登录后即可创建智能体并下载或导入模型。关闭窗口会保留服务，需停止时进入「设置 → 设备与 Harness」。详见[工作台](../../docs/workspace.md)、[执行循环](../../docs/agent-loop.md)和[重构验证记录](../../docs/refactor-results.md)。

以下命令仅供开发。从仓库根目录运行，需要 Python 3.11+、Flutter、Rust 1.88+、protoc、Clang 和 libclang、CMake、Ninja、C/C++ 编译器以及 [Linux 客户端依赖](../client/README.md)。首次构建会编译 llama.cpp。内存紧张时可降低并行度。

```sh
CMAKE_BUILD_PARALLEL_LEVEL=3 CARGO_BUILD_JOBS=3 python3 tool/build_linux.py --auth-config ~/.config/onagents/supabase.json
```

输出在 `dist/OnAgents-0.6.0-linux-x64.tar.gz`。包内有 Flutter 客户端、Host、推理组件和第三方许可，不含模型权重。Linux 运行时依赖 GTK 3、GLES 2、标准 C++ 运行库和中文字体。需要随包附带 Debian 的 GLES 加载库时，同时传入 `--gles` 和 `--gles-license` 指向动态库和匹配的版权文件。

## macOS 桌面构建与自动拉起

在 macOS 上可直接编译本机 Host 并与客户端组成应用包（`onagents-host` 放入 `OnAgents.app/Contents/MacOS/`，客户端启动时自动探测并拉起）：

```bash
ONAGENTS_AUTH_CONFIG=~/.config/onagents/supabase.json FLUTTER_BIN=/path/to/flutter bash tool/build_macos.sh --release
```

需要兼容仓库锁定的 `lucide_icons 0.257.0` 的 Flutter（如 3.41；3.44 起 `IconData` 改为 final class 与该版本不兼容）。默认构建不编译 llama.cpp 推理组件；如需在 Apple Silicon 本机真实推理，用 `HOST_FEATURES=inference FLUTTER_BIN=/path/to/flutter bash tool/build_macos.sh --release`（arm64 llama.cpp 已从源码启用，模型固定 `Qwen3-1.7B-Q4_K_M.gguf` 并校验 SHA-256 后放进数据目录即 Ready）。同时本机 Host 已内置协调器任务自动执行器（`src/desktop/coordinator.rs`）：数据目录存在 `supabase-account.json` 时会自动上线认领分派给本机群成员的任务步骤并用本地 Harness 执行回传。若要让本机 Host 接入 Supabase 账号自动配对，在客户端完成 [GitHub 授权](../../docs/supabase-account.md)，会话将自动写入 Host 数据目录的 `supabase-account.json`：沙盒 App 数据目录为 `~/Library/Containers/<bundle-id>/Data/.local/share/onagents/`，非沙盒直跑为 `$HOME/.local/share/onagents/`。

## 模型提供方配置（OpenAI 兼容协议）

Host 支持两种模型提供方，由数据目录下的 `model-provider.json`（0600，客户端设置页原子写入）决定并每秒热加载：

- `mode: "openai"`：统一使用 OpenAI `/chat/completions` 协议调用配置的 `base_url`、`model`，请求头 `Authorization: Bearer <api_key>`（`api_key` 为空则不发送 Bearer 头，但就绪判定要求非空配置）。字段还包括 `temperature`（默认 0.7）、`max_tokens`（默认 1024，并按 Harness 当前 `Mode` 上限截断）、`timeout_secs`（默认 180，限制 5–900）。Harness 传入的 ChatML prompt 会被解析成标准 `system` / `user` / `assistant` `messages`（去除 `<|im_start|>` 标签与 `/no_think` 标记）。就绪条件：`base_url`、`model`、`api_key` 三者非空；此时无需本地 GGUF 文件也视为模型 Ready（本机工作台与协调器任务共用此路径）。采用 SSE 流式请求（`stream: true`，附带 `stream_options: {"include_usage": true}`；若服务端因不支持 `stream_options` 返回 400 则自动去掉该字段重试一次）。字节级增量解析 SSE：完整行切分前保留残余字节，因此网络分片把 UTF-8 汉字或 JSON 从中间切断也能无损拼装；忽略 `: 注释` 保活帧与 `reasoning_content` 思考增量，遇到 `data: [DONE]` 结束，结束时对未满一行的尾帧做收尾解析。每个新增 `delta.content` 片段实时调用 Harness 的 `partial` 预览回调（本机工作台生成过程实时显示正文），完成后返回完整拼接正文。token 用量优先取流式末块 `usage`，缺失时按字符数保守估算并限制在合法范围。HTTP 非 2xx 错误会截断并脱敏正文。
- `mode: "local_gguf"`：使用本地已验证的 `Qwen3-1.7B-Q4_K_M.gguf`（需 `--features inference` 构建）。

## 边界与恢复

- [协议](../../protocols/README.md)使用一次一条请求的 Unix 套接字。运行锁和 IPC 入口固定在 `$HOME/.local/share/onagents`。同一主目录下启动时只允许一个 Harness，数据另存时再持有该目录的锁。客户端只从应用相邻路径启动 Host。装有 Host 的目录应由本人或系统管理，避免其他用户改写可执行文件。
- 数据目录为 `$XDG_DATA_HOME/onagents`，未指定绝对路径时回退到 `$HOME/.local/share/onagents`。SQLite 适配器打开数据库前先取得同目录的 `workspace.sqlite3.writer` 独占锁，连接关闭后自动释放锁。运行中不可删除锁文件。目录权限为 `0700`，新建文件默认仅本人可读写。`workspace.sqlite3` 使用 WAL，包含本机资料、会话、事件、交互回答、成员设置、任务目标、资料路径与文件身份、指令、草稿、用量和命令回执。小组稿件会保存选中的原文摘录、来源行号和问答。完整文件没有单独存档，短文件可能全部包含在摘录中。旧版数据库会在升级前备份为同目录，以原版本命名为 `workspace.v1-时间戳.sqlite3` 或 `workspace.v2-时间戳.sqlite3`。数据库未加密，同一系统账户中的进程处在同一个信任边界内。
- 指定文件时只读取元数据。单次批准绑定所选文件和当前修订，授权后检查身份、大小与时间，按固定描述符读取 UTF-8 文本。任何路径分量为符号链接、重复文件、内容变化或格式不符都会被拒绝。修改或中断重试需要再次批准。模型不能添加文件或执行命令。
- 进行中的文字仅供显示。每次调用先计入次数，再读取资料与启动子进程。每约 2 秒记录一次运行时长。取消或停止会打断子进程，过期结果无法写回。异常退出后的任务标为中断，用户重试才会继续。原命令 ID 与原始字节摘要匹配时返回当前状态，不重复执行。
- 单任务限 12 次调用、累计 15 分钟生成时间。单人成稿需一次调用，小组成稿需四次，打开「让 AI 先提问」会额外使用一次调用。发起前检查剩余额度。每次最多 6,144 个输入与 2,048 个输出 token，超过限制会说明原因。每次生成重新验证并加载本地 GGUF，使用 CPU，最多 4 个推理线程。安装向导和推理组件的限制见[模型说明](../../docs/models.md)。

## 开发检查

```sh
./tool/check.sh --rust-only
# 单独验证同一回环接口上两个发现实例的可见性，需允许 IPv4 组播
cargo test --locked -p onagents-network discovery_loopback_only -- --ignored
CMAKE_BUILD_PARALLEL_LEVEL=3 cargo test --locked --release -p onagents-host --features inference
CMAKE_BUILD_PARALLEL_LEVEL=3 cargo build --locked --release -p onagents-host --features inference
```

默认特性不编译原生推理引擎，适合快速验证数据库、文件、协议及真实进程通信。此构建会明确报告缺少推理组件。`--features inference` 构建才能安装模型并生成正文。

### 三个 Host 的独立进程和客户端联测

先解压 Linux 完整包，下方示例假定解压目录为 `/tmp/OnAgents`。在仓库根目录执行。工具依赖与双端发现相同。脚本自动清理自己的隔离网络和临时工作区。

```sh
(cd tests/integration && flutter pub get --enforce-lockfile)
./tool/check_linux_hosts.sh /tmp/OnAgents/onagents-host
./tool/check_linux_hosts.sh --client /tmp/OnAgents/onagents-host
```

### 双端设备发现

在仓库根目录执行下列命令。先解析集成测试依赖。Linux 需允许普通用户创建用户与网络命名空间，安装 util-linux、iproute2，内核支持 veth。向[脚本](../../tool/check_linux_discovery.sh)传入解压后的服务路径即可，无需模型。脚本新建两个临时工作区，通过虚拟网卡连接两个真实进程。隔离失败即退出，不会改用现有局域网。

```sh
(cd tests/integration && flutter pub get --enforce-lockfile)
./tool/check_linux_discovery.sh /path/to/OnAgents/onagents-host
```

[客户端测试](../../tests/integration/discovery_smoke.dart)验证默认关闭、改名、双方可见、对方退出后过期、再次加入更新临时标识以及拒绝过期操作。[运行截图](../../docs/screenshots/devices-nearby.png)来自同样的隔离方式。

### 本机模型与会话

在仓库根目录构建带推理特性的服务后，可执行下列额外测试。将 `MODEL` 指向与支持清单匹配的模型文件。测试创建隔离数据目录，额外占用约 1.1 GiB，正常结束后清理。它启动真实进程并导入模型，不自动下载权重。推荐 `--harness` 路径。模型按目标生成问题，暂停后重启，提交类型化回答并重复提交，再续接与验收四轮，检查压缩事件、重启恢复和首轮原文。历史资料样例另有 `--team-only` 测试。无参数模式保留了之前的专项样例断言，结果受小模型内容质量影响。

```sh
cd tests/integration
flutter pub get --enforce-lockfile
dart --packages=.dart_tool/package_config.json local_smoke.dart \
  "$PWD/../../target/release/onagents-host" "$MODEL" --harness
```

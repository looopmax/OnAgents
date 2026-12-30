# 通过 ACP 连接 OnAgents Harness

在桌面端「设置 → 设备与 Harness」中，展开本机或已授权的远端设备。服务卡显示名称、服务版本、协议版本、传输方式、模型配置和支持的操作。未获授权时不能查询对方的私有运行状态。iPhone 和 iPad 是控制端，本机不提供 ACP 推理服务。

![iPhone 模拟器经授权查看 Mac 的 ACP 服务信息](screenshots/ios-peers-acp.png)

[Agent Client Protocol](https://agentclientprotocol.com/) 在这里用来连接编辑器或其他客户端与桌面 Harness。同一账号的设备发现、消息投递和群组历史仍由 [OnAgents 的设备通道](devices.md)负责。使用同账号私聊时无需启动额外的 ACP 进程。

## 启动桌面服务

用 Rust 1.88 或更高版本和 protoc 构建独立 Host。以下命令适用于 Apple Silicon 的 macOS。Intel 使用相应的 Rust 主机目标。

```sh
target=$(rustc -vV | awk '/^host:/ {print $2}')
cargo build --locked --target "$target" -p onagents-host
printf '%s\n' "$PWD/target/$target/debug/onagents-host"
```

在支持 ACP 的客户端里，将输出的绝对路径设为可执行文件，参数填写 `--acp`。由客户端拉起进程并持有标准输入和输出。不要从终端直接启动应用包内带沙箱继承权限的辅助进程。

```json
{
  "command": "/absolute/path/to/onagents-host",
  "args": ["--acp"]
}
```

一条连接使用一套协商后的协议。标准输出只发送换行分隔的 JSON-RPC 数据，不监听 TCP 端口。客户端需提供有效的绝对工作目录。目录只用于会话元数据和恢复校验，不改变文件访问权限。

```mermaid
flowchart LR
  Editor[ACP 客户端] -->|stdio| Init[初始化]
  Init -->|v1| Request[发送提示并等待结果]
  Init -->|v2 预览| Queue[排队与消息回执]
  Request --> Harness[内存中的 Harness]
  Queue --> Harness
  Harness --> Model[本机选定的模型提供方]
  Model --> Reply[回复与结束原因]
  Reply --> Editor
```

## 兼容范围

[Rust SDK](https://agentclientprotocol.com/libraries/rust) 固定为 `agent-client-protocol 5.10.0`，启用 `stdio` 和 `unstable_protocol_v2`。客户端对照使用 [TypeScript SDK](https://github.com/agentclientprotocol/typescript-sdk) 2.16.1。SDK 软件包版本与协议版本分开管理。

| 操作 | [v1 稳定版](https://agentclientprotocol.com/protocol/v1/initialization) | [v2 预览版](https://agentclientprotocol.com/protocol/v2/overview) |
| --- | --- | --- |
| 会话 | 初始化、新建、独立上下文 | 新建、列出、关闭、同一进程内恢复和回放 |
| 提交 | 同一连接只接受一个活动请求，忙时返回错误 | 同会话排队，插入时返回消息回执，按幂等键去重 |
| 停止 | 只接受匹配当前会话的取消 | 区分入队前后的取消，关闭会话清理未处理回合 |
| 完成 | 回复更新和结束原因 | 回复更新、完整消息和会话状态 |
| 适配入口 | [服务实现](../apps/host/src/desktop/acp/v1.rs) | [服务实现](../apps/host/src/desktop/acp/v2.rs) |

- 两版都接受[文本与资源链接](https://agentclientprotocol.com/protocol/v1/content)。每次输入合计最多 1,500 个 Unicode 标量，包含分隔符和资源引用的文字。资源名称及 URI 会传给选中的模型，因此不要把带密钥的地址放进提示里。服务不会自动读取其文件或网页内容。
- 当前实现将生成完成的一条回复作为一个消息块发送。无图片输入、终端执行、嵌入资源读取或外部 MCP 服务。拒绝未支持的目录、系统提示与配置选项。
- 每条连接最多 64 个会话。每次模型调用最多使用最近 8 轮完整问答，一个进程同时只执行一次模型推理。v2 的消息回放与模型上下文分开保存。排队、消息历史和重试数分别有上限，超限返回错误。
- [v2 回执和取消](https://agentclientprotocol.com/protocol/v2/prompt-lifecycle)与[会话恢复](https://agentclientprotocol.com/protocol/v2/session-setup)仅在同一服务进程中有效。退出服务后，临时历史与回执随内存释放，不写入已登录用户的聊天库。需要续接时保留进程及会话标识。
- 服务按进程的数据目录读取默认模型配置。终端、应用沙箱和测试账户可能使用不同目录。未配置时可完成握手和能力查询，推理会明确失败。OpenAI 兼容服务和本地 GGUF 的前置条件见 [Host 的模型配置](../apps/host/README.md)。配置有效只说明本地就绪条件满足，不代表外部服务可达。

## 复验

从仓库根目录执行。需要 Node.js 和 Bun。脚本在临时目录安装锁定的 SDK，可用 `--sdk-dir /path/to/node_modules` 指向已安装版本。两组脚本均隔离 HOME，使用回环推理夹具。

```sh
target=$(rustc -vV | awk '/^host:/ {print $2}')
host="$PWD/target/$target/debug/onagents-host"
python3 tool/check_acp.py "$host"
python3 tool/check_acp_v2.py "$host"
```

这两组检查覆盖协议握手、错误输入、会话隔离、取消、重复请求、关闭及重放。完整验收条件见 [ACP 计划](todo.html#acp)。

### 用项目指定的模型复验离线推理

安装 CMake，准备 [Host 支持的 GGUF](../apps/host/README.md)。`--gguf` 在临时 HOME 复制权重，只写入本地模型配置。每个协议版本都在独立的进程里运行。已有官方 SDK 时可加 `--sdk-dir /path/to/node_modules`，无需下载依赖。

```sh
target=$(rustc -vV | awk '/^host:/ {print $2}')
cargo build --locked --release --target "$target" -p onagents-host --features inference
host="$PWD/target/$target/release/onagents-host"
python3 -B tool/check_acp.py "$host" --gguf /path/to/Qwen3-1.7B-Q4_K_M.gguf
```

本轮 Apple 芯片 Mac 上，官方 SDK 2.16.1 的 v1 客户端收到 `7 + 4 = 11` 的答案，v2 预览客户端收到 `8 + 5 = 13` 的答案。脚本核对返回值、会话标识、`end_turn`、进程退出和工作区未变。此检查不衡量模型质量，也不访问其他客户端的账号。

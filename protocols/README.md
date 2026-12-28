# OnAgents 线协议

## M0 模拟协议

[demo.proto](demo.proto) 定义合成演练用的独立命名空间。线协议版本为 1。每个 WSS 二进制消息封装一个 ClientCommand 或 ServerFrame。当前服务只保留单个内存空间，限可信测试网络。关闭服务会丢弃数据。生产身份、持久化和跨 Host 权限仍以[协议设计](../docs/protocol.md)为准。

- 连接后发送 SYNC，收到完整快照后再开放操作。跨版本请求返回错误。接收方允许额外未知字段。
- 命令使用随机 ID。模拟引擎对最近 512 条命令去重。同 ID 不同载荷拒绝，重复命令返回当前快照。任务变更携带任务 ID 和修订号，修改与验收还需匹配当前成果版本。
- 资料编号从 1 开始。审批只允许非空、不重复的有效编号。拒绝后可以重新申请，或交付标明缺口的草稿。
- 临时片段按消息标识和从零开始的序号追加。缺片时等待最终快照，重连先取快照。没有离线提交队列。

## Linux 本地协议

[local.proto](local.proto) 定义 `onagents.local.v1`，供 Linux Flutter 客户端与同机 Host 私下通信。它和 `onagents.demo.v1` 是不同协议，消息类型、操作枚举及版本不能互换，也不承载 WSS 演练或生产网络协议。

从 0.2.1 起，[主客户端](../docs/harness.md)固定连接 `$HOME/.local/share/onagents/host.sock`。`XDG_DATA_HOME` 只影响首次启动时选用的存储目录。每条 Unix 域套接字连接只传一条命令和一条回执，双方都以四字节大端长度前缀包住 Protobuf。命令上限为 64 KiB，回执上限为 1 MiB，读写超时为 5 秒。Host 仅接收当前用户 UID 的连接，并要求数据目录仅当前用户可访问。

`Command.version` 和 `Reply.version` 当前必须为 1。Host 拒绝其他命令版本，客户端拒绝其他回执版本。Protobuf 解码保留兼容未知字段的能力，但新增字段不会让旧端理解新行为。除 SYNC 外的操作需提供随机命令 ID。除 START 外，任务变更带当前任务修订号，修改或验收还要带当前草稿版本。SYNC 使用 `task_id` 选择任务，0 选择最近创建的任务，`offset` 是倒序历史的起始行。断线后客户端重新同步并核对状态，不会自动重发未确认操作。

历史每页最多 40 项，`task_id = 0` 默认选择本页首项。正在执行的生成或安装会在快照中带上 `activity_id`，空闲时为空。停止服务或取消安装必须把用户操作时看到的标识放回 `expected_activity`，后台工作发生变化后会拒绝旧操作。重复命令先检查已持久化的回执，完全匹配时返回最新状态，不再执行副作用。

## 生成与核对

使用 protoc 3.21.12、Dart protoc_plugin 24.0.0 和 protobuf 5.1.0。在仓库根目录执行，先将 Pub 全局可执行目录加入 PATH。Dart 生成文件提交在客户端源码中，Rust Host 由 `apps/host/build.rs` 在 Cargo 构建时直接从 proto 生成。

```sh
dart pub global activate protoc_plugin 24.0.0
protoc -Iprotocols --dart_out=packages/demo/lib/src/generated protocols/demo.proto
protoc -Iprotocols --dart_out=apps/client/lib/local/generated protocols/local.proto
git diff -- packages/demo/lib/src/generated apps/client/lib/local/generated
./tool/check.sh
```

Rust 的 prost-build 在构建时直接读取协议。验证程序让 Rust 编码一条批准命令，Dart 解码后检查字段，再把有中文修改意见的命令交给 Rust 解码。两次传输都附带一个未知字段，并单独断言拒绝主版本冲突。该程序只供工程测试，不是用户端 CLI。

`./tool/check.sh` 覆盖客户端、模拟协议的 Rust/Dart 互测以及 Linux 上的 Host 测试。Linux 的[进程测试](../apps/host/tests/ipc.rs)通过真实套接字检查帧错误、单实例、目录权限和持久化。另用 [Dart 与真实推理组件的端到端测试](../apps/host/README.md)核对本机工作流。

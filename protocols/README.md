# M0 线协议

[demo.proto](demo.proto) 定义合成演练用的独立命名空间。线协议版本为 1。每个 WSS 二进制消息封装一个 ClientCommand 或 ServerFrame。当前服务只保留单个内存空间，限可信测试网络。关闭服务会丢弃数据。生产身份、持久化和跨 Host 权限仍以[协议设计](../docs/protocol.md)为准。

- 连接后发送 SYNC，收到完整快照后再开放操作。跨版本请求返回错误。接收方允许额外未知字段。
- 命令使用随机 ID。模拟引擎对最近 512 条命令去重。同 ID 不同载荷拒绝，重复命令返回当前快照。任务变更携带任务 ID 和修订号，修改与验收还需匹配当前成果版本。
- 资料编号从 1 开始。审批只允许非空、不重复的有效编号。拒绝后可以重新申请，或交付标明缺口的草稿。
- 临时片段按消息标识和从零开始的序号追加。缺片时等待最终快照，重连先取快照。没有离线提交队列。

## 生成与核对

使用 protoc 3.21.12、Dart protoc_plugin 24.0.0 和 protobuf 5.1.0。在仓库根目录执行，先将 Pub 全局可执行目录加入 PATH。

```sh
dart pub global activate protoc_plugin 24.0.0
protoc -Iprotocols --dart_out=packages/demo/lib/src/generated protocols/demo.proto
./tool/check.sh
```

Rust 的 prost-build 在构建时直接读取协议。验证程序让 Rust 编码一条批准命令，Dart 解码后检查字段，再把有中文修改意见的命令交给 Rust 解码。两次传输都附带一个未知字段，并单独断言拒绝主版本冲突。该程序只供工程测试，不是用户端 CLI。

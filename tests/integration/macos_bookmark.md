# macOS 临时文件、目录和模型授权演练

演练创建一个随机标识的临时签名应用、该应用独占的空沙箱容器和 `/private/tmp` 下的两个合成资料夹。`BookmarkHost` 使用当前仓库的真实 Host 二进制，保留沙箱继承权，在用户选择前启动。它位于测试包的 `Contents/Helpers`，因此不会启用产品钥匙串。模型服务只在本机回环响应一次，用来建立隔离测试任务。

```sh
cargo build --locked -p onagents-host
(cd tests/integration && flutter pub get)
python3 tool/check_macos_bookmark.py target/debug/onagents-host --direct
python3 tool/check_macos_bookmark.py target/debug/onagents-host --file --direct
python3 tool/check_macos_bookmark.py target/debug/onagents-host --manual
python3 tool/check_macos_bookmark.py target/debug/onagents-host --file
```

`--gguf` 要求本机已有 `dist/models/Qwen3-1.7B-Q4_K_M.gguf`，且内容与 [模型校验脚本](../../tool/check_macos_bookmark.py) 固定的长度和摘要一致。演练只操作临时副本，使用 APFS 克隆或普通复制。磁盘要能容纳临时源和 Host 私有副本。

```sh
cargo build --locked -p onagents-host --release --features inference
python3 tool/check_macos_bookmark.py target/release/onagents-host --gguf --direct
python3 tool/check_macos_bookmark.py target/release/onagents-host --gguf
```

`--direct` 使用 Foundation 为本次测试的文件或目录生成临时书签。接收方仍在真实 App Sandbox 下。其他模式需要已解锁的桌面。`--manual` 等待用户在面板内确认唯一的测试目标。省略模式时，脚本使用已有的辅助功能权限，核对进程、面板和唯一标记后才能按下该面板的确认按钮。选错目标时演练立即停止。脚本不会申请系统权限。使用 `--dart` 可指定 Dart 可执行文件。

```mermaid
flowchart LR
  A[临时目录或文件] --> B{书签来源}
  B --> C[真实 NSOpenPanel 选择]
  B --> D[测试程序自有文件或目录]
  C --> E[Foundation 临时书签]
  D --> E
  E --> F[ToolAccessCommand]
  E --> K[IMPORT_MODEL] --> L[校验并复制模型] --> M[移除临时源再重启推理服务]
  F --> G[独立沙箱 Host 解析 CFURL]
  G --> H[元数据审批预览]
  H --> I[拒绝或批准指定操作]
  I --> J[释放授权并验证重启]
```

两条路径都走客户端 SDK 的真实 v3 协议。检查项包括未经选择的目录、同级目录、符号链接、错误书签、审批前无正文或写入、拒绝后重放、单次获准读取、写副本、覆盖并保存旧版，以及每次释放后同一个 Host 拒绝无书签访问。清单还验证重启后访问权限消失、测试存储没有原始或 Base64 书签、模型未收到文件内容。产品在准备审批时检查文件大小和版本等元数据，再在获准后读取或修改正文。[Apple App Sandbox 文件授权](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox)

## 2026-12-31 实测

在 macOS 27.2.1 arm64 上使用临时签名的独立沙箱 Host。目录和单文件均通过真实 NSOpenPanel 选择及确认。单文件测试同时验证相邻文件未获授权，应用沙箱内计数和排序通过直接书签复验。目录测试覆盖读取、写入、覆盖和保留原件。两条路径均验证释放及重启后拒绝访问。

模型测试采用 `--gguf --direct`。错目标、坏书签和跨命令复用被拒绝，取消后释放授权。复制后核对 1,107,409,472 字节完整摘要并执行本机推理。移除临时源、重启 Host 后仍可使用私有副本。GGUF 的真实选取面板、正式分发签名与真实账号登录另行验收。

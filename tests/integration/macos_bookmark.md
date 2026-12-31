# macOS 临时目录授权演练

演练创建一个随机标识的临时签名应用、该应用独占的空沙箱容器和 `/private/tmp` 下的两个合成资料夹。`BookmarkHost` 使用当前仓库的真实 Host 二进制，保留沙箱继承权，在用户选择前启动。它位于测试包的 `Contents/Helpers`，因此不会启用产品钥匙串。模型服务只在本机回环响应一次，用来建立隔离测试任务。

```sh
cargo build --locked -p onagents-host
(cd tests/integration && flutter pub get)
python3 tool/check_macos_bookmark.py target/debug/onagents-host --direct
python3 tool/check_macos_bookmark.py target/debug/onagents-host --manual
```

`--direct` 使用 Foundation 为测试程序自己刚创建的合成目录生成临时书签。接收方仍在真实 App Sandbox 下。第二条命令需在已解锁的测试桌面运行，在面板中确认显示的唯一 `Selected-…` 目录。任何其他选择都会结束演练。省略模式时，脚本尝试利用测试运行器已有的辅助功能权限，按下该面板唯一标记的按钮。自动化不会申请新的系统权限。使用 `--dart` 可指定 Dart 可执行文件。

```mermaid
flowchart LR
  A[外部合成目录] --> B{书签来源}
  B --> C[真实 NSOpenPanel 选择]
  B --> D[测试程序自有目录]
  C --> E[Foundation 临时书签]
  D --> E
  E --> F[ToolAccessCommand]
  F --> G[独立沙箱 Host 解析 CFURL]
  G --> H[元数据审批预览]
  H --> I[拒绝或批准指定操作]
  I --> J[释放授权并验证重启]
```

两条路径都走客户端 SDK 的真实 v3 协议。检查项包括未经选择的目录、同级目录、符号链接、错误书签、审批前无正文或写入、拒绝后重放、单次获准读取、写副本、覆盖并保存旧版，以及每次释放后同一个 Host 拒绝无书签访问。清单还验证重启后访问权限消失、测试存储没有原始或 Base64 书签、模型未收到文件内容。产品在准备审批时检查文件大小和版本等元数据，再在获准后读取或修改正文。[Apple App Sandbox 文件授权](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox)

2026-12-31 在 macOS 27.2.1 arm64 上完成直接书签传递与真实沙箱 Host 回归。系统文件面板已显示目标测试目录。WindowServer 会话报告锁屏，面板未获得焦点，系统选择确认回执尚待在解锁的测试桌面复验。该演练使用临时 Apple 签名；正式分发签名与真实账号登录另行验收。

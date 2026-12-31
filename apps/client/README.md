# OnAgents · Flutter 客户端

桌面、平板和手机共用一套 Dart 界面。当前仓库包含 Linux、macOS、Windows、Android、iOS 五个原生入口。鸿蒙 NEXT 需使用兼容的社区引擎和原生工程，当前尚未完成，见[平台清单](../../docs/m0-platforms.md)。

## 完整桌面体验

在 Linux x86-64 上，从仓库根目录运行 `python3 tool/build_linux.py`。解压生成的完整包，保留所有文件并打开 `OnAgents/onagents`。重复打开会恢复已有窗口。首个客户端发现相邻的 `onagents-host` 后进入本机工作台，自动连接或启动 [Harness](../../docs/harness.md)。关闭工作台后服务继续处理已授权的任务。查看 [Host 构建依赖与离线测试](../host/README.md)和[重构验证结果](../../docs/refactor-results.md)。

从「我的设备」进入[个人空间](../../docs/hosts.md)，可邀请设备、核对指纹、暂停和移除。真实目录与未验证的附近发现分别显示。在[跨设备协作](lib/collaboration)里选定开放的智能体，收发留言、查看请求、允许本机处理和确认回传。普通目录不会授予执行或文件权限。详见[直连投递](../../docs/delivery.md)。[设备界面](../../docs/devices.md)和[智能体提问](../../docs/agent-loop.md)分别由 [设备面板](lib/devices)与 [chat 渲染器](../../packages/chat/lib/src/surface.dart)呈现。资料授权仍须另行确认。

## macOS 桌面体验

macOS 客户端保持原版本机工作台界面（`LocalPage`）与组件体系，本机 `onagents-host` 作为独立后台进程由客户端启动时一起拉起；**协调器只是服务端应用**（`apps/coordinator` + Supabase Edge Function + Postgres），客户端内不提供协调器面板或直接调用协调器 API。

- 一键构建签名包（自动把 `onagents-host` 复制到 `OnAgents.app/Contents/MacOS/` 并用沙盒 entitlements 重新 ad-hoc 签名）：

  ```bash
  FLUTTER_BIN=/path/to/flutter bash tool/build_macos.sh --release   # 去掉 --release 则打 Debug 包
  ```

- 客户端只连本地 Harness Unix socket（`LocalSession` 在本机 socket 缺失时也会自动拉起相邻 `onagents-host`，Host 带单例文件锁可重复接回同一进程）。关掉客户端窗口不影响本机 Host 后台运行。
- 左侧菜单新增「设置」入口。设置作为主工作区视图打开：保留主侧栏与顶部状态栏，内容区顶部提供「账户登录」「模型接口」「本机服务」「关于」四个标签页，离开后再次打开会保留上次分区与未提交输入。
- 「模型接口」分区保存本机 Host 的模型提供方设置（OpenAI `/chat/completions` SSE 流式接口或本地 GGUF），写入数据目录 `model-provider.json`（0600 原子写入），本机 Host 每秒热加载，无需重启进程。
- 「账户登录」分区可直接填写 Supabase URL、Publishable Key 与邮箱密码（或 Refresh Token）登录，支持查看已登录账号和退出登录；表单默认预填已部署的 OnAgents Supabase 项目地址与 Publishable Key（可改成其他项目），会话以 0600 原子写入本机 Host 数据目录的 `supabase-account.json`（macOS 沙盒 App 为 `~/Library/Containers/<bundle-id>/Data/.local/share/onagents/`），Host 每秒热重载 `AccountSync` 并上线配对、打洞和认领执行协调器服务端下发的任务。无界面环境仍可使用 `tool/supabase_login.py` 生成同一格式的会话文件。原工作台的「我的设备」与空间列表直接显示本机所在空间的在线成员数。

## Android 内测

打开应用时，Flutter 工作台通过 Binder 连接独立的 `:harness` 服务进程。只有服务加载 JNI、调用共享的 Rust Harness 并持有工作区写锁。界面卡住或崩溃时，已经交给服务的操作可以独立完成。正常退到后台释放写锁，用户手动停止后在同一服务进程内保持停止。模型推理、文件授权、附近发现和多 Host 联网尚未接入。

安装 Android SDK、NDK 28.2.13676358、JDK、Rust 1.85+、protoc 和 Python 3.11+。在仓库根目录执行以下命令，Gradle 会编译 Rust 和 JNI。详见[移动端构建与模拟器回归](../../docs/mobile.md)。

```sh
rustup target add armv7-linux-androideabi aarch64-linux-android x86_64-linux-android
cd apps/client
flutter pub get --enforce-lockfile
flutter build apk --release --split-per-abi --no-pub
```

## 生产入口和依赖

[main.dart](lib/main.dart) 只装配正式工作台。Linux / macOS 缺少相邻的 `onagents-host` 且未开线上协调器模式时，显示「本机服务不可用」（该页提供「连接线上协调器」入口）。应用没有模拟执行器或 WSS 演示依赖。需要试用合成群聊、浏览器预览、双端模拟服务或渲染压测时，单独构建[演示应用](../../examples/demo/README.md)。

- [client_sdk](../../packages/client_sdk/lib) 是纯 Dart 包，负责协议、连接策略、命令与会话状态。测试可注入传输。
- [platform](../../packages/platform/lib) 负责系统选择器、导出、定位相邻服务、Unix 套接字和移动原生通道。
- [ui](../../packages/ui/lib) 提供视觉组件。[chat](../../packages/chat/lib) 提供交互表单、对话入口和交接记录。
- 本目录只保留页面装配、原生窗口生命周期和应用资源。共享库接入方式见[工程边界](../../docs/engineering.md)。

## 验证

验证版本为 Flutter 3.38.9、Dart 3.10.8。先执行 `flutter doctor -v`。Linux 需 GTK 3 开发包、Clang、CMake、Ninja、pkg-config、GLES 和中文字体。Debian 可用 `libgles2`、`libgles-dev` 和 `fonts-noto-cjk`。仓库根目录的 `./tool/check.sh` 同时检查所有 Dart 包、共享 Rust 库、两种协议和进程测试。只验证此应用可运行下列命令。

```sh
cd apps/client
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
```

Android release 构建使用开发签名，仅供内测。Linux 完整包需要额外装配 Host。

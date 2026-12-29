# OnAgents · Flutter 客户端

桌面、平板和手机共用一套 Dart 界面。当前仓库包含 Linux、macOS、Windows、Android、iOS 五个原生入口。鸿蒙 NEXT 需使用兼容的社区引擎和原生工程，当前尚未完成，见[平台清单](../../docs/m0-platforms.md)。

## 完整桌面体验

在 Linux x86-64 上，从仓库根目录运行 `python3 tool/build_linux.py --auth-config ~/.config/onagents/supabase.json`。配置中只能放项目地址与 Publishable Key，详见[登录配置](../../docs/supabase-account.md)。开发包省略参数时从本机配置读取。解压生成的完整包，保留所有文件并打开 `OnAgents/onagents`。重复打开会恢复已有窗口。客户端自动连接或启动相邻的 [Harness](../../docs/harness.md)，在登录页显示连接状态。通过 GitHub 登录后进入[工作台](../../docs/workspace.md)，可以私聊、创建群组或打开任务记录。关闭工作台后服务继续处理已授权的任务。

从「我的设备」进入[个人空间](../../docs/hosts.md)，可邀请设备、核对指纹、暂停和移除。真实目录与未验证的附近发现分别显示。在[跨设备协作](lib/collaboration)里选定开放的智能体，收发留言、查看请求、允许本机处理和确认回传。普通目录不会授予执行或文件权限。详见[直连投递](../../docs/delivery.md)。[设备界面](../../docs/devices.md)和[智能体提问](../../docs/agent-loop.md)分别由 [设备面板](lib/devices)与 [chat 渲染器](../../packages/chat/lib/src/surface.dart)呈现。资料授权仍须另行确认。

## macOS 桌面体验

macOS 复用桌面工作台和浏览器授权流程。客户端启动时尝试连接或启动独立的 `onagents-host`。协调器服务部署在服务端，客户端无需配置。macOS 沙盒中的浏览器启动、回调与进程签名需在 Mac 上单独验证。

- 一键构建签名包（自动把 `onagents-host` 复制到 `OnAgents.app/Contents/MacOS/` 并用沙盒 entitlements 重新 ad-hoc 签名）：

  ```bash
  ONAGENTS_AUTH_CONFIG=~/.config/onagents/supabase.json FLUTTER_BIN=/path/to/flutter bash tool/build_macos.sh --release
  ```

- 桌面客户端通过 Unix socket 连接本地 Harness（`LocalSession` 在本机 socket 缺失时也会自动拉起相邻 `onagents-host`，Host 带单例文件锁可重复接回同一进程）。关掉客户端窗口不影响本机 Host 后台运行。
- 在「设置 → 模型与推理」添加兼容接口或选择本地模型。配置保存到数据目录 `model-provider.json`，权限为 0600，本机 Host 每秒检查更新。
- [GitHub 登录](../../docs/supabase-account.md)成功后，客户端在本机 Host 数据目录写入权限为 0600 的会话文件。macOS 沙盒路径为 `~/Library/Containers/<bundle-id>/Data/.local/share/onagents/`。Host 每秒检查并重载 `AccountSync`，负责在线配对、打洞和认领协调器下发的任务。在左栏查看设备状态，点击设备名进入「我的设备」。

## Android 内测

打开应用时，Flutter 工作台通过 Binder 连接独立的 `:harness` 服务进程。只有服务加载 JNI、调用共享的 Rust Harness 并持有工作区写锁。界面卡住或崩溃时，已经交给服务的操作可以独立完成。正常退到后台释放写锁，用户手动停止后在同一服务进程内保持停止。模型推理、文件授权、附近发现和多 Host 联网尚未接入。

安装 Android SDK、NDK 28.2.13676358、JDK、Rust 1.85+、protoc 和 Python 3.11+。在仓库根目录执行以下命令，Gradle 会编译 Rust 和 JNI。详见[移动端构建与模拟器回归](../../docs/mobile.md)。

```sh
rustup target add armv7-linux-androideabi aarch64-linux-android x86_64-linux-android
config=$(python3 tool/client_config.py ~/.config/onagents/supabase.json)
cd apps/client
flutter pub get --enforce-lockfile
flutter build apk --release --split-per-abi --no-pub --dart-define-from-file="$config"
```

默认构建在手机上用 `http://127.0.0.1:53682/auth/callback` 接收浏览器回跳。授权期间保留应用，返回页点「返回 OnAgents」。如需使用原生回跳，先登记并验证 `dev.looopmax.onagents://auth/callback`，再在构建时追加 `--dart-define=onagents_android_loopback=false`。两种方式都只显示 GitHub 登录。详见[回调模式与限制](../../docs/supabase-account.md#4-配置-github-登录)。

## 生产入口和依赖

[main.dart](lib/main.dart) 负责装配 GitHub 登录、服务连接和正式工作台。桌面包缺少相邻的 `onagents-host` 时会提示本机服务不可用。旧的任务界面从「任务与记录」进入。需要试用合成群聊、浏览器预览、双端模拟服务或渲染压测时，单独构建[演示应用](../../examples/demo/README.md)。

- [client_sdk](../../packages/client_sdk/lib) 是纯 Dart 包，负责协议、连接策略、命令与会话状态。测试可注入传输。
- [platform](../../packages/platform/lib) 负责系统选择器、导出、定位相邻服务、Unix 套接字和移动原生通道。
- [ui](../../packages/ui/lib) 提供视觉组件。[chat](../../packages/chat/lib) 提供交互表单、对话入口和交接记录。
- 本目录只保留页面装配、原生窗口生命周期和应用资源。共享库接入方式见[工程边界](../../docs/engineering.md)。

## 验证

当前锁文件已用 Flutter 3.41.0、Dart 3.11.0 验证。先执行 `flutter doctor -v`。Linux 需 GTK 3 开发包、Clang、CMake、Ninja、pkg-config、GLES 和中文字体。Debian 可用 `libgles2`、`libgles-dev` 和 `fonts-noto-cjk`。仓库根目录的 `./tool/check.sh` 同时检查所有 Dart 包、共享 Rust 库、两种协议和进程测试。只验证此应用可运行下列命令。

```sh
cd apps/client
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
```

Android release 构建使用开发签名，仅供内测。Linux 完整包需要额外装配 Host。

# OnAgents · Flutter 客户端

桌面、平板和手机共用一套 Dart 界面。仓库包含 Linux、macOS、Windows、Android、iOS 和鸿蒙六个原生入口。各端的可运行范围与待验收项见[七阶段记录](../../docs/roadmap.md)。[鸿蒙构建](../../docs/ohos.md)单独使用 Flutter OH，在临时目录编译 HAP。

## 验证 GitHub 登录

打开客户端，确认「本机 Harness · 已就绪」。点击「使用 GitHub 登录」，在同一设备的浏览器里完成授权。浏览器显示「已收到授权结果」后切回应用。在「设置 → 账户」核对 GitHub 用户名。关闭并重开客户端应保持登录，显式退出后应回到登录页。

部分浏览器会阻止网站返回本机地址，并显示 `ERR_BLOCKED_BY_CLIENT`。若授权后发生该错误，保持本次登录等待状态，复制被拦截页面的完整地址。切回 OnAgents 点「浏览器无法返回？手动完成登录」，粘贴到遮盖输入框，按「继续登录」。不要把地址、验证码、令牌发到聊天、工单或日志。完成后可另复制普通文本以替换剪贴板内容。

手动入口仅在使用回环地址的登录请求等待期间出现。应用只接收指向本次本机监听地址的单一授权码，仍需与内存里的 PKCE 校验值配对。不会打开粘贴的地址。取消、超时或重新登录后，旧页面的结果无效。若拦截发生在进入 GitHub 之前，或返回地址没有授权码，这一方式无法完成登录，需要先核对浏览器和项目配置。

## 完整桌面体验

在 Linux x86-64 上，从仓库根目录运行 `python3 tool/build_linux.py --auth-config ~/.config/onagents/supabase.json`。配置中只能放项目地址与 Publishable Key，详见[登录配置](../../docs/supabase-account.md)。开发包省略参数时从本机配置读取。解压生成的完整包，保留所有文件并打开 `OnAgents/onagents`。重复打开会恢复已有窗口。客户端自动连接或启动相邻的 [Harness](../../docs/harness.md)，在登录页显示连接状态。通过 GitHub 登录后进入[工作台](../../docs/workspace.md)，可以私聊、创建群组或打开任务记录。关闭工作台后服务继续处理已授权的任务。

从「我的设备」进入[个人空间](../../docs/hosts.md)，可邀请设备、核对指纹、暂停和移除。真实目录与未验证的附近发现分别显示。在[跨设备协作](lib/collaboration)里选定开放的智能体，收发留言、查看请求、允许本机处理和确认回传。普通目录不会授予执行或文件权限。详见[直连投递](../../docs/delivery.md)。[设备界面](../../docs/devices.md)和[智能体提问](../../docs/agent-loop.md)分别由 [设备面板](lib/devices)与 [chat 渲染器](../../packages/chat/lib/src/surface.dart)呈现。资料授权仍须另行确认。

## macOS 桌面体验

启动时自动连接或拉起独立的 `onagents-host`。macOS 和 iOS 共用 GitHub 授权链接校验，Mac 使用系统默认浏览器。准备 Flutter 3.41、Xcode、Rust 和 protoc，在仓库根目录构建。默认使用本机架构调试。Release 按应用实际包含的架构构建子进程，通用包需要两套 Rust 目标。

```bash
rustup target add aarch64-apple-darwin x86_64-apple-darwin
export ONAGENTS_AUTH_CONFIG="$HOME/.config/onagents/supabase.json"
./tool/build_macos.sh --release
```

脚本将各架构的 Rust 程序合并为 `OnAgents.app/Contents/MacOS/onagents-host`，先签名继承父应用沙箱的子进程，再签名应用并逐个核验。默认临时签名供本机测试。若需分发，单独设置 `ONAGENTS_MACOS_SIGN_IDENTITY` 选择钥匙串中的 Developer ID Application 身份，使用 `--release`。此步骤不会上传或公证应用。需要本机推理时设置 `HOST_FEATURES=inference`。当前验证边界见[七阶段记录](../../docs/roadmap.md#macos)。

- 桌面客户端通过 Unix socket 连接本地 Harness（`LocalSession` 在本机 socket 缺失时也会自动拉起相邻 `onagents-host`，Host 带单例文件锁可重复接回同一进程）。关掉客户端窗口不影响本机 Host 后台运行。
- 在「设置 → 模型与推理」添加兼容接口或选择本地模型。配置保存到数据目录 `model-provider.json`，权限为 0600，本机 Host 每秒检查更新。
- [GitHub 登录](../../docs/supabase-account.md)成功后，客户端在本机 Host 数据目录写入权限为 0600 的会话文件。macOS 沙盒路径为 `~/Library/Containers/<bundle-id>/Data/.local/share/onagents/`。Host 每秒检查并重载 `AccountSync`，负责在线配对、打洞和认领协调器下发的任务。在左栏查看设备状态，点击设备名进入「我的设备」。

## Android 内测

打开应用时，Flutter 工作台通过 Binder 连接独立的 `:harness` 服务进程。只有服务加载 JNI、调用共享的 Rust Harness 并持有工作区写锁。界面卡住或崩溃时，已经交给服务的操作可以独立完成。正常退到后台释放写锁，用户手动停止后在同一服务进程内保持停止。账号中继已可控制多台电脑上的智能体。手机本机模型推理、文件授权与附近发现尚未接入。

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

Android 的普通 release 构建使用开发签名，仅供内测。正式构建使用[独立签名流程](../../docs/release.md#android-签名和升级)。Linux 完整包需要额外装配 Host。

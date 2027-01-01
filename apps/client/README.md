# OnAgents · Flutter 客户端

桌面、平板和手机共用一套 Dart 界面。仓库包含 Linux、macOS、Windows、Android、iOS 和鸿蒙六个原生入口。各端的可运行范围与待验收项见[七阶段记录](../../docs/roadmap.md)。[鸿蒙构建](../../docs/ohos.md)单独使用 Flutter OH，在临时目录编译 HAP。

## 验证 GitHub 登录

打开客户端，确认「本机 Harness · 已就绪」。点击「使用 GitHub 登录」，在同一设备上完成浏览器授权。Mac 在校验身份并保存会话后自动唤回原窗口。iOS 使用系统浏览器，授权后回到应用，校验成功后进入工作台。在「设置 → 账户」核对 GitHub 用户名。关闭并重开客户端应保持登录，显式退出后应回到登录页。

客户端自动接收本次授权结果，并使用 PKCE 校验。等待期间可点击「取消登录」。若授权超时，请重新发起登录。

## 验证 Apple 和邮箱登录

- 在 iPhone 或 iPad 选择「通过 Apple 登录」，取消后应能重新授权。若要继续使用现有账户，请共享和现有账户相同的已验证邮箱。Apple 的「隐藏邮件地址」提供独立转发地址，不能据此匹配原邮箱。
- 首次使用邮箱可选择「使用邮箱登录或注册 → 没有账号，去注册」。如果项目要求验证邮箱，收到邮件后点击验证链接，再回到应用输入密码登录。
- 已通过 Apple 或 GitHub 登录的用户可以到「设置 → 登录与安全 → 设置邮箱登录密码」为当前账户设置密码。仅有已验证邮箱时显示该入口。保存后退出，再使用此邮箱和密码登录。
- 验收同一账户时，核对「设置 → 账户」中已验证的邮箱，并在 Supabase Auth 核对登录前后的用户 ID 一致。客户端以 Supabase 返回的用户 ID 访问原有设备和会话，不按邮箱自行合并数据。

## 完整桌面体验

在 Linux x86-64 上，从仓库根目录运行 `python3 tool/build_linux.py --auth-config ~/.config/onagents/supabase.json`。配置中只能放项目地址与 Publishable Key，详见[登录配置](../../docs/supabase-account.md)。省略参数时优先读取本机配置，文件不存在时使用内置的 OnAgents 公开配置。解压生成的完整包，保留所有文件并打开 `OnAgents/onagents`。重复打开会恢复已有窗口。客户端自动连接或启动相邻的 [Harness](../../docs/harness.md)，在登录页显示连接状态。登录后进入[工作台](../../docs/workspace.md)，同账号设备和日常会话直接显示。关闭工作台后服务继续处理已授权的任务。

在工作台查看[同账号设备](../../docs/devices.md)、发起私聊或建群。目录可见不会自动授予文件读取或任务执行权限。详见[数据边界](../../docs/data-boundaries.md)。

## macOS 桌面体验

启动时自动连接或拉起独立的 `onagents-host`。macOS 和 iOS 共用 GitHub 授权链接校验，Mac 使用系统默认浏览器。使用 Flutter 3.50.4、Xcode 27（用于 iOS 上传）或更高版本、Rust 1.88 或更高版本及 protoc，在仓库根目录构建。默认调试包使用本机架构，Release 按应用实际包含的架构构建子进程，通用包需要两套 Rust 目标。

```bash
rustup target add aarch64-apple-darwin x86_64-apple-darwin
# 本机调试或临时签名可以沿用内置公开配置
./tool/build_macos.sh
# 分发签名时在运行下一条命令前同时导出 ONAGENTS_AUTH_CONFIG 和 ONAGENTS_MACOS_SIGN_IDENTITY
./tool/build_macos.sh --release
```

脚本将各架构的 Rust 程序合并为 `OnAgents.app/Contents/MacOS/onagents-host`，先签名继承父应用沙箱的子进程，再签名应用并逐个核验。默认临时签名只供本机测试。分发时需使用 `--release`，设置 `ONAGENTS_MACOS_SIGN_IDENTITY` 选择钥匙串内的 Developer ID Application 身份，同时让 `ONAGENTS_AUTH_CONFIG` 指向公开配置文件。脚本不上传或公证应用。使用本机推理时安装 CMake 并设置 `HOST_FEATURES=inference`。当前验证边界见[七阶段记录](../../docs/roadmap.md#macos)。

在仓库根目录运行 `python3 tool/check_macos_launch.py` 验证独立沙箱中的调试包。脚本保留原签名权限，在临时应用标识下检查系统共享名、单窗口、界面暂停和重开、一次性文件批准、接收方变化与未授权路径拒绝。运行 `python3 tool/check_macos_launch.py --release` 复测临时签名的 Release 包。运行 `python3 tool/check_macos_launch.py --auth` 用 Debug 构建验证登录探针让原窗口回到前台。探针使用模拟身份，不会登录真实账号。系统文件选择器授权与分发签名另行验证。

- 桌面客户端通过 Unix socket 连接本地 Harness（`LocalSession` 在本机 socket 缺失时也会自动拉起相邻 `onagents-host`，Host 带单例文件锁可重复接回同一进程）。关掉客户端窗口不影响本机 Host 后台运行。
- 在「设置 → 模型与推理」添加接口，选择 OpenAI、DeepSeek、Moonshot、Ollama 本机预设或手动填写兼容服务。预设只填入地址和模型名，切换服务后需重新输入密钥。同一设置窗口内重新打开编辑器可继续填写未保存的参数，草稿不保留密钥。
- 「设置 → 设备存储 → 关于 OnAgents」显示应用版本。Mac 和 Linux 桌面可点开查看本机数据目录与配置文件用途。macOS 通过系统钥匙串保护模型凭据和登录会话，请勿复制这些文件到其他设备。
- [账户登录](../../docs/supabase-account.md)成功后，客户端在本机 Host 数据目录写入权限为 0600 的会话文件。macOS 沙盒路径为 `~/Library/Containers/<bundle-id>/Data/.local/share/onagents/`。Host 每秒检查并重载 `AccountSync`，负责在线配对、打洞和认领协调器下发的任务。在左栏查看设备状态，点击设备名进入「我的设备」。macOS 默认名称取系统共享名；设备页里的改名只更新 OnAgents 显示名。其他系统的默认名称和改名限制见[设备说明](../../docs/devices.md#默认名称与远端改名)。

## iOS 与 iPadOS 控制端

使用 Xcode 27 及以上和 Flutter 3.50.4，从 [iOS 构建和验收](../../docs/mobile.md#ios-构建和验收) 进入。最低部署版本为 iOS 15。应用前台通过 Swift 队列连接 Rust Harness，退到后台后释放工作区写锁。需要持续执行的任务由 Mac 上的 Host 承担。

## Android 内测

打开应用时，Flutter 工作台通过 Binder 连接独立的 `:harness` 服务进程。只有服务加载 JNI、调用共享的 Rust Harness 并持有工作区写锁。界面卡住或崩溃时，已经交给服务的操作可以独立完成。正常退到后台释放写锁，用户手动停止后在同一服务进程内保持停止。账号中继已可控制多台电脑上的智能体。手机本机模型推理和文件授权尚未接入。

安装 Android SDK、NDK 28.2.13676358、JDK、Rust 1.85+、protoc 和 Python 3.11+。在仓库根目录执行以下命令，Gradle 会编译 Rust 和 JNI。详见[移动端构建与模拟器回归](../../docs/mobile.md)。

```sh
rustup target add armv7-linux-androideabi aarch64-linux-android x86_64-linux-android
config=$(python3 tool/client_config.py ~/.config/onagents/supabase.json)
cd apps/client
flutter pub get --enforce-lockfile
flutter build apk --release --split-per-abi --no-pub --dart-define-from-file="$config"
```

Android 默认通过 `dev.looopmax.onagents://auth/callback` 返回单例 Activity。开发项目须在 Supabase 登记该地址。登录页提供 GitHub 和邮箱入口，用户不接触授权地址或令牌。详见[回调模式与限制](../../docs/supabase-account.md#4-配置-github-登录)。

## 生产入口和依赖

[main.dart](lib/main.dart) 负责装配账户登录、服务连接和正式工作台。桌面包缺少相邻的 `onagents-host` 时会提示本机服务不可用。任务同步授权位于数据与隐私设置中，不通过独立任务记录入口进入。需要试用合成群聊、浏览器预览、双端模拟服务或渲染压测时，单独构建[演示应用](../../examples/demo/README.md)。

- [client_sdk](../../packages/client_sdk/lib) 是纯 Dart 包，负责协议、连接策略、命令与会话状态。测试可注入传输。
- [platform](../../packages/platform/lib) 负责系统选择器、导出、定位相邻服务、Unix 套接字和移动原生通道。
- [ui](../../packages/ui/lib) 提供视觉组件。[chat](../../packages/chat/lib) 提供交互表单、对话入口和交接记录。
- 本目录只保留页面装配、原生窗口生命周期和应用资源。共享库接入方式见[工程边界](../../docs/engineering.md)。

## 验证

当前锁文件已用 Flutter 3.50.4、Dart 3.14.4 验证。先执行 `flutter doctor -v`。Linux 需 GTK 3 开发包、Clang、CMake、Ninja、pkg-config、GLES 和中文字体。Debian 可用 `libgles2`、`libgles-dev` 和 `fonts-noto-cjk`。仓库根目录的 `./tool/check.sh` 同时检查所有 Dart 包、共享 Rust 库、两种协议和进程测试。只验证此应用可运行下列命令。

```sh
cd apps/client
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
```

Android 的普通 release 构建使用开发签名，仅供内测。正式构建使用[独立签名流程](../../docs/release.md#android-签名和升级)。Linux 完整包需要额外装配 Host。

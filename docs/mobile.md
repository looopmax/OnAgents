# 移动端 Harness 接入与验证

Android 安装包包含两个进程。主进程运行 Flutter 工作台，独立的 `dev.looopmax.onagents:harness` 进程运行共享 Rust Harness，独占工作区写锁。两者使用同一应用 UID。进程隔离让服务可以在 UI 无响应时完成已接收的工作，两端仍共享应用沙箱。

手机启动后展示[登录与本机 Harness 状态](screenshots/github-android.png)。登录与恢复需要联网。使用同一 GitHub 账号的设备自动出现在侧栏。点击远端智能体可私聊、发起群聊。手机可以调度运行在不同电脑上的智能体，不公开本机未接入推理的成员资料。手机端暂不运行模型、授权文件或发现附近设备。正常退到后台时释放写锁，回来后重新读取工作区。

## 移动 Host 与前台网络

两端均通过 [Rust 移动 Host](../crates/mobile/src/lib.rs) 持有 Harness 和 SQLite 写入权。Android 用 [HarnessService](../apps/client/android/app/src/main/kotlin/dev/looopmax/onagents/HarnessService.kt) 与 JNI，iOS 使用 [ForegroundHarness](../apps/client/ios/Runner/Harness.swift) 串行队列。两端可以调度远端模型和处理已授权的移动工具请求，不进行本地模型推理。

Android 和 iOS 的[移动端适配器](../crates/mobile/src/link.rs)与桌面共用 [Rust iroh 传输](../crates/network/src/transport.rs)。Flutter 负责 Supabase 登录、设备目录和公钥登记。Rust 保管私钥，验证绑定和设备权限，并收发业务密文。目录授权 35 秒未刷新时停用旧路由。应用恢复后需重新授权。

先部署[设备公钥迁移](../supabase/migrations/20270101000500_iroh_device_keys.sql)，再升级两端。无需配置 MQTT 或订阅 Realtime。验收需覆盖跨网络、禁 UDP、恢复、撤销和真实任务成果。

## 手机连接两台电脑

| 选择智能体 | 设备列表 | 跨设备私聊 |
| --- | --- | --- |
| <img src="screenshots/workspace-android-home.png" width="256" alt="手机登录后可直接选择在线智能体"> | <img src="screenshots/workspace-android-devices.png" width="256" alt="按电脑列出当前账号的智能体"> | <img src="screenshots/workspace-android-private.png" width="256" alt="木棉在书房电脑上回答了手机发来的问题"> |

| 跨设备建群 | 分工与状态 | 协作结果 |
| --- | --- | --- |
| <img src="screenshots/workspace-android-members.png" width="256" alt="在两台设备各选一名成员"> | <img src="screenshots/workspace-android-steps.png" width="256" alt="规划和汇总在书房电脑，协作在星河工作站"> | <img src="screenshots/workspace-android-goal.png" width="256" alt="手机收到三步协作成果"> |

2026-12-29 的隔离联测使用 Android 7.1 x86_64 模拟器、两个独立目录和进程的 Linux Host，以及两份 Qwen3-1.7B。授权、目录与中继由本机测试服务模拟，单独生成的测试包只对该回环地址开放测试授权。正式版仍要求 HTTPS。手机发出私聊后退到桌面，等电脑执行完，再返回取得回复。手机创建 Orbit 群，选中书房电脑的木棉和星河工作站的砚青。一次提交月球展览目标，经历规划、协作、汇总三次模型调用。[覆盖安装后的工作台](screenshots/workspace-android-restored.png)保留了同一账号的群组与结果。这里验证的是三端进程间的协作。还需要独立真机、真实 GitHub 登录和公网环境的验收。

### 哪个进程负责什么

- 客户端从安全存储恢复授权，按需续期，访问固定项目的设备表、智能体表、收件箱和投递接口。HTTP 不跟随重定向。只有当前账号、当前前台会话的结果能进入工作区。iOS 直连开启时前台目录帧只传短期访问令牌，刷新凭据由平台保管。
- Rust 使用账号独立的签名和收件密钥校验发送方、收件设备、消息类型和有效期。大目录分块传递，单块上限 48 KiB，总计不超过 2 MiB。聊天记录、已处理位置和待发送消息存储在工作区。中继确认后才删除待发项。
- 手机建群时，调度状态由手机持有。保持前台可持续派发后续步骤。进入后台会暂停网络和调度，已送到远端的请求可以继续执行。重新打开后检查未过期的回执。超过有效期的任务不能保证恢复，也不会自动重复调用模型。
- 本机登录会话由 Android Keystore 保护。设备签名和收件密钥依赖应用私有目录与禁止备份设置，尚未迁入硬件密钥库。

`tool/check_controller.sh` 在 Linux 或 macOS 上通过真实 C ABI、Dart 传输和两个桌面进程检查目录、私聊、离开与恢复、全远端群、目标及换号隔离。授权和模型使用可重复的测试服务。详见[七阶段验收记录](roadmap.md)。

## 旧版工作区

| 历史版本的任务工作区 | 主动停止后 |
| --- | --- |
| <img src="screenshots/android-harness-042.png" alt="Android 本机工作台展示已保存的成员" width="264"> | <img src="screenshots/android-harness-stop-042.png" alt="手动停止后只能显式重启服务" width="264"> |

截图来自 Android 7.1 x86_64 模拟器。Orbit 是测试时设置的设备名，阿澈是通过正式客户端创建并保存的成员。新安装的工作区为空。

## 一次调用经过哪些层

```mermaid
flowchart LR
  subgraph Client[主进程]
    A[Flutter 工作台] --> B[纯 Dart LocalSession]
    B --> C[MobileTransport]
    C --> D[MethodChannel 和 IPC 队列]
  end
  D -->|Binder · IHarness| E
  subgraph Host[独立服务进程]
    E[HarnessService] --> J[JNI]
    J --> M[mobile · C ABI v1]
    M --> R[bridge · Protobuf v3]
    R --> H[runtime · Harness]
    M --> S[storage · SQLite]
    H --> Q[scheduler]
    S --> Q
  end
```

- [客户端 SDK](../packages/client_sdk/lib/src/session.dart)负责命令 ID、回执校验、界面订阅与前后台切换。它没有 Flutter、JNI 或文件系统依赖。
- [平台适配](../packages/platform/lib/src/foreground.dart)为 iOS、Android、Windows 和鸿蒙选择原生消息通道。macOS 和 Linux 使用用户目录下的 Unix 套接字。两条路径都使用 [local.proto](../protocols/local.proto) v3 原始正文。
- [Android 入口](../apps/client/android/app/src/main/kotlin/dev/looopmax/onagents/MainActivity.kt)把可见性和引擎绑定交给 [HarnessChannel](../apps/client/android/app/src/main/kotlin/dev/looopmax/onagents/HarnessChannel.kt)。主线程只处理可见性、绑定和回执。串行 IPC 队列等待 [Binder 连接](../apps/client/android/app/src/main/kotlin/dev/looopmax/onagents/HarnessBinding.kt)，跨引擎保持发送顺序。连接意外指向本地对象时拒绝调用。
- [服务](../apps/client/android/app/src/main/kotlin/dev/looopmax/onagents/HarnessService.kt)在[清单](../apps/client/android/app/src/main/AndroidManifest.xml)中设为非导出。只有[服务端](../apps/client/android/app/src/main/kotlin/dev/looopmax/onagents/HarnessEndpoint.kt)加载 [JNI](../apps/client/android/app/src/main/c/harness_jni.c)。[IHarness.aidl](../apps/client/android/app/src/main/aidl/dev/looopmax/onagents/IHarness.aidl)传递最多 64 KiB 的命令。`exchange` 执行一次并返回长度。客户端用 `read` 每次拉取最多 48 KiB，整条回执不超过 1 MiB。每次读取都检查凭据和偏移，新命令或新凭据会使上一条回执失效。服务不会持锁等待 UI 消费数据。
- [移动宿主](../crates/mobile/src/lib.rs)持有进程级单例和当前前台所有者。它组合现有的 Harness、SQLite 与 `NoFiles`。平台专属逻辑留在应用工程。[运行时](../crates/runtime/src/lib.rs)保持无平台、无数据库依赖。
- `Snapshot.capabilities` 声明推理、模型管理与本机会话。旧版 v3 服务未声明 `conversations` 时保留原任务入口。能力只控制展示。每个请求仍由 Harness 核验，缺少能力的请求不会占用额度或写入成功回执。

## 生命周期与单例

| 事件 | 原生宿主 | 客户端 |
| --- | --- | --- |
| 首次打开 | `onStart` 绑定服务，连接建立后请求启动服务。首次同步时取得前台凭据和工作区写锁 | 只发一次 `SYNC`，展示真实快照 |
| 重复点击图标 | `singleTask` 和 `documentLaunchMode=never` 复用工作台 | 保留当前页面、输入和对话框 |
| 弹出权限框、分屏失焦 | 可见期间保持连接 | 单纯失焦不触发同步。隐藏后重新可见时即使尚未获得焦点也会恢复，获得焦点时不再重复同步 |
| 退到后台 | `onStop` 先关闭新请求入口，排在已接收命令之后执行 `shutdown`、关闭 SQLite、释放写锁 | 暂停时使未返回请求失效，停止轮询，保留上次快照 |
| 回到前台 | 取得新的前台凭据，必要时重新打开工作区 | 只读同步。离开前没有收到确认的写入提示用户核对，不自动重发 |
| Activity 或引擎替换 | 通道先核对前台所有者，避免曾经打开失败的旧引擎通过重试取得新凭据。Rust 拒绝任何已失效凭据。释放引擎时移除处理器 | 丢弃迟到的回执，重新绑定后读取快照 |
| UI 卡死或 Client 被单独终止 | UI 冻结时服务仍有自己的线程和写锁。意外断开最后一个绑定后，服务等待约 60 秒再请求停止 | 新 Client 重新绑定原服务，用新凭据读快照。未保存的输入可能丢失 |
| 用户确认停止 | 只有活动校验通过的 `STOP_HOST` 才会记录停止意图并关闭写入器 | 同一服务进程存活期间，重建页面也保持停止。点击「重新启动」后再次连接 |
| 服务进程被回收 | 系统释放文件锁，下次打开按事务恢复。旧 Binder 和凭据失效 | 后续连接重新获取服务和凭据。已派发而未确认的操作不自动重放 |
| 系统强行停止应用 | Android 可以同时终止两个进程 | 用户下次启动时重新创建服务，保留已提交的数据 |

服务使用 `START_NOT_STICKY`。Android 对后台服务的限制、内存回收或强行停止应用都可能提前结束重连窗口。如果系统仅允许前台绑定，客户端断开后服务可能直接销毁。服务没有常驻通知、开机自启或定时唤醒。

单例范围是同一 Android 用户下的应用安装。平台的进程级串行队列、Rust 互斥保护的活动实例和 SQLite 同目录的 `.writer` 文件锁分别处理请求顺序、引擎替换与跨进程写入竞争。锁文件本身一直保留，检查持有状态要看内核文件锁。前台空闲时不做定时同步。

工作区为 `Context.noBackupFilesDir/workspace.sqlite3`。应用禁止系统备份，路径由可信原生端提供。Dart、模型和启动 Intent 都不能指定数据库位置。数据库未单独加密，卸载或清除应用数据会删除工作区。设备 ID 是本地随机标识，不具备跨设备认证能力。

## 可复用的接口

原生层引用 [onagents_mobile.h](../crates/mobile/include/onagents_mobile.h)，每个进程只链接一份库。C ABI 的版本独立于协议版本。所有调用同步返回。Android 在服务进程的 Binder 线程上串行调用。参数内存均归调用方所有，在一次调用结束后即可回收。

| C ABI v1 | 成功返回 | 约束 |
| --- | --- | --- |
| `oa_mobile_v1_enter` | 正的 64 位凭据 | 应用创建的绝对目录，UTF-8 编码，不含 NUL，上限 4096 字节。同进程目录固定 |
| `oa_mobile_v1_exchange` | 回执字节数 | 输入为 1 至 65536 字节的命令，输出缓冲区至少 1 MiB。先检查容量，再提交一次，两个缓冲区不可重叠 |
| `oa_mobile_v1_leave` | 0 | 仅当前凭据能关闭写入器。重复关闭同一代安全 |
| `oa_mobile_v1_restart` | 0 | 只在用户要求重新启动且当前宿主可见时调用 |

负值表示桥接错误。参数错误为 `-1`，凭据失效为 `-2`，用户已停止为 `-3`，工作区不可用为 `-4`，内部错误为 `-5`。业务拒绝仍通过 `Reply.error` 返回。

Flutter 通道为 `dev.looopmax.onagents/harness.v1`。方法 `exchange` 接收、返回 `Uint8List`，不增加套接字长度前缀，也不重新编码未知字段。方法 `start` 无参数，只供手动重启。原生端负责进入和退出前台，不能假设 Dart 在系统挂起前仍有机会发出关闭消息。

### iOS 与鸿蒙的接入边界

Rust 静态库、C ABI 和本机协议可复用。Binder 属于 Android 平台。iOS 常规应用无法任意启动独立常驻子进程，鸿蒙需按应用模型验证可用的独立服务。两端在满足隔离和生命周期要求前，持续执行的目标路径是连接同账号的远端 Host。Android 已通过账号中继连接远端 Host。其他原生系统的验证进展见[七阶段验收记录](roadmap.md)。

| 目标 | 复用部分 | 仍需平台实现与验证 |
| --- | --- | --- |
| iOS / iPadOS | Rust 静态库、C 头文件、同一 Flutter 通道和 Dart 会话 | 旧版已在 iPhone 和 iPad 模拟器完成 Xcode 链接、安装、Safari 回跳、钥匙串、应用重启与窗口恢复。正式账号、真机锁屏和签名分发待验证 |
| 鸿蒙 | ARM64 Rust 库和同一 C 接口 | [OpenHarmony ARM64 HAP](ohos.md) 已链接。单例 UIAbility 经 ArkTS、N-API 收发字节。待商业版 SDK、签名、真机回环登录和系统安全存储验证 |

三端都在工程中注册了生产通道。Android 使用独立服务进程。iOS 与鸿蒙通过各自的原生队列在前台持有 Harness，不承诺 UI 进程被回收后继续在本机执行。各平台都不能把暂时失焦当成离开前台，也不能用定时任务保活来绕开系统限制。

### iOS 构建和验收

iOS 使用 `FlutterSceneDelegate`。Apple 90725 规则要求自 2027 年 4 月起上传 App Store Connect 的包必须使用 **iOS 27 SDK（Xcode 27）或更高版本**构建。本工程已具备 Xcode 27 构建要求：UIScene 生命周期已接入（`UIApplicationSceneManifest` + `SceneDelegate`），最低部署版本为 iOS 15.0（Xcode 27 下限也是 iOS 15.0）。CI 中 `macos` 发布构建使用 `xcode-27` runner 标签并通过 `tool/select_apple_xcode.py` 选择正式版 Xcode 27+，上传前由 `tool/check_apple_sdk.py` 校验归档的 `DTSDKName` 与 `DTXcode`；预览版 `ios` 真机构建与 `ios-simulator` 模拟器构建在 `macos-26` runner 上执行，详见[发布验收](release.md#apple-sdk-最低版本与-90725-门禁)。构建工具的 Flutter 版本需支持 Xcode 27（`3.50.4` 及以上，最低部署目标 15.0）。应用只声明一个窗口。首次进入前台时启动共享队列和写入者，窗口断开或进入后台时撤回所有权。窗口即将失去活跃状态时预申请短时后台执行时间；系统登录确认等短暂中断不会关闭工作区，重新活跃时结束申请；真正进入后台后，在串行队列中关闭工作区、释放写锁，完成或到期时结束对应的后台任务，不保持网络常驻。可在系统日志中按子系统 `dev.looopmax.onagents` 和类别 `Workspace` 查看申请失败、到期及关闭耗时。旧窗口的回调不能覆盖新窗口。工作区放在 Application Support，启用首次解锁保护并从备份排除。此队列与 Flutter 仍在同一进程，远端已经接到的任务不依赖手机界面。

原生登录只接受 GitHub、S256 PKCE 和 `http://127.0.0.1:53682/auth/callback`。iPhone 和 iPad 通过系统的非临时会话 `ASWebAuthenticationSession` 打开授权页，可复用浏览器中有效的 GitHub 网页登录状态。仅在 GitHub Mobile 中登录无法保证免登录。授权结果仍通过上述回环地址返回。客户端核验授权结果后关闭授权页，自动回到工作台。关闭页面会同时取消监听。应用被回收后需要重新发起尚未完成的授权。会话放在仅限本机解锁时读取的 Keychain 项，退出时删除。App 不保存 GitHub 密码。

在 macOS 安装 Xcode 27 或以上（上传 App Store Connect 的最低要求）、Flutter 3.50.4、Rust 1.85 或以上和 `protoc`。默认使用内置的 OnAgents 公开配置。需要切换项目时，可用 `tool/client_config.py` 校验配置，再给 Flutter 传入 `--dart-define-from-file`。先从仓库根目录执行下列命令。Xcode 中的 [Harness 构建阶段](../tool/build_ios_harness.sh) 会使用当前 SDK 和体系结构分别构建含 SQLite 的正式库。模拟器和真机库不会混合。

```sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios
cd apps/client
flutter pub get --enforce-lockfile
flutter build ios --simulator --debug
flutter build ios --release --no-codesign
```

在 Xcode 的 RunnerTests 中验证单窗口声明和独立测试项的 Keychain 新建、替换、错误处理及清空。本轮 iOS 验收使用本机模拟器。分发签名、真机设备名称权限和实际待机耗电需要后续独立验证。

#### 模拟器与 macOS 联测

先按上面的步骤生成普通模拟器构建，再回到仓库根目录。需要 Ruby 的 `xcodeproj` 来运行 XCUITest。测试仅确认隔离模拟器里 OnAgents 对回环站点的登录提示，并用短时测试 Cookie 检查重新授权时的网页状态复用。桌面 Host 依赖 Rust 1.88 或更新版本。下列命令会新建并清理专属模拟器，测试用应用标识为 `dev.looopmax.onagents.uitest`，不会覆盖日常使用的客户端。请留出回环端口 53682，不要同时启动两轮授权测试。

```sh
target=$(rustc -vV | awk '/^host:/ {print $2}')
cargo build --locked --target "$target" -p onagents-host
(cd tests/integration && flutter pub get --enforce-lockfile)
python3 tool/check_ios_peers.py --upgrade
```

使用 `--model` 选择已安装的模拟器机型。带 `--upgrade` 时，工具在独立的 Xcode 构建目录生成两个构建号递增的调试包。检查签名后直接覆盖安装，中间不执行卸载，重新打开应用并核对本机身份、钥匙串、消息和草稿。

#### 系统授权与后台恢复验证

2026-12-31 使用 iPhone 17 模拟器（iOS 27.3）和隔离的 HTTPS 站点验证非临时系统会话。中断后旧回调被拒绝，拒绝授权后的下一次登录带回了本站设置的短时 Cookie。PKCE 兑换、钥匙串恢复和退出后的冷启动均通过。此测试没有访问真实 GitHub 账户。

在远端处理消息时切到系统设置，工作区关闭日志记录 526 毫秒。两把写锁均在后台释放，52 秒后返回保持原进程并重新取得写锁，只收到一次回复。这是一次模拟器观测，不能判定真机上的终止原因。

#### iPhone 设备管理与覆盖升级

在已安装 iOS 27.3 模拟器和 iPhone 16 Pro 机型的 Mac 上，本轮使用以下组合复测。拒绝系统通知弹窗由 XCUITest 操作，需要 Ruby 的 `xcodeproj`。

```sh
python3 -B tool/check_ios_peers.py --model iPhone-16-Pro --upgrade \
  --attachments --remote-models --deny-notifications
```

在[紧凑设备列表](screenshots/ios-devices-compact.png)选中一台 Mac，先确认只读状态不能开启管理。由执行端单独授权后，在[管理面板](screenshots/ios-agent-manager.png)创建和重命名智能体。核对另一台 Mac 的成员不变、撤权后列表清空。图文预览、模型用量和智能体管理分别授权。测试完成后删除临时模拟器。

#### iPhone 设置页无障碍

先按上文生成普通模拟器构建，在 Mac 上安装 Ruby `xcodeproj` 和对应的 iOS 模拟器。从仓库根目录分别运行下列命令。每次使用两台同名 Mac 的离线测试数据，自动创建并清理专属模拟器，无需登录或启动桌面 Host。

```sh
python3 tool/check_ios_peers.py --model iPhone-16-Pro --accessibility
python3 tool/check_ios_peers.py --model iPhone-16-Pro --accessibility-audit
python3 tool/check_ios_peers.py --model iPad-Pro-11-inch-M4-8GB --accessibility-audit
```

第一条命令用 XCTest 按系统无障碍树顺序核对两台设备的管理和改名按钮，四个按钮各自带设备标识且均可点击。后两条命令在深色、提高对比度和 `accessibility-medium` 字号下复查按钮，确认系统能找到「设备与 Harness，设置详情」滚动区域，并审计元素描述、特征、对比度和文字截断。本轮在 iOS 27.3 的 iPhone 16 Pro 和 11 英寸 iPad Pro M4 模拟器上通过了这四项审计。

[设置详情](../apps/client/lib/settings/settings_scroll.dart)由 Flutter 处理滚动手势，向 iOS 暴露具名滚动区域和独立子控件。[组件测试](../apps/client/test/settings_agent_hosts_test.dart)在 320 宽、两倍字号下验证上下翻页和跳转到指定位置。1024 × 768 双栏组件测试确认通过状态栏回顶时，详情栏回到顶部，导航列表保留原位置。真人使用 VoiceOver 连续朗读仍待验证。

#### iPad 窗口和导航

在安装了 iPadOS 窗口模式模拟器、Xcode 26 及以上和 Ruby `xcodeproj` 的 Mac 上，可另跑一次系统窗口测试。本轮使用 11 英寸 iPad Pro M4、iOS 27.3 模拟器。保持默认的竖屏和系统窗口模式。

```sh
python3 tool/check_ios_peers.py --upgrade --model iPad-Pro-11-inch-M4-8GB --native-windows
```

[XCUITest](../tests/integration/ios_window.swift) 拖动窗口右下角手柄，在小窗里点击导航按钮，建群、点名后通过系统绿色按钮恢复全宽。[Flutter 测试入口](../apps/client/test_driver/ios_peers.dart) 同时读取原始像素宽度与设备像素比，核对当前会话、输入框、草稿和历史阅读位置。去掉 `--native-windows` 时只调整应用内容区，适合没有系统窗口功能的运行环境。

在 iPadOS 26 及以上，应用使用 [UIKit 窗口布局引导](https://developer.apple.com/videos/play/wwdc2025/282/) 按窗口控制钮的实际位置补充顶部安全区。这样小窗导航能收到系统点击，全宽时无需固定留白。

![iPad 系统窗口内通过点击展开同账号设备导航](screenshots/ios-ipad-navigation.png)

以下联测记录和流程图对应旧版 `SFSafariViewController`，未验证新版系统会话能否复用 GitHub 网页登录状态。

测试连接两个同一测试账号的 macOS Host 和一个独立账号的 Host。系统 Safari 页面、应用回调、Keychain、Flutter 操作、SQLite 和桌面进程是真实执行的。身份提供方、目录、中继和推理在回环地址模拟。用于测试 HTTPS 的临时根证书只装进本次创建的模拟器。

```mermaid
flowchart LR
  Web[系统 Safari] -->|PKCE| Phone[iOS 模拟器]
  Phone -->|同账号私聊和群聊| A[Mac Host A]
  Phone -->|回复与修订| B[Mac Host B]
  Phone -->|进入后台| Unlock[释放两把写锁]
  Unlock -->|同一进程回前台| Receive[重新获取写锁并补收]
  Receive -->|中断回执后重开| Retry[复用原请求标识并清空队列]
  Retry -->|本机退出| Login[重开回到登录页]
  C[不同账号的 Host C] --> Isolated[无会话数据]
```

![iPhone 在同账号目录发现两个独立桌面 Host](screenshots/ios-peers-directory.png)

![iPhone 接收并验收第二版群成果](screenshots/ios-peers-accepted.png)

Linux 或 macOS 可运行 `tool/check_ios_bridge.sh`。该检查编译 Runner 实际使用的 [Swift 队列](../apps/client/ios/Runner/Harness.swift)及 [GitHub 地址检查](../apps/client/apple/GitHubURL.swift)，链接本机 Rust 与 SQLite，跑完停止、重启、恢复、失效回执和 URL 拒绝测试。对 UIKit 文件只作语法解析。本轮已在 Mac 上通过上述 Swift 桥接检查和 iOS 模拟器双架构链接。模拟器构建不覆盖设备签名与真机权限。

## 构建和复验

### Android 正式客户端

本轮工具链为 Flutter 3.41.0、Dart 3.11.0、JDK 21、Android SDK 36、NDK 28.2.13676358、Rust 1.85.1、protoc 3.21.12 和 Python 3.11+。Android 最低 API 24。安装对应的 Rust 标准库。只构建一个架构时可只安装对应目标。

```sh
rustup target add armv7-linux-androideabi aarch64-linux-android x86_64-linux-android
config=$(python3 tool/client_config.py ~/.config/onagents/supabase.json)
cd apps/client
flutter pub get --enforce-lockfile
flutter build apk --release --split-per-abi --no-pub --dart-define-from-file="$config"
```

在打包时提供[项目地址和 Publishable Key](supabase-account.md#4-配置-github-登录)。登录页只提供 GitHub 授权，登录前可查看本机 Harness 状态。+17 起默认通过 `dev.looopmax.onagents://auth/callback` 返回单例 `MainActivity`。授权期间仅将有时限的 PKCE 请求放在客户端加密存储，回调只交给登录模块。移动凭据不通过 Binder 传给服务。未登记自定义地址的独立开发项目可用 `--dart-define=onagents_android_loopback=true` 启用设备本地监听。

[Gradle](../apps/client/android/app/build.gradle.kts) 在 `preBuild` 前调用 [构建脚本](../tool/build_android.py)。Cargo 从锁文件构建 Rust 和随包 SQLite，NDK 将静态库与 JNI 链接成各 ABI 对应的 `libonagents_mobile.so`。不需要预先复制二进制。输出在 `apps/client/build/app/outputs/flutter-apk/`。单架构示例为 `flutter build apk --release --target-platform android-arm64`。当前 release 构建使用开发签名，只供内部测试。

在 Linux 或 macOS 上设置 `ANDROID_HOME`，从仓库根目录执行 [`./tool/check_android_apks.sh`](../tool/check_android_apks.sh) 复验三个分架构 APK。可用 `ANDROID_BUILD_TOOLS` 和 `ANDROID_NDK_HOME` 指向其他版本的工具目录。该检查读取安装包中的清单、签名、JNI 导出、原生库 ELF 段和 ZIP 对齐。只有实际启动工作台才能验证 Java 到 Rust 的完整调用。

构建上述分架构包后，保留相同的 Flutter SDK、Gradle 缓存和编译产物。设置 `JAVA_HOME` 指向 JDK 17 或更高版本，在仓库根目录运行 [`./tool/check_android_channel.sh`](../tool/check_android_channel.sh)。它把 JNI 和 Rust 编译给当前开发机，使用 APK 生成的 AIDL 接口和 Kotlin 类验证[引擎交接、分块读取与断线](../tool/android_channel/OwnershipTest.java)。需要 Android SDK 36 或通过 `ANDROID_JAR` 指定对应的 `android.jar`。测试只在 JVM 中替代 Android 系统接口，按指定顺序送达主线程回调。这些替身不会打入 APK。

在仓库根目录选择已解锁、竖屏的专用模拟器。以下脚本会停止和启动应用，保留数据。可选的 `--create-member` 会在空工作区保存默认成员。脚本使用 Android 无障碍树和系统提供的进程、任务记录。仅当测试镜像的 adb 已有读取权限时才额外检查内核写锁。在已具备 root 权限和 `flock` 的专用 AOSP 镜像中，可以另加 `--check-conflict`。脚本会在应用后台时临时持有写锁，校验拒绝和重试，不会提升权限或清空数据。

```sh
export ANDROID_SERIAL=emulator-5554
adb install -r apps/client/build/app/outputs/flutter-apk/app-x86_64-release.apk
python3 tool/check_android_client.py --check-login
```

在未登录的模拟器上，`--check-login` 检查唯一登录入口、本机服务就绪状态、独立进程、回跳地址解析及前后台切换。脚本通过 Android 发送一次不含凭据的拒绝授权回跳，确认它不会绕过登录或创建第二个窗口。真实 GitHub 授权、Supabase 回跳白名单和用户身份校验仍须单独验收。

以下工作台检查需要已用 GitHub 登录的测试账户。客户端冷启动后，脚本验证工作台和本机 Harness 的连接，并可在空工作区中创建成员。

```sh
python3 tool/check_android_client.py --create-member
```

[正式客户端检查](../tool/check_android_client.py)覆盖冷启动、重复打开后保留设备弹窗、保存、退到后台与恢复、停止、重建 Activity、显式重启、强制结束进程和重开。独立的 [Rust 嵌入检查](../tool/check_embedded_android.sh)可额外覆盖执行循环与授权，使用固定模型测试回复。

### GitHub 登录页验证记录

2026-12-29 在 [Android 7.1（API 25）](screenshots/github-android.png) 和 [Android 11（API 30）](screenshots/github-android-11.png) 两台 x86_64 模拟器上安装了使用本机回调的 release APK。两端都通过了 `--check-login`，确认只有 GitHub 登录入口、本机 Harness 在独立进程中就绪、回跳复用原 Activity，切换前后台后仍显示未登录状态。两台测试镜像都没有 root 权限，本次未检查内核锁表。

+17 的 x86_64 签名交付包在全新 Android 7.1 模拟器验证了原生回调。打开系统浏览器后分别在应用存活和进程终止时模拟拒绝授权，客户端均能接回并显示重试提示。另在[隔离测试包](roadmap.md#android-控制端与一台-linux-电脑)上核对了手机主动退出、Linux 自动续期、重新登录后的设备归属与聊天记录。线上真实身份的两次授权仍需本人完成。

此前的回环回调版本在 Android 7.1 上点击了「使用 GitHub 登录」，由系统浏览器打开授权地址。测试从浏览器向手机本机回调发送拒绝授权的响应，点击「返回 OnAgents」后原客户端显示重试提示，两个进程的 PID 都保持不变。这次测试没有使用真实 GitHub 账号。

另用隔离测试包验证了 Android 7.1 和 Linux 的双端会话。测试包只向专用回环服务发起授权，使用同一个虚构 GitHub 身份。两端各自兑换一次性授权码，得到不同的会话。Linux 退出并重启后停留在登录页，Android 结束进程、重新启动后仍可从密钥库保护的存储恢复，向测试服务核验原会话并进入工作台。Android 随后退出，测试服务确认没有剩余会话。交付包仍要求 HTTPS 授权地址，不包含测试服务配置。真实 GitHub 同意授权和 ARM64 真机测试仍待完成。

没有硬件加速时，Android 11 模拟器在启动阶段可能触发系统看门狗。此次使用单核和 `-qemu -icount shift=2,sleep=on` 启动模拟器，等待 `dumpsys user` 显示 `RUNNING_UNLOCKED` 后再安装。单独检查 `sys.boot_completed` 不能确认用户已解锁。

## 双进程回归

在已授权读取锁表和管理测试进程的专用 AOSP 模拟器上执行。测试使用安装包里的正式入口，无需测试专属 IPC。

```sh
python3 tool/check_android_client.py --create-member --check-isolation --check-conflict
```

- 核对 Client 和 `:harness` 各有一个 PID，工作区 `.writer` 的唯一内核写锁归服务持有。
- 单独冻结 Client，检查系统还能从服务主线程取得响应。强制结束 Client 再次打开，要求新 Client 连回同一个服务 PID，保留本机名称及已保存成员。
- 单独结束服务，保留 Client 和原 Activity。让窗口回到前台后通过新的 Binder 获取相同设备和成员，写锁只属于新服务。
- 正常退到后台需释放写锁。模拟写锁冲突后，只能在竞争解除时重新打开。手动停止、页面重建和整包强行停止另行检查。

### 0.6.0 双进程验证记录

2026-12-30 在隔离的 Android 7.1 x86_64 模拟器上，从 +23 覆盖安装 +24。应用版本码 4024，GitHub 登录页显示本机已就绪，客户端与服务使用不同进程。用拒绝授权回调核对单例页面唤起与前后台恢复。这里没有使用真实 GitHub 身份。APK 的本机通道另通过五项 JVM、JNI 与 Rust 联测。

模拟器没有 root 权限，安装包检查没有访问应用私有的 SQLite 锁。运行 `tool/check_embedded_android.sh` 在独立的临时目录执行 17 项嵌入和 8 项移动端测试。其中 `process_writer_survives_a_stale_engine_and_releases_on_background` 使用第二个系统进程。旧引擎离开后，新引擎仍持有写锁。应用进入后台释放锁后，第二个进程可打开库、读取原成员并释放锁，首个进程随后恢复。同一测试也在 Linux 通过。

2026-12-28 在 Android 7.1（API 25）和 Android 11（API 30）两台 x86_64 AOSP 模拟器上运行了 `560f52a` 的 release 包。两端均通过上面的双向故障、前后台、手动停服和写锁冲突检查。Client 冻结时，系统能通过 `dumpsys activity service` 从服务主线程取得响应。Client 单独退出后重开，内核锁表显示唯一写入器的 PID 不变。单独终止服务后，原窗口恢复连接，新进程取得写锁，成员仍然存在。

另在 Android 11 上单独终止 Client，不立即重启。约 60 秒后，系统服务记录和内核写锁都已消失。再次打开工作台后，设备名称、已保存成员和唯一写入器均恢复。Android 可能缓存已停止服务所在的进程，因此不能仅凭 PID 判断工作区是否仍在使用。

三个 ABI 的安装包均通过合并清单、开发签名、JNI 导出、ELF 和 ZIP 对齐检查。JVM 测试使用真实的 Kotlin、AIDL 接口、JNI 和 Rust，验证引擎替换、1 MiB 回执分成 22 块读取和断线后不重放。双进程版本尚未在实体 ARM 设备上运行。软件模拟器的部分启动等待会超时，必须通过实际界面和内核锁表确认恢复，不能据此推断真机性能。

## 独立宿主与跨平台编译

```sh
cargo test --locked -p onagents-mobile
./tool/check_mobile_abi.sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim aarch64-unknown-linux-ohos
./tool/check_mobile_targets.sh
```

[C 调用检查](../tool/check_mobile_abi.sh)在 Linux 或 macOS 上链接真实 SQLite，并发接管 12 次，证明只有最后一个凭据可以读写，同时检查短缓冲区不会提前执行停止命令。[交叉编译检查](../tool/check_mobile_targets.sh)用 Clang 编译[原生调用方](../crates/mobile/tests/import.cc)、用 `llvm-nm` 核对所需符号和实际导出，可用 `LLVM_NM` 指向 NDK 中的工具。缺少平台 SDK 时，该脚本仅生成保留 SQLite 外部引用的静态归档，单独放在 `target/mobile-abi-check`，不供打包。

## 0.4.2 验证记录

2026-12-28 · 应用代码 `1c4e524` · 正式包名 `dev.looopmax.onagents` · Android 最低 API 24，目标 API 36。

| 检查 | 结果与范围 |
| --- | --- |
| [统一检查](../tool/check.sh) | 通过 188 项测试，其中 Rust 80 项、Dart 与 Flutter 108 项。代码生成、跨语言协议、静态分析和依赖检查通过。另跑了 Linux 组播回环与启用推理特性的 7 项发布模式测试 |
| Android 7.0 · ARMv7 和 Android 7.1、11 · x86_64 模拟器 | 对应架构的 release APK 均通过全流程。连续启动三次，进程、任务、Activity 和已打开的设备弹窗保持不变。通过 Flutter 创建成员，进入后台后内核写锁消失，返回后只有一个写入器。重建 Activity 不会覆盖手动停止。显式重启、强制终止进程后冷启动、竞争写锁并释放后原地重试均通过 |
| 写入后立即离开 · Android 7.1 | 通过界面将设备改名为 Orbit，保存后立即回桌面。返回前台和再次启动均读回 Orbit。只读核对副本，设备修订号从 1 增至 2，SQLite 完整性检查通过 |
| 引擎接管与失焦 | [JVM 通道检查](../tool/check_android_channel.sh)连续通过五轮，覆盖旧引擎打开失败后重试、丢弃迟到回执、手动停止和解绑。使用真实 Flutter 消息编解码、Kotlin、JNI、Rust 和 SQLite。[窗口测试](../apps/client/test/foreground_test.dart)在 320 和 860 逻辑像素宽度模拟隐藏、重新可见和恢复焦点，验证每次恢复只同步一次 |
| 三个 APK | `arm64-v8a`、`armeabi-v7a`、`x86_64` 均通过开发签名、启动模式、四个 JNI 入口、ELF 和 ZIP 对齐检查。当时的版本未申请网络、外部存储或前台服务权限。当前登录和账号中继需要网络权限 |
| Android 7.0 · ARM 原生库 | 在 ARM64 和 ARMv7 模拟器内运行 NDK 链接的 [C 调用程序](../crates/mobile/tests/abi.c)，使用与 APK 相同的 Rust release 静态库和随包 SQLite。12 线程接管、无效凭据、短缓冲区、停止与重启均通过 |
| Android 原生回归 | 在 Android 7.0 的 ARM64、ARMv7 和 Android 7.1 的 x86_64 模拟器上分别运行 [12 项嵌入与 4 项移动宿主测试](../tool/check_embedded_android.sh)，三个架构均通过。这里测试的是 Rust 代码，未加载 Flutter 界面 |
| [独立 Harness 源码包](../tool/build_harness.py) | 在无 Flutter 工程的临时目录中构建，通过 12 项嵌入测试、4 项移动宿主测试和 C 调用检查。重复执行的测试不再计入 188 项 |
| Swift 6.1.2 | 在 Linux 上通过 [OnAgentsMobile 模块](../crates/mobile/include/module.modulemap)运行 [Swift 调用检查](../tool/check_mobile_swift.sh)，完成真实 SQLite 读写、失效凭据、停止和重启测试 |
| 跨平台 | 核心运行时与协议桥通过 Linux、Windows、macOS、Android、iOS、鸿蒙六目标编译检查。iOS 设备与模拟器的 Objective-C 模块、鸿蒙 ARM64 的 C++ 调用方与 Rust 静态库的四个 v1 符号一致。未完成这些平台的 SQLite 链接或应用运行验证 |

ARM64 整包在纯 ARM64 软件模拟器上受系统进程崩溃影响，尚未通过客户端全流程。模拟器均使用软件模拟，不能据此评估真机启动时间。Android 11 的第一次系统启动在安装应用前丢失包管理服务，调整模拟器时钟后完成了全部应用测试。

发布前仍需实体 ARM 设备验证低内存回收、旋转和分屏、安装升级、16 KiB 内存页与真实设备性能。跨端工作区同步、密钥保护、模型推理及远程权限不在本次验收范围。

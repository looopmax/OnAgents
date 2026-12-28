# M0 验证记录

本页记录的是模拟任务。0.2.0 开始，Linux 完整包另有[可离线运行的本机工作台](m1-results.md)，两者使用独立数据和协议。

2026-12-28 · OnAgents 0.1.0+1 · Flutter 主流程 `057a313` 及后续横屏调整 · 模拟服务与协议 `449a70d`

**结论为部分完成。** Linux 和 Android 模拟器已完成一次跨端周报交接。六端构建、真机性能和可用性评审仍未达成 [M0 退出条件](validation.md)。界面使用合成资料和脚本化对话，关闭进程会丢失本地状态。尚未接入生产 Host、模型、持久化、系统文件权限、扫码配对和设备间 P2P。

## 直接查看

[桌面工作台](screenshots/workspace.png) · [窄屏布局](screenshots/mobile.png) · [指定可读资料](screenshots/scope.png) · [收到周报](screenshots/mobile-received.png) · [检查出处](screenshots/mobile-report.png) · [设计取舍](design.md)

## 两台客户端交接同一任务

测试使用默认群 `weekly`、三份合成周记、一个运行在开发机回环地址的 Dart WSS 模拟服务。Linux GTK 调试客户端和 Android x86_64 release 客户端连接同一服务，Android 通过 `adb reverse tcp:9443 tcp:9443` 映射端口。客户端只加载开发证书的公有部分。可按[双端步骤](../examples/demo/README.md)复现。

| 操作 | 观察与证据 |
| --- | --- |
| Android 打开读取申请，批准本次读取三份周记 | [手机上的请求](screenshots/android-approval.png)。桌面显示资料员与审校的[讨论和第一版交付物](screenshots/discussion.png) |
| 手机切回系统桌面，在 Linux 提交「按风险影响排序，先列出风险」 | 手机恢复前台后[同时看到 v1 和 v2](screenshots/android-resumed.png)，[v2 将风险移到进展之前](screenshots/android-v2.png) |
| Android 验收 v2 | [手机收到验收结果](screenshots/android-accepted.png)，[桌面进度达到 4/4](screenshots/desktop-accepted.png)，两端各看到一条确认 |

交接截图拍摄于本轮界面调整期间。之后在独立体验包复查了[竖屏报告底部的操作区](screenshots/android-report.png)、[横屏审批](screenshots/android-scope-wide.png)和[横屏报告](screenshots/android-landscape.png)。在无硬件加速的模拟器上，一次冷启动等待超时，随后确认窗口已获得焦点，实际从横屏审批切回竖屏并收到草稿。两端交接证明了模拟同步与恢复。模拟器端口映射没有覆盖真实 Wi-Fi、系统杀进程、跨网直连或 NAT 穿透。

## 平台范围

| 平台 | 本次结果 | 仍需验证 |
| --- | --- | --- |
| Linux | Debian 13 x86_64，GTK 3.24.49，X11/Xvfb。通过编译、从独立目录解压启动、群聊和交接检查 | 真机图形性能、Wayland、系统文件选择与安全存储 |
| Android | SDK 36、Gradle 8.14、JDK 21。ARM64、ARMv7、x86_64 测试 APK 均通过签名校验。仅在 API 25 x86_64 模拟器 480 × 854 上完成运行验证 | ARM 真机、近期 Android 系统、进程回收与系统权限。API 30 模拟器本轮运行不稳定，未计通过。体验包使用调试签名 |
| macOS / iOS | 已提供 Flutter 原生工程，当前 Linux 环境无法进行 Apple 平台构建 | Mac、Xcode、模拟器或真机、签名、沙箱、局域网权限与恢复 |
| Windows | 已提供原生工程，未构建 | Windows、MSVC、桌面启停与平台适配 |
| 鸿蒙 NEXT | 阻塞。未能在当前环境验证匹配的社区 Flutter 引擎、SDK、ArkTS 插件和签名链。尚无原生工程或 HAP | 先在真机上验证签名启动、中文输入、文件选择、HUKS、Drift、重连和读屏 |

[六端清单](m0-platforms.md)保留完整待测项。各端尚未完成真实用户走查和系统读屏验证。

## 浏览器评审

本地静态 HTTP 服务提供同一套 Flutter 界面。Chromium 测试屏蔽外部网络，桌面授权、查看讨论、要求修订、切换窄屏、对比两版和验收均完成，未记录外部资源请求。浏览器评审不计入六端原生验收。

## 自动化验证

Flutter 3.38.9、Dart 3.10.8、Rust 1.85.1、protoc 3.21.12。仓库根目录运行 [`./tool/check.sh`](../tool/check.sh)，格式、静态分析和 38 项测试通过。

| 套件 | 数量 | 主要验证点 |
| --- | ---: | --- |
| Rust | 3 | Protobuf 往返与兼容性 |
| Dart | 16 | 七种非空授权组合、拒绝、取消、重复命令、过期版本、WSS 证书与双客户端恢复 |
| Flutter | 19 | 成员与组队、私聊、审批、修改与验收、断线草稿、前后台切换、键盘、大字、横屏审批、窄屏与万条历史定位 |

另行通过 [Dart 与 Rust 双向互测](../protocols/README.md)，包含未知字段与不兼容版本。按协议重新生成的 Dart 文件与仓库一致。

## 连续输出的性能

使用 [stream_profile.dart](../examples/demo/tool/stream_profile.dart) 在 1320 × 860 窗口运行 profile 构建。云端容器有 4 核 CPU 配额，无独立 GPU。先装入 10,000 条中文历史，再由四位成员各每秒发送 20 个数字片段，持续 60 秒。逐人核对 1,200 个片段，合计 4,800 个，两个后端的内容均正确。

任一帧的构建或栅格化超过 16,667 微秒即记为慢帧。P95 取每帧两者的较大值。分母是 Flutter 上报的实际帧数。两组均达到至少 1,080 帧的样本要求。

| 后端 | 优化前慢帧率 | 优化后慢帧 | 优化后 P95 | 峰值 RSS |
| --- | ---: | ---: | ---: | ---: |
| Flutter 软件渲染 | 7.85% | 96 / 1,719，5.58% | 17.92 ms | 161.1 MiB |
| Mesa OpenGL，CPU 渲染 | 37.85% | 344 / 1,585，21.70% | 36.50 ms | 297.8 MiB |

时间线从最近消息开始布局，各成员只更新自己的流式文本。优化后两次测量仍超过建议的 5% 慢帧率，程序均返回 2。OpenGL 这轮有 313 帧的栅格化耗时超标。下一次应在 60 Hz 参考真机复测，保留相同输入和判定阈值，单独观察 GPU、阅读位置和触摸滚动。

### 移除重复的重绘边界后复测

2026-12-28 在同一台云端 Linux 设备上，从 `63b751f` 解出两棵独立源码树。候选只移除了每条流式消息外层的 `RepaintBoundary`，段落自身仍有独立重绘边界。两棵树均使用上面的 profile 脚本、窗口尺寸、片段数量、时间和慢帧阈值。每个后端先测基线，再测候选，各跑一次。以下各组均完整收到 4,800 个片段。

| 后端与版本 | 慢帧 / 总帧 | 慢帧率 | P95 | 峰值 RSS | 退出码 |
| --- | ---: | ---: | ---: | ---: | ---: |
| Flutter 软件渲染，基线 | 89 / 1,651 | 5.39% | 16.95 ms | 167.0 MiB | 2 |
| Flutter 软件渲染，候选 | 64 / 1,692 | 3.78% | 15.12 ms | 167.6 MiB | 0 |
| Mesa llvmpipe，基线 | 500 / 1,341 | 37.29% | 68.95 ms | 307.5 MiB | 2 |
| Mesa llvmpipe，候选 | 438 / 1,467 | 29.86% | 40.81 ms | 280.8 MiB | 2 |

软件渲染通过本轮建议阈值。Mesa 的栅格化仍有 419 帧超标。前者用 `FLUTTER_LINUX_RENDERER=software`，后者用 `LIBGL_ALWAYS_SOFTWARE=1 GALLIUM_DRIVER=llvmpipe`。应用没有强制用户切换渲染后端。运行环境有波动，单轮对比不能代表真机或给出稳定提升幅度。保留[时间线回归测试](../examples/demo/test/timeline_perf_test.dart)，还需 60 Hz 参考机复测。

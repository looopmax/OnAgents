# Host 的技术选型与移动端边界

2026-12-28 · 选型建议和独立实验 · 不改变 [M0 交付范围](validation.md)

[当前工程](engineering.md)已将同步的 Rust Harness 与 Tokio 进程分开。Linux 完整包以独立 Host 的形式使用它。0.2.1 起由主客户端自动连接或启动[单例 Harness](harness.md)，通过 SQLite 保留任务，调用随包的 llama.cpp。客户端使用 Flutter。Bun、TypeScript 和 Wasm 仍在独立实验中，使用体验包无需安装它们。

[0.4.1 的验证](refactor-results.md)覆盖六个 Rust 目标和 Android 进程内执行。[Android 正式客户端](mobile.md)已将 0.4.2 的同进程桥接迁移到独立服务，仍复用 JNI 和 C ABI。[iOS 正式入口](mobile.md)已链接 Rust 静态库，本轮在 iPhone 和 iPad 模拟器完成前台运行与恢复验证。鸿蒙仅验证移动接口的交叉编译。下文的 Wasm 实验单独构建。

0.6.0 的[跨设备协作](delivery.md)已把成员与收发状态机放在可移植 Rust 库中，QUIC 由可选适配器驱动。本机宿主按能力装配执行、模型和网络，通用 Harness 无需链接 Flutter 或依赖 Bun。

**可选工具链与未来部署**　在一台电脑上运行一个完整的 Host，手机直接与它连接。需要在手机前台处理少量数据时，再把同一份 Rust 库链接进应用。没有业务需要隔离的小模块时可以直接用 Rust，省掉一次跨语言调用。

## 四种技术各自负责什么

| 层 | 适合承担的工作 | 边界 |
| --- | --- | --- |
| Rust 共享库与桌面 Tokio 适配器 | 群事件的顺序、任务状态机、取消与恢复、授权校验、模型调度、本地存储与网络 | 只保留一份权威状态。身份密钥、资料读取和有副作用的操作均由 Host 控制 |
| TypeScript | 用类型约束描述内置角色、流程、工具输入输出、测试用例和提示模板 | 构建时生成有版本的配置或 Protobuf 数据，Rust 加载时再次校验。配置只能引用已注册的第一方能力 |
| Bun | 运行开发工具、生成配置、校验样例、跑单测。需要成熟 JS 依赖时可试验桌面辅助进程 | 先保持桌面产品可独立启动。若随包附带辅助进程，要验证签名、资源占用、退出回收与权限隔离 |
| WebAssembly | 需要跨端一致的少量计算，如风险排序、格式检查。只考虑随应用交付的自研规则 | 可以用 Rust 编译或用 AssemblyScript 编写类型受限的规则。普通 TypeScript、任意 npm 依赖和 Bun API 无法直接当作 Wasm 模块加载 |

```mermaid
flowchart TD
  subgraph build[开发与打包]
    TS[TypeScript 工作流] --> Bun[Bun 校验与生成]
    Bun --> Spec[版本化流程数据]
    Rule[自研计算规则] --> Wasm[可选 Wasm 模块]
  end
  subgraph computer[个人电脑]
    Host[Rust Host · 调度与授权] --> Desktop[本地模型与已授权工具]
    Host --> Interpreter[Rust 中的 Wasm 解释器]
  end
  subgraph mobile[手机或平板]
    UI[Flutter] -.可选前台计算.-> Core[同进程 Rust 库]
  end
  Spec --> Host
  Wasm --> Interpreter
  Wasm -.随包交付.-> Core
  UI <-->|已配对的加密连接| Host
```

### 可选技术组合示例

1. 团队用 TypeScript 编写「整理、审阅、交稿」的流程。Bun 在构建时检查节点、成员引用、允许调用的工具和版本。产出只含数据的流程定义。
2. 用户在手机里发起任务。群协调 Host 记录任务并派给自研成员。资料端按授权检查可读范围，审批前禁止把文件正文给任何脚本。
3. 资料员需要排序时，Rust 把已授权的数值传入本地函数。实验中的 Wasm 函数只接收两个整数，返回分数。由 Host 校验结果并决定下一步。
4. 用户离开手机应用后，电脑继续工作。回到前台先同步已提交版本。没有在线电脑时，手机只能使用已实现的本地能力，不能承诺长期接单。

用户可以定义成员、角色和合作方式。这里保留自研运行时的范围，不开放第三方 Agent 接入、下载脚本执行或导入任意 npm 包。把 Bun 放到独立进程只能隔离部分崩溃风险。若该进程仍能读取整个用户目录，就不能把它当作安全边界。

## 平台判断

| 对象 | 可实施的形态 | 不作承诺的部分 |
| --- | --- | --- |
| macOS、Windows、Linux | 独立 Rust 服务与 Flutter 客户端，按需通过本机 IPC 调用自研辅助进程 | 桌面辅助进程的体积、签名与权限未完成三端验证 |
| Android | 私有 Binder 服务通过 Kotlin/JNI 接入 NDK 编译的 Rust `.so`。可在前台解释执行随包 Wasm。Android 9 模拟器已跑通随包 Bun 子进程 | 子进程与应用共享权限。仍需验证新系统、不同厂商设备、后台限制和商店准入 |
| iOS / iPadOS | 将 Rust 静态库按设备和模拟器区分，后续用 Xcode 组装 XCFramework。通过 C ABI 接入随包解释器，无需 Wasm JIT | 本轮 Bun 发布清单未提供 iOS 产物。macOS ARM64 程序无法直接充当 iOS 库。设备签名、执行、内存及审核仍待验证 |
| 鸿蒙 NEXT | 保持现有客户端方案，单独验证原生接口及构建链 | Android 的 JNI 与 APK 结果不能代替 HAP 真机验证 |

Android 的长时前台服务有启动条件、用途类型和可见通知要求。iOS 的后台执行由系统按具体用途调度，锁屏后进程可能挂起。两端都需要可中断、可恢复的工作单元。**不把移动设备设为群内唯一的常驻协调器。** 如果后续需要纯手机使用，优先评估用户打开应用时运行的单机模式，测试任务检查点、热量、电量、内存和离线恢复。

如果必须复用一段普通 TypeScript 业务逻辑，另一种候选方案是构建成无平台依赖的 JavaScript，随应用发布。iOS 可单独评估 JavaScriptCore。它不提供 Bun 的文件、进程和包管理 API，首版无需因此引入第二套运行时。

## 这轮实际验证了什么

源码与复现步骤见 [移动端独立实验](../experiments/mobile-host/README.md)。实验没有接入正式 Flutter 应用，也未运行大模型。三种路径使用同一份 57 字节无导入 Wasm 模块，分别测试 1 到 5 之间的影响程度与发生概率，共 25 种组合。

| 验证对象 | 结果 |
| --- | --- |
| Bun 1.5.0 正式发布清单 | 提供 Android x64、x64 baseline、ARM64 可执行文件。下载的 x64 baseline 与 ARM64 文件均标注 Android API 28。未列出 iOS |
| Android 7.1，API 25，x86_64 | Bun 启动时因系统缺少 `getrandom` 符号失败。独立测试 APK 通过 JNI 调用 Rust + wasmi，25 个分数全部正确，两种非法输入被拒绝 |
| Android 9，API 28，x86_64 | 命令行与应用内两种方式均通过。同一个无网络权限的 APK 先经 JNI 运行 Rust + wasmi，再从应用启动随包的 Bun 子进程运行 TypeScript + Wasm。两条路径各通过 25 组，Bun 正常退出 |
| Android 11，API 30，x86_64 | 通过 adb 的命令行入口运行 Bun 1.5.0、TypeScript 与 Wasm，25 组输入一致。模拟器安装对照包时系统包管理服务重启，应用内执行未获验证 |
| Android ARM64 | 构建 API 24 Rust 共享库，打出调试签名测试 APK，通过验签。未做 ARM64 真机运行测试 |
| iOS ARM64 与 Apple Silicon 模拟器 | 两份 Rust + wasmi 静态库均已交叉编译。检查了 Mach-O 目标与 `_oa_score` 符号。该次独立 Wasm 实验环境缺少 Xcode 与 iOS SDK，未链接应用、签名或运行 |

实验禁止客体模块导入文件、网络等能力。Rust 限制每次调用的指令预算、实例数和线性内存，校验输入和输出。指令预算无法替代完整的进程内存、超时或系统权限控制。移动端的后台限制也不会因改用 Wasm 而消失。

### 为什么 Android 上跑通了也不默认带 Bun

同一测试应用的 x86_64 APK 只带 Rust 和 wasmi 时约 0.70 MiB，附带 Bun 1.5.0、固定 TypeScript 和同一份规则后约 77.40 MiB。ARM64 的两份包分别约 0.70 MiB 和 73.25 MiB。这个比较只反映实验包的压缩体积，不能据此推算完整产品的内存或速度。主客户端最低 Android API 为 24，而本轮 Bun 二进制标注为 28，API 25 实测也确实无法加载。

对照实验验证了两条并行路径。Java 调用 Rust，再由 Rust 解释 Wasm。另一路由 Android 启动 Bun 可执行文件，TypeScript 使用其内置 WebAssembly API 执行同一模块。两路间没有建立生产 RPC、共享任务队列或后台保活能力。若全部业务逻辑都依赖 Bun，iOS 端还需要单独实现这部分逻辑。

## 何时值得引入额外运行时

- M1 先交付可离线运行的 Rust 单机 Host。多种流程开始反复手写时再引入 TypeScript 生成器，先用同一批样例对照生成结果与 Rust 校验结果。
- 对依赖 JS 生态的桌面工具，对比直接 Rust 实现与独立 Bun 进程。记录开发时间、冷启动、安装增量、峰值内存和故障恢复。只增加有实际收益的依赖。
- 在 iPhone、低端 Android 和主力机上测相同任务。分别覆盖前台执行、切后台、进程被回收、权限撤销和无网恢复。若没有可用的本地执行能力，明确提示等待可用 Host，禁止悄悄把本地资料转发到另一设备。

## 依据与发行复核

核对了 [Bun v1.5.0 发布文件](https://github.com/oven-sh/bun/releases/tag/bun-v1.5.0)、[同版本 AOT 说明](https://github.com/oven-sh/bun/blob/bun-v1.5.0/docs/compiler/aot.mdx)、[Rust Android 目标](https://github.com/rust-lang/rust/blob/main/src/doc/rustc/src/platform-support/android.md)、[Rust iOS 目标](https://github.com/rust-lang/rust/blob/main/src/doc/rustc/src/platform-support/apple-ios.md)、[AssemblyScript](https://github.com/AssemblyScript/assemblyscript) 和 [wasmi](https://github.com/wasmi-labs/wasmi)。Bun 的实验性 AOT 可以生成不依赖 JIT 的执行文件，不能据此推断有可嵌入的 iOS 运行库。

发行时需按当时条文复核 [Apple 审核指南 2.5.2、2.5.4](https://developer.apple.com/app-store/review/guidelines/#software-requirements)、[iOS 后台任务](https://developer.apple.com/documentation/backgroundtasks/choosing-background-strategies-for-your-app)、[Android 前台服务限制](https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start)与 [Google Play 设备和网络滥用政策](https://support.google.com/googleplay/android-developer/answer/9888379)。本轮云环境访问这些政策页返回 403。这里采用随包固定第一方代码、无在线代码更新、无任意脚本输入的保守设计，尚无上架审核结论。

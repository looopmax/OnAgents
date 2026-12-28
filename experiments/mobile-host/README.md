# 移动端执行实验

本目录验证一件事。**在开发机上用 Bun 和 TypeScript 验证一条规则后，能否在手机里只用 Rust 和 Wasm 得到相同结果？** 可运行性、包体与交付建议见[技术选型](../../docs/host-stack.md)。

这是与 Flutter 客户端隔离的开发实验。独立包名为 `dev.looopmax.onagents.probe`。实验不接收用户脚本，不调用模型、文件或网络工具，不需要常驻后台服务。正式客户端和 `tool/check.sh` 都不依赖此目录的编译工具。

## 代码怎样分工

- [rule.ts](rule.ts) 用 AssemblyScript 的 `i32` 接口计算「影响程度 × 发生概率」。生成的 Wasm 内不包含 Bun。
- [verify.ts](verify.ts) 是普通 TypeScript。Bun 对 25 组输入核对输出并检查模块没有导入。
- [src/lib.rs](src/lib.rs) 将固定的 Wasm 编译进 Rust 库。每次调用先校验两个输入都在 1–5 之间，再用 wasmi 解释执行。没有宿主函数，只有一个实例、最多一个 64 KiB 线性内存和 1,000 单位的执行预算。拒绝非法输入返回 -1，规则执行或输出校验失败返回 -2。
- [ProbeActivity.java](android/ProbeActivity.java) 从普通 Android Activity 调用 JNI，显示 25 组结果以及两种越界输入的拒绝结果。可选对照包还会在工作线程启动随包提供的 Bun 子进程。两种包的清单都没有申请网络权限。

## 本机复现

本次使用 Linux x86_64、Bun 1.5.0、AssemblyScript 0.28.21、Rust 1.101.0、wasmi 2.0.6。测试时使用单独的 Rust 工具链，主项目的 Rust 1.85.1 低于此实验的依赖要求。进入本目录执行以下命令。

```bash
bun install --frozen-lockfile --ignore-scripts
bun run build
cargo test --locked
```

Bun 应输出 `imports=0`、`cases=25`、`score=12` 对应的 JSON 字段。Rust 的三个测试覆盖正常输入、越界拒绝和执行预算为零时停止。构建顺序很重要，Rust 的 `include_bytes!` 会读取第一步生成的 `build/rule.wasm`。改动规则后需重新执行 `bun run build`。

## 在 Android 应用内执行

下例使用 Linux、JDK 21、SDK 与 Build Tools 36、NDK 28.2.13676358。需提前配置 `ANDROID_HOME`、`adb` 和常规 Android 调试签名。下列 Rust 目标也可以用其他工具链管理器安装。

```bash
rustup target add x86_64-linux-android aarch64-linux-android
ndk_bin="$ANDROID_HOME/ndk/28.2.13676358/toolchains/llvm/prebuilt/linux-x86_64/bin"
export CARGO_TARGET_X86_64_LINUX_ANDROID_LINKER="$ndk_bin/x86_64-linux-android24-clang"
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$ndk_bin/aarch64-linux-android24-clang"
./android/build-apk.sh x86_64
./android/build-apk.sh arm64-v8a
```

选择与设备 ABI 匹配的测试包。下例适用于仅连接了一台 x86_64 模拟器的环境。

```bash
adb install -r build/android-x86_64/probe.apk
adb shell am start -W -n dev.looopmax.onagents.probe/.ProbeActivity
adb logcat -d -s OnAgentsProbe:I
```

API 25 上已看到 `JNI + Rust + Wasm   25/25   rejected=true`。构建脚本读取默认的开发调试密钥，不会生成或上传生产签名。ARM64 构建和验签通过，真机运行未验证。

## 可选对照实验，在 APK 中同时运行 Bun 和 Rust

从 [Bun v1.5.0 官方发行页](https://github.com/oven-sh/bun/releases/tag/bun-v1.5.0) 取得原始压缩包。x86_64 使用 `bun-linux-x64-android-baseline.zip`，ARM64 使用 `bun-linux-aarch64-android.zip`。脚本用 `sha256sum` 核验对应版本与架构的发布摘要，使用 `unzip` 提取。请在已完成开机的自有测试设备上运行。对照包复用同一测试包名，不会修改 OnAgents 客户端。

```bash
BUN_ANDROID_ZIP=/path/to/bun-linux-x64-android-baseline.zip ./android/build-apk.sh x86_64
adb install -r build/android-x86_64-bun/probe.apk
adb shell am start -W -n dev.looopmax.onagents.probe/.ProbeActivity
adb logcat -d -s OnAgentsProbe:I
```

对照包由系统安装随包的原生可执行文件，文件名为 `libbun_cli.so`。应用通过 `ProcessBuilder` 启动该程序，执行来自 APK 的固定 `verify.ts`，不接收外部代码、命令或路径。Bun 与应用共享系统权限。它没有作为 JNI 库嵌入 Rust，Rust 也不依赖这个进程才能执行。

Android 9 x86_64 模拟器的实际日志如下。检查同一进程对应的三条输出，最后一条出现在首屏之后。

```text
JNI + Rust + Wasm   25/25   rejected=true
Bun: {"bun":"1.5.0","platform":"android","arch":"x64","imports":0,"cases":25,"score":12}
Bun exit=0
```

| 架构 | JNI + Rust + wasmi | 增加 Bun 和规则资源 | 执行证据 |
| --- | ---: | ---: | --- |
| x86_64 | 0.70 MiB | 77.40 MiB | API 25 执行基础包，API 28 分别执行两种包 |
| ARM64 | 0.70 MiB | 73.25 MiB | 两包均构建与验签，尚未上机 |

这组数字是测试 APK 的压缩文件大小。完整产品的安装占用、内存、耗电和响应速度需要另外测量。仓库不分发 Bun 二进制或对照 APK。

单独检查命令行时，将解压的可执行文件、`verify.ts` 和 `build/rule.wasm` 按本目录结构放在开发模拟器的同一测试目录中。在 adb shell 进入该目录，运行 `./bun verify.ts`。API 28、30 的 x86_64 模拟器成功执行，API 25 无法加载。API 30 模拟器在安装对照包时系统服务重启，未完成应用内测试。

## iOS 目标

```bash
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
for target in aarch64-apple-ios aarch64-apple-ios-sim; do
  cargo rustc --locked --lib --release --target "$target" --crate-type staticlib
done
```

本轮检查了两份 `target/<target>/release/libonagents_mobile_probe.a` 的 Mach-O 平台标识和导出符号。后续需在 Mac 上使用与应用相同的最低部署版本、Xcode 和相应 SDK 重新构建。分别链接设备库和模拟器库，通过 C 函数 `int32_t oa_score(int32_t impact, int32_t probability)` 验证同样的输入。静态库生成不代表 iOS 应用已能启动。

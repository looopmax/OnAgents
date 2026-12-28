# 移动端执行实验

本目录验证一件事。**在开发机上用 Bun 和 TypeScript 验证一条规则后，能否在手机里只用 Rust 和 Wasm 得到相同结果？** 可运行性、包体与交付建议见[技术选型](../../docs/host-stack.md)。

这是与 Flutter 客户端隔离的开发实验。独立包名为 `dev.looopmax.onagents.probe`。实验不接收用户脚本，不调用模型、文件或网络工具，不需要常驻后台服务。正式客户端和 `tool/check.sh` 都不依赖此目录的编译工具。

## 代码怎样分工

- [rule.ts](rule.ts) 用 AssemblyScript 的 `i32` 接口计算「影响程度 × 发生概率」。生成的 Wasm 内不包含 Bun。
- [verify.ts](verify.ts) 是普通 TypeScript。Bun 对 25 组输入核对输出并检查模块没有导入。
- [src/lib.rs](src/lib.rs) 将固定的 Wasm 编译进 Rust 库。每次调用先校验两个输入都在 1–5 之间，再用 wasmi 解释执行。没有宿主函数，只有一个实例、最多一个 64 KiB 线性内存和 1,000 单位的执行预算。拒绝非法输入返回 -1，规则执行或输出校验失败返回 -2。
- [ProbeActivity.java](android/ProbeActivity.java) 从普通 Android Activity 调用 JNI，显示 25 组结果以及两种越界输入的拒绝结果。清单没有申请网络权限。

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

## 单独验证 Bun 的 Android 发行文件

从 [Bun 官方发行页](https://github.com/oven-sh/bun/releases/tag/bun-v1.5.0) 取得与设备架构对应的压缩包并核对发行摘要。在自有开发模拟器内，将解压的可执行文件、`verify.ts` 和 `build/rule.wasm` 按本目录结构放在同一个测试目录中，在 adb shell 中进入该目录，运行 `./bun verify.ts`。API 30 x86_64 使用 x64 baseline 包执行成功，API 25 无法加载。这个步骤只测试命令行环境，正式应用没有此依赖。

## iOS 目标

```bash
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
for target in aarch64-apple-ios aarch64-apple-ios-sim; do
  cargo rustc --locked --lib --release --target "$target" --crate-type staticlib
done
```

本轮检查了两份 `target/<target>/release/libonagents_mobile_probe.a` 的 Mach-O 平台标识和导出符号。后续需在 Mac 上使用与应用相同的最低部署版本、Xcode 和相应 SDK 重新构建。分别链接设备库和模拟器库，通过 C 函数 `int32_t oa_score(int32_t impact, int32_t probability)` 验证同样的输入。静态库生成不代表 iOS 应用已能启动。

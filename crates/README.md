# OnAgents Harness

一套可在原生进程内运行的 Rust 库。独立源码包包含运行时、协议、SQLite 适配器和一组可执行的接入示例。无需安装 Flutter、启动桌面服务、打开网络端口或下载模型。构建需要 Rust 1.85+、Cargo、protoc 和 C 编译器。首次构建可能需要获取 Cargo 的锁定依赖。

## 从源码包运行

解压后在包含 `Cargo.toml` 的目录执行。完整仓库中也可在仓库根目录执行相同命令。

```sh
cargo build --locked -p onagents-runtime -p onagents-bridge
cargo test --locked -p onagents-embedded -p onagents-mobile
./tool/check_mobile_abi.sh
```

跨端构建时指定实际的 Rust 目标。例如安装 iOS 目标后可编译共享运行时和协议桥，生成供 Rust 宿主链接的库。SQLite 单独需要相应目标的 C 工具链。

```sh
rustup target add aarch64-apple-ios
cargo build --locked --target aarch64-apple-ios -p onagents-runtime -p onagents-bridge
```

Android 集成测试另需 adb、NDK 和指定的测试设备。在 Linux 或 macOS 上安装匹配的 `x86_64-linux-android` 、`armv7-linux-androideabi` 或 `aarch64-linux-android` 目标，设置 `ANDROID_NDK_HOME`、`ANDROID_SERIAL` 后运行 `./tool/check_embedded_android.sh`。它将测试程序临时推到设备上并清理。

## 移动设备上的 C 接口

在宿主 SDK 环境执行 `cargo build --locked -p onagents-mobile --release --target <目标>`。归档 `libonagents_mobile.a` 和头文件 `crates/mobile/include/onagents_mobile.h` 组成进程内接口。默认构建包含 SQLite，需要该目标的 C 工具链。Linux 和 macOS 的 `tool/check_mobile_abi.sh` 运行一个真实 C 调用者，源码在 `crates/mobile/tests/abi.c`。

用后台串行队列调用四个入口。首次可见时调用 `enter`，保存返回的正整数。只允许当前可见的宿主持有该凭据。命令以原始 v3 正文交给 `exchange`，提供独立的 1 MiB 输出缓冲区。最后一个窗口不可见时调用 `leave`。用户主动停服后，只有明确要求重启才调用 `restart`。移动宿主默认关闭推理、模型管理、发现和文件访问。

Swift 6 可在模块搜索路径加入 `crates/mobile/include`，通过 `import OnAgentsMobile` 调用同一接口。在 Linux 或 macOS 上运行 `./tool/check_mobile_swift.sh` 可复验 Swift 调用、凭据交接与 SQLite 恢复。

缺少平台 SDK 时，可安装三个 ARM64 Rust 标准库、Clang 和 llvm-nm，通过 `tool/check_mobile_targets.sh` 比对 iOS 设备和模拟器的 Objective-C 模块、鸿蒙 C++ 调用方与 Rust 库导出。该脚本留给最终链接器解析 SQLite 符号，生成的检查归档不能用来发布应用。详见[移动接入方案](https://github.com/looopmax/OnAgents/blob/main/docs/mobile.md)。

## 连接自己的宿主

1. 参照 `tests/embedded/harness.rs`。在应用私有目录中用 `Sqlite::open` 打开工作区，交给 `Harness::new`，未实现文档权限时传入 `NoFiles`。同一系统用户只持有一个活动实例。按工作区串行处理命令，不能把数据库锁当成应用单例。
2. 接收受信任调用方的 `protocols/local.proto` v3 消息正文。由 `Request::decode` 和 `Request::submit` 校验并提交。用 `Environment::embedded` 明确传入模型可用状态。该默认环境关闭安装和发现。
3. 只在获得 `Action::Infer` 时运行一次模型调用。实际后端由宿主提供。用 `Call::fit` 核对输入，限时执行，定期 `checkpoint`，通过 `advance` 原样交回凭据和结果。若收到后续调用，用新凭据驱动下一步。过期的回调不会改变状态。
4. 用 `snapshot` 查询结果，`encode_reply` 编码有界回执。用户停止请求走 v3 的活动校验。挂起或终止前停止原生工作，调用 `shutdown` 并释放实例。遇到终态写入失败时关闭写入器，重新打开仓库恢复中断记录。
5. 参照 `tests/embedded/grants.rs` 注入 `FileAccess`。检查元数据和读取正文分开执行，授权必须绑定用户看到的资源和不可变版本。用 `Repository` 和 `Journal` 可替换 SQLite 并保留事务语义。

`tests/embedded` 为模型提供可重复的测试回复。源码包不包含推理引擎、系统通信或移动平台插件。正式工作区的边界和 Linux 驱动见[工程说明](https://github.com/looopmax/OnAgents/blob/main/docs/engineering.md)。

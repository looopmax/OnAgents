# OnAgents Harness

一套可在原生进程内运行的 Rust 库。独立源码包包含运行时、协议、SQLite 适配器和一组可执行的接入示例。无需安装 Flutter、启动桌面服务、打开网络端口或下载模型。构建需要 Rust 1.85+、Cargo、protoc 和 C 编译器。首次构建可能需要获取 Cargo 的锁定依赖。

## 独立接入多 Host

`onagents-mail` 提供桌面与移动端共用的账号目录、签名和加密信封。这个模块不持有登录会话，也不监听网络端口。设备用不同的密钥签名和接收邮件。调用者需要从已验证的同账号设备目录获取发送方证书指纹、收件方公钥及实际设备 ID。`Route` 将收发设备、账号、用途、消息 ID、失效时间和正文一起签名。只有验签通过的消息才能交给会话存储，收件游标在存储提交后推进。

普通源码包包含 `onagents-cluster` 的空间成员规则和 `onagents-storage::HostStore`。`python3 tool/build_harness.py --with-hosts` 在完整仓库中生成带 `onagents-network` 的源码包。它额外需要 CMake 和可编译 AWS-LC 的工具链。在解压后的工作区执行以下命令，可在回环网络验证配对、重启恢复、同名设备、并发投递、撤销与持久化失败。测试不会向局域网投放邀请。

```sh
cargo test --locked -p onagents-cluster -p onagents-network -p onagents-storage
```

1. 只在拥有本机实例的受信宿主中装配 `Links`。用私有目录的 `HostStore::open` 提供独立信任库，或实现 `onagents_cluster::Repository`。向 `Links::open` 传入仓库和本机 `DeviceProfile`。不持有网络资源的嵌入端可以省去整层。
2. 在启用 I/O 和计时的 Tokio 运行时中串行操作。同一份本机 v3 正文只路由一次。先由 `Request::decode` 校验，再用 `Request::host_control` 区分管理请求。将有效的管理操作交给 `Links::manage`（会返回目录或单条详情），普通工作区命令交回 `Request::submit`。两条路径都需要经过宿主对本机调用者的认证。
3. 宿主定期调用 `Links::tick().await`，Linux 实现每 120 毫秒一次。用 `update_device` 和 `set_model_ready` 更新可见资料，用 `view` 生成 `Snapshot.hosts`。保存的目录仅供离线展示，重新握手后才有在线状态。停止时释放 `Links`，持久暂停使用 `PAUSE_LINKS`。
4. `protocols/hosts.proto` 定义对等链路的邀请、身份声明、在线报告、目录和点对点投递。远程请求不进入 `Request::decode`，访问设备目录不具备读取资料、发起推理或批准任务的权限。

## 可选的智能体协作

1. 只使用设备目录的宿主无需注册智能体。需要协作时，由本机宿主在启动和每次配置变更后调用 `Links::update_agents`。可传一组 `onagents_core::agents::LocalAgent`，也可用 `workspace_agents(primary.as_ref(), &teams)` 从当前工作区生成。用稳定的本机槽位标记同一份配置。槽位、小组和提示词留在本机。注册不会自动开放智能体。
2. 使用 `HostStore` 或提供 `Repository::read_mailbox` 和 `save_mailbox` 的实现。后者必须保证提交成功后才返回，连带成员变更时需要同一事务。默认实现不接受投递写入。先完成可信本机的开放操作，才能得到直连目录。每台最多开放 4 位。
3. 宿主空闲且模型就绪时，在一次 `tick` 后调用 `Links::reserve`。调度器从可达、已获批且身份和发布仍有效的请求中按本机批准顺序领取。用 `Harness::begin_text(&job.id, &job.member, &job.text, env)` 取得一次模型调用。它与本机任务共用一个执行位置，不能触发工作区工具或带入聊天历史。
4. 每次 `tick` 和本机控制后检查 `Links::is_running`。若任务失效，停止推理并用 `Harness::end_text` 释放凭据。已核验的撤销导致运行中任务失效时，即使事务失败也要停止推理，继续驱动 `tick` 以便补写。正常完成时也用 `end_text` 归还结果，再对仍在执行的记录调用 `Links::finish(&job.id, result.as_deref())`，其中 `result` 为 `Option<String>`。启动失败或没有结果时传 `None`。`reserve` 或 `finish` 返回持久化错误应停止该驱动并重新打开仓库，不能重放已开始的推理。
5. 结果先留在接收端，用户单独确认后才可回传。断线不影响本机任务。关闭前终止工作并释放凭据和 `Links`。移动 C 接口目前没有装配此网络驱动。

随包的 `HostStore` 在同一笔事务中分别保存旧版可读的收件箱和本机批准顺序。旧程序写入收件箱时，数据库清除过时的排序索引。自定义仓库若需要兼容旧程序，可用 `Mailbox::split_approval_order` 拆分保存，用 `with_approval_order` 恢复后再调用 `validate`。索引只能排序，不能赋予执行权。远端撤回、已核验的撤权和任务到期都可能使运行失效，宿主应在每次轮询后检查执行凭据。

独立示例见 `crates/network/src/links/tests.rs`、`crates/network/src/links/tests/delivery.rs` 和 `tests/embedded/harness.rs`。带网络的源码包还可以直接复验两台设备同时请求第三台执行、第一项在运行中被撤销、第二项接续且旧回调失效。下面的测试在进程内装配 Harness、三个独立的 SQLite 信任库与真实 QUIC，推理使用固定回复。入口为 `crates/network/src/links/tests/delivery/embedded.rs`。

```sh
cargo test --locked -p onagents-network revoking_one_sender
```

完整流程见[空间协议](https://github.com/looopmax/OnAgents/blob/main/docs/hosts.md)和[投递说明](https://github.com/looopmax/OnAgents/blob/main/docs/delivery.md)。

## 从源码包运行

解压后在包含 `Cargo.toml` 的目录执行。完整仓库中也可在仓库根目录执行相同命令。

```sh
cargo build --locked -p onagents-runtime -p onagents-bridge -p onagents-cluster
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

`tests/embedded` 为模型提供可重复的测试回复。两个源码包均不包含推理引擎、Linux 应用入口或移动平台插件。正式工作区的边界和 Linux 驱动见[工程说明](https://github.com/looopmax/OnAgents/blob/main/docs/engineering.md)。

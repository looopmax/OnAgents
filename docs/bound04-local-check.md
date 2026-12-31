# BOUND-04 本机离线部分复测

本检查只覆盖单台 macOS 上两份相互隔离的 Host。它们分别使用独立临时 HOME、独立设备身份，并通过 test-only ephemeral loopback QUIC 监听器配对。**同机环回验证不等于两台实体 Mac 的局域网验收，也不证明真实外网已断开。**

## 显式运行

先将已存在的锁定权重放在仓库相对路径：

`dist/models/Qwen3-1.7B-Q4_K_M.gguf`

检查器会验证固定大小和 SHA-256，使用 APFS `cp -c` 在系统临时目录建立私有写时复制副本，不会改动权重原件。也可以用 `--model /path/to/Qwen3-1.7B-Q4_K_M.gguf` 指定现有权重。依赖从本机缓存离线构建，确保 `cmake`、`cargo`、`dart` 和 `sandbox-exec` 都能从 `PATH` 找到；Cargo 与 CMake 并行度均限制为 2。

从仓库根目录运行：

```sh
python3 tool/check_macos_bound04.py --run
```

若模型不在默认仓库相对路径，运行时添加 `--model /path/to/Qwen3-1.7B-Q4_K_M.gguf`。测试日志默认写到 `dist/evidence/bound04-local.log`，也可用 `--log` 指定位置。

没有 `--run` 时检查器会拒绝启动。每个 Host 测试进程由独立的 `sandbox-exec` profile 限制，只允许对 `localhost` 发起网络连接。检查器先确认 loopback 可连接，再确认连接 `1.1.1.1:443` 被操作系统沙盒以 `EPERM` 拒绝。进程退出后删除临时 HOME、身份、模型副本和测试状态。

## 通过条件

测试驱动两份实际 Host 测试进程依次完成：loopback Manager/Participant 配对、双方显式发布成员、QUIC 直连、接收端看到待批准请求、接收端批准执行、本机 Qwen3 GGUF 生成私有草稿、请求方读取时结果仍为空、接收端明确分享后请求方收到同一结果。隔离 Host 使用 test-only `open_loopback_for_test`；它的 libtest 进程仅为 loopback 服务。`cfg(test)` 下由 fixture 指向单独构建的 `--features inference` Host binary 处理 `--inference-worker`，正式构建仍按 `current_exe()` 启动同一 Host binary，不读取该测试变量。

本轮同机实测通过。日志记录了 sandbox 权限探针、Host 配对、直接任务待批准、批准后进入 `PRIVATE_DRAFT`，以及明确分享后收件端取得相同结果。任务返回内容仅在测试进程内核验，不写入日志；运行日志不包含设备指纹、配对票据或对话正文。

该测试无需外网或真实账号。GitHub 登录和同账号设备目录需要相应在线服务；从未安装的设备获取模型需要下载或离线导入；跨 NAT/公网配对需要打洞信令或其他可达路径。以上场景不在本机环回测试中。

# 断开外网时的本机协作验证

BOUND-04 的这项检查在一台 Mac 上启动两个独立 Host，各有自己的临时目录和设备身份。它们只通过回环 QUIC 通信。两台实体 Mac 连接同一个局域网、切断外网后的验收仍需另外完成。

## 运行检查

在 Apple 芯片 Mac 上安装 Flutter、Rust、CMake 和本机推理所需的构建工具。先缓存 Cargo 与 Flutter 依赖，并确认系统可用 `sandbox-exec`。将项目指定的 Qwen3 权重放在 `dist/models/Qwen3-1.7B-Q4_K_M.gguf`，或者用 `--model` 指定已有文件。模型与系统临时目录需支持 APFS 写时复制。

从仓库根目录执行以下命令。

```sh
(cd tests/integration && flutter pub get --offline --enforce-lockfile)
python3 tool/check_macos_bound04.py --run
```

检查器核对模型大小和 SHA-256，用 `cp -c` 创建私有副本。Cargo 离线构建，CMake 和 Cargo 各用两个并发任务。两份 Host 及其推理进程继承网络沙箱。程序先确认可以连接回环地址，再确认沙箱拒绝对外连接。测试结束后清理临时目录，原模型和系统网络设置保持不变。

日志默认保存到 `dist/evidence/bound04-local.log`，可用 `--log` 另选位置。运行时只记录阶段和检查结果，模型输出在测试进程内比对。

## 验收路径

```text
两端配对 → 发布智能体 → QUIC 直连 → 收到请求
                                     ↓
请求方收到结果 ← 明确分享 ← 私有草稿 ← 批准本地推理
```

测试用 Host 在临时回环端口监听。通过审批后，由启用推理的原生 Host 二进制运行 Qwen。接收端生成私有草稿，分享前请求方无法读取内容。分享后，双方看到的结果必须一致。

这条路径需要已就绪的本地模型。GitHub 首次授权、在线账号目录更新和从网络下载模型分别依赖外部服务。跨公网连接还需另外验证信令和网络可达性。

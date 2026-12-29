# 鸿蒙前台控制端

[原生入口](../apps/client/ohos/entry/src/main/ets/entryability/EntryAbility.ets)和 Flutter 工作台使用同一个应用窗口。已在 Linux 构建 OpenHarmony ARM64 Release HAP，包内有 Flutter 引擎、Dart AOT、ArkTS 和链接了 Rust、SQLite 的 `libonagents_harness.so`。此包未签名。商业版 HarmonyOS SDK、安装和真机验收尚未完成。

## 窗口、写入权和登录

- 只有一个对外的 `EntryAbility`，启动模式为 `singleton`。固定 Dart 入口，忽略外部传入的路由、参数和引擎选项。只声明联网权限。重复激活不会创建第二个写入者。
- `onForeground` 通过 [HarnessQueue](../apps/client/ohos/entry/src/main/ets/entryability/HarnessQueue.ets) 取得前台凭据。退到后台、引擎分离或窗口销毁时使凭据失效。旧回调不能归还新窗口的凭据。用户停止后需要显式重启。
- [N-API 适配器](../apps/client/ohos/entry/src/main/cpp/harness_napi.cpp) 复制输入后在工作线程调用移动 C ABI。最多排队 16 个请求。单条命令不超过 64 KiB，回执不超过 1 MiB。Flutter 和本机 Harness 仍在同一进程。进程被杀时已交给其他设备的步骤可以继续，手机负责的下一步派发需要恢复前台连接。
- 与 Android、iOS 共用账号目录、加密私聊、群聊和目标协议。未接入手机本机推理或文件授权。系统浏览器入口只接收 GitHub、S256 PKCE 和固定回环地址。浏览器回调由 Dart 监听 `127.0.0.1:53682`。退出时删除会话。应用被系统终止后重新登录。
- [会话适配器](../apps/client/ohos/entry/src/main/ets/entryability/GitHubChannel.ets)使用 Asset Store，要求设备已解锁，禁用跨设备同步和卸载保留。会话分块写入另一组记录，完成后切换索引。中断时不混读两组数据。账号消息密钥仍位于应用私有目录，系统备份策略和硬件保护仍需实测。

## 构建 OpenHarmony HAP

以下是 2026-12-29 在 Linux x86_64 验证的版本。OpenHarmony SDK 自报 Beta，不用于证明生产兼容性。

| 组件 | 版本 |
| --- | --- |
| [Flutter OH](https://gitcode.com/openharmony-sig/flutter_flutter.git) | `oh-3.41.9-release`，提交 `d03b3f393d7f58c3c251934854d1ce8229dec95f`，Flutter 3.41.9+ohos-1.0.5，Dart 3.11.5 |
| [OpenHarmony 公共 SDK](https://repo.huaweicloud.com/openharmony/os/7.0-Release/) | 26.0.0.38，目标 API 26，最低声明 API 17 |
| [Command Line Tools](https://repo.huaweicloud.com/openharmony/compiler/hvigor/6.26.1/) | 26.0.0.461，Hvigor 6.26.1，OHPM 26.0.0.410，工程 modelVersion 6.0.0 |
| 系统依赖 | Rust 1.85.1，`aarch64-unknown-linux-ohos`，protoc，Python 3.11+，JDK 21，Node.js 24 |

将 SDK 的 `ets`、`js`、`native`、`previewer`、`toolchains` 放在工具目录的 `sdk/26.0.0` 内。Hvigor 按完整版本查找。该版 Flutter OH 按整数枚举目录，在同一位置为 `26.0.0` 建立名为 `26` 的目录链接。在独立的终端会话中，令 `OH_CLI` 和 `FLUTTER_OH` 分别指向这两套工具。确保 `node`、`java`、`cargo` 和 `protoc` 已在路径中。

```sh
export PATH="$FLUTTER_OH/bin:$OH_CLI/bin:$OH_CLI/sdk/26/toolchains:$PATH"
export OHOS_HOME="$OH_CLI/sdk" OHOS_BASE_SDK_HOME="$OH_CLI/sdk"
export OHOS_SDK_HOME="$OH_CLI/sdk" DEVECO_SDK_HOME="$OH_CLI/sdk"
export DEVECO_NODE_HOME="$(dirname "$(dirname "$(command -v node)")")"
rustup target add aarch64-unknown-linux-ohos
flutter precache --ohos
flutter doctor -v
python3 tool/build_ohos.py --auth-config ~/.config/onagents/supabase.json
python3 tool/build_ohos.py --check dist/OnAgents-0.6.0-openharmony-arm64-unsigned.hap
```

[构建脚本](../tool/build_ohos.py)在 `dist` 下建立临时工程。只允许项目根地址与公开发布密钥。Flutter OH 固定的两个测试包在副本中按校验和替换，其他依赖继续使用原锁文件。`--offline` 仅表示 Pub 使用缓存。CMake 交叉编译并链接移动 Harness。导出前解包检查应用标识、版本、系统、权限、单例入口、三份 ARM64 动态库、ArkTS 与 Flutter 资源。

商业版 DevEco 工具链准备好后，可在其终端给同一脚本添加 `--harmonyos`。此选项切换到手机和平板 SDK 配置，只生成未签名包。配置转换经过单元测试，尚未用商业版 SDK 编译。签名证书、私钥、描述文件和密码均由发布环境保管。

## 分层验收

```sh
python3 tool/test_ohos_build.py
OHOS_NATIVE_HOME="$OH_CLI/sdk/26/native" NODE_INCLUDE="$DEVECO_NODE_HOME/include/node" \
  ./tool/check_ohos_bridge.sh
```

- Flutter OH 下通过 104 项客户端、47 项平台测试。标准 Flutter 不含 `TargetPlatform.ohos`，同一份平台代码按枚举名适配。
- [桥接回归](../tool/check_ohos_bridge.sh)需要匹配的 Node.js 24 头文件。在 SDK 下编译真实 ARM64 共享库并检查四个 C ABI 符号、SQLite 与 N-API。Linux 上用 Node-API 驱动相同的 C++ 入口，测试输入复制、失效回调、拥塞、停止、恢复、会话中断和退出。控制端与两个独立的 Linux Host 联测目录、私聊、重连、群聊、三步协作和账号切换。身份、模型和中继使用本地测试服务。
- 真机还需执行签名安装、重复启动、浏览器切换与回环回调、锁屏和卸载清理、文件锁、系统回收、中文输入、无障碍、断网补收、升级和回滚。记录设备型号与实际系统版本后再更新[六端清单](m0-platforms.md)。

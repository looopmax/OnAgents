# 发布验收

当前是内测版本，尚未正式发布。账号服务、安装包和升级各自验收。任何本地测试证书都不能用于正式分发。

## 账号与服务

1. 按[服务端验证](../apps/coordinator/README.md#github-会话验证)在测试项目验收迁移和协调服务，再部署经审核的版本。检查数据库策略及函数代码与提交一致。
2. 运行 `python3 tool/supabase_login.py --check` 和 `python3 tool/configure_github_auth.py --verify-returns`。第一个命令要求登录提供方只有 GitHub，第二个命令用拒绝授权响应验证返回地址。二者都不创建真实用户会话。
3. 用两台设备分别完成同一 GitHub 身份登录。观察在线状态、智能体目录、私聊、群消息和一轮目标分工。重启客户端后复查身份和消息顺序。退出其中一台，确认另一台还可以工作。使用另一个账号时原账号的私聊和群不能出现。
4. 检查设备撤销和旧令牌失效，核对系统日志、崩溃信息和安装目录不含回调、口令或会话。检查工作区升级备份和断电恢复。

本地 PostgreSQL 17 已从空库应用 `0001` 至 `0008`，再用部署脚本重跑 `0003` 至 `0008`，共通过 121 项检查。Node.js 24 下 31 项服务测试通过。上一次线上只读检查显示 GitHub 和回环地址可用，邮箱仍开启，Android 自定义回调地址当时未通过检查。此后用户已在模拟器完成 GitHub 登录。本轮没有重新检查线上配置。正式项目尚未验证新数据库策略、函数部署和真实双设备登录。

## Android 签名和升级

Gradle 只接受 `preview` 和 `unsigned` 两种构建模式。默认使用调试密钥，便于现有开发流程。分发包必须使用未签名模式，另在签名机执行签名。签名机从独立可信渠道取得预期证书 SHA-256 指纹。不要从待验证的 APK 反推受信任指纹。

```sh
config=$(python3 tool/client_config.py ~/.config/onagents/supabase.json)
(
  cd apps/client
  flutter pub get --enforce-lockfile
  ONAGENTS_ANDROID_PACKAGE=unsigned flutter build apk --release --no-pub \
    --target-platform=android-arm,android-arm64,android-x64 --split-per-abi \
    --dart-define-from-file="$config"
)
./tool/check_android_apks.sh --unsigned
```

将三份未签名 APK 放在受控目录 `$INPUT`。签名机安装 JDK、Android SDK Build Tools 36.0.0、NDK 28.2 和 Python 3.11。密钥库置于仓库外，文件权限仅限属主。签名阶段单独注入 `ONAGENTS_ANDROID_STORE_PASSWORD`。如果密钥和库密码不同，另设 `ONAGENTS_ANDROID_KEY_PASSWORD`。不要在构建期间向 Flutter、Gradle 或 Cargo 提供这些值。

```sh
python3 tool/sign_android.py --certificate-sha256 "$CERT_SHA256" sign \
  --keystore "$KEYSTORE" --alias "$KEY_ALIAS" --source "$INPUT" --out "$NEW_DISTRIBUTION"
python3 tool/sign_android.py --certificate-sha256 "$CERT_SHA256" check "$NEW_DISTRIBUTION"
```

[签名工具](../tool/sign_android.py)核对证书、包名、ABI 对应的版本代码、权限和完整性，拒绝已签名的输入、调试证书及已有输出目录。APK 使用 v2 和 v3 签名。签名前后都运行[清单、回调、独立服务、JNI 和 16 KiB 对齐检查](../tool/check_android_apks.sh)。三份成品都复验通过后才导出。

### 已复核的结果

- `0.6.0+14` 使用独立临时测试证书。ARMv7、ARM64、x86_64 的版本代码分别为 `1014`、`2014`、`4014`。三个包均通过签名前后检查和证书指纹复验。与 `+13` 及更早内测包的签名不同，请在空白模拟器上体验，保留已登录的环境。
- 此前的 Android 7.1 x86_64 模拟器在临时磁盘中拒绝了不同证书的覆盖安装。使用当时的源码和同一把测试密钥生成 `4008`、`4009`，依序安装。升级前后应用 UID、首次安装时间不变。GitHub 登录页和独立 Harness 均可用，拒绝回调、重新激活和退后台恢复通过。尝试安装 `4008` 返回 `INSTALL_FAILED_VERSION_DOWNGRADE`，当前版本保持 `4009`。
- 这些模拟器结果限于旧版的系统安装策略。`+14` 仅核验构建和签名。未验证历史数据迁移、生产证书、应用商店签名、真实 GitHub 授权或所有 Android 设备。真实回退应使用原签名和更高版本代码发布兼容的修复包，保留现有数据。不要靠卸载或强制降级处理。

## Linux 离线签名与升级

适用于 Linux x86-64 上的完整桌面包。客户端和独立 Harness 一起切换。检查与安装需要 Python 3.11 以上版本及 `cryptography`（本轮使用 50.0.0）。更新工具不联网下载。发布方通过可信渠道预置更新工具和 Ed25519 公钥。接收方不应把随待测下载一起收到的公钥视为独立的信任依据。

### 构建和签名

在构建机使用只含项目地址与可发布密钥的[登录配置](supabase-account.md)。每次发布都增加 `apps/client/pubspec.yaml` 的构建号。将完整归档交给签名机，归档内的 `data/release.json` 记录应用、平台、版本、构建号、工作区版本和登录配置状态。未配置 GitHub 的开发包无法发布。

```sh
python3 tool/build_linux.py --auth-config ~/.config/onagents/supabase.json
python3 tool/test_linux_release.py
```

签名机核对来源、版本和测试记录。以下示例的 `$PACKAGE` 是传入的完整归档，`$MANIFEST` 是新文件。预览版和正式版使用不同的密钥与安装目录。私钥为仓库外仅属主可读的 PEM 文件。正式通道必须使用加密密钥，只在签名进程中注入 `ONAGENTS_RELEASE_PASSPHRASE`。清单最长有效 90 天。

```sh
python3 tool/release_linux.py sign --channel preview --days 30 \
  --private-key "$PRIVATE_KEY" --package "$PACKAGE" --manifest "$MANIFEST"
```

### 核验、安装与恢复

将 `$PUBLIC_KEY` 指向独立取得的受信公钥。先验签。等待任务完成，在「设置 → 设备与 Harness」停止本机服务，关闭应用后再安装。已运行的服务和客户端都会阻止版本切换。

```sh
python3 tool/release_linux.py verify --channel preview --public-key "$PUBLIC_KEY" \
  --package "$PACKAGE" --manifest "$MANIFEST"
python3 tool/release_linux.py install --channel preview --public-key "$PUBLIC_KEY" \
  --package "$PACKAGE" --manifest "$MANIFEST"
"$HOME/.local/opt/onagents/current/onagents"
```

安装包大小限制为 256 MiB，解压后最多 512 MiB。安装器核验签名、通道、时间、包哈希和应用标识，将新版本放入独立私有目录。它用临时 HOME 启动候选 Harness 并检查进程身份与 v3 快照，成功后原子切换 `current`。运行数据不经过更新目录。自定义安装位置时，为安装与回滚指定同一个 `--root`。

如果新版本有问题，等任务结束后再次停服务并关窗口。下面的命令只允许回到上一次成功安装且签名仍有效的包。它从已验签的归档重新解压和试启动，保留历史最高构建号。回滚后修复版必须比历史最高构建号更高。工具保留旧版本目录，不自动清理。丢失 `current` 或历史损坏时停止更新，应核对备份后恢复完整安装目录。

```sh
python3 tool/release_linux.py rollback --channel preview --public-key "$PUBLIC_KEY"
```

目前只接受工作区 v5，回滚仅切换程序文件。数据库迁移和备份见[工作区升级](harness.md#工作区升级到-v5)。本轮未验证生产密钥、签名轮换、跨数据库版本回退、后台分发或同一系统用户篡改本机状态后的恢复。

### 已复核的结果

- 使用临时预览密钥、独立 HOME 和网络命名空间，从 `0.6.0+13` 升级到实际交付的 `0.6.0+14`。两版通过 Host 健康检查，核对客户端、Flutter 运行文件和 Host 内容后回滚到 `+13`。重复安装 `+14` 被拒绝，未打开用户工作区。
- 另从 `+14` 解压目录实际启动新版桌面客户端，有无 D-Bus 两种情况下均通过启动竞争、最小化、唤回、冻结及终止客户端、重连和服务恢复测试。
- [异常测试](../tool/test_linux_release.py)覆盖篡改、过期、错误公钥和通道、危险归档、缺失入口、运行锁冲突、启动失败和原子切换前后中断。

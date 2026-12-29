# 发布验收

当前是内测版本，尚未正式发布。账号服务、安装包和升级各自验收。任何本地测试证书都不能用于正式分发。

## 账号与服务

1. 按[服务端验证](../apps/coordinator/README.md#github-会话验证)在测试项目验收迁移和协调服务，再部署经审核的版本。检查数据库策略及函数代码与提交一致。
2. 运行 `python3 tool/supabase_login.py --check` 和 `python3 tool/configure_github_auth.py --verify-returns`。第一个命令要求登录提供方只有 GitHub，第二个命令用拒绝授权响应验证返回地址。二者都不创建真实用户会话。
3. 用两台设备分别完成同一 GitHub 身份登录。观察在线状态、智能体目录、私聊、群消息和一轮目标分工。重启客户端后复查身份和消息顺序。退出其中一台，确认另一台还可以工作。使用另一个账号时原账号的私聊和群不能出现。
4. 检查设备撤销和旧令牌失效，核对系统日志、崩溃信息和安装目录不含回调、口令或会话。检查工作区升级备份和断电恢复。

本地 PostgreSQL 17 已从空库应用 `0001` 至 `0007`，再用部署脚本重跑 `0003` 至 `0007`。Node.js 24 下 31 项服务测试通过。线上只读检查显示 GitHub 和回环地址可用，邮箱仍开启，Android 自定义回调地址未通过。正式项目尚未验证新数据库策略、函数部署和真实双设备登录。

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

- 本次运行使用独立临时测试证书。ARMv7、ARM64、x86_64 分别生成 `1009`、`2009`、`4009`。错误指纹会在写出安装包前失败。日常调试签名不能通过分发检查。
- Android 7.1 x86_64 模拟器在临时磁盘中拒绝了不同证书的覆盖安装。用本次源码和同一把测试密钥生成 `4008`、`4009`，依序安装。升级前后应用 UID、首次安装时间不变。GitHub 登录页和独立 Harness 均可用，拒绝回调、重新激活和退后台恢复通过。尝试安装 `4008` 返回 `INSTALL_FAILED_VERSION_DOWNGRADE`，当前版本保持 `4009`。
- 这次测试验证系统安装策略。未验证历史数据迁移、生产证书、应用商店签名、真实 GitHub 授权或所有 Android 设备。真实回退应使用原签名和更高版本代码发布兼容的修复包，保留现有数据。不要靠卸载或强制降级处理。

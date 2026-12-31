# 发布验收

当前是内测版本，尚未正式发布。账号服务、安装包和升级各自验收。任何本地测试证书都不能用于正式分发。

## 账号与服务

1. 按[服务端验证](../apps/coordinator/README.md#github-会话验证)在测试项目验收迁移和协调服务，再部署经审核的版本。检查数据库策略及函数代码与提交一致。
2. 运行 `python3 tool/supabase_login.py --check` 和 `python3 tool/configure_github_auth.py --verify-returns`。第一个命令要求登录提供方只有 GitHub，第二个命令用拒绝授权响应验证返回地址。二者都不创建真实用户会话。
3. 用两台设备分别完成同一 GitHub 身份登录。观察在线状态、智能体目录、私聊、群消息和一轮目标分工。重启客户端后复查身份和消息顺序。退出其中一台，确认另一台还可以工作。使用另一个账号时原账号的私聊和群不能出现。
4. 检查设备撤销和旧令牌失效，核对系统日志、崩溃信息和安装目录不含回调、口令或会话。检查工作区升级备份和断电恢复。

### 2026-12-30 线上复核

项目 `ayfuibribjgawvkhyxpj` 正常运行，数据库为 PostgreSQL 17.12。早期四次迁移分步执行，另含群事件修正。上线前 8 条记录对应仓库 `0001` 至 `0005`，本次保留了原有历史。已核对新增迁移的实际结构和函数内容。

| 仓库迁移 | Supabase 版本 | 核对结果 |
| --- | --- | --- |
| `0006` | `20261230054054` | 设备更新策略阻止撤销后复活，步骤租约回收函数和 RPC 权限符合预期 |
| `0007` | `20261230054100` | 14 张表启用限制性 GitHub 会话策略，身份函数及执行权限符合预期 |
| `0008` | `20261230054106` | 设备活动及时间列的类型、默认值、非空和检查约束均符合预期 |
| `0009` | `20261230100919` | 设备旧任务副本检查与清除接口、私有表限制、两张表上的写入保护触发器、函数内容及授权均已复核 |

协调器从 v3 更新到 v4，部署后 `/health` 的源码 SHA-256 为 `fa28af94df061aa55759f015c8cb34772f4d0d5d9cf64315ec6060e756ce5463`。未登录访问设备、群组、信封、会话和租约回收均返回 HTTP 401。管理配置和公开配置均确认只启用 GitHub，两条精确回调地址均通过拒绝授权测试。

备份接口没有列出可恢复的托管备份，连续恢复未开启。变更前在仓库外的私有目录中保存受影响的数据库定义、权限、版本记录、原有登录开关、回调名单及 v3 函数包。在隔离库以原云端函数完成升级、恢复和再次升级。本次没有导出用户数据。仍需单独验证全量数据恢复能力。

### 0009 生产部署与隔离验收

2026-12-30 10:09 UTC 仅提交 `0009`。部署前在仓库外保存结构快照。部署后只读复核，生产共 12 条迁移记录，无待执行项，协调器和登录配置未变。复核没有读取、删除用户任务，未在生产环境调用清除接口。此前产生的副本仍可能留存。`0009` 提供按设备清理旧副本与防止旧请求回填的能力，仍允许旧客户端在未清除时上传任务。

隔离 PostgreSQL 17 从空库应用 `0001` 至 `0009`，重复执行 `0003` 至 `0009`，通过 138 项检查。另有 14 项发布演练。两个数据库连接同时清理与上传时，上传先等待设备锁，在删除提交后被拒绝。Node.js 24 协调器通过 31 项测试。实际设备的同账号授权、会话退出隔离和跨网交互另行记录。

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

- `0.6.0+17` 使用独立临时测试证书。ARMv7、ARM64、x86_64 的版本代码分别为 `1017`、`2017`、`4017`。三个包均通过签名前后检查和证书指纹复验。测试证书与早期评估包不同。请保留原有安装和数据，使用干净的测试设备。
- 此前的 Android 7.1 x86_64 模拟器在临时磁盘中拒绝了不同证书的覆盖安装。使用当时的源码和同一把测试密钥生成 `4008`、`4009`，依序安装。升级前后应用 UID、首次安装时间不变。GitHub 登录页和独立 Harness 均可用，拒绝回调、重新激活和退后台恢复通过。尝试安装 `4008` 返回 `INSTALL_FAILED_VERSION_DOWNGRADE`，当前版本保持 `4009`。
- 在全新的 Android 7.1 x86_64 模拟器安装 `+17` 签名交付包，核对登录页、独立 Harness、后台恢复和原生回调路由。模拟用户拒绝授权，应用在进程存活和被回收两种情况下均能接回结果。完整的授权成功和聊天路径另用[隔离测试包与本地身份服务](roadmap.md#android-控制端与一台-linux-电脑)联测。
- 升级与降级结果限于前述旧版。未验证历史数据迁移、生产证书、应用商店签名、真实 GitHub 授权或所有 Android 设备。真实回退应使用原签名和更高版本代码发布兼容的修复包，保留现有数据。不要靠卸载或强制降级处理。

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

从 `+22` 起只允许安装支持工作区 v7 的程序。更新器可以验证 v5 和 v6 的已安装签名清单以保留升级序号，但不会将程序回滚到无法读取 v7 数据的版本。数据库迁移和备份见[工作区升级](harness.md#工作区升级到-v7)。本轮未验证生产密钥、签名轮换、跨数据库版本回退、后台分发或同一系统用户篡改本机状态后的恢复。

### 已复核的结果

- 使用临时预览密钥、独立 HOME 和网络命名空间，从 `0.6.0+16` 升级到 `0.6.0+17`。两版通过 Host 健康检查，核对客户端、Flutter 运行文件和 Host 内容后回滚到 `+16`。重复安装 `+17` 被拒绝，未打开用户工作区。
- 另从 `+17` 解压目录实际启动新版桌面客户端，有无 D-Bus 两种情况下均通过启动竞争、最小化、唤回、冻结及终止客户端、重连和服务恢复测试。
- [异常测试](../tool/test_linux_release.py)覆盖篡改、过期、错误公钥和通道、危险归档、缺失入口、运行锁冲突、启动失败和原子切换前后中断。

### Linux 工作区升级演练

在仓库根目录准备旧版 `+20`（v5）或 `+21`（v6）与 `+22`（v7）的 Linux 发行包。分别解压到不同目录，使用包内的 `onagents-host`。以下命令只在临时目录中启动程序。账号与模型均由本机测试服务提供。不要使用私人工作区作为试验数据。

```sh
cd tests/integration
flutter pub get --enforce-lockfile
python3 -B check_workspace_upgrade.py /path/to/previous/OnAgents/onagents-host /path/to/current/OnAgents/onagents-host
```

演练创建两个未向账号公开的智能体、一条未发送草稿、一项验收任务和同一群成果的两个版本。只有第 2 版已验收。准备好数据后直接终止旧进程，保留 WAL。测试在新进程完成备份但尚未提交迁移时强制终止，再启动完成升级。核对旧版拒绝读取新库、新版可在第二次强制退出后重启。恢复阶段另用同一时刻的完整停机快照，将其中的工作区文件替换为独立备份，先在旧版读取再执行升级。检查设备标识、成员资料、授权、草稿、会话、群消息、成果版本和模型调用计数。

这项演练覆盖进程异常退出。断电导致存储介质损坏、线上数据库恢复与密钥轮换需另外验证。自动生成的 `workspace.vN-*.sqlite3` 只含任务库，无法单独恢复整台设备。恢复时先停止所有客户端与 Harness，保留当前目录的完整副本，按同一快照恢复会话库、设备身份和工作区。不要将来自其他时间点的 WAL、共享内存文件或回滚日志与独立备份混用。恢复旧备份可能重新带回过往授权，联网前应先核对授权和设备撤销状态。

### 桌面加密备份与设备遗失恢复

在 macOS 或 Linux 桌面端打开「设置 → 同步与隐私 → 备份与恢复」。导出时选择一个新的 `.onabackup` 文件，将界面生成的 64 位恢复码单独保存并确认。每次导出使用独立恢复码。当前单份档案上限为 8 MiB、32,768 条记录、每条 48 KiB，超过任一上限会在写入前提示。

```mermaid
flowchart LR
  A[原桌面的已发布历史] -->|明确导出| B[用户保管的加密文件]
  A -->|封装后的数据密钥| C[账号授权服务]
  B --> D[新桌面]
  C -->|核验当前登录、设备、恢复码| D
  D --> E[查看只读成员、消息与成果版本]
```

新设备使用同一账号登录，等待设备注册完成。选择「从文件恢复」，输入单独保存的恢复码。查看档案可核对会话、成员和已送达的消息。成果行显示原目标 ID 和版本号。再次恢复相同文件会沿用已有档案。恢复后的本机副本仍是密文，重新打开或翻页均需当前账号的在线授权。档案不会恢复成员执行指令、未发送草稿、待执行工作、模型设置、设备身份或配对权限。原设备中的普通可继续编辑会话与这些只读档案分别保存。

设备遗失时，在新桌面先恢复并打开档案，再点「更换恢复码」，单独保存新码。只有服务能核验档案所登记设备最初的登录，且它与正在操作的设备不同，界面才提供撤销选项。核对来源设备标识后勾选撤销。操作会同时轮换此档案的恢复码、撤销原登录的应用数据权限，并禁止原证书再次注册。旧码无法从服务取得当前封装。安装迁移前已经登记的设备若没有原始注册证据，可以轮换恢复码，不能仅凭设备名称撤销登录。

线上授权服务保存加密后的数据密钥、文件摘要和恢复码派生的验证值。本机使用 ring 提供的 AES-256-GCM 和 HKDF-SHA256。完整文件和恢复码分开保管，单独一项不足以打开档案。已留存在原设备的聊天、已复制的明文，以及等价于已解密副本的完整旧密钥材料无法远程擦除。历史文件的使用者需保护自己的操作系统账号。遗失设备若仍控制 GitHub 账号，还应通过账号提供方处置该登录。原有局域网管理证书和配对关系由各设备保管，新桌面需要重新建立受信连接。此路径恢复的是可读历史。

部署时先应用 `supabase/migrations/20261231001100_archive_recovery.sql`，随后发布与仓库一致的 coordinator，再开放桌面备份功能。迁移沿用原有 GitHub 会话谓词。服务对每次数据密钥申请检查当前设备与登录撤销状态；撤销来源设备还会核对该证书首次登记时的登录。JWT 的 `session_id` 跨令牌刷新标识同一次登录。[Supabase 会话说明](https://supabase.com/docs/guides/auth/sessions)

复验使用隔离 HOME。本地 PostgreSQL 命令行工具、PostgREST 和 Node 需在 PATH，Python 环境需安装 PyJWT 2。执行 `python3 tool/test_supabase_rls.py` 验证全套真实迁移、角色、错误恢复码、撤销后的新请求及证书重新登记。构建 `cargo build --locked -p onagents-host` 后，在 `tests/integration` 离线安装 Dart 依赖，运行 `dart --packages=.dart_tool/package_config.json account_smoke.dart --archive-only ../../target/debug/onagents-host`。该测试启动三个真实桌面 Host、独立磁盘目录、PostgREST、coordinator 和 PostgreSQL。登录签发与回环实时通道使用本地模拟服务。原 Host 在恢复前被强制关闭，换码后重新启动并尝试访问；测试同时检查账号请求中是否出现草稿、成果正文或恢复码。

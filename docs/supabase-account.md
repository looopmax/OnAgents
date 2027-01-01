# Supabase 账号、加密实时转发与桌面直连

从 `0.6.0+26` 起，任务、私聊、群协作和接续请求只由用户的设备保管。设备之间同时在线才传递。同账号设备目录和日常会话直接可用；任务数据同步仍由双方单独授权，默认关闭。Supabase 提供登录、设备目录、配对信令和临时转发。新客户端不再读写服务器任务队列或信封表，也不会认领旧版云端任务。

## 1. 角色分工与架构边界

| 通路 | 保存位置 | 离线行为 |
| --- | --- | --- |
| 账号与设备目录 | Auth 保存身份，数据库保存设备、公开成员名、指纹、公钥、状态和配对信令 | 目录过期后保留历史和草稿，停止向未核验的设备派发 |
| 私聊、群目标与接续 | 发送与接收设备各自的 SQLite。群调度设备负责排序、审批和分派 | 点击发送才会排队。未签收的工作在发送端按原标识重试，超时后停止 |
| 桌面任务共享 | 两台设备都开启后，来源设备保管任务，接收设备保管获准的本地镜像 | 新任务的事件进度保存在来源设备，双方重新在线时继续 |

如果执行设备使用外部模型，所选提供方仍会收到推理上下文。需要完全本地推理时选择本地模型。具体内容见[数据边界](data-boundaries.md)。

## 2. 同账号传输要求

新版四端共享 [Rust iroh 端点](../crates/network/src/transport.rs)。先应用[设备公钥迁移](../supabase/migrations/20270101000500_iroh_device_keys.sql)，再更新客户端。设备目录只记录 iroh 公钥、绑定签名和版本。现有业务加密公钥继续使用。私钥保存在本机。无需 Realtime 或 MQTT 订阅。空间成员配对和 RPC 仍保留独立的原有协议。

## 3. 创建项目并应用 SQL

1. 登录 [supabase.com](https://supabase.com) → **New project**，选择 Free 计划，记录 **Project URL**（形如 `https://abcdefgh.supabase.co`）以及 **Publishable key**（形如 `sb_publishable_...`，在 Project Settings → API Keys）。
   - 客户端与 Host 只需要 **publishable key**（通过 `--anon-key` / `SessionFile.anon_key` 传入，代码将其放在 `apikey` 请求头）；**不要把 `service_role` / `sb_secret_...` 放进任何 Host 或客户端**。key 本身可公开，数据隔离完全由 RLS 保证。
   - 注意：新建项目的 GoTrue 认证接口（`/auth/v1/token`）会拒绝旧版 JWT 格式的 legacy `anon` key 并返回 `Invalid API key`，请使用 `sb_publishable_...`。
2. 依次应用迁移文件（幂等，可重复执行）：
   - `supabase/migrations/20261229000100_supabase_account_punch.sql`
   - `supabase/migrations/20261229000200_agent_groups.sql`
   - `supabase/migrations/20261229000300_harden_table_grants.sql`（收紧表级授权：Supabase 默认给 `authenticated` 授予 ALL 表权限，仅靠 RLS 拦截无权限写会返回空结果 204；此迁移显式 REVOKE 后再最小化 GRANT，使越权 UPDATE/DELETE 直接返回 403 `42501 permission denied`，`group_events` 只读+追加，`punch_signals` 不可改）
   - `supabase/migrations/20261229000400_global_coordinator.sql`（全局协调器支持：`coordinator_device_id` 改为可空、`groups.last_seq`、任务/步骤执行租约字段与 `task_steps.result`、仅 `service_role` 可执行的 `coordinator_commit` / `coordinator_sweep_expired` RPC、群相关表加入 Realtime publication，并收回客户端对群表的直接写权限，实行协调器单写入）
   - `supabase/migrations/20261229000500_relay_and_session_sync.sql` 增加中继、会话和事件三张表。
   - `supabase/migrations/20261229000600_step_leases_and_device_revocation.sql` 收紧设备撤销和步骤租约。
   - `supabase/migrations/20261229000700_github_sessions.sql` 给每张用户表增加不可由原有查询策略放宽的 GitHub 会话限制。
   - `supabase/migrations/20261229000800_device_activity.sql` 在设备表增加状态与心跳对应时间。原有身份和撤销策略继续生效。见[设备状态的判断规则](devices.md#如何判断远端状态)。
   - `supabase/migrations/20261229000900_task_copy_control.sql` 增加[任务副本核对与清除](#核对和清除云端任务副本)。安装时不清理数据。
   - `supabase/migrations/20261231001100_archive_recovery.sql` 单独提供[加密档案与设备撤销](release.md#桌面加密备份与设备遗失恢复)。它不依赖候选 `0010`。
   - `supabase/migrations/20261231001200_remove_account_device.sql` 增加删除设备 RPC。
   - `supabase/migrations/20270101000100_email_sessions.sql` 增加已确认的邮箱密码会话校验。
   - `supabase/migrations/20270101000200_apple_sessions.sql` 允许 Apple OAuth 和关联身份。原 RPC 名 `onagents_github_session()` 为兼容既有策略保留。
   - 新建项目按顺序执行迁移。已有 OnAgents 云项目的早期历史包含拆分版本，先对照[结构核对和发布流程](../apps/coordinator/README.md#云端部署)，避免重写迁移记录。
   - 2026-12-30 已部署至 `0009`。生产库共 12 条记录，含早期拆分迁移。协调器 v4 的源码指纹前 12 位为 `fa28af94df06`，详见[服务端验收](release.md#账号与服务)。
3. `0009` 的 14 张业务表开启 RLS。`0011` 另有 3 张独立的私有表，分别记录档案访问、退役身份和注册来源。`anon` 没有表权限。用户需通过 GitHub、Apple 或已确认邮箱登录，且只能访问本人数据。前 11 张表列在下方，另三张为 `relay_envelopes`、`agent_sessions` 和 `agent_session_events`。
   - `profiles`：公开用户资料（`id` 引用 `auth.users` 并级联删除），通过触发器随新用户注册自动建行，解决 `auth.users` 不能通过 PostgREST 查询的问题。
   - `devices`：设备目录（`id` uuid 主键、`cert_sha256`、`endpoints`、`space_id`、`last_seen_at`、`revoked_at`），`unique(user_id, cert_sha256)` 支撑心跳幂等 upsert。
   - `agents`：Agent 归属表，通过 `device_id uuid` 外键直接关联 `public.devices(id)`，`on delete cascade`（删除设备自动清理名下 Agent），`unique(device_id, agent_key)` 支撑 upsert；RLS 同时校验该 `device_id` 属于当前账号。
   - `pairing_invites`：邀请票据，`manager_host_id` 保留线上协议用的证书指纹 hex 并带复合外键（设备删除时级联清理）。
   - `punch_signals`：打洞信令。`from_cert` 与 `to_cert` 使用线上证书指纹（打洞协议需要），必须是本账号已注册设备；`authenticated` 对这张表**没有 UPDATE 权限**，消费即 DELETE。
   - 历史群组、任务、步骤、成果、会话、事件和信封表保留以供旧数据管理。`0009` 不会禁止旧版本继续写入。已在隔离库验证的[候选 0010](../supabase/pending/README.md)放在常规迁移目录之外，没有发布到生产。不要把它加入自动发布流程。

## 4. 配置 GitHub 登录

GitHub OAuth App 的回调填写 `https://<项目编号>.supabase.co/auth/v1/callback`。在 Supabase Auth 的 GitHub 提供商中填写 Client ID 和 Client Secret。应用端不持有 GitHub 密钥。

在 Auth 的 URL Configuration 增加下面两个精确地址，保留原返回地址和 Site URL。

- 桌面端使用 `http://127.0.0.1:53682/auth/callback`，仅在登录期间监听当前设备的 IPv4 回环接口。
- iOS 和 Android 默认使用 `dev.looopmax.onagents://auth/callback`。授权中途应用被回收后，可用设备加密存储中的待处理请求恢复有效回调。独立开发项目没有登记应用地址时，Android 构建可加 `--dart-define=onagents_android_loopback=true`，该模式只在同一进程内有效。

### macOS Apple ID 登录

macOS 登录页使用系统 AuthenticationServices。用户点击「使用 Apple ID 登录」后，主程序先检查签名中的 `com.apple.developer.applesignin`。有权限时，原生端对一次性 nonce 做 SHA-256，授权后将身份令牌交给客户端与 Supabase 交换会话。没有权限的临时签名包显示签名提示，不发起浏览器登录。

发布时将 `ONAGENTS_MACOS_APPLE_PROFILE` 指向 Apple 签发的 macOS 描述文件，需匹配 `dev.looopmax.onagents` 和 Developer ID 签名证书并允许 Sign in with Apple。沿用已有 `ONAGENTS_MACOS_SIGN_IDENTITY`、`ONAGENTS_AUTH_CONFIG` 和 `bash tool/build_macos.sh --release`。仅主应用嵌入描述文件，Host 和 updater 不添加此权限。签名后检查应用权限，并实测取消、重新授权、登录恢复与同邮箱 UID。iOS 描述文件不能用于 macOS。

### Apple、邮箱和身份关联

1. 保留全局注册开关和 Email 提供商。开启邮箱确认并关闭自动确认。按部署环境配置邮件发送服务和有效的 Site URL。
2. 在 [Apple 提供商配置](https://supabase.com/docs/guides/auth/social-sign-in/auth-apple)中启用 Apple，允许 iOS 应用实际签名的 Bundle ID（默认 `dev.looopmax.onagents`），保留 nonce 校验。iOS 使用原生 Apple ID 登录。核对 Apple Developer 中的 Sign in with Apple 能力和发布包权限。
3. [Supabase Auth 自动关联身份](https://supabase.com/docs/guides/auth/auth-identity-linking)。新 OAuth 身份提供与已有账号相同且已验证的邮箱时，Supabase 可将身份关联到已有账号。已有 OAuth 用户需要先为原账号设置密码，才能用邮箱密码登录。重复注册不能代替设置密码。
4. OnAgents 仅以同一项目内 Auth 返回的用户 ID 识别账号。切换登录方式后应核对用户 ID 和设备目录。Apple 隐藏邮箱可能返回不同的转发地址，不能据此推断真实邮箱或合并不同用户 ID。

### 忘记邮箱密码

在「使用邮箱登录或注册 → 忘记密码？」输入邮箱，选择「发送重置邮件」。保持窗口打开，在同一台设备上打开最新邮件中的链接。收到回调后输入并确认新密码，再用新密码登录。停止等待、链接已使用或等待超过 5 分钟时，请重新发送。首次使用 Apple 或 GitHub 且尚未设置密码时，先用原方式登录，再到「设置 → 登录与安全」设置邮箱登录密码。

按 [Supabase 密码恢复流程](https://supabase.com/docs/reference/dart/auth-resetpasswordforemail)，保留恢复邮件模板中的 `{{ .ConfirmationURL }}` 并允许上文的两个回调地址。客户端使用 PKCE S256，验证码只在最初发起请求的设备上兑换。恢复会话仅用于更新密码，不写入登录存储或交给 Host。移动端在受保护的临时存储中保留待处理请求，进程重启后若从邮件唤回，可选择「继续重置邮箱密码」。桌面端需要保持回环监听进程运行。

### 本地与云端开关

本地 `supabase/config.jsonc` 启用三种提供商。需要提供的开发密钥通过环境变量传入，不能写入仓库。云项目的 `tool/configure_github_auth.py` 管理返回地址、邮箱确认和注册开关。它不会自动启用 Apple，也不会部署 SQL 或协调器。通过安全的环境配置提供 `SUPABASE_ACCESS_TOKEN`，仅授权 `api.supabase.com`。先执行只读检查，确认迁移和服务版本后再按需应用。

```bash
python3 tool/configure_github_auth.py
python3 tool/configure_github_auth.py --apply
python3 tool/supabase_login.py --check
```

可另行运行 `python3 tool/configure_github_auth.py --verify-returns` 检查云项目当前实际使用的返回地址。它会通过公开 Auth 接口分别发起两次 PKCE 请求，并模拟拒绝授权，检测服务端是否把未登记的地址替换为站点首页。检查不读取管理凭据，不跟随重定向到 GitHub 或本机，不创建登录会话。通过这项检查仍需用真实账号单独验证同意授权后的登录。

客户端默认使用内置的 OnAgents 项目地址与 Publishable Key。构建参数优先。桌面端可从 `$XDG_CONFIG_HOME/onagents/supabase.json` 或 `~/.config/onagents/supabase.json` 读取以下两个公开字段来覆盖默认值。配置文件缺失时使用内置值，配置无效时停止登录。仅使用 Publishable Key，不要加入后台凭据。

```json
{
  "supabase_url": "https://<项目编号>.supabase.co",
  "anon_key": "sb_publishable_..."
}
```

发行包应内置项目地址和公开密钥。Linux 构建脚本接受 `--auth-config`，macOS 构建脚本读取 `ONAGENTS_AUTH_CONFIG`，两者都用 `tool/client_config.py` 校验文件。Android 先运行同一校验，再将返回的绝对路径传给 Flutter 的 `--dart-define-from-file`。参见[客户端各端构建步骤](../apps/client/README.md)。

GitHub 登录用系统浏览器和 PKCE S256。客户端用一次性授权码换取 Supabase 会话。恢复时校验项目、账号和登录状态。退出只结束当前设备的会话并保留本地工作资料。`supabase_login.py --check` 仅检查只读状态。

在桌面「设置 → 设备存储 → 关于 OnAgents」查看本机数据目录。桌面 Host 使用 `supabase-account.json`，目录权限 0700、文件权限 0600，使用私有临时文件原子替换。macOS 应用通过系统钥匙串保护会话，文件中保存引用。独立 Host 负责轮换令牌，刷新落盘和客户端退出共用文件锁，旧请求不能恢复已退出的账号。iOS 通过系统钥匙串保存会话。Android 以 Keystore 密钥保护会话和自定义地址模式的短时验证信息，轮换由客户端完成。

取消时客户端会关闭浏览器回调监听。若本地写入已经开始，先等待它结束并清除已写入的会话。若服务端在取消后才返回会话，或验证信息清理、首次写入失败，客户端使用原项目和这次签发的访问令牌请求 `logout?scope=local`。重试登录或其他设备的会话不受影响。网络中断时无法保证服务端已撤销。若本地清理也失败，工作台保持锁定，直到用户重试退出成功。

本地 Supabase 用独立开发 OAuth App。将 `SUPABASE_AUTH_EXTERNAL_GITHUB_CLIENT_ID` 和 `SUPABASE_AUTH_EXTERNAL_GITHUB_SECRET` 交给 Supabase CLI 再执行 `supabase start`。开发 OAuth App 的回调指向 `http://127.0.0.1:54321/auth/v1/callback`。移动设备须使用能访问的 HTTPS 开发项目，不能用设备自身回环地址连接电脑。

## 5. 启动与验证

先让旧版任务执行完毕，再在每台设备更新 Client 和 Harness。启动客户端时，桌面会先探测本机服务。旧版缺少设备间传递能力标记时，登录前提示升级。确认后仅停止空闲的旧服务。升级会备份本机工作区并迁移至 v8，旧版不能直接打开新版数据库。

1. 在两台设备上分别登录同一 Supabase 账号。每台设备使用自己的登录会话，禁止复制会话文件。客户端自动刷新令牌。
2. 桌面创建一个允许同账号访问的智能体，选择本地模型或配置接口。在手机侧栏等设备和智能体出现。Android 目前是前台控制端，推理由桌面执行。
3. 先让桌面离线。在目录仍然可核验时，用手机发送一句话。确认只显示本机待发，5 分钟内恢复桌面并保持手机前台，检查仅执行一次。只输入草稿时，重连不应触发投递。
4. 停用旧版全部设备，避免旧协议上传历史。要共享桌面单独创建的新任务，见[设备间任务共享](#设备间任务共享)。私聊和群聊不要求打开此开关。

桌面登录状态、心跳、同账号设备管理和 NAT 信令继续由 `AccountSync` 处理。会话删除或身份变更会关闭旧频道并清空在线证明。设备活动过期时前台保留成员名称，真实派发前仍需验证签名。

## 6. 服务中断与恢复

[数据去向与保留](data-boundaries.md)列出设备目录、模型调用、私聊、群组和桌面会话同步的区别。

| 场景 | 用户可以做什么 | 恢复条件 |
| --- | --- | --- |
| 首次授权时登录服务不可达 | 保持登录页，可重新发起授权。未完成的授权不会创建会话。 | 重新登录并核验账号身份。 |
| 重启应用时无法核验已保存的身份 | 登录页显示网络提示，私有工作区保持关闭。 | 联网后点「重新检查登录状态」。身份不符或令牌被拒时重新登录。 |
| 已登录且会话仍有效，账号目录中断 | 可查看之前的私聊、编辑本机草稿、使用本地模型。不能通过缓存目录发起新私聊、拉入远端成员或在跨设备群组里发言。 | 自动重试。完整目录返回后，重新核对成员身份和心跳，由用户决定是否发送草稿。此前已提交的投递仍按原有效期与去重规则处理。 |
| 核验暂时失败但已登录会话仍有效 | 客户端在有效期内保留当前窗口，最多 30 秒后再次核验。 | 身份被拒或到期后无法续期时，关闭私有界面，回到登录页。 |

[设备与 Harness](devices.md) 依据两项独立信息显示状态。账号目录只有在本机归属有效且设备、成员两次读取都成功后才可信。读取失败时标记为「待同步」。距离上次完整读取满 60 秒时，即使网络请求仍在等待，Harness 也会停止使用缓存目录授权新请求。时间使用进程的单调时钟。设备心跳单独计算，超过 50 秒后显示离线。

### 其他网络边界

- **对称型 NAT 与严格 CGNAT** 可能针对不同目的地址分配不同源端口。UDP 打洞超时后保留局域网直连路径。当前没有通用 TURN 中继，跨设备会话接续可通过第 8 节的 Supabase 加密信封传输。
- **NAT 非端口保留（外部端口与内网端口不同）**：无第三方 STUN 时默认只上报 `公网IP:本地端口`；端口保留型 NAT 可直接命中，端口重排型 NAT 单地址端口互探可能猜不中。对端真实映射地址一旦收到对端探测包，会通过 peer-reflexive 学习（`punch.rs` 中高优先级 `learned` 队列不受候选上限挤占，主动重传探测）快速收敛；端口完全不保留且无法首轮互达时需显式配置 `stun_servers` 或走中继/协调器队列兜底。
- **运营商/企业防火墙拦截非 47719 端口 UDP**：打洞使用临时 UDP 端口，若网络仅放行固定端口出站则无法建立。局域网原有监听端口规则不变。
- **设备换网**　QUIC 禁用了连接迁移（`migration(false)`）。直连心跳或投递失败后，Harness 会释放失效的打洞通道并允许重建。移动控制端遇到连接丢失时关闭旧 HTTP 连接池，暂停目录，重新登记心跳并核对设备后才继续投递。真机跨 Wi-Fi 与蜂窝网切换仍待验证。
- **早期版本验证**　历史记录包括 PostgreSQL 16 与云端用户隔离检查、旧版登录和设备操作、本机 REST 信令联测和真实套接字双向认证。两台跨公网设备的打洞和真实 GitHub 双端登录仍待实测。
- **本机代理提示**：macOS 系统代理若指向未运行的本地代理（如 `127.0.0.1:7890`），Python `urllib` 会自动读取该代理导致 `Connection refused`（`curl` 默认不走系统代理所以正常）。可关闭系统代理，或运行登录脚本时禁用代理 opener。

## 7. 在线证明、加密和本机队列

[共享实现](../crates/mail/src/live.rs)供桌面与移动 Harness 使用。网络层分别见 [Rust 连接](../crates/network/src/transport.rs)和 [Dart 前台适配器](../packages/platform/lib/account_link.dart)。

1. 只接收新鲜、同账号、未撤销的设备目录。加密公钥与证书指纹从同一记录取出。设备 ID 有歧义时暂停派发。连接前验证设备签名绑定。
2. 发送任务前先交换不含正文的签名加密探测包。对端必须回答本轮随机挑战。在线证明有效 15 秒，接收桌面任务还需表明已开启共享。重连或设备密钥变化后重新验证。
3. 每次只加密给一个接收设备。沿用设备证书签名和 X25519、AES-GCM 封装，签名绑定账号、收发设备、消息类型、标识与时限。广播载荷只含密文。接收端校验再执行，拒绝重放标记。
4. 发送设备先在本机持久化。接收设备在本机保存后发送签名回执。WebSocket 写入成功、服务器心跳和入群成功都不能清除本机队列。断线后用原标识重试，接收端按账号和发送设备去重。回执与模型回复分开显示。
5. 私聊和接续请求从发起时计时 5 分钟。设备下线、移动端退到后台或 Harness 重启都不延长截止时间。群目标有自己的截止时间。接收设备已经执行的操作无法靠撤回本地队列取消。

### 桌面消息选路与故障定位

参见[交互链路图](network-map.html#directory)。先核对两端登记的公钥与签名，再检查本机端点是否启动和对端是否已连接。只有业务回执能证明投递。连接类型为 iroh 时，不能仅凭此字段区分物理直连和加密中继。两条路径都不可用时由本机队列重试。

## 8. 桌面会话和历史数据

### 设备间任务共享

每个工作区按 Supabase 项目和登录用户分区。`workspace.sqlite3` v8 清除旧版授权和待上传标记，保留历史内容和原来的设备身份。选项「同步本机新任务」默认关闭。旧版确认请求不能代替新的设备共享授权。关闭后取消本机未派发任务与接续请求，不从其他设备删除已经收到的记录。

原设备只为授权后创建的新会话登记待发事件。每个设备独立记录已确认序号。传输目标、已验收答复与进度字段，过滤未验收草稿、会话记忆、文件权限和模型配置。若用户将敏感内容写入目标或验收答复，这些文字仍会发给对端。接收方验证来源与事件顺序，在本机建立只读镜像。详见[事件和接续实现](../crates/storage/src/sync/peer.rs)。

桌面单用户 `sync.sock` 支持 `status`、`list_remote_sessions`、`list_remote_session_events` 和 `send_peer_continuation`。接续请求在发起设备排队。原设备复核任务、版本和授权，在已有会话中运行，保留审核流程。重复投递沿用同一命令标识。旧版服务不识别新命令。

### 核对和清除云端任务副本

`0009` 在数据库中提供 `onagents_task_copies`。它要求有效的登录会话，身份取自 `auth.uid()`。RPC 接收一台仍有效的来源设备，验证它属于登录账号。账号是服务端的授权边界，同账号的持有人可直接指定该账号下的设备。桌面 Harness 的本机接口只使用自己已登记的设备，不接受客户指定其他来源。

1. 不传确认内容时，仅返回设备标识、当前代次、会话数、事件数及 `deleted=false`。核对不会读取正文。
2. 删除操作必须完整提交服务器上次返回的核对结果。服务器持有设备行锁，重新核对归属、两项计数与代次，任何一项变化都会拒绝本次操作。核对粒度是来源设备和条数，不提供单条选择或内容快照。
3. 清除后在同一事务中切换该设备的代次。会话和事件写入触发器都要等待同一把锁，延迟到达的旧请求无法恢复已清理的内容。保留的代次标识不含任务文本。
4. 清除只影响活动数据库中该设备的任务会话和事件。本机原件、其他设备已下载的内容、群记录、私聊、信封和历史备份各有独立的存储周期。没有配置定期清理任务副本，操作前按持续保留理解。

`0009` 不会主动清理用户数据。生产复核只检查结构、权限、配置和版本。隔离测试使用临时库造出的历史记录验证清理。旧协调器文档仅供兼容维护，见[历史协议](../apps/coordinator/README.md)。

## 9. 隔离复验

开发与测试时移除管理令牌。以下测试使用本机临时账号和独立数据库。先按[测试说明](roadmap.md)准备依赖。在仓库根目录执行。

```sh
unset SUPABASE_ACCESS_TOKEN SUPABASE_SERVICE_ROLE_KEY SUPABASE_DB_URL ONAGENTS_LIVE_SESSION
python3 tool/test_device_only.py
python3 tests/integration/test_account_audit.py
ONAGENTS_TEST_POSTGREST=1 ONAGENTS_TEST_SCHEMA=0009 ./tool/check_controller.sh
ONAGENTS_TEST_POSTGREST=1 ONAGENTS_TEST_SCHEMA=0010 ./tool/check_controller.sh --one-desktop
(cd tests/integration && ONAGENTS_TEST_SCHEMA=0009 dart run task_sync_smoke.dart ../../target/debug/onagents-host)
```

本地 `0009` 与候选 `0010` 均检查九张历史表没有新增内容。在真实项目上使用同一 GitHub 账号完成两次授权和公网连接验证，是独立的验收步骤。

## 10. 同账号设备的自动协商与端口窗口打洞（`crates/network`）

- **同账号后台协商**：`AccountSync` 对同账号 `pairing_invites` 里的邀请通过 `punch_signals` 先向 Manager 证书发起打洞（不要求事先在 `owned_certs` 中；信令接收方校验 `account_certs` 即本账号未撤销设备证书集合，伪造外部证书信令直接丢弃）。打通后由 `Links::join_space_via_punched(code, peer_remote, socket)` 在已打通的 QUIC socket 上完成原有 `Claim → ConfirmHost → Admitted` 流程。
- **安全边界不变**：公开 `JoinSpace` 与 `Links::decode` 仍强制私网 IP + `47719`（`invitation_is_not_an_arbitrary_network_target` 等测试通过）；只有 `decode_inner(code, true)` 放宽 endpoint 地址检查，且仅限内部 punched 通道调用，版本、`valid_space`、32 字节 ticket、有效期窗口、非自身证书、叶子证书校验全部保留。`reported_route`/`validate_routes` 仅允许与本机已建立 punched 映射完全一致的公网 `ip:port`，其他地址仍走严格 LAN 校验。
- **邀请可靠性与信任保持**：邀请发布失败在后台有限重试 + 周期补发（1s 节流，已发布 code 幂等零请求）；邀请只在双方完成 `Participant` 认证加入后才消费（避免开始加入即烧掉邀请），消费 PATCH 失败重试最多 5 次；跨网加入的打洞 offer 未完成时每 2 秒重发请求。打洞自动触发不再要求 `route_peers` 已有 LAN 路由。
- **端口预测窗口与限速轮询**：`SyncConfig.candidate_port_window`（默认 16）对公网候选端口做 `±window` 邻域扩展（仅公网 IPv4、精确候选在前、总量上限 512）；`punch_udp` 每 120ms 按 8 个 learned + 16 个静态目标轮询发送（线上周期速率 ≤200 包/秒，覆盖偏口 NAT 映射端口且不再瞬间齐射几十个包）。

## 同账号群组投递

与私聊相同，`agent-group-v1` 通过在线加密广播传输，并在接收时核对账号、签名、发送设备指纹及路由。建群设备为每台参与设备分别编号。对端在本地写入连续的消息后才返回已收序号，建群设备收到应用层确认后才清理该段待投递记录。乱序消息先暂存，缺失部分重发后按序应用。

参与设备可以发言，不能修改成员名单。建群设备按当前成员、群版本和公开目标 ID 检查请求。新增成员会重新标记可用于群内推理的上下文起点。移除成员后不再把新群消息投递给该设备。已经交付的历史仍由原设备保存。离线时无法远程擦除其记录。

### 同一账号的群聊已读

从 `0.6.0+15` 起，建群端和成员端分别为新群消息建立投递序号与本机消息序号的对应关系。收到消息并保存只表示送达。客户端在前台显示到最新一条定稿消息后，才向本机 Harness 确认。它在同一事务中核对最新序号并更新未读数，旧页面不能清掉后来到达的消息。

已读通过 `agent-group-v1` 实时加密传递。建群端把各端不同的序号换算到同一条消息，只向已确认连续收齐、仍在当前群里且支持此功能的设备发送。本地保留最新位置，离线或丢失确认后可重试。只传群标识、群版本、该链路的序号和确认标记，不传正文、草稿或用户的具体滚动位置。账号服务仍能看到信封的路由、大小和时间。格式见[本机协议](../protocols/README.md#群聊已读位置)。

### 群组目标与身份切换

目标使用既有的已认证群组通道和私聊请求通道。目标进度带有公开成员 ID，接收方按当前群成员映射为本机或远端标识，只有建群设备能继续调度。令牌正常轮换保持任务运行。退出登录或切换账号时，桌面 Host 取消该账号正在执行的会话推理，并将其在本机负责调度的目标置为终态。对端已开始的工作可能在远端收到取消或自身超时前短暂继续。

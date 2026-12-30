# 基于 Supabase 的账号体系与跨 NAT Host 直连

OnAgents 使用 Supabase 处理 GitHub 登录、账号目录、中继和部分工作区同步。用托管项目可以免去自建服务器。两台桌面 Host 在局域网也可以直接配对和投递。登录与账号同步依赖联网，具体操作见[工作台说明](workspace.md)。

## 1. 角色分工与架构边界

- **登录和目录**　客户端完成授权。每台设备单独持有会话，登记设备、在线状态和公开的 Agent 信息。配对票据与打洞信令由 Supabase 提供。TLS 私钥、模型密钥与工具授权保留在设备上。
- **桌面直连**　附近发现和手工配对沿用本机成员信任记录、证书指纹与密钥持有证明。同一局域网可用 QUIC 双向认证直连，跨网打洞受到 NAT 和防火墙限制。默认使用协调器提供的公网地址信息，第三方 STUN 可以选配。
- **工作台私聊、群组和目标**　当前经同账号加密信封送达执行设备。服务器可见路由、时间、长度等元数据。群顺序和目标分工由建群设备管理。此通道与第 7 节的云端任务协调器各有独立的状态和调度规则。
- **任务记录**　桌面任务同步默认关闭。开启后，账号服务可以读取新会话的目标、已验收答复和事件。云协调器也可保存步骤和成果。设备发现、局域网投递、工作台聊天及分组都不要求开启此项。

- `User`（`auth.users`）→ 多个 `Device`（`public.devices`，以 `cert_sha256` 即 `host_id` 区分）→ 多个 `Agent`（`public.agents`，以 `device_id + agent_key` 归属到具体设备）。
- 存储层的 `AgentWorkspaces` 支持为独立任务分配工作目录。设备的默认工作区使用 `<root>/workspace.sqlite3`，额外工作区使用 `<root>/agents/<id>/workspace.sqlite3`，目录权限为 `0700` 并持有独占写锁。该接口与工作台群内的消息隔离是不同机制。

## 2. 免费额度说明

Supabase Free 套餐面向个人/原型场景免费。关键配额与对应设计取舍（以 Supabase 官网最新 Pricing 页面为准）：

| 资源 | 免费版额度 | 本项目对应策略 |
|---|---|---|
| Edge Function 调用次数 | 500,000 次 / 月 | **所有轮询与拉取全部走 PostgREST 直连**，不调用 Edge Function；函数只承担真实写入、`net.whoami` 和协调器认领/心跳/提交 |
| Edge Function 运行时长 | 有免费 wall-clock 配额 | **禁止常开长轮询**（长轮询挂起会持续烧函数秒）；轮询一律走短连接 PostgREST GET |
| PostgREST REST API | 请求数不限量（受库大小与出网流量约束） | 群组列表、`last_seq` 版本检查、加密信封收件箱、远端 session 事件全部走 `/rest/v1/...`（RLS 限制只能读本人数据） |
| 数据库空间 / 出网流量 | 500 MB / 5 GB 每月 | 空轮询响应只有几字节；信封带 `expires_at` 与 TTL（5~300 秒）自动清理；会话只传结构化增量而非 SQLite 文件 |
| Realtime | 200 峰值并发 / 200 万条每月 | 当前默认不依赖 Realtime 推送，避免消息配额开销 |

注意两点：

- 免费项目长期无活动可能被 Supabase 暂停，重新进入 Dashboard 恢复即可。
- GitHub 登录不依赖邮箱验证码。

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
   - 新建项目按顺序执行迁移。已有 OnAgents 云项目的早期历史包含拆分版本，先对照[结构核对和发布流程](../apps/coordinator/README.md#云端部署)，避免重写迁移记录。
   - 2026-12-30 已部署至 `0009`。生产库共 12 条记录，含早期拆分迁移。协调器 v4 的源码指纹前 12 位为 `fa28af94df06`，详见[服务端验收](release.md#账号与服务)。
3. 共 14 张表开启 RLS。`anon` 没有表权限。用户需通过 GitHub OAuth 登录，且只能访问本人数据。前 11 张表列在下方，另三张为 `relay_envelopes`、`agent_sessions` 和 `agent_session_events`。
   - `profiles`：公开用户资料（`id` 引用 `auth.users` 并级联删除），通过触发器随新用户注册自动建行，解决 `auth.users` 不能通过 PostgREST 查询的问题。
   - `devices`：设备目录（`id` uuid 主键、`cert_sha256`、`endpoints`、`space_id`、`last_seen_at`、`revoked_at`），`unique(user_id, cert_sha256)` 支撑心跳幂等 upsert。
   - `agents`：Agent 归属表，通过 `device_id uuid` 外键直接关联 `public.devices(id)`，`on delete cascade`（删除设备自动清理名下 Agent），`unique(device_id, agent_key)` 支撑 upsert；RLS 同时校验该 `device_id` 属于当前账号。
   - `pairing_invites`：邀请票据，`manager_host_id` 保留线上协议用的证书指纹 hex 并带复合外键（设备删除时级联清理）。
   - `punch_signals`：打洞信令。`from_cert` 与 `to_cert` 使用线上证书指纹（打洞协议需要），必须是本账号已注册设备；`authenticated` 对这张表**没有 UPDATE 权限**，消费即 DELETE。
   - `groups`：Agent 群组（`group_id`、`space_id`、`coordinator_device_id uuid` 可空，为空表示由全局 Edge Function 协调器协调、非空则指向设备上的协调 Host，`lead_agent_id` 负责人、`membership_version` 成员版本、`revision` 修订号、`last_seq` 最新事件序号），`coordinator_device_id` 外键指向 `devices(id)`。
   - `group_members`：群成员（`group_id + agent_id` 唯一、`host_device_id uuid` 执行设备、`duty` 职责、`joined_seq` 加入事件序号、`left_at` 移除时间）。
   - `group_events`：群事件时间线（群内递增 `seq`、`event_id`、`reply_to` 因果关联、`task_id`、`sender_kind/sender_id`、`body`）。按 `(user_id, group_id, command_id)` 唯一约束做命令幂等去重；`sender_kind = 'user'` 时强制 `sender_id = auth.uid()`。权限随版本演进：`0002` 允许客户端 SELECT+INSERT（不可 UPDATE/DELETE）；应用 `0004` 后收紧为客户端**仅 SELECT**，写入统一走协调器 `coordinator_commit`。
   - `tasks` / `task_steps`：群任务（`goal`、`acceptance`、状态机、`epoch` 代次、`revision` 修订号、`membership_version`）与执行步骤（`unique(user_id, group_id, task_id, epoch, step_id, attempt)`，严格对齐 `docs/protocol.md` 的执行幂等键）。
   - `artifacts`：版本化成果（`artifact_id + version` 唯一、`parent_version`、`content_hash` 正文摘要值、`citations` 引用、`open_issues` 未解决项、`status` 草稿/提交/验收状态）。

   > 边界说明：未应用 `0004` 时，数据库只提供表结构与 RLS 隔离，单写入顺序需由调用方自律。应用 `0004` 后由数据库行锁 + `coordinator_commit` + 表级 REVOKE 从机制上保证单写入点；但跨设备源文件读取/Grant 授权与 Host Harness 自动接单执行仍属运行时后续接入工作（见第 7 节）。

## 4. 配置 GitHub 登录

OnAgents 只提供 GitHub 授权。GitHub OAuth App 的回调填写 `https://<项目编号>.supabase.co/auth/v1/callback`。在 Supabase Auth 的 GitHub 提供商中填写 Client ID 和 Client Secret。应用端不持有 GitHub 密钥。

在 Auth 的 URL Configuration 增加下面两个精确地址，保留原返回地址和 Site URL。

- 桌面使用 `http://127.0.0.1:53682/auth/callback`，仅在登录期间监听当前设备的 IPv4 回环接口。
- Android 从 +17 起默认用 `dev.looopmax.onagents://auth/callback`。系统把响应交给单例 Activity，再由客户端登录模块核对请求。应用被回收后，仍可用设备加密存储中的待处理请求恢复有效回调。

登录页无配置项。授权等待上限为五分钟，取消或超时后重新发起。客户端自动接收回调并用 PKCE 校验值兑换会话。独立开发项目没有登记应用地址时，可在构建时加 `--dart-define=onagents_android_loopback=true`。这种模式下只能在本次授权的应用进程内完成登录。详见[授权与重试](workspace.md#授权与重试)。

2026-12-30 在项目 `ayfuibribjgawvkhyxpj` 保留旧白名单，补齐两条精确地址，关闭 Email，保留 GitHub。公开配置和管理配置复核一致，两条拒绝授权测试均返回预期地址。真实账号首次授权、再次登录及双端会话恢复需单独验收。

确认已有账号能通过 GitHub 登录，再关闭 Email 提供商。保留项目的全局注册开关，以便首次通过 GitHub 建立账号。关闭 Email 不会自动撤销历史会话。旧版未标注提供商的会话文件不能恢复，需在每台设备用 GitHub 重新登录。

当前云项目的管理脚本仅更新返回地址白名单及邮箱开关。通过安全的环境配置提供 `SUPABASE_ACCESS_TOKEN`，仅授权 `api.supabase.com`。默认只读，`--apply` 会先确认 GitHub 已启用，提交最小变更后重新读取校验。不要把管理令牌放进客户端配置或仓库。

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

登录用系统浏览器和 PKCE S256。客户端用一次性授权码换取 Supabase 会话，只信任 Auth 返回的 GitHub 身份。恢复时校验项目、账号和登录状态。桌面将会话写入数据目录的 `supabase-account.json`，目录权限 0700、文件权限 0600，使用私有临时文件原子替换。独立 Host 负责轮换令牌，刷新落盘和客户端退出共用文件锁，旧请求不能恢复已退出的账号。Android 以 Keystore 密钥保护会话和自定义地址模式的短时验证信息，轮换由客户端完成。退出只结束当前设备的会话并保留本地工作资料。`supabase_login.py --check` 仅检查只读状态。

取消时客户端会关闭浏览器回调监听。若本地写入已经开始，先等待它结束并清除已写入的会话。若服务端在取消后才返回会话，或验证信息清理、首次写入失败，客户端使用原项目和这次签发的访问令牌请求 `logout?scope=local`。重试登录或其他设备的会话不受影响。网络中断时无法保证服务端已撤销。若本地清理也失败，工作台保持锁定，直到用户重试退出成功。

本地 Supabase 用独立开发 OAuth App。将 `SUPABASE_AUTH_EXTERNAL_GITHUB_CLIENT_ID` 和 `SUPABASE_AUTH_EXTERNAL_GITHUB_SECRET` 交给 Supabase CLI 再执行 `supabase start`。开发 OAuth App 的回调指向 `http://127.0.0.1:54321/auth/v1/callback`。移动设备须使用能访问的 HTTPS 开发项目，不能用设备自身回环地址连接电脑。

## 5. 启动与验证

启动桌面 Host 即可（Linux 或 macOS 桌面进程适配器均已支持，macOS 客户端打包后也会自动拉起相邻 Host；无需额外开关）：数据目录存在 `supabase-account.json` 时，`Host::open` 自动加载 `AccountSync`（`crates/network/src/sync.rs`），不存在时保持原有纯局域网行为、零变化。

Host 每秒检查一次会话文件。写入新的 GitHub 会话后启动账号同步，文件删除或无效时卸载旧账号并重置协调器。每台设备分别登录，避免复制文件引起令牌轮换冲突。

注意两处已实测修复的实现细节：Host 的 Supabase REST 写入统一只用 `Prefer: return=minimal` 请求头（早期代码把 `return=minimal` 拼进 URL 查询参数会被真实 PostgREST 当过滤器解析返回 400）；自动选 Manager / 确认成员只在 `devices` 中带非空 `endpoints` 的 P2P 设备间进行（纯客户端登记的无候选地址行不会抢占自动配对的最小证书位置）。

自动流程：

1. **令牌维护**：`access_token` 到期前 60 秒自动用 `refresh_token` 刷新并原子保存轮换后的新 `refresh_token`；加载时 `SessionFile::load` 强制检查权限必须为 0600 且非符号链接，权限过宽会拒绝读取。
2. **设备注册与心跳**：定期 upsert 本机 `devices` 行（证书指纹、局域网候选、当前 `space_id`、`last_seen_at`），拉取未撤销的本账号设备列表（`owned_certs`）与未消费邀请。
3. **自动配对**：
   - 两个全新 Standalone 设备发现同账号还有其他未链接设备时，由 `cert_sha256` 字典序最小者确定性地引导为 Manager 并创建空间邀请（避免双 Manager 分裂），随后调用 `publish_invite` 上传邀请码。
   - 已有 Manager 在发现未链接设备且当前没有开放邀请时自动 `CreateInvite` 并上传。
   - Standalone 从 `list_invites` 选取有效邀请码执行 `JoinSpace`，成功后 `consume_invite` 标记 `consumed_at`，防止其他设备重复领取同一一次性票据。
   - Manager 仅对出现在 `owned_certs` 中的待确认候选自动执行 `ConfirmHost`；底层仍要求对方通过 mTLS 完成密钥持有证明（`offer.proof.fresh()`）且 `space_id` 匹配。失败动作带冷却退避，不会刷屏。
4. **自动打洞**：
   - 对同一非空 `space_id` 且已在本机 `mesh.routes` 验证路由中的同账号设备，触发 `punch-offer` / `punch-answer` 信令交换（30 秒 TTL，消费即删）。
   - 本端默认不再依赖第三方公共 STUN（`SyncConfig.stun_servers` 默认为空，仍可显式配置开启）。公网 IP 由同一个 Edge Function 的 `net.whoami` 提供（缓存约 25 分钟），打洞 UDP socket 绑定物理网卡（macOS `IP_BOUND_IF`、Linux `SO_BINDTOIFINDEX`/`SO_BINDTODEVICE`）绕开代理 TUN，保证 `whoami` 看到的公网 IP 与 UDP 出口公网 IP 一致；候选为本机公网映射 `公网IP:端口`（端口保留型 NAT 直接命中）与局域网 IPv4 候选。若显式配置了 `stun_servers` 仍额外合并 STUN 映射。
   - 打洞成功后调用 `Links::attach_punched_socket`：校验对端证书确实属于已验证空间路由且指纹一致后，在**该 UDP socket 上**创建双工 QUIC `Endpoint`（入站走 `punch_servers`、出站走 `punch_endpoints`），客户端钉住 `route.certificate` 叶子证书，服务端配置复用 `Links` 的信任锚，证书信任随 `configure` 同步刷新。
   - 也可通过 `AccountSync::request_punch(peer_cert)` 手动请求对指定设备发起打洞。
   - 收到非 `owned_certs` 证书发来的信令、session 不匹配或过期的信令一律忽略并清理。原局域网连接与心跳不受打洞成功或失败影响。

常用检查命令：

```bash
# 本地临时 PostgreSQL 16 实例上实测 SQL 迁移、四表 RLS 跨用户隔离与幂等
python3 tool/test_supabase_rls.py

# Rust 测试（含 token 刷新、REST、自动配对、STUN、UDP 打洞、打洞上的 QUIC mTLS 投递与拒绝野证书）
cargo test --locked -p onagents-network
```

## 6. 服务中断与恢复

[数据去向与保留](data-boundaries.md)列出设备目录、模型调用、私聊、群组、直连任务和桌面会话同步的区别。

| 场景 | 用户可以做什么 | 恢复条件 |
| --- | --- | --- |
| 首次授权时登录服务不可达 | 保持登录页，可重新发起授权。未完成的授权不会创建会话。 | 重新登录并核验 GitHub 身份。 |
| 重启应用时无法核验已保存的身份 | 登录页显示网络提示，私有工作区保持关闭。 | 联网后点「重新检查登录状态」。身份不符或令牌被拒时重新登录。 |
| 已登录且会话仍有效，账号目录中断 | 可查看之前的私聊、编辑本机草稿、使用本地模型。不能通过缓存目录发起新私聊、拉入远端成员或在跨设备群组里发言。 | 自动重试。完整目录返回后，重新核对成员身份和心跳，由用户决定是否发送草稿。此前已提交的投递仍按原有效期与去重规则处理。 |
| 核验暂时失败但已登录会话仍有效 | 客户端在有效期内保留当前窗口，最多 30 秒后再次核验。 | 身份被拒或到期后无法续期时，关闭私有界面，回到登录页。 |

[设备与 Harness](devices.md) 依据两项独立信息显示状态。账号目录只有在本机归属有效且设备、成员两次读取都成功后才可信。读取失败时标记为「待同步」。距离上次完整读取满 60 秒时，即使网络请求仍在等待，Harness 也会停止使用缓存目录授权新请求。时间使用进程的单调时钟。设备心跳单独计算，超过 50 秒后显示离线。直连使用独立的配对与连接状态。

### 其他网络边界

- **对称型 NAT 与严格 CGNAT** 可能针对不同目的地址分配不同源端口。UDP 打洞超时后保留局域网直连路径。当前没有通用 TURN 中继，跨设备会话接续可通过第 8 节的 Supabase 加密信封传输。
- **NAT 非端口保留（外部端口与内网端口不同）**：无第三方 STUN 时默认只上报 `公网IP:本地端口`；端口保留型 NAT 可直接命中，端口重排型 NAT 单地址端口互探可能猜不中。对端真实映射地址一旦收到对端探测包，会通过 peer-reflexive 学习（`punch.rs` 中高优先级 `learned` 队列不受候选上限挤占，主动重传探测）快速收敛；端口完全不保留且无法首轮互达时需显式配置 `stun_servers` 或走中继/协调器队列兜底。
- **运营商/企业防火墙拦截非 47719 端口 UDP**：打洞使用临时 UDP 端口，若网络仅放行固定端口出站则无法建立。局域网原有监听端口规则不变。
- **设备换网**　QUIC 禁用了连接迁移（`migration(false)`）。直连心跳或投递失败后，Harness 会释放失效的打洞通道并允许重建。已配对成员还会验证[同网段的管理设备新地址](hosts.md#换网后如何重连)。移动控制端遇到连接丢失时关闭旧 HTTP 连接池，暂停目录，重新登记心跳并核对设备后才继续投递。真机跨 Wi-Fi 与蜂窝网切换仍待验证。
- **早期版本验证**　历史记录包括 PostgreSQL 16 与云端用户隔离检查、旧版登录和设备操作、本机 REST 信令联测和真实套接字双向认证。当前版本使用 GitHub 授权。两台跨公网设备的打洞和真实 GitHub 双端登录仍待实测。
- **本机代理提示**：macOS 系统代理若指向未运行的本地代理（如 `127.0.0.1:7890`），Python `urllib` 会自动读取该代理导致 `Connection refused`（`curl` 默认不走系统代理所以正常）。可关闭系统代理，或运行登录脚本时禁用代理 opener。

## 7. 中心化全局群协调器（Supabase Edge Function）

群协调器实现为独立 TypeScript 服务，代码位于 `apps/coordinator/`（详细接口、curl 示例、测试与部署说明见 `apps/coordinator/README.md`）：

- **云端任务协调器**　云端群任务表和租约操作由 Supabase Edge Function 管理。客户端通过行级策略读取本账号的数据。当前工作台的私聊、群消息与目标均复用其信封中继，由设备侧持有会话和调度状态。
- **设备 Host**　在本机执行 Agent，负责持久化、消息校验和协作调度。桌面可另行接入云端协调器，认领与续租云端任务步骤。原始文件留在所属设备，交给其他成员的文本摘录会离开设备。
- **动作能力**：建群/查群/增量同步（`group.create` / `group.list` / `group.sync`）、成员增删与 `membership_version`（`group.members.update`）、消息与因果回复（`message.send`）、任务创建与步骤 DAG 校验（`task.create`）、任务/步骤级租约认领与心跳（`task.claim` / `task.heartbeat`）、成果版本提交（`step.submit`）、用户验收或退回（`task.review`）、取消/暂停/恢复（`task.cancel` / `task.pause` / `task.resume`）、超时租约重派（`sweep` / `coordinator_sweep_expired`）以及无正文的迟到结果审计（`audit.stale_result_dropped`）。
- **本地运行与验证**　`supabase functions serve coordinator --no-verify-jwt` 在本机启动协调器，函数自行向 Auth 核验会话。Node.js 24 的 31 项服务测试与 PostgreSQL 17 的权限验证已通过，部署前按[服务端检查步骤](../apps/coordinator/README.md#github-会话验证)复验。
- **历史云端联调**　早期版本已部署协调器并实测任务认领、心跳、成果提交和验收、迟到结果处理、分页、去重和超时重派。当前仓库的服务版本、验证结果及部署前提见[发布验收](release.md)。
- **历史执行记录**　macOS arm64 本地推理与 Host 协调器执行器（`apps/host/src/desktop/coordinator.rs`）已实现，Host 在有 `supabase-account.json` 时自动认领本机群成员的任务步骤并在本地 Harness 执行、续租和回传成果；云端已配置 SQL `pg_cron` 任务 `onagents-coordinator-sweep` 每 15 秒执行 `coordinator_sweep_expired`（纯 SQL 不存 secret）。已在客户端关闭期间实测两步任务自动执行至 `awaiting_review`、重开客户端验收为 `completed` 以及取消后不写入迟到结果。

## 8. 单 Edge Function 加密信封中继与会话增量同步

桌面 Host 可以通过局域网或 UDP 打洞建立 P2P 连接。跨设备任务接续通过 Supabase 的 `coordinator` 函数传递加密信封。桌面任务记录在明确开启后另行增量同步，云端可读取这些 JSON 内容，客户端读取受账号行级权限限制。信封中继仅覆盖接入它的消息类型。

### 8.1 数据库迁移与权限

迁移 `supabase/migrations/20261229000500_relay_and_session_sync.sql`（已应用到线上项目并实测，单测覆盖 SQL 结构）：

- `public.relay_envelopes`：加密信封表，`(user_id, from_device_id, envelope_id)` 唯一保证幂等，`expires_at` 带 TTL 索引。
- `public.agent_sessions`：主写设备推上来的会话元数据，主键 `(user_id, session_uid)`，`memory` 为旧版字段，新版固定发送 `null`。
- `public.agent_session_events`：全局递增 `id`（作为拉取游标）+ 唯一约束 `(user_id, session_uid, seq)`，`task_data` 的新版格式只包含目标和已验收文本，`origin_device_id` 记录主写设备。
- 三张表均开启 RLS：`authenticated` **仅授予 `SELECT`** 且 `auth.uid() = user_id`；**客户端直写一律 403（已实测 42501）**，写入只能经 `coordinator` Edge Function 以 `service_role` 调用。
- `public.devices` 新增 `relay_pubkey text` 列（X25519 公钥 base64），由各设备 Host 启动后用 PostgREST `PATCH` 上报自己的公钥，供同账号其他设备加密信封使用。

### 8.2 Edge Function 新增动作（复用同一个 `coordinator` 函数）

- `net.whoami`：需用户 JWT（函数内部已校验），返回 `{ ok, public_ip, server_time }`，`public_ip` 取自 `x-forwarded-for` 首段并做 IPv4/IPv6 合法性校验。Host 侧 `SupabaseClient::public_ip_direct` 用 DoH（`dns.alidns.com`，修正了大写 `Answer` 键映射）拿到 Supabase 真实 IP 后，通过 `.no_proxy()` + 物理网卡 `interface` + `resolve` 直连访问，绕开系统 HTTP 代理和 fake-IP TUN。
- `relay.push` / `relay.pull`：校验收发双方 `device_id` 均属于当前用户且未撤销（否则 `403 INVALID_DEVICE`），`envelope_id` 幂等重试返回 `deduplicated: true`；`relay.pull` 支持 `after_id` 游标、`expires_at` 过滤与可选 `wait_ms`（Host 侧**不使用** `wait_ms` 长轮询，统一走 PostgREST GET 拉取）。Edge Function 每 50 次 pull 异步清理一次过期信封。
- `session.push` / `session.pull`：仅允许 `origin_device_id == device_id` 的主写设备推自己的会话（否则 `403 DEVICE_MISMATCH`），事件按 `(user_id, session_uid, seq)` `ignore-duplicates` 幂等写入（分批 ≤500 行）；`session.pull` 传 `device_id` 时排除该设备自身产生的行，按 `id > after_id` 返回增量。

### 8.3 本地 SQLite：不传裸 WAL 文件，同步已提交的逻辑变更

`crates/storage` 已是 `journal_mode=WAL; synchronous=FULL`：事务一旦 COMMIT，读连接立刻可见（无需 checkpoint）。跨设备同步不拷贝 `-wal` 二进制帧（WAL 帧绑定页号与盐值，跨库直接套会损坏，且违背“一库一写者 + 文件租约”约束），而是同步逻辑行：

- `user_version=4` 迁移新增：
  - `sync_session_uids`：为每个本地会话分配稳定 `session_uid`（`s_` + 32 位十六进制，跨设备不撞本地自增 `id`）。
  - `sync_dirty(session_id, generation)` + `sync_clock` 代次计数器：本地 `sessions::start` / `append` / `accept` 在**同一 SQLite 事务**里标记 dirty 并递增 `generation`。
  - `sync_remote_sessions` / `sync_remote_events` / `sync_pull_state`：远端会话的本地只读镜像表与持久化拉取游标，与本地主写的 `tasks` / `sessions` 完全隔离（不撞 ID、不会回流重推）。
- 写入上传安全：`pending_session_push` 记录读取时的 `(session_id, generation)`；`ack_session_push` 只在 `generation` 未变时清除 dirty。上传 HTTP 期间本地又有新写入时，新写入保持 dirty，下一轮必会被再次同步。
- 执行归属：一个会话的正式记录由**主写 Host（执行它的那台设备）**写入，其他设备通过镜像表读取并可发起新的任务/步骤给主写方，避免多写者并发改同一 SQLite。

#### v6 按设备授权任务同步

`+21` 起，「设置 → 会话与同步 → 同步本机新任务」默认关闭。每个桌面工作区的 Supabase 项目和账号分别授权，切换身份时会取消未完成的同步。退出不撤销该设备上已保存的偏好。开启后可以查看同账号桌面设备已同步的记录，并请求在原设备接续。发起和接收接续都要求启用同步，原设备还要核对会话是否属于当前授权。

- `sync_policy` 保存设备本地的随机绑定标识、开关和修订号。确认操作只能针对原绑定和原修订号。相同请求的迟到重放无法恢复已经撤回的权限。
- `sync_session_owners` 在创建会话时记录授权版本。关闭或换账号不会让新写入获得历史授权。关闭后不再接收远端事件，取消尚未发送的同步请求与后续分片。已经发出的请求可能完成。重新开启时只允许新会话上传。
- 上传内容包括会话与设备标识、任务目标、最后验收的一版答复、事件编号、类型、时间、步骤和计数。应用按字段组装内容。不会上传工作区文件绑定、系统指令、未验收草稿、模型配置或会话记忆。用户或模型已写入目标与答复的敏感文字也会进入云端。
- `+20` 及更早的桌面 Host 可能自动上传完整任务记录及记忆，包含路径、指令或历史草稿。先等任务结束，在设备设置中停止旧 Harness 并退出客户端，然后升级各台执行设备。关闭开关不会自动清除云端副本和其他设备已经下载的数据。

隔离复验在仓库根目录运行 `cargo build --locked -p onagents-host`，进入 `tests/integration` 运行 `dart run task_sync_smoke.dart ../../target/debug/onagents-host`。测试启动独立 PostgreSQL、PostgREST、协调器和三个桌面进程，使用临时账号与模拟推理服务。

#### 核对和清除云端任务副本

`0009` 在数据库中提供 `onagents_task_copies`。它要求 GitHub 会话，身份取自 `auth.uid()`。RPC 接收一台仍有效的来源设备，验证它属于登录账号。账号是服务端的授权边界，同账号的持有人可直接指定该账号下的设备。桌面 Harness 的本机接口只使用自己已登记的设备，不接受客户指定其他来源。

1. 不传确认内容时，仅返回设备标识、当前代次、会话数、事件数及 `deleted=false`。核对不会读取正文。
2. 删除操作必须完整提交服务器上次返回的核对结果。服务器持有设备行锁，重新核对归属、两项计数与代次，任何一项变化都会拒绝本次操作。核对粒度是来源设备和条数，不提供单条选择或内容快照。
3. 清除后在同一事务中切换该设备的代次。会话和事件写入触发器都要等待同一把锁，延迟到达的旧请求无法恢复已清理的内容。保留的代次标识不含任务文本。
4. 清除只影响活动数据库中该设备的任务会话和事件。本机原件、其他设备已下载的内容、群记录、私聊、信封和历史备份各有独立的存储周期。没有配置定期清理任务副本，操作前按持续保留理解。

#### v5 同步范围与同账号目录

桌面 Host 根据 Supabase 项目与用户 ID 在本机选择同步范围。退出时销毁旧同步器，清除内存中的目录、收件箱和待执行指令。每个账号有自己的会话镜像、回执检查和增量位置。没有可核验归属的旧数据保留在本机，在本机开启任务同步后按账号重新拉取。

工作台智能体使用现有 `agents` 表登记。每个设备仅管理自己生成的 `chat_` 标识，按设备与标识更新名称。目录对设备撤销状态、用户归属和心跳做检查。模型配置、行为指令、私聊和草稿不会随目录发布。原有配对和用户主动开放的 P2P 投递权限保持独立。

### 同账号智能体私聊

工作台的 `agent-chat-v1` 消息通过加密中继发送。发送端用本机 Host 证书对应的密钥签名，签名包含账号、来源设备、接收设备、消息类别、信封 ID、有效期和内容。接收端核对当前目录的证书指纹、设备归属和本机登记的智能体。该机制依赖可信的账号目录和设备公钥登记。中继可见路由、长度、时间等元数据。两边的 SQLite 数据依赖系统账户保护。

消息正文和待投递记录在同一事务中写入。收到中继确认后移除该投递记录。接收端按账号、发送设备、请求 ID 去重，处理完成后再推进收件游标。历史最多带入当前私聊的八轮已完成问答，组合提示时另有长度限制。远端只接受文本请求和取消，无法修改执行设备的模型、指令或文件权限。使用远端配置的 API 模型时，该模型服务会收到请求及相关上下文。

### 8.4 Host 自动调度与 E2E 加密（`apps/host/src/desktop/bridge_sync.rs`）

- Host 启动时通过 `BridgeSyncRunner::open(dir)` 在数据目录加载或生成 `relay-key.json`（原子写入、`0600` 权限校验），X25519 密钥对由 `aws-lc-rs` 生成。
- 加密格式（`crates/network/src/envelope.rs`）：每条信封生成**临时 X25519 密钥对**，与收件方公钥做 ECDH，再与临时公钥、收件公钥经 SHA-256 域分离 KDF 派生 AES-256-GCM 密钥加密。密文转 base64 放入 `payload_b64`，Edge Function / Postgres 只见密文。接收方另用 `EnvelopeReplayGuard` 对 `(from_device_id, envelope_id)` 去重防重放。
- Host 主循环 `Host::tick` 驱动 `BridgeSyncRunner`（与 `CoordinatorRunner` 相同模式，所有 HTTP 经 `AccountSync` 单一会话持有者的 `bridge()` 转发，不另开 token 刷新者）：
  - **session 上传**：每 1 秒检查本地 `sync_dirty`（纯本地查询，空闲 0 网络请求）；有脏数据才调用 `session.push`，成功后按代次 ack；失败或超时退避 30 秒，不刷接口。账号上线瞬间立即触发一轮。
  - **session 拉取**：每 15 秒用 PostgREST GET 直接读 `agent_session_events`（`id > cursor`）与 `agent_sessions` 写入本地镜像，**0 次 Edge Function 调用**。
  - **加密信封收发**　发送使用 `relay.push`。桌面端通过 PostgREST 收件并保存游标。私聊和群组在正式工作台按会话呈现，用户无需操作中继队列。

### 8.5 降低协调器调用频率

- 修复了 `coordinator.rs` 中 `group.list` 200 后把 `last_list_groups` 置 `None` 导致每 120ms（约 8.3 次/秒）狂调 Edge Function 的缺陷：该循环一台机器一个月原本会烧掉约 **2,100 万次**函数调用。
- 现在 `group.list` 改为 PostgREST `GET /rest/v1/groups?select=group_id`（15 秒一次，0 次 Edge Function）；每个群的 `group.sync` 前先用 PostgREST 轻量查 `groups.last_seq,revision`，与上次成功同步的版本一致就跳过 `group.sync`（0 次函数调用、不读大表），版本变化才调 `group.sync`；404 自动清除本地陈旧群快照。
- 多步任务 `build_prompt` 上游成果状态判断同步修为 `submitted | completed`，下游步骤现在能拿到上游已提交正文。

### 8.6 实云验证结果

- 云端冒烟（真实用户 JWT + 真实 PostgREST）：`relay.push` 幂等（`201 deduplicated:false` → 重试 `200 deduplicated:true` 同 `id`）、`relay.pull` 游标、客户端直写 `relay_envelopes` 返回 `403 (42501)`、直连 PostgREST 读取成功、`session.push` 幂等、`session.pull` 排除自身源设备过滤全部通过，测试后云端三张表计数恢复为 0。
- 实云双设备端到端（`ONAGENTS_LIVE_SESSION` 环境变量启用、`#[ignore]` 默认不跑的测试 `live_cloud_two_device_session_sync_and_e2e_relay`）：设备 A 本地 SQLite 两轮会话写入自动上传，设备 B 本地镜像库拉到全部事件；A→B 加密信封云端中转并由 B 解密成功。全程约 40 秒，**总共只发生 2 次 Edge Function 调用**（1 次 `session.push`、1 次 `relay.push`），其余全部走 PostgREST（空闲轮询 0 次函数调用）。
- 直连 `net.whoami` 实云测试 `live_direct_whoami_reports_real_broadband_ip` 返回本机真实宽带 IP `117.143.105.63`（与物理网卡 UDP 出口一致，而非代理 IP `13.208.150.13`）。

### 8.7 已知边界

- **首次配对**保留 `Links` 对局域网邀请地址的检查。同账号跨网设备可通过第 9.2 节的信令和打洞流程发起配对，仍需在不同公网实测。
- **对称型 NAT 无 UDP 中继**：对称 NAT 下裸 UDP 打洞本身不可保证，且 Edge Function 不支持 UDP socket，无法做 TURN；此类网络下跨设备协作通过协调器任务队列（HTTPS）与上述加密信封通道兜底。

## 9. 跨公网配对与跨设备会话接续

### 9.1 代码审查 P1/P2 修复清单

- **设备撤销防复活**：`DeviceRow.revoked_at` 改为 `skip_serializing_if = "Option::is_none"`，心跳 upsert 不再发送 `"revoked_at": null`；`0006` RLS 进一步禁止 `authenticated` 更新已撤销行或把 `revoked_at` 改回 NULL。
- **JWT 刷新不再误杀任务**：`Host::reload_account_if_changed` 改为按 `(supabase_url, user_id)` 判断是否为同一账号会话（去掉按 `(mtime, len)` 比文件的粗糙判断），本进程或外部工具轮换 `refresh_token` 时**不再重建 `AccountSync`、不再中止正在跑的模型任务**；只有真实换账号才重建。`SupabaseClient::access_token` 刷新失败时若磁盘上同用户 `refresh_token` 已更新则重读重试一次；`rest()` 收到 401 时强制刷新并重试一次；`refresh` 先落盘 0600 再替换内存 session（落盘失败不造成内存/磁盘 token 分裂）。
- **Host 自动注册 Agent**：`BridgeSyncRunner` 默认把 `default_exec` 加入待注册，同时 `CoordinatorRunner` 自动把当前群中绑定到本机 `device_id` 的成员 `agent_id` 上报给 `BridgeSyncRunner`；通过 PostgREST 先 `GET /rest/v1/agents` 查已存在项，再按需 `POST` 缺失行（`default_exec` 与各群成员 key），全程 **0 次 Edge Function 调用**。新设备不再需要手工 SQL 插 Agent 行。
- **session.push 分块与严格 ack**：`BridgeSyncRunner` 把大上传拆成每片 ≤1000 条事件、≤50 个会话的顺序请求串行发送，**所有分片 200 后才按代次 ack 一次**；任何分片失败/超时则不 ack 并退避 30 秒（服务端事件幂等，重传不重复）。
- **协调器步骤租约与分页**：见 `apps/coordinator/README.md` 迁移 `0006` 小节（`step.submit` 拒绝过期租约、`step_lease_expired` 原地回收、心跳成员校验、群任务/步骤/成果分页取全）。
- **OpenAI 流式健壮性**（`engine.rs`）：OpenAI 请求带上 `call.history` 组装 `system → 历史 user/assistant 对（含较早节选标记）→ 当前 user`（与本地 GGUF 历史语义对齐且不重复拼当前问句）；`finish_reason: "length"` / `"content_filter"` 返回错误而不提交截断正文；SSE 多行 `data:` 按事件块拼接 JSON；单行缓冲上限 1MiB；SSE `error` 消息中的 API Key 同样脱敏为 `***`。

### 9.2 跨公网首次配对与端口窗口打洞（`crates/network`）

- **跨公网首次配对**：`AccountSync` 对同账号 `pairing_invites` 里的邀请通过 `punch_signals` 先向 Manager 证书发起打洞（不要求事先在 `owned_certs` 中；信令接收方校验 `account_certs` 即本账号未撤销设备证书集合，伪造外部证书信令直接丢弃）。打通后由 `Links::join_space_via_punched(code, peer_remote, socket)` 在已打通的 QUIC socket 上完成原有 `Claim → ConfirmHost → Admitted` 流程。
- **安全边界不变**：公开 `JoinSpace` 与 `Links::decode` 仍强制私网 IP + `47719`（`invitation_is_not_an_arbitrary_network_target` 等测试通过）；只有 `decode_inner(code, true)` 放宽 endpoint 地址检查，且仅限内部 punched 通道调用，版本、`valid_space`、32 字节 ticket、有效期窗口、非自身证书、叶子证书校验全部保留。`reported_route`/`validate_routes` 仅允许与本机已建立 punched 映射完全一致的公网 `ip:port`，其他地址仍走严格 LAN 校验。
- **邀请可靠性与信任保持**：邀请发布失败在后台有限重试 + 周期补发（1s 节流，已发布 code 幂等零请求）；邀请只在双方完成 `Participant` 认证加入后才消费（避免开始加入即烧掉邀请），消费 PATCH 失败重试最多 5 次；跨网加入的打洞 offer 未完成时每 2 秒重发请求。打洞自动触发不再要求 `route_peers` 已有 LAN 路由。
- **端口预测窗口与限速轮询**：`SyncConfig.candidate_port_window`（默认 16）对公网候选端口做 `±window` 邻域扩展（仅公网 IPv4、精确候选在前、总量上限 512）；`punch_udp` 每 120ms 按 8 个 learned + 16 个静态目标轮询发送（线上周期速率 ≤200 包/秒，覆盖偏口 NAT 映射端口且不再瞬间齐射几十个包）。

### 9.3 跨设备会话查看与“接续输入”闭环（`sync.sock` + UI）

不改动现有 protobuf `Command/Reply` 与原版 `LocalPage` 主工作台：
- Host 新增本地 Unix socket `<HOME>/.local/share/onagents/sync.sock`：位于 0700 目录，逐连接校验 `peer_cred().uid() == geteuid()`，单行 JSON 请求/响应（请求 ≤64KiB，5 秒超时）。支持方法：`status`、`list_remote_sessions`、`list_remote_session_events`、`relay_send`、`relay_inbox`、`send_continuation`。
- 客户端侧栏「跨设备会话」页（`apps/client/lib/settings/remote_sessions_page.dart`，平台层客户端在 `packages/platform/lib/src/remote_sessions.dart`）：每 5 秒只读本机 Host 镜像库刷新（0 云端调用），展示本机同步计数、远端会话列表与同步下来的每轮正文。
- **跨设备接续执行闭环**：在 B 设备选中 A 的会话输入接续内容 → B Host `send_continuation` 查出 `origin_device_id` 并发送 X25519+AES-256-GCM 加密的 `kind="session-continue"` 信封（B 的本地 session 拉取自动加速到 3 秒间隔、持续 60 秒）→ A Host 拉取解密后校验本会话 `latest_task` 可接续且 revision 匹配 → 以 `Operation::Start` + `continue_from` 调用本机 Harness 正常会话管线（进入同一 session 历史、写入本地 SQLite，不绕开审批）→ 本地 dirty 触发自动 `session.push` → B 拉取到新增轮次。确定性 `command_id`（由信封 ID 哈希派生）配合 SQLite `receipts` 表实现持久化幂等，重放信封不会重复执行。

### 9.4 跨公网接续的历史验证与当前发布状态

- 单测/集成测试：Rust `onagents-storage` 16、`onagents-network` 56（含跨公网不可路由邀请地址走打洞完成配对与 Exchange 投递测试，连续 10 轮全绿）、`onagents-host` 默认与 `--features inference` 各 29 单测 + 5 IPC 测试全过；协调器 TS **28/28**；Flutter `platform` 全过、`client` **68/68** 全过，analyze 0 issues；`check_architecture.py --rust-only` 通过。
- RLS 全链实机：隔离真实 PostgreSQL 上完整跑 `0001–0006` 迁移，`tool/test_supabase_rls.py` 全部通过（含 `authenticated` 直写群表拒绝、0005 三表只读不可写、`revoked_at` 不可被 `authenticated` 清除/更新已撤销行、`coordinator_sweep_expired` 步骤租约回收）。本机为跑该脚本通过 Homebrew 安装了 `postgresql@17` 二进制，未启动常驻数据库服务。
- **双真实 Host 进程端到端实测（全部在本地 Docker Supabase，不依赖公网）**：两个独立 `HOME` 启动两个 `onagents-host` 进程（本地 OpenAI SSE 流式桩模型），实测自动上线获得两个不同 `device_id`、自动注册 2 个 Agent、自动上传 2 个真实 `relay_pubkey`；A 跑完并 ACCEPT 第 1 轮 → A 自动上传 → B 本地镜像库拉到该会话及 4 条事件 → B 通过 `sync.sock` 发 `send_continuation` 走加密信封 → A 解密并在本机真实执行第 2 轮接续 → 第 2 轮 OpenAI 请求 `messages` 角色为 `['system','user','assistant','user']` 且全部 `stream: true` → A 自动回传 → B 拉到全部 7 条事件，断言全部通过。测试结束后进程、临时目录、本地数据库测试用户及测试行全部清理归零（已复查）。
- **云端发布边界**　已上线 `0006` 至 `0009` 和协调器 v4。线上核对 14 张表的 GitHub 策略、服务权限、设备活动列、撤销策略及函数版本。跨端授权与推理验收按[发布记录](release.md#账号与服务)区分本地和真机结果。

## 同账号群组投递

与私聊相同，`agent-group-v1` 通过加密中继传输，并在接收时核对账号、签名、发送设备指纹及路由。建群设备为每台参与设备分别编号。对端在本地写入连续的消息后才返回已收序号，建群设备收到应用层确认后才清理该段待投递记录。乱序消息先暂存，缺失部分重发后按序应用。

参与设备可以发言，不能修改成员名单。建群设备按当前成员、群版本和公开目标 ID 检查请求。新增成员会重新标记可用于群内推理的上下文起点。移除成员后不再把新群消息投递给该设备。已经交付的历史仍由原设备保存。离线时无法远程擦除其记录。

### 同一账号的群聊已读

从 `0.6.0+15` 起，建群端和成员端分别为新群消息建立投递序号与本机消息序号的对应关系。收到消息并保存只表示送达。客户端在前台显示到最新一条定稿消息后，才向本机 Harness 确认。它在同一事务中核对最新序号并更新未读数，旧页面不能清掉后来到达的消息。

已读通过原有 `agent-group-v1` 加密信封传递。建群端把各端不同的序号换算到同一条消息，只向已确认连续收齐、仍在当前群里且支持此功能的设备发送。本地保留最新位置，离线或丢失确认后可重试。只传群标识、群版本、该链路的序号和确认标记，不传正文、草稿或用户的具体滚动位置。账号服务仍能看到信封的路由、大小和时间。格式见[本机协议](../protocols/README.md#群聊已读位置)。

### 群组目标与身份切换

目标使用既有的已认证群组通道和私聊请求通道。目标进度带有公开成员 ID，接收方按当前群成员映射为本机或远端标识，只有建群设备能继续调度。令牌正常轮换保持任务运行。退出登录或切换账号时，桌面 Host 取消该账号正在执行的会话推理，并将其在本机负责调度的目标置为终态。对端已开始的工作可能在远端收到取消或自身超时前短暂继续。

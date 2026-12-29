# 基于 Supabase 的账号体系与跨 NAT Host 直连

本文档说明如何在不自建后端服务器的前提下，用免费的 Supabase（Auth + Postgres/PostgREST）实现中心化账号、设备与 Agent 目录，并让同一账号下的不同 Host 通过 UDP 打洞（NAT hole punching）直连。

## 1. 角色分工与架构边界

- **Supabase 只做控制面**：用户登录与令牌刷新（GoTrue）、设备目录与 Agent 归属、配对邀请票据、打洞候选地址与信令交换。
- **Host 之间直连数据面**：空间成员资格与证书信任完全沿用本地 `Links` 协议（`book` 绑定、证书指纹 pinning、候选设备密钥持有证明 `ConfirmHost`）。业务消息与推理内容不经过 Supabase，Supabase 也拿不到任何 Host 的 TLS 私钥。
- **局域网优先**：同一局域网内仍走原有局域网监听地址直连；只有跨 NAT 场景才在已验证空间路由上挂载打洞后的 UDP socket，且打洞后的 socket 同时复用为双向 QUIC mTLS 传输。
- **不使用 Tailscale 等第三方组网服务**，也不要求用户拥有自己的公网服务器。公共 STUN 服务（默认 Google、Cloudflare、小米）仅用于发现本机公网映射地址，可在配置中替换。

```text
        Supabase（免费档）
  Auth + devices / agents / invites / punch_signals
        │  HTTPS REST / 刷新令牌（仅控制面）
   ┌────┴──────────────┐
Host A（本账号设备）      Host B（本账号设备）
   │  ① Supabase 交换候选地址与配对码
   │  ② UDP STUN Binding 互相打洞
   └───③ 复用打洞 socket 的 QUIC mTLS 直连（证书 pinning）───┘
```

数据模型：

- `User`（`auth.users`）→ 多个 `Device`（`public.devices`，以 `cert_sha256` 即 `host_id` 区分）→ 多个 `Agent`（`public.agents`，以 `device_id + agent_key` 归属到具体设备）。
- 每个 Agent 拥有独立工作目录：存储层 `onagents_storage::AgentWorkspaces`（`crates/storage/src/workspaces.rs`）将保留名 `default` 映射为原有的 `<root>/workspace.sqlite3`（旧空间无缝兼容），其余合法 id 映射为 `<root>/agents/<id>/workspace.sqlite3`（目录权限 0700、独占写租约、拒绝路径穿越）。Linux Host 主存储已通过 `workspaces.default_path()` 打开，额外独立 Agent 工作区使用同一存储 API 打开对应 Sqlite。

## 2. 免费额度说明

Supabase Free 套餐面向个人/原型场景免费（常见额度包括约 500 MB 数据库空间、每月约 5 万月活认证用户、足够本方案使用的 REST 请求量；具体数值以 Supabase 官网最新 Pricing 页面为准）。注意两点：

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
   - 方式任选：Dashboard → **SQL Editor** → 粘贴内容 → **Run**；安装 Supabase CLI 后执行 `supabase link --project-ref <项目ref>` 与 `supabase db push`；或通过 MCP `apply_migration`。
   - 当前本地与云端迁移状态：**本地 Supabase** 已应用 `0001`–`0004` 全部迁移；**云端项目 `ayfuibribjgawvkhyxpj`** 已应用 `0001`、`0002`（含 group_events check 修复），`0003` 与 `0004` 的内容也已应用到云端（通过 MCP 分步执行，SQL 等价且幂等，迁移历史版本号记录为自动时间戳；若本地 `supabase db push` 提示待应用可执行 `supabase migration repair --status applied 20261229000300 20261229000400` 对齐）。
3. 迁移共创建 11 张表并全部开启 RLS，`anon` 角色无任何表权限，`authenticated` 仅能访问本用户（`auth.uid() = user_id`）的行：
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

## 7. 中心化全局群协调器（Supabase Edge Function）

群协调器实现为独立 TypeScript 服务，代码位于 `apps/coordinator/`（详细接口、curl 示例、测试与部署说明见 `apps/coordinator/README.md`）：

- **定位**：中心化全局服务，托管于 Supabase Edge Functions（Deno 运行时）；共享群状态全部持久化在 Supabase Postgres，读取走 PostgREST / Realtime，写入走 Edge Function → `coordinator_commit` 单事务提交。
- **设备 Host 的角色**：只执行本地 Harness（Agent Loop）与设备间 P2P 互联（第 5 节的打洞 + QUIC mTLS），原文件与工作目录保留在设备本地。
- **动作能力**：建群/查群/增量同步（`group.create` / `group.list` / `group.sync`）、成员增删与 `membership_version`（`group.members.update`）、消息与因果回复（`message.send`）、任务创建与步骤 DAG 校验（`task.create`）、任务/步骤级租约认领与心跳（`task.claim` / `task.heartbeat`）、成果版本提交（`step.submit`）、用户验收或退回（`task.review`）、取消/暂停/恢复（`task.cancel` / `task.pause` / `task.resume`）、超时租约重派（`sweep` / `coordinator_sweep_expired`）以及无正文的迟到结果审计（`audit.stale_result_dropped`）。
- **本地运行与验证**：本地函数服务 `http://127.0.0.1:54321/functions/v1/coordinator`（`supabase functions serve coordinator --no-verify-jwt`），已通过 8 个 Node 单元测试、真实 Edge Runtime 端到端流程与并发认领/幂等测试。
- **云端已部署上线**：云端项目 `ayfuibribjgawvkhyxpj` 的 `0003` / `0004` 迁移已生效，Edge Function 已通过官方 CLI（`supabase functions deploy coordinator --project-ref ayfuibribjgawvkhyxpj --no-verify-jwt`）部署标准源码并处于 `ACTIVE` 状态，地址为 `https://ayfuibribjgawvkhyxpj.supabase.co/functions/v1/coordinator`（`/health` 正常）。云端真实端到端联调（跨设备任务认领/心跳/成果 v1 v2/验收、取消后迟到结果无正文审计、分页、`group_events` 直写 403、`command_id` 并发去重、跨设备任务租约互斥、SQL 超时租约重派）全部通过，测试群与测试设备已清理为零。本机已在 `~/.zshrc` 配置 `SUPABASE_ACCESS_TOKEN` 并完成 `supabase login`，后续修改代码后执行 `(cd apps/coordinator && SKIP_DB_PUSH=1 npm run deploy:cloud)` 即可重新发布。
- **Host 自动执行与超时重派已闭环**：macOS arm64 本地推理与 Host 协调器执行器（`apps/host/src/desktop/coordinator.rs`）已实现，Host 在有 `supabase-account.json` 时自动认领本机群成员的任务步骤并在本地 Harness 执行、续租和回传成果；云端已配置 SQL `pg_cron` 任务 `onagents-coordinator-sweep` 每 15 秒执行 `coordinator_sweep_expired`（纯 SQL 不存 secret）。已在客户端关闭期间实测两步任务自动执行至 `awaiting_review`、重开客户端验收为 `completed` 以及取消后不写入迟到结果。

## 4. 配置 GitHub 登录

OnAgents 只提供 GitHub 授权。GitHub OAuth App 的回调填写 `https://<项目编号>.supabase.co/auth/v1/callback`。在 Supabase Auth 的 GitHub 提供商中填写 Client ID 和 Client Secret。应用端不持有 GitHub 密钥。

在 Auth 的 URL Configuration 增加下面两个精确地址，保留原返回地址和 Site URL。

- 桌面和 Android 默认使用 `http://127.0.0.1:53682/auth/callback`，仅监听发起登录的设备自身的 IPv4 回环接口。
- Android 可选择 `dev.looopmax.onagents://auth/callback`，由单例 Activity 接收，交给客户端登录模块。

默认模式下，手机浏览器会回到手机自己的 `127.0.0.1:53682`。客户端只在本次授权期间监听这个地址，收到响应、取消或超时都会关闭监听。浏览器中的「返回 OnAgents」只唤回窗口，不传授权码。PKCE 验证信息只保存在内存中，客户端进程被回收时需重新授权。

如需支持 Android 授权途中进程被回收后通过原生回跳恢复，请先登记自定义地址并用下方 `--verify-returns` 核对实际返回路径。验证通过后，构建 APK 时追加 `--dart-define=onagents_android_loopback=false`。登录页不提供配置入口。

确认已有账号能通过 GitHub 登录，再关闭 Email 提供商。保留项目的全局注册开关，以便首次通过 GitHub 建立账号。关闭 Email 不会自动撤销历史会话。旧版未标注提供商的会话文件不能恢复，需在每台设备用 GitHub 重新登录。

当前云项目的管理脚本仅更新返回地址白名单及邮箱开关。通过安全的环境配置提供 `SUPABASE_ACCESS_TOKEN`，仅授权 `api.supabase.com`。默认只读，`--apply` 会先确认 GitHub 已启用，提交最小变更后重新读取校验。不要把管理令牌放进客户端配置或仓库。

```bash
python3 tool/configure_github_auth.py
python3 tool/configure_github_auth.py --apply
python3 tool/supabase_login.py --check
```

可另行运行 `python3 tool/configure_github_auth.py --verify-returns` 检查云项目当前实际使用的返回地址。它会通过公开 Auth 接口分别发起两次 PKCE 请求，并模拟拒绝授权，检测服务端是否把未登记的地址替换为站点首页。检查不读取管理凭据，不跟随重定向到 GitHub 或本机，不创建登录会话。通过这项检查仍需用真实账号单独验证同意授权后的登录。

桌面开发包从 `$XDG_CONFIG_HOME/onagents/supabase.json` 或 `~/.config/onagents/supabase.json` 读取以下两个公开字段。构建参数优先，移动端须在打包时提供。仅使用 Publishable Key，不要加入后台凭据。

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
   - 本端用同一个 UDP socket 先做 STUN Binding 探测公网映射地址，合并本地非回环 IPv4 候选；收到对端候选后两端并发发送 STUN Binding 探测（`punch_udp`），打洞超时预算默认 8 秒。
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

## 6. 边界与失败模式（如实说明）

- **对称型 NAT（Symmetric NAT）与严格 CGNAT**：这类 NAT 给不同目的地址分配不同源端口，仅靠 STUN 观测到的映射端口无法预测对端真实端口，UDP 打洞大概率超时。由于本方案明确不引入 TURN 中继或任何中转服务器，打洞会在预算超时（默认 8s）后放弃并记录「NAT 打洞超时，已保留局域网直连路径」，不会自动回退到第三方代理。两台设备处于同一局域网时，局域网直连始终可用，不受 NAT 类型影响。
- **公共 STUN 不可达**：`discover_stun` 在预算内收不到响应会返回空公网映射，仅保留局域网接口候选地址；跨公网因此无法发现对端公网入口，同内网仍可打洞/直连。
- **运营商/企业防火墙拦截非 47719 端口 UDP**：打洞使用临时 UDP 端口，若网络仅放行固定端口出站则无法建立。局域网原有监听端口规则不变。
- **已建立连接的 IP 迁移**：QUIC 配置禁用了连接迁移（`migration(false)`），Wi-Fi 切换到蜂窝网后需重新触发打洞；旧连接在 12 秒空闲超时后自动回收。
- **本次交付的验证范围**：SQL/RLS 已在本地 PostgreSQL 16 独立临时实例及真实 Supabase 云端项目（跨用户隔离、`anon` 拒绝）实测通过；早期版本曾验证云端账号密码登录（`sb_publishable_...` key，0600 会话写入）及带用户 token 的 `devices` 增删查；Rust 侧 token 刷新、邀请/信令 REST 通过本地有状态 HTTP mock 服务测试；自动配对与 UDP 打洞后的 QUIC mTLS 数据投递、野证书拒绝均通过本机真实 socket 测试。GitHub 授权须单独验证。尚未在两台跨公网真实 NAT 的 Host 上联调端到端打洞。
- **本机代理提示**：macOS 系统代理若指向未运行的本地代理（如 `127.0.0.1:7890`），Python `urllib` 会自动读取该代理导致 `Connection refused`（`curl` 默认不走系统代理所以正常）。可关闭系统代理，或运行登录脚本时禁用代理 opener。

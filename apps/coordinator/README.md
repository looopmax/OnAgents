# OnAgents Global Coordinator (`apps/coordinator`)

本目录保留 Supabase Edge Function v4 的 TypeScript 服务和兼容测试。下面的任务、群组、持久化信封及会话接口描述旧版。`0.6.0+26` 已移除桌面云任务执行器，私聊、群协作和会话接续由各设备的 Harness 处理，参见[当前传输路径](../../docs/supabase-account.md)。请勿用本页历史示例向线上提交任务。生产目前为 `0009`，旧版仍可写入。候选 `0010` 位于[待部署目录](../../supabase/pending/README.md)，只在隔离库验证。

## 网络探测边界

`net.whoami` 返回 HTTP 出口 IP 和服务端时间。当前 Edge Function 没有公网 UDP 监听端口，无法作为 QUIC 的 STUN Binding 端点。本目录提供[独立 UDP 服务和互通测试](stun/README.md)。桌面 Host 可独立指定 STUN 服务，继续使用原有账号信令和中继。配置、验证与部署边界见[公网候选地址与 STUN](../../docs/connectivity.md)。

## 架构与一致性模型

- **单写入方**：客户端与 Host 用普通用户 JWT 直接通过 PostgREST SELECT 读取群数据，并订阅 Supabase Realtime（`group_events`、`tasks`、`groups`、`group_members`）。对 6 张群表（`groups`、`group_members`、`group_events`、`tasks`、`task_steps`、`artifacts`）的 INSERT/UPDATE/DELETE 在迁移 `20261229000400` 中被收回，所有写操作必须经本协调器。
- **原子提交 RPC**：`CoordinatorService` 每次提交调用 Postgres `public.coordinator_commit(req jsonb)`（`security definer`，仅 `service_role` 可 EXECUTE）。该函数在一行 `groups ... for update` 行锁内依次完成：去重、版本/成员版本/发送者校验、全部 member/task/step/artifact 操作预校验、落库、`last_seq + 1` 分配与事件写入、`revision` 递增。任何预校验失败都在写入前返回 `{ok:false, code}`，不会半截提交。
- **幂等与并发**：客户端每次命令携带 `command_id`（群内唯一约束）。重复提交相同内容返回 `deduplicated: true`；同 `command_id` 不同内容返回 409 `COMMAND_CONFLICT`。任务与步骤带 `epoch`、`revision`、`attempt` 围栏（fencing）。
- **租约与故障重派**：任务级认领（`task.claim` 无 `step_id`）或步骤级租约（带 `step_id`，允许多台设备并行执行不同步骤）。执行方周期发送 `task.heartbeat`（不刷 `revision`、不写事件流）。租约过期后由 `coordinator_sweep_expired`（或 `action: "sweep"`，仅 service token）将任务重置回 `queued`、`epoch + 1` 并复制新 epoch 步骤、追加 `task.requeued` 事件；旧持有者的迟到提交只记录无正文的 `audit.stale_result_dropped` 审计事件，不覆盖成果。
- **成果版本与验收**：`step.submit` 提交成果自动生成 `artifact` 新版本（`version = max+1`、`parent_version`），所有当前 epoch 步骤完成后任务进入 `awaiting_review`；仅用户可调用 `task.review`（`accept` 校验 `artifact_version` 与 `revision` 后转 `completed`，`request_changes` bump epoch 重开步骤）。成员被移除时，其名下未终结任务自动暂停并递增 `membership_version`。

## 运行时与为什么代码里同时看到 Node / Bun / Deno

- **托管环境固定是 Deno**：Supabase 云端托管 Edge Functions 只支持 Deno 运行时（Bun 不能作为 Supabase 托管运行时）。
- **零外部依赖、只用标准 Web API**：`src/` 只依赖 `fetch`、`Request`、`Response` 和标准 TypeScript，运行时从 `Deno.env` 或 `process.env` 读取 `SUPABASE_URL`、`SUPABASE_SERVICE_ROLE_KEY`（Edge Runtime 自动注入，无需手动配置 secret）。
- **本地用 Node 25 测试、用 Bun 打包**：Node 25 原生支持 type-stripping 直接跑 `.ts` 单测（`npm test`）；本机若需单文件产物可用 `bun build src/index.ts --target=browser --minify`。代码行为与运行时无关。
- **`verify_jwt = false`**：Supabase 网关默认 JWT 校验会拒绝新版非对称/ publishable key 体系的自定义校验路径，因此在 `supabase/config.jsonc` 中设为 `verify_jwt: false`，由 `src/http.ts` 在函数内部用 `fetch(${SUPABASE_URL}/auth/v1/user)` 校验每个用户 Bearer token；只有等于 `SUPABASE_SERVICE_ROLE_KEY` 的 token 才拥有 `sweep` 等系统权限。`coordinator_commit` / `coordinator_sweep_expired` 两个 RPC 本身也只授予 `service_role`。

## 目录与同步

源码在 `apps/coordinator/src/`（扁平相对导入 `./xxx.ts`）：

- `types.ts`、`store.ts`（`GroupStore` 接口与 PostgREST/RPC 实现 `HttpGroupStore`）
- `service.ts`（动作入口、重试循环、分页 `group.sync`）
- `decide.ts` 分发到 `decide_common.ts`、`decide_group.ts`、`decide_dispatch.ts`、`decide_result.ts`、`decide_review.ts`
- `http.ts`（CORS、`GET /health`、POST 鉴权）、`index.ts`（Deno.serve 入口）

`supabase/functions/coordinator/` 是同步产物（**不要直接改**），修改 `src/` 后运行：

```bash
cd apps/coordinator
npm test          # node --test tests/*.test.ts（8 个测试）
npm run sync      # 复制 src/*.ts 到 supabase/functions/coordinator/
```

## 本地运行

前置：Docker 运行中，已 `supabase start --yes`（本地 API `http://127.0.0.1:54321`）。

```bash
# 项目根目录执行（--no-verify-jwt 与 config.jsonc 对应；热重载挂载 supabase/functions）
supabase functions serve coordinator --no-verify-jwt --yes
# 函数地址：http://127.0.0.1:54321/functions/v1/coordinator
# 健康检查：curl http://127.0.0.1:54321/functions/v1/coordinator/health
```

## 云端部署

使用仓库根目录下的 [发布工具](../../tool/rollout_supabase.py) 更新现有项目 `ayfuibribjgawvkhyxpj`。工具只向 `api.supabase.com` 发送管理凭据，拒绝重定向。账户、客户端、编译流程和测试不需要管理令牌。

### 预检与发布

1. 通过受保护的环境配置临时注入 `SUPABASE_ACCESS_TOKEN`。仅给目标项目读写迁移、读取数据库结构与备份、读写 Auth 配置及 Edge Functions 所需权限。发布完成后移除并撤销临时授权。不要放入 shell 启动文件。
2. 在 `~/.config/onagents/supabase.json`（或 `$XDG_CONFIG_HOME/onagents/supabase.json`）指定目标项目地址和 publishable key。客户端配置与管理凭据分开。
3. 以下命令应先在不携带管理令牌的构建环境运行。使用 Node.js 24、Python 3.11+ 和 PostgreSQL 17，PG 工具可通过 `PG_BIN` 指定。

```bash
(cd apps/coordinator && npm run sync && npm run check:sync && npm test)
python3 tool/test_supabase_rls.py
python3 tool/test_rollout_supabase.py
```

4. 在带管理权限的发布环境先运行只读计划。核对目标、备份和变更范围，确认没有遗漏恢复步骤，再单独执行发布命令。

```bash
python3 tool/rollout_supabase.py
# 按需发布。目录必须在仓库以外且尚未创建。
python3 tool/rollout_supabase.py --apply --snapshot-dir "$HOME/onagents-backups/$(date -u +%Y%m%dT%H%M%SZ)"
python3 tool/rollout_supabase.py --verify
python3 tool/supabase_login.py --check
python3 tool/configure_github_auth.py --verify-returns
```

在 `apps/coordinator` 中也可用 `npm run plan:cloud` 与 `npm run verify:cloud` 只读检查。默认项目的 `npm run deploy:cloud` 使用上述定向发布流程，必要时在 `$HOME/onagents-backups` 生成结构快照。单独指定其他项目或设置 `SKIP_DB_PUSH=1` 仍沿用原有 Supabase CLI 流程，不用于本次复核。

旧项目的 `0003` 和 `0004` 曾拆分发布。通过 [系统目录查询](../../tool/supabase_rollout.sql) 同时核对权限、策略、函数体、约束和迁移记录，版本号由管理 API 分配。只应用尚未执行且前置条件完整的 `0006` 至 `0009`。发现历史和实际结构冲突时先调查，不自动修复迁移记录。全新项目须先按[迁移清单](../../docs/supabase-account.md)初始化。

授权白名单保留旧值，确认两条返回地址有效后再迁移。管理 API 每次提交一项迁移。每项完成后重新读取结构。协调器只上传与源码完全一致的 16 个 TypeScript 文件，禁用网关旧版 JWT 校验，由函数逐请求向 Auth 核实用户和 GitHub 来源。新建版本后比对 `/health` 的 `build` 和本地源码 SHA-256，最后关闭 Email。发布器在边缘节点传播期间只重查函数和登录状态，不重发写请求。`--verify` 在配置和版本一致后还会测试两条拒绝授权回调。若复查失败，先运行只读 `--verify`，确认缺失项后再重试。不要在网络超时后盲目重复发布。

### 恢复与验证

发布前确认可用的完整备份。没有可见托管备份时，这三项结构迁移允许用 `--snapshot-dir` 保留原有函数、设备策略和迁移记录。该目录不含用户数据。另在私有目录保存原函数源包、版本、回调名单和提供商开关。不要导出完整 Auth 配置。先在隔离库演练还原和重新升级。

排障时先读取现有结构、函数版本、错误码和公开登录设置。优先修复并前滚，保留已写入的活动列和 GitHub 会话限制。回退函数前须确认旧版提供等价的身份和权限校验。不要自动恢复开放邮箱的历史配置。

本轮生产版本和仍待实机验证的部分见[发布记录](../../docs/release.md#账号与服务)。编译时 `npm run sync` 自动计算指纹。`npm run check:sync` 不改文件，镜像或指纹过期时返回非零。

## API 调用方式

所有业务请求（除 `/health`）：

- 方法：`POST`，路径为函数根路径 `/`
- 头：`Authorization: Bearer <用户 access_token>`、`apikey: <sb_publishable_...>`、`Content-Type: application/json`
- 通用字段：`action`、`group_id`、`command_id`（强烈建议每次写命令带唯一值）

动作一览（`sender_kind` 为 `user` 或 `agent`；`agent` 发送需带 `device_id`（`sender_device_id`）且该设备活跃、`agents` 表中存在对应 `agent_key`、`group_members` 中该 Agent 活跃且 `host_device_id` 匹配）：

| action | 调用方 | 关键参数 |
|---|---|---|
| `group.create` | user | `name`, `lead_agent_id?` |
| `group.list` | user | 无 |
| `group.sync` | user | `after_seq?`, `limit?`（返回事件、任务、成员与 `next_after_seq` / `has_more`） |
| `group.members.update` | user | `ops: [{op: "upsert"|"remove", agent_id, host_device_id?, duty?}]` |
| `message.send` | user/agent | `kind`（user 须 `user.*` 且非系统保留前缀；agent 须 `agent.*`）、`body`、`to?`、`reply_to?`、`task_id?` |
| `task.create` | user | `task_id`, `goal`, `acceptance?`, `assignee_agent_id?`, `steps: [{step_id, assignee_agent_id, depends_on?}]`（校验 DAG 无环） |
| `task.claim` | user/agent | `task_id`, `lease_ttl_ms?`, `step_id?`（不带为任务级认领并自动下发 `step.assign` 事件） |
| `task.heartbeat` | user/agent | `task_id`, `lease_ttl_ms?`, `step_id?` |
| `step.submit` | user/agent | `task_id`, `step_id`, `epoch`, `result`, `artifact: {artifact_id, title, content_hash, uri, ...}` |
| `task.review` | user | `task_id`, `decision: "accept"|"request_changes"`, `artifact_version?`, `expected_revision?` |
| `task.cancel` | user | `task_id`, `reason?` |
| `task.pause` / `task.resume` | user | `task_id` |
| `sweep` | service_role token | `limit?` |

读取最新状态：可直接 PostgREST `GET /rest/v1/tasks?group_id=eq.<gid>`（带用户 JWT）或用 `group.sync` 游标拉事件。

## 云端定时 sweep（租约超时重派）

协调器不会在无请求时自动唤醒，需要定时触发 `sweep`（每 15–30 秒一次即可）。在 Supabase Dashboard → SQL Editor 用 **service_role**（可在 Project Settings → API Keys 查看，**不要写进客户端代码或本仓库**）配置 `pg_cron` + `pg_net`：

```sql
create extension if not exists pg_cron;
create extension if not exists pg_net;
select cron.schedule(
  'coordinator-sweep',
  '*/15 * * * *',
  $$
  select net.http_post(
    url := 'https://ayfuibribjgawvkhyxpj.supabase.co/functions/v1/coordinator',
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer <SERVICE_ROLE_KEY>'),
    body := '{"action":"sweep","limit":100}'::jsonb
  );
  $$
);
```

若暂时不配置 Cron，也可直接定时在数据库执行 `select public.coordinator_sweep_expired(100);`（效果相同，但不经过 HTTP）。

## 已实现边界与当前状态

- 2026-12-30 的生产复核确认 `0009` 对应结构、14 张表的限制性策略、协调器 v4 及两个登录回调。历史版本曾验证任务认领、成果、验收、分页和命令去重。v4 的双真机授权与跨网验收单独跟踪。
- **设备 Host 协调器自动执行循环已实现**（`apps/host/src/desktop/coordinator.rs`）：本机数据目录存在 `supabase-account.json` 时自动启用。Host 通过 `AccountSync` 内的单一会话持有者的 Bridge 请求访问协调器（共享 token 刷新，不另起并发会话），按以下流程工作：
  - 自动从云端 `devices` 查到本机证书对应的 `device_id`（UUID），轮询 `group.list` / `group.sync` 找到 `host_device_id` 为本机成员名下的可执行步骤（依赖按后端语义接受 `submitted` / `completed`）。
  - 在本机模型 Ready 且 Harness 排他计算槽空闲时调用 `task.claim` 认领步骤租约（失败按 15 秒冷却退避；超时重试复用同一 `command_id` 保证幂等）。
  - 通过本地 Harness 的隔离执行通道（`begin_text` / `end_text`，与本地工作台、P2P 直连共享同一推理槽，不污染本机工作台历史）真实运行本地 GGUF 模型；期间每 20 秒同时续任务级与步骤级租约，避免跨步骤间隙被 `sweep` 误回收。
  - 执行完成后 `step.submit` 回传真实正文到 `result.text` 并为任务成果递增 `version`（步骤全部提交后任务自动进入 `awaiting_review`）；提交网络重试使用同一个 `command_id`。
  - 若任务被取消、暂停、`epoch` 变化、步骤持有者变更或步骤租约返回 `LEASE_LOST`，立即中止本地推理进程且不写入迟到结果；本地推理出错则不伪造成功，交由租约到期后由 `sweep` 重派新 epoch。
- **云端已启用 SQL `pg_cron` 定时过期重派**：定时任务名 `onagents-coordinator-sweep`，每 15 秒直接在数据库内执行 `select public.coordinator_sweep_expired(100);`（`pg_cron 1.6.4`，纯 SQL、无需在 cron 中存 `service_role` secret，已确认 `job_run_details` 状态 `succeeded`）。如需停用：`select cron.unschedule('onagents-coordinator-sweep');`。因此上文 HTTP `pg_cron + pg_net` 方式属于备选方案，不需要与当前 SQL 任务重复配置。
- **Apple Silicon（macOS arm64）本地推理已启用并实测**：构建时加 `HOST_FEATURES=inference`（`tool/build_macos.sh --release`），模型文件为 `Qwen3-1.7B-Q4_K_M.gguf`（约 1.107 GB，固定 SHA-256 `b139949c...` 校验后放入 Host 数据目录即变为 `READY`）。macOS 加载模型使用同目录临时硬链接固定已验证 inode（不依赖 Linux `/proc/self/fd`），模型推理仍在独立 `--inference-worker` 子进程执行。
- 仍未覆盖的范围（如实说明）：
  - 跨**不同账号用户**组群不支持（当前 RLS 与协调器均按同一 `user_id` 隔离，仅支持同一账号多设备多 Agent）。
  - 任务验收仍由用户执行（Host 只把任务推进到 `awaiting_review`，最终 `task.review` `accept` 由客户端触发，Host 不自我批准）。
  - 跨设备**源文件正文**仍留在各设备本地，协调器只存成果正文（步骤 `result` JSON 内）与成果版本元数据；原文件路径授权读取需走已有的 P2P QUIC mTLS 通道与文件 Grant（尚未接入协调器调度）。文件路径中填在 `artifact.uri` 的位置当前由客户端/协调器自行解释。

## 模型接口配置（OpenAI 协议）

协调器任务本身不关心模型类型：Host 端执行器通过 Harness 执行步骤，因此只要在 UI「模型设置」页配置并保存 OpenAI 兼容接口（`model-provider.json`），协调器步骤就会用该 OpenAI 接口生成结果，不需要本地 GGUF。详见 `apps/host/README.md` 的「模型提供方配置」。

补充：Host 的 OpenAI 调用与设置页「测试接口连接」均使用 `stream: true` SSE 流式请求并组装完整正文后回传 `step.submit`。


## 新增轻量动作：whoami、E2E 信封中继与 Session 增量同步（迁移 `20261229000500`）

- `net.whoami`：返回调用方公网 IP（`x-forwarded-for` 首段，校验 IP 格式），供 Host 在无第三方 STUN 时获取公网候选 IP（缓存约 25 分钟）。
- `relay.push` / `relay.pull`：账号内设备间加密信封存储与拉取。`envelope_id` 在 `(user_id, from_device_id, envelope_id)` 上幂等；双方设备须归属当前用户且未撤销；`payload_b64` 由客户端端到端加密（函数不持密钥），TTL 5~300 秒并异步清理过期行。
- `session.push` / `session.pull`：设备本地 SQLite session 的增量上传与拉取。要求 `device_id` 与每个 session 的 `origin_device_id` 一致（仅主写设备可推自己的会话），事件按 `(user_id, session_uid, seq)` 幂等写入，单次最多 50 个 session / 5000 条事件（内部按 500 条分批 upsert/insert）；`session.pull` 以 `agent_session_events.id` 作游标。

省免费额度约定：客户端轮询（含 Host 后台轮询）应直接用 PostgREST GET 读这三张表（已授予 `authenticated` 本人 RLS `SELECT`，直写仍禁止），不要把 `relay.pull` 或 `group.list` 当高频轮询入口，也不要长开 `wait_ms` 长轮询（会消耗函数运行时长配额）。详见 `docs/supabase-account.md` 第 2 节与第 8 节。


### 迁移 `20261229000600_step_leases_and_device_revocation.sql`（步骤租约与防撤销复活）

- `devices_update_own` 收紧：`authenticated` 只能更新 `revoked_at is null` 且更新后仍为 NULL 的本机行；被撤销设备无法再自助清 `revoked_at`（`service_role` 撤销不受限）。
- `coordinator_sweep_expired`（原有 `pg_cron` 每 15 秒调用的同一个 SQL 函数，零新增 Edge Function 调用）：新增步骤级过期租约回收——任务租约仍有效时，把 `assigned`/`running` 且 `lease_expires_at` 已过期的步骤原地重置为 `pending`、`attempt+1`、清空持有者（写 `task.step_lease_expired` 审计事件），旧持有者的迟到提交按旧 `attempt` 被隔离。
- `step.submit` 拒绝已过期的步骤/任务租约（`409 LEASE_EXPIRED`）；`task.heartbeat` 校验当前活跃成员身份且只续 `running` 未过期租约；`task.pause` 与成员移除重置受影响的运行步骤租约；`listTasks`/`listSteps`/`listArtifacts` 按 1000 条分页取全；`STEP_CONFLICT` 纳入可重试冲突；`task.review` 幂等区分 `decision`。

## 设备活动状态

`0008` 为 `devices` 添加可选上报的 `activity` 和 `activity_at`。四种状态为 `unknown`、`idle`、`busy`、`suspending`。时间必须对应当前心跳才会被客户端采用。不会新增授权路径。旧版服务缺少两列时，桌面和移动端继续使用原有设备目录。见[设备状态说明](../../docs/devices.md#如何判断远端状态)。

## GitHub 会话验证

`0007` 在 14 张表上增加 `AS RESTRICTIVE` 策略，与原有的归属、权限和设备撤销检查同时生效。只放行当前用户的 GitHub OAuth 会话。检查使用 Supabase 签发的 `app_metadata` 和 `amr`，不接受用户可编辑的 `user_metadata`、请求体中的 `user_id` 或仅有账号绑定的密码会话。允许同时绑定邮箱和 GitHub 的账号通过 GitHub 授权，并保留双重验证。其他 OAuth 提供方混用、匿名会话、第三方 OAuth 客户端和缺失认证方法都被拒绝。

所有普通协调请求先把同一 Bearer 令牌交给 Supabase Auth 验证。验证成功后才读取令牌中的登录方式，同时检查当前用户的绑定和令牌主体。认证和数据库请求禁止重定向，设有超时。会话不符合策略返回 `403 GITHUB_REQUIRED`，此时不能通过重试写入数据。

发布前确认 GitHub 为唯一外部提供方，关闭邮箱登录并核对两条回调地址。先在测试项目使用真实账号检查 GitHub 登录、刷新后再次读取目录、群聊、撤销和退出，再上线数据库迁移与协调器。仅更新客户端不能替代服务端检查。`0007` 会拒绝不带 `oauth` 认证记录的旧会话，这些设备需要重新登录。

```sh
python3 tool/test_supabase_rls.py
node --test apps/coordinator/tests/*.test.ts
node apps/coordinator/scripts/sync-function.mjs
diff -qr apps/coordinator/src supabase/functions/coordinator
python3 tool/supabase_login.py --check
python3 tool/configure_github_auth.py --verify-returns
```

数据库测试需要本机 `initdb`、`pg_ctl` 和 `psql`，可设置 `PG_BIN`。最后两项只检查线上公开配置与拒绝授权后的返回路径，不能代替双设备实测。

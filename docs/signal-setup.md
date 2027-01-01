# 私有信令通知和在线状态

> 历史记录。新版同账号消息使用[共享 Rust iroh 通道](network-map.html#iroh)，无需配置 MQTT 或 Realtime。下文原有配对机制仍适用于桌面空间成员。

同一 Supabase 账号下的设备订阅私有频道 `oa-signal:<用户 UUID>`。频道用于唤醒接收设备和交换 Presence。信令内容仍通过受 RLS 保护的 `public.punch_signals` 表读取。

```mermaid
sequenceDiagram
    participant A as 发送设备
    participant DB as PostgreSQL
    participant RT as 私有 Realtime 频道
    participant B as 接收设备
    B->>DB: 查询 onagents_signal_ready()
    B->>RT: 用有效用户会话加入并发布 Presence
    A->>DB: 插入 punch_signals
    DB->>RT: AFTER INSERT 调用 realtime.send
    RT-->>B: signal 事件，仅携带 to_cert
    B->>DB: 匹配本机证书后拉取信令
    Note over DB,B: 漏收时仍可查询已提交的信令行
```

## 安装与核验

1. 确认项目已安装 Supabase Realtime，`realtime.messages` 开启 RLS，`authenticated` 有 schema USAGE 和表级 SELECT、INSERT 权限。先完成[已有账号迁移](supabase-account.md#3-创建项目并应用-sql)，包括邮箱、Apple 和已撤销会话的校验。
2. 在仓库根目录运行 `python3.12 tool/rollout_supabase.py` 只读核对迁移计划。该工具使用管理令牌，目标为脚本绑定的 OnAgents 项目。检查计划是否还包含其他迁移、认证配置或协调器发布。仅在已授权发布、具备备份且核对全部变更后使用 `--apply`，随后以 `--verify` 复核。独立开发项目按序执行[本次迁移](../supabase/migrations/20270101000300_private_signal_notifications.sql)。
3. 使用正常登录取得的用户 JWT，向 `/rest/v1/rpc/onagents_signal_ready` 发送 POST，正文为 `{}`。有效会话和启用中的目标触发器应返回 `true`。返回 `false`、接口不存在或私有频道加入失败时保留轮询。此检查无法证明 WebSocket 已加入或消息已送达。
4. 两台设备用同一账号，设置 `private: true` 并传入用户访问令牌。先建立连接，再触发一次信令写入。检查对方能看到 Presence、收到 `signal` 并拉取对应记录。用不同账号再次订阅原频道应被拒绝。断开 Realtime 后确认仍能拉取信令，重连后重新验证。

## 权限与故障处理

- [Realtime 授权](https://supabase.com/docs/guides/realtime/authorization)同时校验请求频道、消息行的 topic、`auth.uid()` 和已有账号会话。只允许同账号读取 Broadcast 和 Presence，客户端仅可发布 Presence。Presence 内容由客户端提供，不能作为设备身份或执行权限凭据。
- 触发器调用 [realtime.send](https://supabase.com/docs/guides/realtime/broadcast#broadcast-from-the-database)，只传 `{"to_cert":"<接收方证书指纹>"}`。服务端可能自动附加消息 ID。不要广播信令正文、地址、密钥或 JWT。此频道必须私有，迁移不更改项目全局公共频道设置，避免影响其他业务频道。
- 广播失败时保留原信令写入。检查 Realtime 服务日志、当天消息分区和订阅授权。需要临时停用通知时，可由有权限的管理员禁用 `public.punch_signals` 上的 `onagents_notify_signal` 触发器，确认就绪 RPC 返回 `false`。恢复后启用触发器并重新连接。
- 离线回归执行 `python3.12 tool/test_supabase_rls.py` 和 `(cd tool && python3.12 -m unittest test_rollout_supabase test_device_only)`。测试运行独立 PostgreSQL 实例，以本地函数模拟 Realtime 边界。真实 Realtime 订阅和双设备收发需单独验收。

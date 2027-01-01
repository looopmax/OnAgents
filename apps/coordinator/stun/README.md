# Coordinator UDP 地址发现

桌面 Host 使用与打洞相同的 UDP 套接字发送 Binding 请求。这个独立进程只返回它看到的源 IPv4 和端口。现有 HTTP 协调器、Supabase 认证和 Realtime 继续独立工作。无需数据库或服务密钥。

## 本机复验

从仓库根目录执行，使用 Node 24 和本项目的 Rust 工具链。

```sh
cd apps/coordinator
node --test tests/stun.test.ts
npm run check:stun
npm run check:sync
```

第二条命令使用操作系统分配的回环端口启动真实 UDP 服务，调用 Rust Host 的发现逻辑，比较映射与发包套接字的端口，然后关闭服务。第三条检查 Edge Function 发布文件与 HTTP 协调器一致，UDP 服务不打包到 Edge Function。

## 部署

在具有稳定公网 IPv4 和 UDP 入站能力的主机上，以非特权用户运行。只需 Node 24 和本目录的两个 TypeScript 文件。默认监听 127.0.0.1:3478，仅供本机使用。需要对其他设备提供服务时显式选择可达接口，例如在独立网络命名空间中运行以下命令。

```sh
STUN_BIND=0.0.0.0 STUN_PORT=3478 node main.ts
```

防火墙仅向获准的来源开放选定 UDP 端口，确认转发时保留原始源地址。HTTP 反向代理无法转发该流量。用进程管理器监控退出状态，SIGTERM 可停止服务。启动时不会联系外部服务或记录用户地址。

## 桌面 Host 配置

在两端实际运行的 Host 环境中配置 `ONAGENTS_STUN_SERVERS`，重启 Host 后生效。GUI 启动的应用可能不会继承终端变量。

| 环境变量 | 行为 |
| --- | --- |
| 未设置 | HTTPS 项目默认并发查询 `stun.cloudflare.com:3478`、`stun3.l.google.com:19302`、`stun.miwifi.com:3478`。本机 HTTP 测试项目不自动查询公网节点 |
| 设置为空字符串 | 禁用 STUN 映射发现，保留其他连接候选和 Realtime 中继 |
| 设置自定义列表 | 完全替换默认值。使用逗号分隔的 DNS 名或 IPv4 加端口，忽略空项，最多取前 8 项，不加 URL 协议头 |

```sh
# 恢复默认节点
unset ONAGENTS_STUN_SERVERS
# 禁用发现
export ONAGENTS_STUN_SERVERS=''
# 使用上文启动的本机服务
export ONAGENTS_STUN_SERVERS='127.0.0.1:3478'
```

STUN 服务器能看到请求的公网源 IP 和 UDP 端口。Binding 请求不含登录凭据、消息或任务内容。已知公共节点被系统 DNS 解析到 198.18.0.0/15 时，Host 会尝试通过 AliDNS DoH 解析这些公共域名。自建服务应使用可信的地址。

## 验收边界

- 只处理 OnAgents 发出的 20 字节无属性 IPv4 Binding 请求，回复 32 字节的 XOR-MAPPED-ADDRESS。不提供 TURN、账号认证或通用 ICE 服务。
- 单进程每秒每个源 IPv4 最多回复 20 次，总计最多 500 次。共享公网出口的设备共用限额。服务没有客户端鉴权，公网部署还应在入口限制流量和来源。
- 用不同宽带下的两台实体机复验，先检查双方映射，再核对 QUIC 回执和实际任务交付。阻断直连后，应核实 Realtime 回退及恢复后的重复投递情况。仅见本地回环结果或设备心跳时不能判定跨网可达。

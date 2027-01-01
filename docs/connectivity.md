# 不租服务器，设备怎样互联

> 历史记录。新版同账号消息使用[共享 Rust iroh 通道](network-map.html#iroh)，无需配置 MQTT 或 Realtime。下文原有配对机制仍适用于桌面空间成员。

[查看双设备交互架构图](network-map.html) · [地址发现](network-map.html#discovery) · [QUIC 直连](network-map.html#quic) · [加密中继](network-map.html#relay)

**同账号工作台**　Linux 和 Android 都用 GitHub 登录，首次登录和冷启动恢复通过 Supabase Auth 核验，无需自己运维服务器。账号服务保存设备目录和配对信令。私聊、群任务、接续请求只在双方在线时通过 Realtime 加密转发。对端离线时，已发送的内容仅在发送设备排队。手机作为控制端时请保持前台。两端若从不同时在线，消息无法送达。详见[账号和转发规则](supabase-account.md)。

## 同账号信令与恢复

```mermaid
flowchart LR
  A[发送端] --> B[(punch_signals)]
  B -->|私有 Broadcast 唤醒| C[接收端]
  C -->|认证读取与补查| B
  P[Presence 变化] -->|刷新提示| D[账号设备目录]
  C -->|核验候选与设备| Q[尝试 QUIC]
```

[数据库迁移](../supabase/migrations/20270101000300_private_signal_notifications.sql)启用后，桌面 Host 每分钟检查一次触发器是否可用。每个 Host 增加一个独立私有 WebSocket，原有业务频道继续负责加密转发。广播只携带目标证书指纹。Presence 只提示刷新设备目录，权限仍由账号会话和目录决定，保留周期心跳。

默认收信策略如下。首次加入和重连后补查，连续唤醒最短间隔 300 毫秒。推送健康时，等待配对或有待连接设备每 5 秒补查，空闲时每 15 秒补查，留出 30 秒信令有效期内的重试机会。未迁移、频道断开或读取失败时恢复每 2 秒轮询。发送邀约独立调度。暂停时释放私有订阅。默认链路无需 MQTT 或 TURN。桌面端可配置[EMQX 唤醒试点](mqtt.md)，成功订阅时替代私有信令 WebSocket。

## 公网候选地址与 STUN

```mermaid
flowchart LR
  H[桌面 Host 的 UDP 套接字] -->|Binding 请求| S[可选的独立 STUN 服务]
  S -->|观察到的公网 IP 和端口| H
  H --> C[账号信令交换候选地址]
  W[Coordinator 的 net.whoami] -->|HTTP 出口 IP 加本地端口推测| C
  C --> Q[双方 UDP 探测与 QUIC 握手]
  Q -->|未取得回执| R[Realtime 中继]
  Q -->|收到有效回执| D[确认直连]
```

现有 [Coordinator](../apps/coordinator/src/http.ts) 作为 [Supabase Edge Function](https://supabase.com/docs/guides/functions) 接收 HTTP 请求。它无法观察客户端 UDP 源端口。仓库已提供[独立 UDP 服务及部署说明](../apps/coordinator/stun/README.md)，实现 [STUN Binding](https://www.rfc-editor.org/rfc/rfc8489.html) 的 IPv4 无属性请求子集。公网使用需单独部署。只做映射发现不需要 TURN。映射成功也不能保证目标网络允许直连。

桌面 Host 可通过环境变量 `ONAGENTS_STUN_SERVERS` 指定逗号分隔的可信 `host:port` 列表，最多 8 项，当前只发现 IPv4 映射。HTTPS 项目默认并发查询 `stun.cloudflare.com:3478`、`stun3.l.google.com:19302`、`stun.miwifi.com:3478`。显式设为空字符串可关闭，非空配置完全替换默认列表。本地 HTTP 测试项目默认关闭。配置应传给实际运行的 Host 进程，重启前先确认没有正在执行或待审批的任务。STUN 端点将看到请求的公网源地址。无需向其发送账号凭据或会话内容。

[握手逻辑](../crates/network/src/sync/mail.rs) 在打洞使用的套接字上收集候选。[候选生成](../crates/network/src/sync.rs) 优先使用 STUN 实测映射，保留 HTTP 出口 IP 与本地端口组合以及局域网候选。DNS 查询与响应共享超时预算。

本地复验用 `cargo test -p onagents-network actual_udp_mapping_precedes_http_port_guess`。测试在回环 UDP 上传输真实报文，用合成映射模拟端口重排。跨宽带验收需另记录双方 Host 版本、映射结果、QUIC 是否建立、任务回执及中继回退。没有回执时不能仅凭心跳判定可达。

## 开发环境的公共 STUN 实测

本机 macOS 单网络，使用 Host 的 UDP 绑定和发现函数，单轮预算 2 秒。系统 DNS 将候选域名解析为非公网地址。现在仅在已知公共节点返回 198.18.0.0/15 时使用项目已有的 AliDNS DoH 查询。自定义域名不进入这个外部解析分支。STUN 运营方能看到请求的公网源地址和端口。

```text
三轮中取得公网映射的次数（reuse）
小米、Google stun3、Google stun4    ███ 3/3
Cloudflare、Google 主站、stun1     ██░ 2/3
Google stun2                       █░░ 1/3
腾讯、阿里、BlackBerry、stunprotocol ░░░ 0/3
```

[原始样本](stun-samples.csv)中 before 是三个节点的原始系统解析，after 为独立 DoH 客户端，reuse 复用 HTTP 连接，combined 每轮用同一套接字并发查询小米、Google stun3 和 Cloudflare。每轮之间重新绑定套接字。三轮 combined 均取得一个去重后的公网映射，耗时 345、219、236 ms，均未保留本机端口。耗时包含 DNS、等待其他地址及超时，不能作为单包 RTT。没有映射可能是解析失败或未收到有效回包。样本无法证明每个服务器均有应答、NAT 类型或另一台设备可达。

从仓库根目录按需复验，移除 `--combined` 可分节点测量。

```sh
cargo run --locked -p onagents-network --example stun_public -- --combined stun.miwifi.com:3478 stun3.l.google.com:19302 stun.cloudflare.com:3478
```

## 设备有心跳但探测超时

1. 核对两端 Host 版本、设备目录、同步暂停状态和对端中继公钥。设备心跳通过 HTTP 上报，不能证明对端加入了 Realtime。
2. 各端读取本机同步状态的 `live_state` 和 `direct_ready_devices`。无直连时，仍需单独检查双方 WebSocket 连接。
3. 触发一次只读设备探测，比较前后的 `relay_sent`、`relay_received` 和 `confirmed_routes`。发送确认计数为零只能说明未收到相应确认，不能证明没有发包。路径记录为最近 30 秒内该设备的确认，不能替代当前请求的业务回复。
4. 若收到传输回执但没有设备信息，检查两端时钟及业务消息有效期。只读设备名请求和匹配的只读回复允许最多 5 秒提前量。已过期消息、修改设备名操作及本机等待时限沿用原校验。

## 如何使用

1. 在执行电脑登录 GitHub，创建智能体并确认模型可用。
2. 另一台设备登录同一账号，在工作台选择可见的智能体私聊，或建群并提交目标。
3. 发现设备不会开放资料或模型管理权限。需要访问时在所属设备逐项授权。

账号目录中断时可在有效登录会话内查看本地历史、编辑草稿。目录恢复后重新核对身份与在线状态。详见[网络边界](supabase-account.md)和[设备状态](devices.md)。

## 历史验证（Linux 个人空间已退役）

以下历史记录不代表同账号工作台支持离线投递。

0.6.0 用[三进程直连测试](delivery.md#如何复验)验证了只阻断 B 到 C 时不改由 A 中转、重新连接续投、执行与回传分开确认，以及接收端重启后私有草稿恢复。

0.5.0 的三个独立 Linux Host 在无外网、无默认路由和没有专用组播路由的虚拟局域网内完成配对，覆盖管理设备与成员重启、原 IP 被替换、管理设备换址、暂停和撤销。另以 Flutter 界面驱动相同的隔离环境完成关联与移除。步骤及未覆盖范围见[多 Host 验证](hosts.md#如何复验)。

0.4 的两个 Linux Harness 已通过一对隔离的虚拟网卡[互相发现](screenshots/devices-nearby.png)。各自使用独立的数据库和网络命名空间，无外网路由。测试覆盖关闭发现、对方条目过期和再次加入。设备仍处于未配对状态。验证条件和限制见[验证记录](foundation-results.md)。

M0 仅用合成周记和内存状态验证交互。Linux 与 Android 模拟器可以通过开发机上的测试 WSS 服务交接同一份任务，详见[实测记录](m0-results.md)与[复现步骤](../examples/demo/README.md)。该实验用回环地址和模拟器端口映射。真实扫码配对、mDNS、Host 之间的 QUIC、离线持久化与跨网穿透均未在此实验中验证。

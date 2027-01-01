# OnAgents 桌面 MQTT 信令试点

> 历史记录。新版同账号消息使用[共享 Rust iroh 通道](network-map.html#iroh)，无需配置 MQTT 或 Realtime。下文原有配对机制仍适用于桌面空间成员。

[亚太 Serverless 实例](https://cloud-intl.emqx.com/console/deployments/t9810f1c/overview) · [交互架构图](network-map.html#iroh) · [Supabase 信令](signal-setup.md)

2027-01-01 在 OnAgents 项目创建 `onagents-signal`。控制台显示 Running，Spend Limit 为 $0.00。每月包含 100 万会话分钟和 1 GB 流量，免费额度耗尽时实例会暂停。公网测试使用同一台 Mac 上的两个独立测试身份。真实用户设备尚未切换。

```mermaid
sequenceDiagram
    participant A as 桌面 A
    participant S as Supabase
    participant M as EMQX
    participant B as 桌面 B
    B->>M: MQTT/TLS 8883 订阅 B 的精确主题
    M-->>B: SUBACK QoS 1
    B->>S: 补查有效信令
    A->>S: 写入打洞候选
    S-->>A: 写入成功
    A->>M: 非保留 wake
    M-->>B: wake
    B->>S: 按证书和有效期认证读取
    alt MQTT 断开
        B->>S: 恢复私有频道就绪检查及轮询
    end
```

## 传输边界

默认继续使用 Supabase。仅当 MQTT 订阅成功时，桌面 Host 才释放私有信令 WebSocket。数据库触发器仍为其他设备发送 Broadcast。独立的业务中继 WebSocket 始终保留。启用 MQTT 时，设备目录使用 15 秒心跳，不再接收该私有频道的 Presence 刷新提示。iPhone 新版可通过设置 → 设备 → 导入 MQTT 凭据选择本机专用 JSON。删除凭据可回退。iOS 仅接受上方实例并核对账号、证书、文件类型与权限，配置存放于沙箱账号目录。Android 暂未接入 MQTT。

只发送固定的 `{"event":"wake"}`，QoS 1，retain=false。主题包含随机命名空间和目标设备证书指纹，Broker 可见这些标识、连接地址和时序。邀请、IP 候选、任务内容、账号 JWT 和私钥均不进入 MQTT 消息。收到提示后仅触发原有受 RLS 保护的信令读取。与未启用 MQTT 的设备混用时可能依赖 5 秒活动补查或 15 秒空闲补查。断线后客户端重连，未建立推送期间默认 2 秒轮询。

## 为一对实际设备启用

1. 为同一账号的两台桌面设备生成一个共享的随机 32 位十六进制命名空间。每台设备分别使用独立的 Broker 用户名和随机密码。先设置用户名权限，再创建认证记录。控制台全局默认允许未匹配操作，不能只添加允许规则。
2. 按优先级为 A 添加三条用户名规则。允许订阅 `oa/v1/{namespace}/{cert_A}`，允许发布 `oa/v1/{namespace}/{cert_B}`，最后拒绝该用户名对 `#` 的发布及订阅。B 的规则对调 A、B。绝不能以客户端自报的 Client ID 代替认证身份。检查实例中的其他账号，确认没有无约束用户。
3. 为每个 Host 分别创建仓库外的普通文件，属主为运行 Host 的用户，权限严格为 0600。示意字段如下。不要把测试凭据复用到生产设备。

```json
{
  "host": "t9810f1c.aka.ap-southeast-1.emqxsl.com",
  "username": "<本机专用 MQTT 用户>",
  "password": "<本机独立密码>",
  "user_id": "<Supabase 用户 UUID>",
  "cert": "<本机证书 SHA-256 的 64 位小写十六进制>",
  "namespace": "<同账号共享的 32 位随机小写十六进制>"
}
```

4. 在实际 Host 进程环境中设置 `ONAGENTS_MQTT_CONFIG` 为该文件的绝对路径，确保沙箱可读。启动或安全重启 Host。文件权限、账号或指纹不符时继续原链路。取消环境变量并重启可回退。仅 Unix 平台启用。
5. 先用两份隔离配置做下面的验证。撤销测试身份时先移除认证，再移除其授权。禁用一个设备时还要同步吊销其 Broker 凭据。

## 复测与验收

```sh
python3.12 tool/check_mqtt.py --self-test --install
python3.12 tool/check_mqtt.py "$OA_MQTT_TEST_A" "$OA_MQTT_TEST_B" --install
cargo test --locked -p onagents-network mqtt_live_roundtrip -- --ignored --nocapture
```

后两条命令需要提前导出 OA_MQTT_TEST_A 和 OA_MQTT_TEST_B，值为各自测试配置文件路径。公网探测会使用少量会话分钟和流量。

| 公网测试 | A → B | B → A |
| --- | ---: | ---: |
| Python 首次收发 | 167.04 ms | 145.84 ms |
| Python 重连后 | 161.44 ms | 160.76 ms |
| Rust Host 信令模块 | 131 ms | 162 ms |

四次跨设备精确订阅均收到拒绝，未观测到越权投递。这些样本仅测量唤醒消息，不包含数据库读写、打洞、模型执行或真实任务回执。仍需在双设备上切断 MQTT 验证自动恢复 Supabase，再对比成功率、延迟及实际流量。

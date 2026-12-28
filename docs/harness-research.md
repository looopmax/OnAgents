# Harness 调研与工程取舍

2026-12-28 查阅。以下链接锁定上游提交和行号，方便复核。这里只借鉴公开设计，OnAgents 的运行时、智能体和协议均自研。已落地行为见 [运行循环与会话](agent-loop.md)。

## 先确定谁能让运行继续

用户可能关闭客户端、几小时后才回复，或者在第二台设备上看到一个旧按钮。模型也可能只返回半段参数。此时应该由哪个进程判断下一步，判断依据是什么？

| 一手材料 | 观察 | 对 OnAgents 的影响 |
| --- | --- | --- |
| [OpenAI Agents SDK · Runner](https://github.com/openai/openai-agents-python/blob/3c8538c1937d1a5f0455bd96d39e7409d2ed3312/docs/running_agents.md#L29-L45) | 最终输出、移交、工具、进度和检查点有不同的后续动作，轮数可以设上限。 | Harness 选择下一步和执行预算。模型给出的内容必须先通过协议校验。 |
| [Pi · 下一轮准备](https://github.com/earendil-works/pi/blob/d5c6ac060b2949b62a0ff274da7e27fb10ed0cbb/packages/agent/src/agent-loop.ts#L180-L216)、[工具循环](https://github.com/earendil-works/pi/blob/d5c6ac060b2949b62a0ff274da7e27fb10ed0cbb/packages/agent/src/agent-loop.ts#L267-L310) | 轮次间可替换上下文和模型。工具批次结束后回填结果，截断的消息不能按正常参数调用工具。 | 把生成、验证、等待、执行分开。结构化内容只在完整解析后发布。 |
| [LangGraph · 中断恢复](https://github.com/langchain-ai/docs/blob/8e508e4c41f25e57fd9355c011ab932c120f3d23/src/oss/langgraph/interrupts.mdx#L85-L105) | 恢复时需要同一个线程标识。暂停所在的节点会从头执行，暂停前的代码可能重复运行。 | 在提交事务后才启动推理。等待用户时持久化问题及标识，崩溃时禁止自动重做外部操作。 |

在本机，关闭窗口和停止运行是两个动作。前者不应破坏正在进行的计算，后者需要校验用户看到的活动是否仍为当前活动。一次提交发生超时时，客户端先读回现状。重发同一命令时由 Harness 用命令标识和内容摘要去重。

## 分清记录、运行位置和可复用信息

| 一手材料 | 观察 | 对 OnAgents 的影响 |
| --- | --- | --- |
| [OpenAI Agents SDK · Session 与 RunState](https://github.com/openai/openai-agents-python/blob/3c8538c1937d1a5f0455bd96d39e7409d2ed3312/docs/sessions/index.md#L36-L66) | 会话跨多次运行保存历史，暂停位置和审批在运行状态中。等审批时另开同一会话的运行，会把新消息插进调用与结果之间。 | 每条会话只有一个最新任务。续接同时核对任务版本和会话最新任务，用户可以另开独立会话。 |
| [LangGraph · 持久化](https://github.com/langchain-ai/docs/blob/8e508e4c41f25e57fd9355c011ab932c120f3d23/src/oss/langgraph/persistence.mdx#L15-L21) | 检查点负责线程内状态，跨线程信息另有存储。 | 当前只在用户明确续接时使用这条会话的已验收内容。跨会话长期记忆另设产品授权。 |
| [Codex · rollout 持久化策略](https://github.com/openai/codex/blob/8eb11e410dab255ba2cb9ab4545b73e4805a3e1a/codex-rs/rollout/src/policy.rs#L33-L63) | 有选择地保存消息、智能体交换、轮次上下文、压缩标记和用量。 | 保存任务事实和单调递增的会话事件。流式半成品不上下文，事件表不复制整段正文。 |
| [Claude Agent SDK · 存储示例](https://github.com/anthropics/claude-agent-sdk-python/blob/6194733ee06e0a032d1c34afaafe0363d23aeb1e/examples/session_stores/README.md#L1-L12)、[生产检查清单](https://github.com/anthropics/claude-agent-sdk-python/blob/6194733ee06e0a032d1c34afaafe0363d23aeb1e/examples/session_stores/README.md#L46-L57) | 官方明确把存储适配器定位为参考实现，并提示镜像写失败可产生缺口。 | 本机确认必须等权威存储提交成功。将来 P2P 镜像另记同步游标，不能把本机提交误报为远端已收到。 |

## 压缩下一次推理需要的上下文

| 一手材料 | 观察 | 对 OnAgents 的影响 |
| --- | --- | --- |
| [Pi · 预留窗口与压缩流程](https://github.com/earendil-works/pi/blob/d5c6ac060b2949b62a0ff274da7e27fb10ed0cbb/packages/coding-agent/docs/compaction.md#L27-L49)、[切点与来源](https://github.com/earendil-works/pi/blob/d5c6ac060b2949b62a0ff274da7e27fb10ed0cbb/packages/coding-agent/docs/compaction.md#L128-L154) | 压缩前预留输出，保留最近内容，记录第一条保留记录。工具结果不能与调用分离。 | 先按完整问答对缩减，再用目标模型分词器核算真实输入。节选携带来源任务编号。 |
| [Codex · 重建上下文](https://github.com/openai/codex/blob/8eb11e410dab255ba2cb9ab4545b73e4805a3e1a/codex-rs/core/src/compact.rs#L99-L136)、[摘要指令](https://github.com/openai/codex/blob/8eb11e410dab255ba2cb9ab4545b73e4805a3e1a/codex-rs/prompts/templates/compact/prompt.md#L1-L9) | 压缩后重新组装初始上下文。交接摘要聚焦决定、约束、待办和必要引用。 | 当前指令、权限和本轮输入都在压缩范围外。未来的语义摘要应区分用户事实、模型推断和未完成事项。 |
| [Goose · 成组压缩](https://github.com/aaif-goose/goose/blob/250d77def390b48065d22aa8841e1404361b69d8/crates/goose/src/agents/state_machine/ops_tool_pair_compaction.rs#L98-L129) | 同一消息可能包含多个并行调用，需核对请求与响应标识集合，跳过不完整的组。 | 现在只投影已验收的个人问答。通用工具接入前要有完整调用组、持久化结果和未完成标记。 |
| [OpenCode · 压缩触发与预算](https://github.com/anomalyco/opencode/blob/9a16cb39c2575b981fc0405489862e27505d5e47/packages/core/src/session/compaction.ts#L311-L340) | 区分手动、预估即将超限和实际溢出，溢出后采用更小的预算。 | 区分持久化节选与本次调用的额外缩减。当前请求本身过长时返回可理解的错误，避免反复扣减额度。 |

0.4 采用确定性首尾节选。它可在离线环境重建，重建不消耗模型调用，但中间的关键事实可能丢失。后续若引入模型摘要，先用包含数字、更正、否定和待办的固定样本比较事实保真度、输入 token、延迟和额外调用次数。摘要失效时仍需能回到原始任务。

## 让智能体描述交互，让宿主决定能力

[A2UI 组件目录](https://github.com/a2ui-project/a2ui/blob/929c45ed134fd725ac6448bed7a6d825ec7bb10b/docs/site/src/content/docs/concepts/catalogs.mdx#L15-L26)约束可用组件，[交互事件与函数](https://github.com/a2ui-project/a2ui/blob/929c45ed134fd725ac6448bed7a6d825ec7bb10b/docs/site/src/content/docs/concepts/actions-and-functions.mdx#L14-L45)区分提交给智能体的动作和预注册函数。OnAgents 采用独立的 [UI 协议](../protocols/agent_ui.proto)，只支持声明式控件与类型化回答。按钮文字即使写着“同意读取”，回传的也只是本次回答，文件读取必须经过单独的系统审批。未实现 A2UI 线协议、模型注入脚本或第三方 Agent 加载。

## 接下来优先证明的能力

1. **中断后的外部动作可核对。** 给每个有副作用的工具调用分配稳定标识，持久化提议、授权、执行和结果。模拟工具已完成但回执丢失的崩溃点，先查询结果，无法核实时交给用户确认。
2. **让模型决定何时需要追问。** 在受限的输出中加入提问、交付和工具提议。保留显式等待、步数和时间上限，用空转与重复提问测试阻止死循环。0.4 只开放一次由用户开启的前置提问。
3. **分开处理同步和推理。** 同一会话先由一台 Host 负责写入，其他设备接收有序事件和经过授权的内容。独立测试乱序、重投、离线冲突与撤销权限。当前本机序号没有实现跨设备一致性。

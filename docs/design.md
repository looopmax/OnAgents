# OnAgents 视觉与交互设计

**登录**　[桌面登录页](screenshots/github-login.png)把海岸插画和操作区分开，突出唯一的 GitHub 按钮。本机 Harness 状态在分隔线下，用颜色和短句同时表达。[小屏](screenshots/github-android.png)将插画收至顶部，高度不足时优先保留操作区。

**当前工作台**　[按设备查看智能体](screenshots/workspace-hosts.png)，在 Groups 下查看群聊。左侧深绿导航使用浅色高亮标出当前会话，白色主区域保留给对话。右侧[智能体设置](screenshots/agent-panel.png)可以直接修改当前成员的行为指令和模型。全局[账户页](screenshots/workspace-account.png)和[模型页](screenshots/workspace-models.png)使用独立设置导航。更多运行截图见[工作台说明](workspace.md)。

**任务与记录**　[本机任务](screenshots/agent-surface.png)在主区域放目标与成员回复，详情栏标明执行位置。[设备视图](devices.md)用文字明确运行、未配对和离线状态。[个人空间](screenshots/hosts-manager.png)把本机、已核验成员、未验证的附近设备分为三个层次。名称相同的设备可以用分组显示的指纹区分。模型可以提交结构化界面，颜色、排版、可访问性和权限按钮由客户端掌握。

## 模拟群聊的设计探索

**让用户先看见团队在做什么，再决定要不要介入。** 工作台默认打开群聊，成员直接在同一条时间线上分工。需要授权时，选择和影响放在请求下方。交稿时，正文入口留在对话里，任务栏只保留最新版本和进度。

![项目周报组，等待用户选择本次读取的资料](screenshots/workspace.png)

## 参考案例与取舍

| 已查看的产品画面 | 值得保留的体验 | OnAgents 的选择 |
| --- | --- | --- |
| [Zulip 群聊](https://raw.githubusercontent.com/zulip/zulip/main/static/images/landing-page/hello/original/screen-1.png)与[手机布局](https://raw.githubusercontent.com/zulip/zulip/main/static/images/landing-page/hello/original/screen-1-mobile-dark.png) | 多个发言者共用一条清晰的阅读路径 | 群聊作为主视图。保留角色、时间和上下文，把成员间的追问折叠成可展开的讨论 |
| [Cherry Studio 智能体与交付物](https://raw.githubusercontent.com/CherryHQ/cherry-studio/main/.github/images/readme/agent-light-en.webp) | 智能体和交付物都有稳定的入口 | 左侧同时提供群聊与私聊，文档卡显示版本、出处数量和核实状态。用户在群内就能打开草稿 |
| [Memos 个人时间线](https://raw.githubusercontent.com/usememos/.github/refs/heads/main/assets/previews/timeline-light.png) | 信息间距和纸面层次让长内容容易回看 | 普通对话用开放排版，资料授权和成果才单独成块。任务封面与报告共用一幅插画 |

三个案例只用于评审。产品图标、头像、文件夹与田野插画在本项目内绘制。常规操作图标采用 Lucide，少量系统控件沿用 Material。

## 同一个任务在手机上的三个时刻

| 核对范围 | 检查交付物 | 验收或要求修改 |
| --- | --- | --- |
| ![展开本次授权范围](screenshots/scope.png) | ![讨论与成果卡片](screenshots/mobile-received.png) | ![周报正文与出处](screenshots/mobile-report.png) |

以上为 Flutter Linux 客户端的 390 × 844 逻辑像素窗口。手机真实可用面积还受系统栏、键盘与文字缩放影响，见 [Android 运行记录](m0-results.md)。

[手机横放时](screenshots/android-scope-wide.png)，收起重复的任务摘要，把提及、发起任务和发送并入一行。打开[横屏周报](screenshots/android-landscape.png)时，封面变为标题旁的缩略图，正文与主要操作同时可见。系统键盘或大字进一步压缩空间时，操作可随正文滚动。

- **定位。** 宽屏左侧常驻群与私聊，右侧可收起任务。窄屏顶部显示任务摘要，左上角打开带待办入口的抽屉。审批时保留刚才的发言，避免跳到另一张表单。
- **识人。** 同一个智能体在侧栏、会话和任务里始终使用同一头像。主编是系围巾的黑猫，资料员是拿书的小芽，审校是戴眼镜的猫头鹰。文字始终保留姓名与职责，不靠颜色猜身份。头像可在成员编辑器更换。
- **授权。** 展开清单能看到具体文件与共享上限。未勾选的记录不进入报告或流式发言。切换会话保留勾选，拒绝后可改范围或要求带缺口提交。新任务单独确认。
- **交稿。** 点击群内文档或右侧「查看周报」进入同一份报告。版本按钮切换历史稿，旧版不显示验收操作。对比模式按顺序展示两版正文，未实现逐字标红。
- **中断。** 离线保留当前进程的草稿和最后快照，敏感动作停用。移动系统暂停应用后，远程模式恢复到前台时先同步，用户主动断开的连接保持断开。

## 视觉规则

| 用途 | 色彩或尺寸 | 约束 |
| --- | --- | --- |
| 空间导航 | 深松绿 `#163A33`，杏黄 `#FFBC67` | 黄点提示待办，选中项另有背景和字重变化 |
| 会话与任务 | 白色对话区，暖白 `#FCFCF9` 任务栏，正文 `#1B2926` | 成员发言无外框，用户消息右对齐，时间和职责退到第二层 |
| 行动与状态 | 主色 `#17614C`，等待提示 `#A04C0E` | 实心按钮突出下一步。始终有文字说明状态，取消任务需二次确认 |
| 阅读 | 桌面正文 16、紧凑正文 15、标题 17–20 逻辑像素 | 跟随系统缩放，标题过长省略，正文自然换行。任务栏收起后仍有任务入口 |
| 分栏 | 宽度 760 起显示常驻侧栏，1130 起可同时展示任务栏 | 文字显著放大时优先会话可读性。正文区域最大宽度 920，超宽窗口不拉长单行 |

具体组件见[主题](../packages/ui/lib/src/design.dart)、[头像与品牌](../packages/ui/lib/src/art.dart)、[任务封面](../packages/ui/lib/src/landscape.dart)、[消息与输入](../examples/demo/lib/timeline.dart)和[审批与成果](../examples/demo/lib/tasks.dart)。

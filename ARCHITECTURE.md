# 架构

依赖方向：界面 → 交互与会话接口 → 适配层 → HAR。界面不直接拼装原生消息，内核不决定左右按键的语义。

## 模块

| 层 | 模块 | 职责 |
|---|---|---|
| 界面 | `pages/Index.ets` | 唯一 `@Entry`。按 `screen` 切换管理页与控制页；承载密码、2FA、服务器变更确认、退出、意外断开、保存设备等弹层 |
| 界面 | `view/ManageView.ets` | 「连接」「设置」两个页签，自绘页签按钮。目标输入、连接与取消、设备列表、服务器表单、重命名弹层 |
| 界面 | `view/ControlView.ets` | 工具条、XComponent 远程画面与透明触摸层、左右侧键栏、隐藏的输入法捕获框 |
| 界面 | `view/SideKeyBar.ets` | 单列侧键。每个键自己消费落在它上面的触点，直到抬起 |
| 状态 | `model/AppController.ets` | 单例。连接状态机、50 ms 事件轮询、认证流程、服务器校验与公共服务器守卫、表面绑定、渲染尺寸、设备列表 |
| 状态 | `model/Stores.ets`、`model/Models.ets` | Preferences 同步读写；`ServerConfigData`、`DeviceRecord`、`SessionInfo` |
| 交互 | `engine/InteractionEngine.ts` | 触点按 ID 归属、修饰键、右键模式、单击与拖拽判定、双指缩放滚动平移、`releaseAll(reason)` |
| 交互 | `engine/ViewportModel.ts` | 本地与远端坐标换算，含缩放、平移与黑边 |
| 交互 | `engine/SideKeys.ts`、`engine/InputTypes.ts` | 十键规格（顺序固定）、逻辑输入事件、`InputSink` 接口 |
| 校验 | `util/TargetParser.ts`、`util/ServerAddress.ts` | ID 与 IPv4 识别；地址、端口、公钥校验；服务器身份指纹 |
| 适配 | `adapter/RustDeskAdapter.ets` | 唯一导入 `rustdesk-ohrs` 的模块：初始化、服务器配置读写、会话增删启停、事件轮询、登录与 2FA、表面绑定与尺寸、键鼠与文本发送 |
| 适配 | `adapter/NativeTypes.ets` | 原生 JSON 的类型声明 |

## 关键设计

**触点分流**：侧键栏与桌面触摸层各自 `onTouch`，按 `changedTouches[].id` 交给引擎。引擎在按下时记录归属，之后只接受同一 ID 的后续事件；未知 ID、重复 ID、以及侧键持有的 ID 走桌面路径，一律忽略。桌面触摸层是叠在 XComponent 上的 `HitTestMode.Block` 透明层，`focusable(false)`、`focusOnTouch(false)`，不抢输入法焦点。

**右键模式**：右侧「右键」只改变本地模式，按下时不向远端发事件。桌面触点按下时锁定本次使用的按钮，抬起时按同一按钮收尾，先松侧键也不会错配。松开侧键恢复左键，松开本身不产生点击。

**修饰键**：Shift、Ctrl、Alt、Win 用 `down=true/false, press=false` 保持到松开。Esc、Tab、退格、回车、空格用一次 `press=true`。所有键盘事件都带当前修饰状态，回车在 Shift 按住时 `shift=true`。

**坐标与缩放**：画面用 `.scale()` 加 `.translate()`，与上游做法一致；`ViewportModel` 负责本地到远端坐标换算。请求的渲染尺寸等于缩放后的视口尺寸乘像素密度，长边限制 1280。

**统一释放**：`releaseAll(reason)` 在取消、失焦、隐藏侧键、切后台、旋转、离开会话、断线时清理触点、修饰键与右键模式。连接仍在时补发已按下键的释放，断线后只清本地状态。只读会话（`permission` 事件 `keyboard=false`）在引擎入口处拒绝发送控制事件。

**服务器守卫**：启动时把已保存配置（可能为空）推给内核。保存设置与按 ID 连接前都要求 ID 服务器、中继、公钥齐全，并读回内核配置：回读的 ID 服务器、中继服务器、公钥必须与已保存值一致（忽略协议、大小写、默认端口与 Base64 变体），空回读、无法解析或 `usingPublicServer` 为真都阻止。按 IP 连接不要求服务器配置。

**会话标识**：每次连接分配独立 `sessionId`，旧会话的回调与输入一律丢弃。

## 状态机

`idle → connecting → authenticating → connected`。失败进入 `failed` 并保留目标输入，下一次连接直接重新开始；主动断开或已连接后结束回到 `idle`。连接超时 45 s；非连接态 120 s 无活动、连续 3 次轮询失败结束会话。内核 `msgbox` 的 `title` 为 `Connection Error` 视为致命失败。

## 尚未验证的假设

1. `runtimeInit` 返回 JSON 的结构；`runtimeGetServerConfig()` 是否可能直接返回配置对象（适配层两种都兼容）。
2. 内核 `runtimeGetServerConfig` 的回读格式（字段名、是否带端口、公钥是否原样返回）是否与比较规则一致。
3. 原生帧在 surface 内居中 letterbox 绘制。
4. `onWillInsert`、`onWillDelete` 对拼音组字与上屏的实际触发语义。
5. IP 直连时内核的行为，以及指纹确认的应答接口（`index.d.ts` 中未找到）。

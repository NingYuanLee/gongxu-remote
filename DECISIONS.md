# 决策记录

只记录会影响后续改动的决定。日期均为 2026-12-12。

| # | 决定 | 理由 | 状态 |
|---|---|---|---|
| 1 | 工作目录 `D:\tools\lingqiRemote` 下分 `lingqiRemote\`（产品工程）与 `work\ToRustDesk-reference\`（参考副本）；不移动交接文档，不建 `outputs/` | 与交接文档的三目录约定一致 | 已定 |
| 2 | 参考副本用 `--filter=blob:none --no-checkout` 加 `switch --detach` 获取 | 提交与 HAR 摘要与文档一致，体积更小 | 已定 |
| 3 | `compatibleSdkVersion` 与 `targetSdkVersion` 暂为 `6.0.0(20)`，modelVersion `6.1.0` | HAR 最低 12，自研代码只用长期稳定 API | **待调整**：手机已确认 HarmonyOS 7（API 26.0.0）。装好 DevEco 26.0.0 后先按现状试构建；没有 API 20 SDK 就改用 26.0.0，并用 API Change Assistant 逐条核对，不只改版本号 |
| 4 | 调试包名 `com.lingqi.lingqiremote` | 唯一、可签名 | 临时，正式包名另定 |
| 5 | 不预置公共服务器；按 ID 连接前校验内核配置 | 交接文档的硬边界 | 已定，B2 待验证守卫是否可靠 |
| 6 | 单一 `@Entry`，按 `screen` 切换两个主页面；管理页页签自绘 | 只有两个页面，不需要路由与 Tabs 组件 | 已定 |
| 7 | 控制页为「左列、桌面、右列」并排，侧键不叠在画面上 | 避免侧键触摸与桌面触摸命中重叠 | 已定，M1/M6 待真机确认观感 |
| 8 | 侧键与桌面各自 `onTouch`，按触点 ID 交给引擎 | 上游验证过的做法，语义清晰 | 已定 |
| 9 | 缩放用 XComponent 的 `.scale()` 加 `.translate()` | 与上游一致 | 已定，B3 待验证 |
| 10 | 键盘一律走 `sessionInputKey`；鼠标移动只带坐标，按下抬起只带 `type` 与 `buttons` | 上游载荷格式 | 已定 |
| 11 | 密码只转发给 `sessionLogin`，不保存、不写日志，提交后清空输入框 | 交接文档的硬边界 | 已定 |
| 12 | IP 直连只接受 IPv4 加可选端口，域名与 IPv6 明确拒绝 | 避免把域名当 ID 提交到 ID 服务器 | 已定，M3 待实测 |
| 13 | 连接失败靠内核 `msgbox` 文本与 `close` 事件分类 | 不猜测失败原因 | 已定 |
| 14 | 引擎与校验写成 `.ts`，用 Node 内置测试运行器加自写解析器单测 | 无鸿蒙工具链时也能回归 | 已定 |
| 15 | 增加 `tools/check_sources.py` 做编码、括号配平、空白自检 | 工具链到位前先排除低级错误 | 已定 |
| 16 | 文档、测试、提交记录不写入真实地址、设备 ID、公钥、签名材料与输入内容 | 交接文档的硬边界 | 已定 |
| 17 | IDE 用 DevEco Studio 26.0.0 Release，自带 HarmonyOS SDK 26.0.0 | 华为官方版本表把 26.0.0 标为推荐使用与推荐升级；自 6.0.0(20) 起 IDE 预装对应 SDK | 已定 |

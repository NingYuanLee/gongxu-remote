# 决策记录

只记录会影响后续改动的决定。日期均为 2026-12-12。

| # | 决定 | 理由 | 状态 |
|---|---|---|---|
| 1 | 工作目录 `D:\tools\lingqiRemote` 下分 `lingqiRemote\`（产品工程）与 `work\ToRustDesk-reference\`（参考副本）；不移动交接文档，不建 `outputs/` | 与交接文档的三目录约定一致 | 已定 |
| 2 | 参考副本用 `--filter=blob:none --no-checkout` 加 `switch --detach` 获取 | 提交与 HAR 摘要与文档一致，体积更小 | 已定 |
| 3 | ~~SDK 版本暂为 `6.0.0(20)`~~ | 已被 19 取代 | 已作废 |
| 4 | 调试包名 `com.lingqi.lingqiremote` | 唯一、可签名 | 临时，正式包名另定 |
| 5 | 不预置公共服务器；按 ID 连接前校验内核回读 | 交接文档的硬边界 | 已改为失败即阻止（见 27），B2 待验证 |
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
| 17 | IDE 用 DevEco Studio 26.0.x（本机安装 26.0.1.450，自带 SDK 26.0.1） | 官方版本表把 26.0.0 标为推荐；自 6.0.0(20) 起 IDE 预装对应 SDK，本机实际装到的是 26.0.1 | 已定 |
| 18 | 命令行构建的 SDK 根目录用 `<IDE>\sdk`，`DEVECO_SDK_HOME` 指向它；`local.properties` 的 `sdk.dir` 同步 | 指向 `sdk\default` 及其子目录都会扫到 0 个 SDK 组件并报 00303312 | 已定 |
| 19 | SDK 版本取值：最低兼容与目标 `26.0.0`，编译 `26.0.1`，`modelVersion 26.0.1` | 手机是 API 26.0.0，最低兼容不能写 26.0.1；`compileSdkVersion` 必须等于 IDE 版本；兼容与目标必须是 `X.Y.Z` 字符串 | 已定 |
| 20 | 监听器接口 `AppListener` 用函数类型属性声明 | ArkTS 不接受用对象字面量初始化以方法签名声明的接口（arkts-no-untyped-obj-literals） | 已定 |
| 21 | 修饰键参数用 `engine/InputTypes.ts` 的 `Modifiers`，不用内联对象字面量类型 | ArkTS 禁止把对象字面量当类型声明（arkts-no-obj-literals-as-types） | 已定 |
| 22 | 控制页顶部工具条构建器改名 `sessionBar` | `toolbar` 与 CustomComponent 的同名属性冲突 | 已定 |
| 23 | 输入法回调只转发 `InsertValue.insertValue`，返回 false 拦截本地插入，并在提交后清空本地输入框 | 这套 SDK 的 `InsertValue` 只有 `insertOffset` 与 `insertValue`；官方说明 `onWillInsert` 在预览与候选词操作时不触发 | 已定，08 待真机验证 |
| 24 | 首版不改键盘避让模式（`KeyboardAvoidMode` 推迟到第二阶段） | 键盘避让属于第二阶段；首版若设为 RESIZE，键盘弹出会连带改变视口并可能请求远端改分辨率，干扰 01–05 验收 | 已定 |
| 25 | 签名材料不进 Git：自动签名会把加密口令写进 `build-profile.json5`，届时把该文件改为不跟踪并保留同内容的 `build-profile.json5.dist`；`.gitignore` 增加 `*.p12/*.cer/*.csr/*.p7b/*.pem` | 交接文档要求签名材料不进入 Git | 计划，签名时执行 |
| 26 | 调试签名走 DevEco Studio 自动签名（需登录华为账号并连接真机），不自行生成非华为签发的证书 | 官方文档：真机调试必须签名，自动签名未登录时需先 Sign In；用 SDK 自带 OpenHarmony 调试材料离线自签的包在 HarmonyOS 真机上不可用（第三方记录，未在本机验证） | 已定 |
| 27 | 公共服务器守卫改为失败即阻止：保存设置与按 ID 连接前，内核回读的 ID 服务器、中继服务器、公钥都必须等于已保存值（忽略协议、大小写、默认端口与 Base64 变体），空回读或无法解析一律拒绝 | 上游把 `usingPublicServer` 硬编码为 `false`，内核响应很可能没有该字段，原判断等于永远放行；回读为空时旧逻辑也会放行 | 已定，B2 待验证 |

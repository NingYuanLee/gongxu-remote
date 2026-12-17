# 待办

## 真机（2026-12-14）

签名与装机已完成：自动签名材料在 `.sign/` 与用户目录 `.ohos/config`（都不进 Git），`build-profile.json5` 的 product 已引用 `"signingConfig": "default"`；`entry-default-signed.hap` 已验签、装机、启动成功。详见 `PROGRESS.md` 的「真机签名、装机与启动」。

1. 机主在手机「设置」页填写真实 ID 服务器 / 中继 / 公钥（不要发到对话里），随后按 ID 连接一台真实被控端。
2. 连上后先复核 H1：会话栏标题应显示「主机名 · 中继 · 只读」或「主机名 · 中继」，按钮在第二行。
3. 逐项记录 B2–B5 与 01–05 的结果；02 需要记录 `runtimeGetServerConfig` 的原始回读字段（只记字段名与判定，不记录公钥明文）。
4. 如果连接失败：先看界面给出的「内核拒绝 / 回读不一致」分类，再按 `PROGRESS.md` 的守卫规则对照。

## 模拟器路线（不解决签名）

1. 替身包已就绪：`tools\build_emu_hap.ps1` 产出 `..\work\emu-build\out\lingqiRemote-emu-unsigned.hap`（不链接内核、未签名）。
2. 前置条件（2026-12-13 02:2x 实测）：
   - `HypervisorPlatform` 可选功能为**已禁用**（`Win32_OptionalFeature.InstallState=2`）——这是 Windows 上跑本地模拟器的前提，必须先启用并重启；当前会话不是管理员，UAC 需要机主。
   - 系统 Windows 11 家庭版 10.0.26300；VBS/HVCI 正在运行（`SecurityServicesRunning=2,3,4,7`、`HypervisorPresent=True`），所以 `VirtualizationFirmwareEnabled=False` 属正常现象，不需要改 BIOS。
   - C 盘可用 199 GB；镜像目录 `C:\Users\liyun\AppData\Local\Huawei\Sdk` 尚不存在；`.emu_config` 里 `HarmonyOS_SDK_Agreement:disagree`。
   - 模拟器组件 `Emulator.exe` 版本 26.0.1.200（`supportVersion 7.0-hos-single-6`），无命令行入口，镜像下载只能走 Device Manager 界面。
3. 启用 WHPX（二选一，需管理员，改完必须重启）：`Enable-WindowsOptionalFeature -Online -FeatureName HypervisorPlatform -All` 或 `bcdedit /set hypervisorlaunchtype auto`。
4. 重启后：Device Manager 右上角「用户协议」接受 HarmonyOS SDK 协议 → 点 Mate 90 Pro 行右侧下载按钮取镜像（数 GB）→ 启动模拟器。
5. 模拟器在线后用 `tools\deploy.ps1 -HapPath <替身包> -SkipVerify -EvidenceDir tests\out\emu` 装机并抓日志，按 `tools\emu\EmuKernel.ets` 顶部的场景表逐个验证界面与状态机。
6. 替身包不验证内核 B1–B5，也不能装到真机。

## 开发侧

1. ~~签名后构建并校验签名，交付 HAP~~ —— 已做：`entry-default-signed.hap` 验签通过。
2. ~~未签名包试装~~ —— 已做：`code:9568320 no signature file`。
3. B1 启动与初始化 —— 已在真机启动到连接页（见 `PROGRESS.md`）；剩余验证放在「真机」小节。
4. 逐项验证 B2–B5 并记录证据（B2 记录 `runtimeGetServerConfig` 的原始回读字段，用于核对回读比对规则）。
5. 四键真机验收 01–05，通过后补齐其余六键。
6. 验证 IME 拦截对中文组字的实际行为，必要时改方案。
7. 第二阶段：十键、中文连续输入、键盘避让（评估 RESIZE 与 OFFSET）、缩放与横竖屏细节、06–09；并实测从后台返回时渲染表面是否自动重绑（当前依赖 XComponent 的重建回调）。
8. 20→26 的 API 行为变化逐条核对：当前编译无告警，但行为差异仍需真机确认（XComponent、触摸事件、输入法回调、Preferences、window、display、hilog、FocusController）。

## 已知风险

| 风险 | 影响 | 应对 |
|---|---|---|
| 内核回读的规范化细节未实测（字段名与信封已静态核对：上游读 `response.config` 与 `message`，字段为 camelCase；公钥是否被规范化、地址是否带默认端口仍未知） | 保存设置或按 ID 连接被误阻止 | B2 实测：确认正常回读能通过；若被阻止，界面会指出是哪个字段不一致，再对照 `runtimeGetServerConfig` 的原始回读调整比较规则 |
| IP 直连路径未实测 | M3 无法完成 | 在授权环境分别测直连可用与不可用 |
| 原生帧居中假设 | 缩放后坐标偏移 | B3 与 05 用四角点击核对 |
| IME 组字语义 | 中文输入重复、丢字或本地残留 | 08 实测；不行则改为上屏后发送 |
| 键盘避让推迟 | 键盘弹出时画面底部被遮挡 | 第二阶段用真机比较 RESIZE 与 OFFSET 后再定 |
| 指纹确认接口未知 | 首次直连可能卡在确认 | 查上游与内核行为，必要时补桥接 |

## 可选增强（HAR 已导出，待评估）

| 接口 | 用途 |
|---|---|
| `runtimeTestServerConfig` | 保存设置前预检服务器，不必先写入内核 |
| `runtimeGetFingerprint` | B2 核对内核实际采用的服务器公钥指纹 |
| `sessionReconnect` | 意外断开后在原会话上重连，替代重新建会话 |
| `inputInterceptorStart` / `inputInterceptorPollEvents` / `inputInterceptorStop` | D 阶段评估自动弹键盘时查看语义 |
## 模拟器验收（已完成，证据见 `PROGRESS.md`）

- 替身包在 HarmonyOS 7.0.1 x86_64 模拟器（`127.0.0.1:5555`）上跑通连接页、设置持久化、场景 1–9 与 0、触控映射、侧键与会话页工具；本机未启用 `HypervisorPlatform` 也能运行。
- 待真机复核一项：只读状态下会话栏标题宽度塌成 0，看不到「… · 只读」。
- 模拟器不覆盖内核 B1–B5，也不替代签名与装机；真机主线仍等手机连上电脑。

## 交接队列 H1–H3（2026-12-13）

1. H1 已改代码（`ControlView.ets` 会话栏改两行）；因本轮模拟器启动失败（`devecocli emulator start` 超时、`hdc list targets` 为空），尚无设备证据。下次模拟器在线时先跑 `tools\emu\run_matrix.ps1 -Scenarios 0`，确认标题带「· 只读」。
2. H2 已完成：`tools\emu\run_matrix.ps1` 串跑 0–9 并按预期文本判定、非零退出；尚未在设备上实跑。
3. H3 已完成：新增 10 项引擎/视口单测，71/71 全绿，并做过破坏实现的失败验证。

5. 复核「记住密码」：勾选后重连应不再弹密码（由内核保存）；不勾选时仍弹。
6. 复核触摸板模式：滑动只移动指针、点按在当前指针处点击；侧栏「指针/触摸」切换后绝对定位恢复；双指缩放/滚动仍可用。
7. 复核控制页底部无白边、横屏进入/返回竖屏正常。
- [ ] 真机核对 `sessionGetRenderStats` 实际 JSON 字段（当前兼容 latency_ms/latency/delay），必要时调整阈值；顺带复核信号条配色与重连 5 次行为。
- [ ] 真机复核按键/滚轮震动强度，确认 `ohos.permission.VIBRATE` 生效且不扰民。
- [ ] 真机核对 `runtimeGetPeerActionState` 实际 JSON，确认在线设备能被识别并正确分组。
- [ ] 真机复核本轮六项：键列对齐、I 形双击弹键盘（墨迹 21x36/336 像素）、滚轮外观、重连取消与横屏 loading、后台回来自动重连+✗、断开锁屏。
- [ ] 真机验证 PunchHole 探测：管理页卡片在线状态是否与实际一致、被控端是否会被探测打扰；若 hbbs 要求注册 socket，此路也不通，需 HAR 提供在线接口。

## AppGallery 首发（2026-12-14）

- [x] 确认正式包名并创建手机应用，构建 Release APP，核实华为软件包合法性并关联草稿。
- [x] 保存市场分类、标签、图标、首发地区、简体中文文案和隐私网址，核实 Pages 正文。
- [x] 准备审核自测操作说明，见仓库外 ../work/AppGallery-0.1.0/lingqiRemote-0.1.0-review.docx。
- [ ] 补齐可公开演示环境的截图与自测材料。仅使用审核专用或已授权的演示数据。
- [ ] 完成分级、隐私标签、备案适用性和负责人联系方式核验。检查应用内隐私告知、开源许可与图标使用权，重跑预检，提交审核并跟踪上架结果。
- [x] 修复手机仅显示工具栏与鼠标的黑屏，补齐 RGBA 帧消费并真机复测。
- [ ] 固定动态场景测量收帧、转换与上屏耗时，验证稳定 60 fps 的可行性。
- [x] 2026-12-15 重新打包含黑屏修复的 Release APP，更新上架草稿中的隐私与安全说明。
- [x] 新版构建 3 已上传并通过软件包合法性检测，首发草稿已由构建 1 切换至构建 3。
- [x] 已核对 12 月 15 日构建 2、3 的本地签名包与新版程序一致。登录后先核对云端构建记录，避免重复上传。
- [x] 完成横向介绍截图本地制作与尺寸、隐私检查。上传后需保存草稿并复查预检和负责人验证状态。
- [x] 华为首发草稿已确认保存 3 张横图并完成应用信息智能预检。
- [x] 已确认 0.1.0 构建 3 进入华为预审。
- [ ] 跟踪预审和正式审核，留意单机分类及联网场景反馈。上架后按 docs/STORE_LISTING.md 核验搜索表现。

## 2026-12-17 共序远控

已关联构建 5 并更新截图及自测材料。跟踪华为预检与审核情况，关注联网应用备案提示。

# 进度

更新：2026-12-12 · 阶段：B（独立集成验证）已启动；B1 的干净构建部分完成，签名与真机待办

## 当前基线

- 产品工程：`lingqiRemote\`，独立 Git 仓库
- 参考副本：`..\work\ToRustDesk-reference\`，固定提交 `cb6d561235303752e56c2b96b46da39eca6735e4`，只读
- 候选内核：`libs\rustdesk-ohrs.har`，SHA-256 `0A9239…59FAE`，来源与许可见 `NOTICE.md`
- 技术路线：方案二（复用内核、自研上层），**尚未确认为基线**，需 B1–B5 全部通过
- 目标手机：华为 Pura 80 Pro，HarmonyOS 7.0.0.111 SP12（API 26.0.0）；开发者选项、USB 调试与本机授权已由机主完成

## 工具链（本机实测）

| 组件 | 版本 | 路径 |
|---|---|---|
| DevEco Studio | 26.0.1.450（build 261.23567.138.36.2601450） | `D:\Program Files\Huawei\DevEco Studio` |
| HarmonyOS SDK | 26.0.1（26.0.1.130），apiVersion 26 | `<IDE>\sdk\default` |
| hvigor | 6.26.22 | `<IDE>\tools\hvigor\bin\hvigorw.bat` |
| ohpm | 26.0.1.220 | `<IDE>\tools\ohpm\bin\ohpm.bat` |
| JBR | OpenJDK 25.0.2 | `<IDE>\jbr\bin\java.exe` |
| Node | v24.14.1（IDE 自带）、v24.22.3（系统） | `<IDE>\tools\node\node.exe` |
| hdc | 随 SDK 提供 | `<IDE>\sdk\default\openharmony\toolchains\hdc.exe` |

命令行构建的规则（都是实测踩出来的）：

- `DEVECO_SDK_HOME` 必须是 `<IDE>\sdk`（含 `default\` 的那一层）。指向 `sdk\default`、`sdk\default\openharmony`、`sdk\default\hms` 都会扫到 0 个 SDK 组件，报 `00303312 Cannot find the corresponding SDK version under the specified SDK path`。
- `compileSdkVersion` 必须等于 IDE 版本 `26.0.1`（或省略）；填 `26.0.0` 报 `00303313`。
- `compatibleSdkVersion`、`targetSdkVersion` 必须是 `X.Y.Z` 字符串；填 `26` 报 `00306042`。
- 三者关系须 `compatible ≤ target ≤ compile`。当前取值 `26.0.0 / 26.0.0 / 26.0.1`，`modelVersion 26.0.1`。
- 最低兼容取 `26.0.0` 而不是 `26.0.1`：手机是 API 26.0.0，写成 26.0.1 会装不上。
- `local.properties` 的 `sdk.dir` 已同步为 `<IDE>\sdk`（该文件不跟踪）。

## 构建结果

`hvigorw assembleHap --mode module -p module=entry@default -p product=default -p buildMode=debug` → **BUILD SUCCESSFUL**（33 个任务）。

产物：`entry\build\default\outputs\default\entry-default-unsigned.hap`（**未签名，不能装机**，15852771 字节）。一键脚本：`tools\build_hap.ps1`。

| 成员 | 说明 |
|---|---|
| `libs/arm64-v8a/librustdesk_native_har.so` | 14,042,184 字节（HAR 内 17,372,504 字节，strip 后） |
| `libs/arm64-v8a/libc++_shared.so` | 1,262,504 字节 |
| `ets/modules.abc` | 364716 字节 |
| `module.json` | `minAPIVersion` 与 `targetAPIVersion` 均为 `260000026`（按 major·10⁷ + minor·10⁵ + patch·10³ + API 编码即 26.0.0；手机端解码未实测）；`bundleName com.lingqi.lingqiremote`；`debug true`；权限仅 `ohos.permission.INTERNET` |

首批 ArkTS 编译错误 11 条，已全部修复，修复方式见 `DECISIONS.md` 20–24。

## 本阶段已完成

| 工作 | 状态 | 证据 |
|---|---|---|
| 工具链核查与就位 | 已完成 | 上表版本均为本机实测 |
| 参考副本获取与校验 | 已完成 | HEAD 与固定提交一致，工作区干净；HAR 摘要一致 |
| 独立工程骨架 | 已编译 | AppScope、entry、hvigor、oh-package、`libs/` HAR 与许可 |
| 交互引擎与校验模块 | 已编译 | `engine/`、`util/` 共 7 个文件 |
| 适配层、状态机、界面 | 已编译 | `adapter/`、`model/`、`view/`、`pages/` 共 9 个文件 |
| 首批 ArkTS 编译错误 | 已修复 | 11 条，见 `DECISIONS.md` |
| 调试 HAP 构建 | 已通过 | BUILD SUCCESSFUL，成员见上表 |
| 逻辑单测 | 已通过 | 61 项全绿（新增守卫字段诊断用例后复跑） |
| 源码静态自检 | 已通过 | `python tools/check_sources.py`，24/24（含替身内核） |
| HAR 导入核对 | 已完成 | 适配层 18 个导入名与签名逐项对照 `package/libs/index.d.ts`，全部匹配 |
| 内核接口契约核对 | 已完成 | 与参考副本的上游调用点逐项比对：会话 ID 解析、连接选项、登录载荷、鼠标与按键载荷、服务器配置字段全部一致；查出 `usingPublicServer` 不能作为守卫依据 |
| 独立代码审查与修复 | 已完成 | 通读全部 ArkTS 源码，发现 7 项并全部修复：等待输入时套用连接超时、输入权限跨会话污染、多显示器序号与坐标原点、设置落盘时机、页面销毁未收尾、失败连接残留旧目标；修复方式见 `DECISIONS.md` 28–31 |
| ArkTS 禁用语法扫描 | 已通过 | `any`、`var`、`for…in`、`apply/call/bind`、`delete`、动态下标赋值均无命中 |
| 工程文档 | 已完成 | `README.md`、`ARCHITECTURE.md`、`DECISIONS.md`、`TODO.md`、`NOTICE.md` |
| 构建脚本 | 已新增 | `tools/build_hap.ps1`：构建、列出 HAP、有签名时用 `hap-sign-tool verify-app` 校验 |
| 部署脚本 | 已新增 | `tools/deploy.ps1`：签名后一键构建、验签、装机、启动、抓日志、截图，证据写入 `tests/out/device/`（已忽略）；新增 `-HapPath`、`-SkipVerify`、`-EvidenceDir` 以支持未签名的模拟器替身包；`-DryRun` 两种路径均已在 Windows PowerShell 5.1 下实测，装机与抓日志待真机验证 |
| 替身构建（模拟器） | 已通过 | `tools/build_emu_hap.ps1`：暂存目录 `..\work\emu-build\lingqiRemote`，产物 `..\work\emu-build\out\lingqiRemote-emu-unsigned.hap`（495,121 字节，未签名，无 `libs/` 成员，`ets/modules.abc` 323,828 字节）；BUILD SUCCESSFUL（34 个任务）；产品工程与产物未被改动 |
| 服务器守卫诊断 | 已改进 | 失败时区分「内核拒绝」与「回读不一致」：拒绝时显示内核自己的原因（含逐字段 `errors`），不一致时指出具体字段；新增 `firstServerMismatch` 与单测 |
| 独立 Git 仓库 | 已完成 | 提交记录见 `git log` |

## 测试证据

⟦FENCE⟧text
node --import ./tests/register.mjs --test tests/engine.test.ts tests/viewport.test.ts tests/target.test.ts tests/server.test.ts tests/sidekeys.test.ts
tests 61 / pass 61 / fail 0

python tools/check_sources.py
24/24 files passed

hvigorw assembleHap --mode module -p module=entry@default -p product=default -p buildMode=debug
BUILD SUCCESSFUL in 2 s 514 ms
33 tasks in total: 17 executed, 16 up-to-date
⟦FENCE⟧

单测覆盖：第 7 节 01–05 与 07 的逻辑事件序列（模拟发送器）、视口换算与缩放边界、目标解析、服务器地址与公钥校验、其余六键的列顺序与修饰语义、阶段开关（控制页只接四键）。**单测只证明事件顺序与换算正确，不等于真机通过。**

## 验收状态

状态分级：已编码、已编译、已装机、真机通过、待验证。

### B 阶段（独立集成验证）

| 编号 | 状态 | 说明 |
|---|---|---|
| B1 独立构建与加载 | 构建已完成，真机待验证 | 不含参考副本的独立目录、仅用声明依赖完成干净构建；HAP 含 arm64-v8a 内核库。启动与初始化无缺失符号需真机确认 |
| B2 配置与认证 | 待验证 | 公共服务器守卫已改为失败即阻止：保存与按 ID 连接都要求内核回读的 ID 服务器、中继服务器、公钥与已保存值一致；认证流程已编译 |
| B3 画面 | 待验证 | 表面绑定、缩放与渲染尺寸已编译 |
| B4 输入 | 待验证 | 键鼠与文本发送已编译，未在远端验证 |
| B5 释放与重连 | 待验证 | `releaseAll` 与会话清理已编译 |

### 第 7 节真机验收

| 编号 | 状态 | 说明 |
|---|---|---|
| M1 | 待验证 | 两页签、回填与去设置流程已编译 |
| M2 | 待验证 | 设备保存、整行重连、去重已编译 |
| M3 | 待验证 | 只接受 IPv4 加可选端口；内核直连行为未实测 |
| M4 | 待验证 | 取消、错误密码、主动与意外断开已编译 |
| M5 | 待验证 | 重命名、移除、服务器身份校验已编译 |
| 01–05 | 逻辑单测覆盖，真机待验证 | 四键已接入控制页 |
| 06 | 部分编码 | 控制页只渲染 Shift、Ctrl、回车、右键四个键；其余六键的引擎逻辑与单测已就绪，待 01–05 通过后接入 |
| 07 | 逻辑单测覆盖，真机待验证 | 释放路径与只读拦截已编译 |
| 08 | 部分编码 | 输入法入口已编译；改为转发 `InsertValue.insertValue` 并拦截本地插入；组字后本地残留文本的处理未验证 |
| 09 | 待验证 | 需真机与两种网络 |

## 阻塞

- **调试签名**：官方要求真机调试必须签名；自动签名需要登录华为账号，并把当前连接的设备写进证书。机主已在 IDE 登录，但手机未连接、Signing Configs 也还没勾选，所以本机仍没有签名材料，只能产出未签名包。
- 手机不在电脑旁；可用无线调试把它连到电脑（见下），不必等机主回到电脑前。B1 的加载部分、B2–B5 与 01–05 都要等可安装的 HAP 交付后再验证。
- 本地模拟器：替身包已就绪，但模拟器本身还要在 IDE 接受 HarmonyOS SDK 协议、下载 x86_64 镜像并确认虚拟化可用（当前 WMI 报告固件虚拟化未启用、已有 hypervisor）。替身包不能装到真机，也不验证内核。

## 需要机主操作（当前唯一阻塞）

2026-12-12 复核：机主已在 DevEco Studio 登录华为开发者账号，但登录本身不生成签名材料——工程里没有 `.sign/`，`build-profile.json5` 里没有 `signingConfigs`，`~/.ohos` 不存在，`hdc list targets` 为空。自动签名还差两步：让手机连上电脑、在 IDE 界面勾选。

1. 让手机连上电脑，两条路任选：
   - 有线：数据线连接，手机「开发人员选项 → USB 调试」已开，弹窗点允许。
   - 无线（人不在电脑前时可用）：手机与电脑连同一个 Wi-Fi，手机「开发人员选项 → 无线调试」打开，页面上会显示 IP 地址和端口；在电脑上执行 `hdc tconn <ip>:<port>`，首次连接手机会弹授权，点允许。
2. 在 DevEco Studio 打开 `File → Project Structure → Project → Signing Configs`，勾选 Automatically generate signature（若界面出现 Support HarmonyOS 一并勾选），点 Apply。本地系统时间须与北京时间一致，否则签名会失败（官方说明）。
3. 告知「已签名」，我重新构建并交付可安装的 HAP 与安装步骤；手机在线时可直接用 `tools/deploy.ps1` 装机并抓日志。

签名配置位置：26.0.1 起默认写在工程根 `.sign/sign-config.json5`（`build-profile.json5` 里的旧配置仍生效，同名签名方案以 `.sign/` 优先）。`.sign/` 已加入 `.gitignore`；若 IDE 把口令写进 `build-profile.json5`，届时把该文件改为不跟踪。

备选（自动签名不可用时）：在 AppGallery Connect 申请调试证书、登记调试设备、申请调试 Profile，再在 Signing Configs 里手动配置。

## 下一步

签名后构建并校验 → 交付 HAP → 机主安装（手机直接安装；被拦截时用 `hdc install`）→ B1–B5 → 四键真机验收 01–05 → 补齐十键、中文输入、键盘避让 → 06–09。

并行：模拟器可用时先用替身包过一遍界面、状态机与触控引擎（不等签名），见 `README.md` 的「替身构建」。

## 模拟器验收结果（2026-12-13，替身包 + HarmonyOS 7.0.1 x86_64 镜像）

环境：模拟器 `127.0.0.1:5555`，API 26 / `7.0.0.130(SP8DEVC00E999R4P11)`，设备档 1280×2832；本机 `HypervisorPlatform` 仍为禁用状态，未改系统设置。

| 项 | 结果 |
| --- | --- |
| 连接页渲染与输入 | 通过；位数与「只接受 IPv4」两类校验提示按预期出现 |
| 服务器设置与持久化 | 通过；重启应用后配置仍在；未配置时连接被守卫拦下并给「去设置」 |
| 场景 1 成功 | `phase=connected`，会话页出现工具条与两侧侧键 |
| 场景 2 密码 | 「需要密码」弹窗，提交后 `phase=connected` |
| 场景 3 首次错误 | 「密码不正确，请重新输入」，再次提交后 `phase=connected` |
| 场景 4 两步验证 | 「两步验证」六位验证码，提交后 `phase=connected` |
| 场景 5 被拒 | 「Connection Error：… 被控端拒绝了连接」，回到连接页 |
| 场景 6 连上后断开 | 「连接已断开 / 远端连接已结束」，附返回与重连 |
| 场景 8 事件通道中断 | 「连接已断开 / 连接通道已断开」，附返回与重连 |
| 场景 9 会话启动失败 | 「无法启动会话：… 内核无法启动会话」 |
| 场景 7 永不响应 | 45 秒后「连接超时…」，`phase=failed` |
| 场景 0 收回键盘权限 | 会话页保留，点击与侧键不再下发；界面本身仍可操作 |
| 触控映射 | (640,1506)→远程 (960,628)、(700,1400)→(1133,322)，同一仿射比例；落在内容矩形外按设计丢弃；滑动到边界夹到 y=0 |
| 侧键 | 回车 → `emu key name=VK_RETURN down=false press=true` |
| 会话页工具 | 隐藏/显示侧键、保存设备（别名可空）、断开（二次确认）；返回连接页显示「已断开连接」与已保存设备 |

证据：`tests/out/emu/` 下的截图、同名 `.txt`（布局树文本）与 `hilog` 片段，该目录已忽略。

待真机复核：只读状态下会话栏标题宽度塌成 0，看不到「… · 只读」（其余状态正常显示「EMU-WINDOWS · 中继」）。

模拟器不覆盖内核 B1–B5，也不替代真机签名与装机。

## 交接队列 H1–H3（2026-12-13）

本轮模拟器未能启动：`devecocli emulator start "Mate 90 Pro"` 超时，随后 `hdc list targets` 仍为空，`devecocli emulator list` 显示 `stopped`，因此本轮结论均来自源码、既有布局树证据与 Node 单测，未新增模拟器/真机证据。

| 编号 | 状态 | 做了什么 | 证据 |
| --- | --- | --- | --- |
| H1 只读标题塌宽 | 已改代码，待设备复核 | 根因由 `tests/out/emu/s0-readonly.txt` 的 bounds 定位：工具栏 5 个按钮占据 x=70…1280 整行宽度，`layoutWeight(1)` 的标题被压到 0 宽；`sessionBar()` 改为两行（标题 + 收起/工具 一行，操作按钮一行），并加注释说明原因 | `entry/src/main/ets/view/ControlView.ets` 的 `sessionBar()`；`arkts_check` 无错误；产品构建 BUILD SUCCESSFUL |
| H2 场景矩阵脚本 | 已新增，待设备执行 | 新增 `tools/emu/run_matrix.ps1`：逐场景先回到连接页（处理密码/两步/确认/断开确认/已断开弹窗），再调用 `emu-scenario.ps1`，按预期文本判定并汇总到 `tests/out/emu/matrix-summary.txt`，任一场景失败非零退出 | 脚本解析通过；无设备时按设计输出「模拟器不在线」并 exit 1（本轮实测） |
| H3 引擎单测补充 | 已完成 | 新增 10 项：只读中途收权后拖动/修饰键只在本地清理、只读下开始的拖动与控制恢复后都不补发、只读下文本丢弃；内容矩形边界（含右/下边界像素、半像素外、滑动越界夹取、越界起点不按下）；缩放到适配轴后平移只夹另一轴、缩回 1 倍重居中 | 71/71 全绿；反向验证：去掉 `clamp` 后 4 项失败、去掉 `emitTap` 的 `canSend` 门控后 2 项失败，均已还原 |

## 真机签名、装机与启动（2026-12-14）

- 真机已连接（HUAWEI Pura 80 Pro，HarmonyOS API 26）。先用**未签名包**试装，系统按预期拒绝：`code:9568320 error: no signature file`。
- 自动签名：`devecocli signature generate` 不可用（报「Unable to create the profile file due to missing devices」，`devecocli auth status` 已登录、`devecocli device view` 也能看到设备）；改走 IDE：`File → Project Structure → 签名配置` 中「自动生成签名文件」已勾选，点「确定」后生成材料并写入 `.sign/sign-config.json5`（材料在用户目录 `.ohos/config`，未进仓库）。
- 仅写 `.sign/sign-config.json5` 时 hvigor 仍报 `No signingConfig found for product default`；在 `build-profile.json5` 的 product 中补 `"signingConfig": "default"` 后构建成功并验签通过。
- 产物：`entry/build/default/outputs/default/entry-default-signed.hap`（16,040,516 字节），`hap-sign-tool verify-app success`。
- 装机与启动：`hdc install -r` 成功；`aa start` 成功；连接页正常渲染（截图与布局见 `tests/out/device/`，已忽略）。
- 首次真机跑 `tools/deploy.ps1` 暴露一个脚本缺陷：`hap-sign-tool` 往 stderr 写 WARN，PowerShell `Stop` 偏好把 `2>&1` 的 stderr 变成终止错误，验签后中断。已改为在验签调用期间临时 `Continue`，复跑整链路通过：验签 → 装机 → 启动 → 抓日志（16,381 行，应用相关 1,124 行）→ 截图。

**尚未验证**：H1 的只读标题（需要一次真实会话）；B2–B5、01–09 仍要真实 RustDesk 被控端与机主在手机上填写连接参数。

## 证据与命令（真机）

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1 -SkipBuild -Serial <序列号>
# → tests/out/device/summary.txt、verify.txt、install.txt、start.txt、hilog-app.txt、screen.jpeg
```

## 真机反馈迭代（2026-12-14）

| 项 | 结果 | 证据 |
| --- | --- | --- |
| 记住密码 | 密码框新增复选框，默认不勾选；勾选后 `sessionLogin` 传 `remember=true`，由内核加密保存，App 不保存密码 | `RustDeskAdapter.login(password, remember)`、`AppController.submitPassword`、`Index.passwordPanel` |
| 触摸板指针 | 引擎新增 `relative` 模式并设为默认：滑动按位移移动指针（起点为远端中心、夹在桌面内），点按在当前指针处点击；侧栏「指针/触摸」切回绝对模式；本地圆环随指针位置显示 | `InteractionEngine` 的 `setPointerMode`/`cursorPoint`；单测 75/75（含默认模式、位移换算、边界夹取、只读门控） |
| 横竖屏 | 管理页固定竖屏；进入控制页切横屏，返回切回竖屏 | `Index.applyScreenChrome()`（`setPreferredOrientation` + 全屏 + 系统栏黑色）；竖屏管理页截图 `tests/out/device/v5-manage.jpeg` |
| 底部白边 | 控制页根容器 `expandSafeArea`，全屏布局，系统导航栏背景改黑 | 待重连后截图复核 |
| 控制页布局 | 去掉顶部工具条；画面全高贴边；左列 Shift/Ctrl + 输入法/指针/保存设备/隐藏侧键，右列 回车/右键 + 断开；标题改左上角半透明浮层 | 横屏控制页截图 `tests/out/device/current.jpeg`（标题「lny · 中继」可见，即 H1 在真机正常态通过） |

### 第二轮真机反馈（2026-12-14）

- 去掉「隐藏/显示侧键」按钮，两列侧键常驻。
- 修复「Ctrl/Shift+鼠标点选无效」：根因是修饰键的 keyDown 事件没有带上自身修饰标志，内核状态因此滞后；改为登记后计算再发送，抬起后按新状态发送。新增回归用例（keyDown/keyUp 标志、Ctrl+Shift+点击、指针模式右键），79/79。
- 启用内核光标 `sessionSetShowRemoteCursor(true)` 后由内核渲染真实指针；移除 App 自绘光标（实测会双光标、形状卡死），触屏模式才画触摸圆环；指针模式下右键键直接在当前指针处右击。
- 「输入法」按钮在请求焦点后显式拉起系统软键盘；模式按钮改名为「指针/触摸」。
- 构造与装机：BUILD SUCCESSFUL，签名验签通过并 `install -r` 成功；待机主重连复核光标、修饰键、键盘与白边。

- 触屏手势：按下不立即点击；250 ms 内快速抬起且位移 < 10 px 才算单击；按住满 250 ms 进入拖动（起点按下，之后小位移也拖动）；快速滑出只悬停不点击。新增 5 项时间/拖动单测，84/84。
- 光标改为 App 绘制内核位图（按 id 缓存，处理 cursor_id 切换）；鼠标事件补带修饰标志；指针模式支持长按拖动，左上角增加「拖动中」指示。85/85 单测通过，已装机。
- 控制页右上角新增「☰」菜单（指针/触摸并列切换、输入法、保存设备、断开）；左右侧键改为各 5 键：左 Esc/Shift/Ctrl/Win/Alt，右 Del/Tab/Enter/空格/右键，十键全部接入。85/85 通过并装机。
- 移除输入法按钮，改为 I 形光标下单击自动弹键盘；断开弹窗新增「返回桌面」；控制页标题/提示移入右上角菜单。85/85、24/24 通过并装机。
- 侧键改为左 6（Esc/Shift/Ctrl/Win/Alt/Space）右 5（⌫/Tab/Enter/右键/PrtSc），两列内侧加竖向滚动滑块（18px=1 格，松手回中）。86/86 通过，待装机。
- 滚动滑块仅保留右侧并加宽（32 宽、滑块 24×42），按住偏离中心会每 80 ms 连续发滚轮，松手回中。86/86 通过并装机。

## 第三轮真机反馈（2026-12-14 晚）

- 滚轮控件改成鼠标滚轮形态：横轴固定在原位，上下拨动时纹路原地旋转，每 15px 发一格滚轮；反向拨动可抵消。
- 按键按下与滚轮拨动加入马达短振（`model/Haptics.ets`，`ohos.permission.VIBRATE`，28ms 节流）。
- 控制页左下角新增信号条：4 格矩形，强=绿色、中等=黄色、弱=红色，异常时全灰并显示红 ✗；每 1.5s 采样一次。
- 意外断线自动重连：最多 5 次、间隔约 1.8s，第 5 次仍失败则回到管理页并提示；首次连接与每次重试都有居中 loading 浮窗和「第 N 次重试」文案，可手动停止。
- 采样来源：`sessionGetRenderStats` 的 latency 优先，取不到时按最近内核事件活跃度与轮询失败数估算（真机待验证返回字段）。
- 87/87 单测、25/25 静态自检、BUILD SUCCESSFUL，已更新 `work/deliver/lingqiRemote-latest.hap`。
- 抽屉新增「重连」（断开当前会话后立即重连同一目标）；断开确认弹窗左右互换；断开前锁屏、控制期间隐私模式关闭被控显示器（不支持时提示且不阻断）。
- 2026-12-14 移除已保存设备时同步调用 `mainRemovePeer` + `runtimeForgetPeerPassword` 清掉内核侧 ID 记录与保存的密码；连接页设备列表按在线/离线分组（`runtimeGetPeerActionState` 每 6s 查询，状态字段兼容 online/is_online/isOnline/status）。
- 2026-12-14 修复：I 形判定上下横条改按墨迹范围取样（此前仍按 66px 画布，永远取不到）；兜底阈值放宽到宽/高<=0.62、填充<=0.6。
- 2026-12-14 侧键两列改为撑满高度 SpaceBetween 均分，首键上沿与菜单、末键下沿与右键对齐；去掉 SideKeyBar 横向内边距避免右侧键被挤窄。
- 2026-12-14 滚轮改为竖长深色圆柱+灰色横条，拨动时横条原地滚动。
- 2026-12-14 重连/连接修复：取消/停止重连不再被立即重连覆盖（userStopped 守卫）；loading 只在控制页横屏显示；密码/2FA 通过即切控制页横屏再 loading；手动重连保持控制页。
- 2026-12-14 连接中收到 “Connection Error” 视为异常断线并触发重连；信号条随即显示全灰+红✗。
- 2026-12-14 断开锁屏修复：先锁屏/恢复隐私模式，再 detach 会话并延时关闭（此前先清空 activeSessionId 导致锁屏调用无效）。
- 2026-12-14 管理页在线状态改为服务端 PunchHole 探测（`model/PeerProbe.ets`，UDP 21116，PunchHoleRequest/PunchHoleResponse）：返回地址即在线，OFFLINE/ID_NOT_EXIST 即离线；只在管理页前台时轮询，不建立会话。已放弃内核 action state 解析（仅返回 hasStoredPassword）。
- 2026-12-14 手动断开后回管理页修复：userStopped 只用于抑制自动重连，不再阻断页面跳转。
- 2026-12-14 在线状态最终口径：ID 保存的设备没有 IP，无法 ping；LAN 发现返回 0；hbbs 对未注册 socket 的 OnlineRequest/PunchHoleRequest 静默丢弃。改为「就绪/未就绪」：内核仍保存该设备密码且属于当前服务器=就绪，否则未就绪（连接需密码/确认服务器）。已装机。
- 2026-12-14 修复手动重连：`disconnect(lockRemote=false)` 不再锁被控端；手动重连改走重连循环（800ms 后发起，等旧会话 600ms 关闭），loading 显示第 N 次并可取消；取消/断开后的 userStopped 改为粘性，直到下一次主动连接或会话就绪才清除，避免取消后又被自动重连拉回去。

## 华为应用市场首发准备（2026-12-14）

- 代码基线 dbff929。在仓库外从受版本控制的产品文件构建，副本不引用本地调试签名。DevEco Studio 26.0.1.450 的 assembleApp 使用 release 模式，44 项任务成功。原工程代码、调试签名和 SDK 配置未改。编译器提示 TextInputController 的系统能力并非所有设备都支持，当前未开启混淆。
- 实查签名包内应用 0.1.0（1000000）、手机、debug=false、ARM64 远控原生库和两项权限。签名前后 ArkTS 字节码和两份原生库摘要一致。华为软件包管理中显示构建 1、测试和正式上架，合法性已达标。合法性校验与上架自检、人工审核是不同步骤。
- 已保存图标、分类、标签、首发版本、仅中国大陆、17 字简介及 459 字介绍、自定义隐私政策网址、AI 生成合成服务不涉及。智能预检首次列出截图、分级、隐私标签和备案四类缺项，未提交审核。
- 经机主授权，仅将 docs/privacy.html 以 807186e 推送到 main。GitHub Pages 构建成功，原网址 HTTP 200 且正文含 rustdesk-ohrs。机主确认没有自营或委托运营的账号、服务器、日志或统计服务。
- 仓库外的 ../work/AppGallery-0.1.0 提供已传版本的 APP、图标、审核自测操作说明、文案和校验清单。说明列的是复现步骤和预期结果，不能代替真机证据。

- 2026-12-15 控制页菜单新增「隐私模式」开关（持久化 `privacy_mode`）：连接后按开关调用 `sessionTogglePrivacyMode`，真机实测开关切换无报错，说明文字随状态变化。实现名解析修正见 DECISIONS 同日条目；被控端物理屏幕的实际黑屏效果需机主在现场确认。

- 2026-12-15 菜单：隐私分组改名「隐私与安全」并新增「断开后锁屏」开关（默认开）；「显示与键盘」改名「显示与操控」。
- 2026-12-15 性能模式（速度/平衡/质量三档）因真机控制端全黑被机主要求回退，代码与持久化已移除，恢复 1280 长边上限；改名与锁屏开关保留。连接时若隐私关闭会主动补发一次关闭隐私，处理可能的残留黑屏。已重装，黑屏是否消失待机主复连确认。

- 2026-12-15 手机控制页黑屏修复。真机 AV1、VP9 均可创建解码器，Surface 无缓冲，重新绑定无效。内核 totalFrames=0 但有 20736000 字节 RGBA 待取（2880×1800×4）。补齐取帧、绘制与通知下一帧后，已覆盖安装签名包，自动协商 AV1 下真机中央桌面从全黑恢复，连续截图区域亮度有变化。87/87 单测、25/25 源码检查通过。性能模式保持移除。触发传输路径变化的原因未确认，软件绘制的长期功耗、流畅度待测。
- 2026-12-15 已覆盖安装 60 fps 目标版。内核接受并逐步调至 60，首批 11 个约 5 秒窗口的 RGBA 更新速率 13–25 次/秒，均值 18.5，非持续运动基准。电脑 2880×1800 120 Hz，手机 1276×2848 观察到 60/120 Hz。单测 87/87，静态检查 25/25。

- 2026-12-15 以当前工作区（含未提交的黑屏修复和隐私、锁屏开关）重新全量构建 0.1.0（1000000）。44 个任务全部执行，校验 APP 与 HAP 完整性、release、debug=false、arm64-v8a 及新旧 ArkTS 字节码差异。新未签名包与文案在仓库外 ../work/agc-1215-c0a711ac/release/，原构建 1 已备份。华为首发草稿已保存新版说明，仍关联构建 1。预检提示缺少应用截图和视频。Windows 锁屏，暂未使用 DevEco Studio 云签名或上传新包，未提审。
- 2026-12-15 本地已有 DevEco Studio 重新签名的构建 2 和 3。已核对两者的版本、包名、Release 标志、APP/HAP 完整性及字节码，均对应新包，构建 3 已备份至仓库外 ../work/agc-1215-c0a711ac/release/。后台刷新要求重新登录，云端上传、合法性检测和草稿选包状态待核实。

- 2026-12-15 华为后台确认构建 2、3 均为测试和正式上架用途，合法性已达标。首发草稿已保存并重新载入 0.1.0（1000000）构建 3，仅中国大陆。上架自检未检测。智能预检仅报应用截图和视频，横向介绍截图至少 3 张，视频选填。机主暂缓截图，尚未提审。单机 APP 选项保留，联网场景存在审核风险。
- 2026-12-15 已用已有真机图本地排版 3 张 1920×1080 横图（双手操控、连接页、断线重连），保存在 ../work/agc-1215-c0a711ac/release/screens/。未使用含真实 ID 或私人桌面的截图。Edge 直接传图权限受限，原生选择框待核实上传结果。
- 2026-12-15 已保存 0.1.0 构建 3 的 3 张横向介绍截图，重新载入后均为 1920×1080。华为应用信息智能预检显示已通过。此项不等同于软件包上架自检或正式审核，待核实负责人验证和单机分类。
- 2026-12-15 华为后台显示 0.1.0 构建 3 已进入预审，审核通过立即上架，首发仅中国大陆。预审通过会自动转正式审核，暂未确认审核结果。不要重复提交。

## 2026-12-17 共序远控

中文名改为共序远控，沿用原包名。首次启动显示可离线查看的隐私政策，同意前不启动远控，拒绝后退出。89 项测试和 27 项源码检查通过。改名版 release 编译成功，真机覆盖安装验证。仅隐私页已推送并验证。华为应用名和版本介绍已保存，尚未重新提交。

构建 5 通过云管理签名上传，后台合法性已达标。已核对签名前后 ABC 一致，资源包含共序远控。版本草稿已关联该包，保存中文介绍、3 张横图、审核备注及脱敏真机分段视频与说明，演示会话已断开。
华为智能预检明确通过。2026-12-17 北京时间 16:39 左右核实「共序远控」0.1.0 构建 5 已进入预审中，尚未确认正式审核结果或上架。

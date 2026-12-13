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

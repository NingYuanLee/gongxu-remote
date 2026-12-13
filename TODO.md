# 待办

## 需要机主操作（当前唯一阻塞）

1. 让手机连上电脑：有线（数据线，USB 调试已开，弹窗点允许），或无线（手机与电脑同一 Wi-Fi，手机「开发人员选项 → 无线调试」打开，把页面上的 IP 与端口发我，我执行 `hdc tconn <ip>:<port>`，首次连接手机点允许）。
2. File → Project Structure → Project → Signing Configs → 勾选 Automatically generate signature（若界面出现 Support HarmonyOS 一并勾选）→ Apply。
3. 告知「已签名」，我重新构建并交付可安装的 HAP 与安装步骤。

华为开发者账号已在 IDE 登录（2026-12-12）；登录本身不生成签名材料。

备选：自动签名不可用时，走 AppGallery Connect 手动签名（调试证书、登记调试设备、调试 Profile）。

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

1. 签名后用 `tools\build_hap.ps1` 构建并校验签名，交付 HAP 与安装步骤（手机直接安装；被拦截时 `hdc install`）。
2. 手机回来后先试一次 `hdc install` 未签名包，确认「未签名不可装」这一前提（预期失败）。
3. 跑通空白页与初始化，确认 HAR 加载无缺失符号（B1）。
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

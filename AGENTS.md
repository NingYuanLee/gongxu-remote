# AGENTS.md — 灵栖远控（lingqiRemote）给 AI 助手的常驻约定

本文件是仓库级契约：任何在本仓库内工作的 AI 助手（含 IDE 内置助手）先读它，再读 `HANDOFF.md`。

## 1. 这是什么

HarmonyOS 原生远程桌面主控端，中文名「灵栖远控」，工程名/包名 `com.lingqi.lingqiremote`（调试包名，临时）。
远端内核通过 HAR `rustdesk-ohrs` 提供，适配层在 `entry/src/main/ets/adapter/RustDeskAdapter.ets`。

## 2. 硬边界（不得越过，越界即停手并询问）

- 不修改机主现有的远控端、代理、防火墙、云端配置；本机有 Mihomo 代理虚拟网卡，不得改动。
- 不预置、不回退到任何公共服务器；真实连接参数由机主在手机上填写。
- 不读取、不写入密码文件；真实连接参数、签名材料、输入内容不得出现在代码、日志、测试夹具或 Git。
- 密码由本应用保存是禁止的；「记住密码」只允许把 `remember=true` 交给内核，由内核自己加密保存。
- 不为跑通而降低身份校验、关闭加密或绕过系统授权。
- 安装系统软件需机主明确批准；DevEco Studio 只能从华为官方开发工具页获取。
- 改 SDK 版本不能只改版本号，须按官方流程。
- 许可证按更严格的 AGPL-3.0 处理（HAR 自述 MIT），记录在 `NOTICE.md`。

## 3. 目录

| 路径 | 用途 |
| --- | --- |
| `entry/src/main/ets/` | 应用源码（ArkTS） |
| `entry/src/main/ets/engine/` | 纯逻辑：视口、输入、侧键、类型，写成 `.ts` 以便 Node 直接跑测试 |
| `entry/src/main/ets/view/` | ArkUI 组件 |
| `tools/` | 构建、部署、自检脚本 |
| `tools/emu/EmuKernel.ets` | 替身内核（只用于模拟器，实现适配层导入的 17 个函数） |
| `tools/emu/emu-scenario.ps1` | 场景驱动：清空输入框 → 输入目标 ID → 连接 → 截图 + 导出布局树文本 |
| `tools/emu/emu-tap.ps1` | 按布局树文本定位并点击控件；`-List` 列出界面文本与 bounds |
| `tools/emu/run_matrix.ps1` | 串跑场景 0–9：回连接页 → 跑场景 → 按布局树预期文本判定，失败非零退出 |
| `tools/emu/win-emu.ps1` | 宿主机侧点击/按键，仅用于设备内注入无效的系统弹窗 |
| `tests/` | Node 测试与设备/模拟器证据（`tests/out/` 已忽略） |

## 4. 常用命令（都在仓库根执行）

```powershell
# 产品构建（未签名时产物不可安装）
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_hap.ps1

# 替身构建（不链接 arm64 内核，只用于 x86_64 模拟器；暂存在仓库之外）
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_emu_hap.ps1

# 逻辑单测（86 项）
node --import ./tests/register.mjs --test tests/engine.test.ts tests/viewport.test.ts tests/target.test.ts tests/server.test.ts tests/sidekeys.test.ts

# 静态自检（源码规范与禁区扫描，24 项）
python tools/check_sources.py

# 部署（-DryRun 不触碰设备；-HapPath 可装替身包）
powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1 -DryRun
```

模拟器：`hdc list targets` 里出现 `127.0.0.1:5555` 即为在线。装替身包：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1 -HapPath 'D:\tools\lingqiRemote\work\emu-build\out\lingqiRemote-emu-unsigned.hap' -SkipVerify -EvidenceDir tests\out\emu -Serial 127.0.0.1:5555
```

## 5. 代码约定

- ArkTS：不新增 `any`；纯类型导入用 `import type`；只有一个 `@Entry`；所有按键统一走 `sessionInputKey`。
- 密码只在提交时转发给内核，不保存、不记录、不回显明文；勾选「记住密码」时只多传 `remember=true`，保存由内核负责。
- IP 直连只接受 IPv4（可带端口），域名提示先解析。
- 引擎逻辑写成 `.ts` 并配 Node 测试；UI 只做展示与事件转发。
- 改动后必须：单测全绿 + `check_sources.py` 全过。

## 6. 留痕

- `PROGRESS.md` 记录做完了什么、验证到哪一步、卡在哪。
- `DECISIONS.md` 是决策表，动手前先读；改变既有决策要新增一行并写理由。
- `TODO.md` 是待办队列；接手后按它推进并把完成项标掉。
- 不要把签名口令、设备序列号、真实 ID/密码写进任何文档。

## 7. 禁忌（会直接破坏交付）

- 不要为了「能跑」把守卫、校验、加密关掉。
- 不要在仓库里生成签名材料；`.sign/` 与证书扩展名已在 `.gitignore`。
- 不要改 `tools/emu/` 之外的源码去适配模拟器；替身包靠白名单复制与重建配置实现隔离。
- 不要声称未实测过的结论为「已验证」。

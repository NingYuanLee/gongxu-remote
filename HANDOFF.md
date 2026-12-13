# HANDOFF.md — 交接给下一个 AI 助手（或人）

更新时间：2026-12-13，仓库 HEAD `9727b49`。先读 `AGENTS.md`。

## 1. 现在到哪一步

- 产品源码已全部实现、编译通过；逻辑单测 61/61 全绿，静态自检 24/24。
- **未签名 HAP** 在 `entry/build/default/outputs/default/entry-default-unsigned.hap`，**不可安装**。
- **替身包**（不链接 arm64 内核）在 `D:\tools\lingqiRemote\work\emu-build\out\lingqiRemote-emu-unsigned.hap`，只用于模拟器。
- 已在 HarmonyOS 7.0.1 x86_64 模拟器（`127.0.0.1:5555`，API 26）跑通：连接页、服务器设置与持久化、场景 1–9 与 0、触控映射、侧键、会话页工具。结果见 `PROGRESS.md` 的「模拟器验收结果」。
- **真机线仍卡在签名**：需要手机连上电脑，并在 IDE 勾选 `Automatically generate signature`。

## 2. 可以立刻接手（不需要手机）

| 编号 | 任务 | 改动面 | 验收 |
| --- | --- | --- | --- |
| H1 | 只读状态下会话栏标题宽度塌成 0，看不到「… · 只读」；其余状态正常 | `entry/src/main/ets/view/ControlView.ets` 的 `sessionBar()` / `sessionLabel()` | 模拟器场景 0（目标 `000000`）下标题可见且带「· 只读」；其它场景标题不变 |
| H2 | 把 `tools/emu/` 里的三个脚本串成一条命令跑完场景 0–9（现有 `emu-scenario.ps1` 一次只跑一个目标） | `tools/emu/`（新增 `run_matrix.ps1` 即可） | 一条命令跑完并产出布局树文本；任一场景失败即非零退出 |
| H3 | 补充引擎单测：只读门控、内容矩形裁剪、滑动夹取边界 | `tests/` | 新增用例全绿，且能在改坏实现时失败 |

H1 是最小、最可验证的起点：先复现，再改，再用模拟器场景 0 验收。
### 复现 H1 的最短路径（模拟器）

前置：`hdc list targets` 里有 `127.0.0.1:5555`；应用已装；设置页已存过 ID 服务器/中继/公钥（重装应用会丢）。

```powershell
Set-Location D:\tools\lingqiRemote\lingqiRemote
# 1) 连上并等远端收回键盘权限（场景 0）
powershell -NoProfile -ExecutionPolicy Bypass -File tools\emu\emu-scenario.ps1 -Target 000000 -WaitSec 7 -Shot s0-readonly.jpeg
# 2) 看会话栏标题是否还在布局树里
powershell -NoProfile -ExecutionPolicy Bypass -File tools\emu\emu-tap.ps1 -List -Contains -Text 'EMU'
```

现状：第 2 步查不到（标题宽度塌成 0）；换成 `-Target 100000` 就能查到 `EMU-WINDOWS · 中继`。
对照点：`ControlView.ets` 的 `sessionBar()` 里标题 `layoutWeight(1)` + `maxLines(1)` + 省略号，紧邻的按钮是固定 padding 的 `Text`。

设备内注入（`uitest uiInput`）对本应用的普通界面有效；只有系统输入法首次配置这类弹窗才需要 `tools\emu\win-emu.ps1`。

## 3. 必须等人或设备（AI 无法独立完成）

| 事项 | 为什么 |
| --- | --- |
| 真机签名 | 自动签名要把当前连接的设备写进证书，必须手机连着电脑并在 IDE 里点选 |
| B1–B5（内核连通、身份校验、密码、双显示器、断线重连） | 需要真实 RustDesk 被控端与真机 |
| 01–09 手势与四/十键验收 | 需要真机触控与输入法 |
| 原生帧居中、指纹确认接口 | 模拟器无真实帧、无真实指纹 |

## 4. 接手后的固定动作

1. 读 `AGENTS.md` → `DECISIONS.md` → `TODO.md`，再动代码。
2. 动手前先跑一遍单测与自检，确认基线是绿的。
3. 一次只推进一个编号（H1/H2/H3 或 TODO 里的一项），改完立刻跑验证命令。
4. 收尾时更新 `PROGRESS.md`（做了什么/证据在哪）与 `TODO.md`（标掉完成项）；有决策变更就加 `DECISIONS.md` 一行。
5. 报告只说实测结论，不把「应该可以」写成「已验证」。

## 5. 交给 IDE 内置助手时的开场提示（可直接粘贴）

> 你在 HarmonyOS 工程 `D:\tools\lingqiRemote\lingqiRemote` 里工作。先读根目录的 `AGENTS.md`、`HANDOFF.md`、`DECISIONS.md`、`TODO.md`，严格按 `AGENTS.md` 的硬边界行事：不改代理/防火墙/云端、不预置公共服务器、不读取或写入任何密码与签名材料、不为跑通而降低校验。
> 本轮只做 `HANDOFF.md` 第 2 节的 H1：只读状态下会话栏标题宽度塌成 0。先定位 `ControlView.ets` 的 `sessionBar()` 与 `sessionLabel()`，给出根因假设再改；改完跑单测与 `python tools/check_sources.py`，两者都要绿。
> 不要动签名配置、不要改包名与 SDK 版本、不要为模拟器改产品源码（替身构建靠 `tools/build_emu_hap.ps1` 隔离）。做完把结论写进 `PROGRESS.md` 并在 `TODO.md` 标掉。

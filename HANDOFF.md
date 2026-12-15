# HANDOFF.md — 交接给下一个 AI 助手（或人）

更新时间：2026-12-13（本轮之后），仓库 HEAD `7e74178` 加未提交改动。先读 `AGENTS.md`。

## 1. 现在到哪一步

- 产品源码已全部实现、编译通过；逻辑单测 86/86 全绿，静态自检 24/24。
- **未签名 HAP** 在 `entry/build/default/outputs/default/entry-default-unsigned.hap`，**不可安装**。
- **替身包**（不链接 arm64 内核）在 `D:\tools\lingqiRemote\work\emu-build\out\lingqiRemote-emu-unsigned.hap`，只用于模拟器。
- 已在 HarmonyOS 7.0.1 x86_64 模拟器（`127.0.0.1:5555`，API 26）跑通：连接页、服务器设置与持久化、场景 1–9 与 0、触控映射、侧键、会话页工具。结果见 `PROGRESS.md` 的「模拟器验收结果」。
- 交接队列 H2/H3 已完成；H1 已改代码但**本轮模拟器启动失败**（`devecocli emulator start "Mate 90 Pro"` 超时，`hdc list targets` 为空），尚无设备证据。
- **真机已打通签名与装机**（2026-12-14）：自动签名材料在 `.sign/`（忽略）与用户目录 `.ohos/config`；`build-profile.json5` 的 product 已引用 `"signingConfig": "default"`；`entry-default-signed.hap` 验签通过、装机成功、启动到连接页。详见 `PROGRESS.md` 的「真机签名、装机与启动」。
- **下一步阻塞变成真实被控端**：B2–B5、01–09 与 H1 的只读标题都需要机主在手机上填写真实连接参数并连接一台真实 RustDesk 被控端。

## 2. 可以立刻接手（不需要手机）

| 编号 | 任务 | 改动面 | 验收 |
| --- | --- | --- | --- |
| H1 | 只读/按钮全展开时标题被压成 0 宽（已改为两行会话栏） | `entry/src/main/ets/view/ControlView.ets` 的 `sessionBar()` | 模拟器场景 0 下标题可见且带「· 只读」；其它场景标题不变 |
| H2 | 场景矩阵脚本（已完成，待设备实跑） | `tools/emu/run_matrix.ps1` | 一条命令跑完 0–9 并产出布局树文本；任一场景失败非零退出 |
| H3 | 引擎单测补充（已完成） | `tests/` | 71/71 全绿；破坏实现会失败（已双向验证） |

H1 的设备复核是最小起点：先启动模拟器，再跑 `powershell -NoProfile -ExecutionPolicy Bypass -File tools\emu\run_matrix.ps1 -Scenarios 0`。

### 复现 H1 的最短路径（模拟器）

前置：`hdc list targets` 里有 `127.0.0.1:5555`；应用已装；设置页已存过 ID 服务器/中继/公钥（重装应用会丢）。

```powershell
Set-Location D:\tools\lingqiRemote\lingqiRemote
# 1) 连上并等远端收回键盘权限（场景 0）
powershell -NoProfile -ExecutionPolicy Bypass -File tools\emu\emu-scenario.ps1 -Target 000000 -WaitSec 7 -Shot s0-readonly.jpeg
# 2) 看会话栏标题是否还在布局树里
powershell -NoProfile -ExecutionPolicy Bypass -File tools\emu\emu-tap.ps1 -List -Contains -Text 'EMU'
```

现状：改代码前第 2 步查不到（`tests/out/emu/s0-readonly.txt` 显示 5 个按钮占满 x=70…1280，标题宽度为 0）；`sessionBar()` 已改为两行，需在模拟器上重跑上面两步确认标题带「· 只读」。
对照点：`ControlView.ets` 的 `sessionBar()` 现在是「标题 + 收起/工具」一行、操作按钮一行；标题仍 `layoutWeight(1)` + `maxLines(1)` + 省略号。

设备内注入（`uitest uiInput`）对本应用的普通界面有效；只有系统输入法首次配置这类弹窗才需要 `tools\emu\win-emu.ps1`。

## 3. 必须等人或设备（AI 无法独立完成）

| 事项 | 为什么 |
| --- | --- |
| 真实 RustDesk 被控端与连接参数 | 机主在手机上填写，B2–B5、01–09 与 H1 的只读标题都依赖一次真实会话 |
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
> 本轮先启动模拟器并跑 `tools\emu\run_matrix.ps1 -Scenarios 0`，复核 H1 的两行会话栏是否让标题带「· 只读」；随后按 `TODO.md` 推进。改完跑单测与 `python tools/check_sources.py`，两者都要绿。
> 不要动签名配置、不要改包名与 SDK 版本、不要为模拟器改产品源码（替身构建靠 `tools/build_emu_hap.ps1` 隔离）。做完把结论写进 `PROGRESS.md` 并在 `TODO.md` 标掉。

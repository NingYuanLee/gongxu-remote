# 共序远控（lingqiRemote）

为手机双手办公设计的原生鸿蒙远程桌面主控端。首台目标设备：华为 Pura 80 Pro；被控端：Windows 11 + RustDesk 1.5.5。

- 中文显示名：共序远控；英文显示名、工程名、目录名：`lingqiRemote`
- 正式包名：`com.lingqi.lingqiremote`，已在华为 HarmonyOS 开发者中心创建
- 许可：AGPL-3.0，见 `LICENSE` 与 `NOTICE.md`
- 状态：已有真机调试记录，0.1.0 Release APP 已构建，商店信息已保存为草稿。[上架说明](docs/AGC_SUBMISSION.md) · [商店文案](docs/STORE_LISTING.md) · [验证记录](PROGRESS.md)

## 目录

| 路径 | 内容 |
|---|---|
| `AppScope/` | 应用级配置与名称资源（中文「共序远控」，英文 `lingqiRemote`） |
| `entry/src/main/ets/engine/` | 交互引擎：触点分流、修饰键、右键模式、缩放平移。纯 TypeScript，可在 Node 下单测 |
| `entry/src/main/ets/util/` | 目标解析（ID / IPv4）与服务器地址、公钥校验 |
| `entry/src/main/ets/adapter/` | 远控适配层，唯一接触 `rustdesk-ohrs` HAR 的模块 |
| `entry/src/main/ets/model/` | 连接状态机、本地持久化、数据模型 |
| `entry/src/main/ets/view/`、`pages/` | 管理页（连接 / 设置）、控制页、侧键栏 |
| `libs/rustdesk-ohrs.har` | 候选 RustDesk 原生内核，未修改，来源见 `NOTICE.md` |
| `tests/` | 逻辑单测（Node 内置测试运行器） |
| `tools/` | 构建脚本、签名后的一键部署脚本、图标生成脚本、源码静态自检脚本、替身构建脚本与替身内核（`tools/emu/`） |

## 本地验证（不需要鸿蒙工具链）

⟦FENCE⟧powershell
# 逻辑单测：交互引擎、视口、目标解析、服务器校验
node --import ./tests/register.mjs --test tests/engine.test.ts tests/viewport.test.ts tests/target.test.ts tests/server.test.ts tests/sidekeys.test.ts

# 源码静态自检：编码、括号配平、空白
python tools/check_sources.py
⟦FENCE⟧

## 构建与安装

需要 DevEco Studio 及其配套的 SDK、hvigor、ohpm、hdc。本机已安装 DevEco Studio 26.0.1.450（`D:\Program Files\Huawei\DevEco Studio`）。

⟦FENCE⟧powershell
# 一键构建调试 HAP：使用 IDE 自带工具链；配置了签名时产出可安装的签名包，否则产出未签名包
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_hap.ps1
⟦FENCE⟧

```powershell
# 签名就绪后的一键流程：构建 → 验签 → 装机 → 启动 → 抓日志 → 截图（证据写入 tests\out\device\，该目录已被忽略）
powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1

# 只检查环境与选包，不接触设备
powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1 -DryRun
```

签名与装机：真机调试必须签名，自动签名需要登录华为账号并让设备连上电脑（数据线或无线调试），步骤见 `PROGRESS.md` 的「需要机主操作」。签名材料不进入 Git。

## 替身构建（本地模拟器）

内核 HAR 只有 arm64-v8a，本地模拟器是 x86_64，装不上也加载不了。替身构建产出一个**不链接内核**的未签名包，用来在模拟器上验证界面、状态机与触控引擎；它不连接任何服务器、不渲染画面，也不解决真机签名。

```powershell
# 产物：D:\tools\lingqiRemote\work\emu-build\out\lingqiRemote-emu-unsigned.hap
powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_emu_hap.ps1

# 模拟器在线时装机、启动、抓日志、截图（证据写入 tests\out\emu\，该目录已被忽略）
powershell -NoProfile -ExecutionPolicy Bypass -File tools\deploy.ps1 -HapPath D:\tools\lingqiRemote\work\emu-build\out\lingqiRemote-emu-unsigned.hap -SkipVerify -EvidenceDir tests\out\emu
```

脚本不改产品工程：按白名单复制到暂存目录，在副本里把适配层的内核导入换成 `tools/emu/EmuKernel.ets`，并用不含内核依赖、不含签名配置的最小配置重建 `oh-package.json5` 与两个 `build-profile.json5`。构建后会核对产物是未签名包且不含 `libs/`。

场景由目标 ID 的首位数字选择（IP 目标一律走成功路径）：

| 首位 | 场景 | 首位 | 场景 |
|---|---|---|---|
| 1 | 直接成功 | 6 | 连上 5 秒后意外断开 |
| 2 | 需要密码 | 7 | 内核永不响应（验证应用自身超时） |
| 3 | 第一次密码错 | 8 | 连上 5 秒后事件通道中断（验证连续失败 3 次结束会话） |
| 4 | 密码后两步验证 | 9 | 启动会话报错 |
| 5 | 被控端拒绝 | 0 | 连上 3 秒后收回键盘权限（验证只读拦截） |

服务器设置页的守卫分支用公钥取值触发：`bad` 内核拒绝并带逐字段错误，`drift` 回读的中继服务器不一致，`driftkey` 回读的公钥不一致，`public` 回读声称在用公共服务器。

替身内核只记录事件类型、坐标、按键名与文本长度，不记录输入内容、连接目标与服务器配置。

## 边界

- 不预置、不回退到任何公共服务器。ID 服务器、中继服务器、公钥由机主在手机「设置」页填写，只保存在本机。
- 不保存密码。密码由机主在手机端输入后直接交给内核认证，不写入代码、日志或 Git。
- 真实地址、设备 ID、公钥、签名材料、输入内容不进入源码、测试夹具与提交记录。

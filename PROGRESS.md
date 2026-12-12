# 进度

更新：2026-12-12 · 阶段：A（准备独立工程）收尾，B（独立集成验证）待启动

## 当前基线

- 产品工程：`lingqiRemote\`，独立 Git 仓库，首个提交见 `git log`
- 参考副本：`..\work\ToRustDesk-reference\`，固定提交 `cb6d561235303752e56c2b96b46da39eca6735e4`，只读
- 候选内核：`libs\rustdesk-ohrs.har`，SHA-256 `0A9239…59FAE`，来源与许可见 `NOTICE.md`
- 技术路线：方案二（复用内核、自研上层），**尚未确认为基线**，需 B1–B5 全部通过
- 目标手机：华为 Pura 80 Pro，HarmonyOS 7（API 26.0.0）；开发者选项、USB 调试与本机授权已由机主完成

## 本阶段已完成

| 工作 | 状态 | 证据 |
|---|---|---|
| 工具链与工程现状核查 | 已完成 | git 2.56.0、Node v24.22.3、Python 3.14.3 可用；`hdc`、`ohpm`、`hvigorw`、`java` 缺失；DevEco Studio 未安装 |
| 参考副本获取与校验 | 已完成 | HEAD 与固定提交一致，工作区干净；HAR 摘要一致 |
| 独立工程骨架 | 已编码 | AppScope、entry、hvigor、oh-package、`libs/` HAR 与许可 |
| 交互引擎与校验模块 | 已编码 | `engine/`、`util/` 共 7 个文件 |
| 适配层、状态机、界面 | 已编码 | `adapter/`、`model/`、`view/`、`pages/` 共 9 个文件 |
| 逻辑单测 | 已通过 | 55 项全绿，命令见 `README.md` |
| 源码静态自检 | 已通过 | `python tools/check_sources.py`，23/23 |
| HAR 导入核对 | 已完成 | 适配层 18 个导入名与签名逐项对照 `package/libs/index.d.ts`，全部匹配 |
| 六键逻辑单测 | 已通过 | Esc、Tab、Alt、退格、空格、Win 的列顺序、修饰语义与阶段开关，14 项 |
| ArkTS 禁用语法扫描 | 已通过 | `any`、`var`、`for…in`、`apply/call/bind`、`delete`、动态下标赋值均无命中 |
| 工程文档 | 已完成 | `README.md`、`ARCHITECTURE.md`、`DECISIONS.md`、`TODO.md`、`NOTICE.md` |
| 独立 Git 仓库 | 已完成 | 首个提交包含全部源码、HAR 与文档 |

## 测试证据

```text
node --import ./tests/register.mjs --test tests/engine.test.ts tests/viewport.test.ts tests/target.test.ts tests/server.test.ts tests/sidekeys.test.ts
tests 55 / pass 55 / fail 0

python tools/check_sources.py
23/23 files passed
```

单测覆盖：第 7 节 01–05 与 07 的逻辑事件序列（模拟发送器）、视口换算与缩放边界、目标解析、服务器地址与公钥校验、其余六键的列顺序与修饰语义、阶段开关（控制页只接四键）。**单测只证明事件顺序与换算正确，不等于真机通过。**

## 验收状态

状态分级：已编码、已编译、已装机、真机通过、待验证。

### B 阶段（独立集成验证）

| 编号 | 状态 | 说明 |
|---|---|---|
| B1 独立构建与加载 | 待验证 | 无工具链，未编译、未装机 |
| B2 配置与认证 | 待验证 | 公共服务器守卫与认证流程已编码；`usingPublicServer` 可靠性未核实 |
| B3 画面 | 待验证 | 表面绑定、缩放与渲染尺寸已编码 |
| B4 输入 | 待验证 | 键鼠与文本发送已编码，未在远端验证 |
| B5 释放与重连 | 待验证 | `releaseAll` 与会话清理已编码 |

### 第 7 节真机验收

| 编号 | 状态 | 说明 |
|---|---|---|
| M1 | 待验证 | 两页签、回填与去设置流程已编码 |
| M2 | 待验证 | 设备保存、整行重连、去重已编码 |
| M3 | 待验证 | 只接受 IPv4 加可选端口；内核直连行为未实测 |
| M4 | 待验证 | 取消、错误密码、主动与意外断开已编码 |
| M5 | 待验证 | 重命名、移除、服务器身份校验已编码 |
| 01–05 | 逻辑单测覆盖，真机待验证 | 四键已接入控制页 |
| 06 | 部分编码 | 控制页只渲染 Shift、Ctrl、回车、右键四个键；其余六键的引擎逻辑与单测已就绪，待 01–05 通过后接入 |
| 07 | 逻辑单测覆盖，真机待验证 | 释放路径与只读拦截已编码 |
| 08 | 部分编码 | 手动输入法入口与拦截已编码，中文组字行为未验证 |
| 09 | 待验证 | 需真机与两种网络 |

## 阻塞

- 缺 DevEco Studio、HarmonyOS SDK、`hdc`、`ohpm`、`hvigorw`、`java`：无法构建 HAP、无法安装到手机。
- 缺调试签名，需在 DevEco Studio 登录后配置。

## 需要机主操作

1. 从[华为官方开发工具页](https://developer.huawei.com/consumer/cn/deveco-studio/)下载安装 DevEco Studio 26.0.0 Release，自带 HarmonyOS SDK 26.0.0；首次启动登录华为开发者账号。
2. Project Structure → Signing Configs 勾选自动调试签名。
3. 装机后在手机「设置」页填写自建 ID 服务器、中继服务器与公钥。

已完成：手机开发者选项、USB 调试与本机授权（机主 2026-12-12 确认）。

## 下一步

工具链到位后：同步依赖并构建 debug HAP → 修首批编译错误 → B1–B5 → 四键真机验收 01–05 → 补齐十键与中文输入 → 06–09。

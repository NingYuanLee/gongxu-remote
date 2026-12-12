# 待办

## 需要机主操作（阻塞 B 阶段）

1. 从[华为官方开发工具页](https://developer.huawei.com/consumer/cn/deveco-studio/)下载并安装 DevEco Studio 26.0.0 Release，SDK 随 IDE 安装。首次启动登录华为开发者账号。
2. 在 DevEco Studio 的 Project Structure → Signing Configs 勾选自动调试签名。
3. 在手机「设置」页填写自建 ID 服务器、中继服务器与公钥。

已完成：手机开发者选项、USB 调试与本机授权；手机系统为 HarmonyOS 7（API 26.0.0）。

## 开发侧（工具链到位后）

1. 按 IDE 实际版本对齐 `modelVersion` 与 SDK 版本；改 SDK 版本前先用 Tools → API Change Assistant 核对 20→26 的 API 变化并逐条处理。然后用 IDE 配套 `ohpm` 同步依赖、`hvigorw` 构建 debug HAP，定位首批编译错误。
2. 跑通空白页与初始化，确认 HAR 加载无缺失符号。
3. 逐项验证 B1–B5 并记录证据。
4. 四键真机验收 01–05，通过后补齐其余六键。
5. 验证 IME 拦截对中文组字的实际行为，必要时改方案。
6. 完成 06–09，补齐横竖屏与键盘避让细节。

## 已知风险

| 风险 | 影响 | 应对 |
|---|---|---|
| `usingPublicServer` 可能不可靠 | 公共服务器回退守卫失效 | B2 实测空配置与自建配置两种情形 |
| IP 直连路径未实测 | M3 无法完成 | 在授权环境分别测直连可用与不可用 |
| 原生帧居中假设 | 缩放后坐标偏移 | B3 与 05 用四角点击核对 |
| IME 组字语义 | 中文输入重复或丢字 | 08 实测；不行则改为上屏后发送 |
| 指纹确认接口未知 | 首次直连可能卡在确认 | 查上游与内核行为，必要时补桥接 |

## 可选增强（HAR 已导出，待评估）

| 接口 | 用途 |
|---|---|
| `runtimeTestServerConfig` | 保存设置前预检服务器，不必先写入内核 |
| `runtimeGetFingerprint` | B2 核对内核实际采用的服务器公钥指纹 |
| `sessionReconnect` | 意外断开后在原会话上重连，替代重新建会话 |
| `inputInterceptorStart` / `inputInterceptorPollEvents` / `inputInterceptorStop` | D 阶段评估自动弹键盘时查看语义 |

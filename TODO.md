# 待办

## 需要机主操作（当前唯一阻塞）

1. 用数据线把手机接回电脑。
2. 在 DevEco Studio 登录华为开发者账号（账号与口令由机主本人输入）。
3. File → Project Structure → Project → Signing Configs → 勾选 Automatically generate signature（HarmonyOS 工程同时勾 Support HarmonyOS）→ Apply。
4. 告知「已签名」，我重新构建并交付可安装的 HAP 与安装步骤。

备选：自动签名不可用时，走 AppGallery Connect 手动签名（调试证书、登记调试设备、调试 Profile）。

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
| 内核回读格式可能与预期不同（例如公钥被规范化、地址带默认端口） | 保存设置或按 ID 连接被误阻止 | B2 实测：确认正常回读能通过；若被阻止，对照界面提示与 `runtimeGetServerConfig` 的原始回读再调整比较规则 |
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

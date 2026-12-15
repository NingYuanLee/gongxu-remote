# AppGallery 提交流程（灵栖远控）

> 需要机主本人操作，涉及华为开发者账号、实名认证、APP 备案与发布证书。

## 1. 前置

- 华为开发者联盟账号完成实名认证。
- AGC 创建应用，包名必须是 `com.lingqi.lingqiremote`。
- 中国大陆分发需完成工信部 APP 备案，并在 AGC 填写备案号。
- 远程控制类应用可能要求补充用途说明，按审核意见补充。

## 2. 发布签名（不要用调试签名）

1. 在 AGC「证书、APP ID 和 Profile」中创建发布证书（.cer/.p12）与发布 Profile（.p7b）。
2. DevEco Studio → File → Project Structure → Signing Configs：选择 release，导入上述材料。
3. 确认工程根 `build-profile.json5` 的 product 使用 release signingConfig。
4. 构建 release HAP：`powershell -NoProfile -ExecutionPolicy Bypass -File tools\build_hap.ps1`
5. 产物在 `entry/build/default/outputs/default/`，上传 AGC 前确认已使用发布证书签名。

签名材料不要提交到 Git（`.gitignore` 已排除 `.sign/`、`*.p12`、`*.cer`、`*.p7b`、`*.pem`）。

## 3. 商店信息

| 字段 | 内容 |
| --- | --- |
| 应用名称 | 灵栖远控 |
| 副标题 | 远程桌面 · 手机控电脑 |
| 分类 | 工具 > 效率 / 远程办公 |
| 隐私政策 URL | https://ningyuanlee.github.io/lingqiRemote/privacy.html |
| 包名 | com.lingqi.lingqiremote |

详细描述、关键词见 `docs/STORE_LISTING.md`。

## 4. 权限用途说明（审核用）

- `ohos.permission.INTERNET`：连接用户自行配置的 ID/中继服务器与被控设备，传输画面与输入事件。
- `ohos.permission.VIBRATE`：按键与滚轮的短振反馈。

## 5. 数据安全与年龄分级

- 是否收集个人信息：否（连接配置仅存本机；无自建后端）。
- 数据是否共享给第三方：否（仅通过用户配置的服务器传输会话数据）。
- 是否含广告：否。
- 是否含内购：否。
- 年龄分级建议：3+；按 AGC 问卷如实填写（无暴力、色情、赌博、恐怖内容）。

## 6. 截图清单

1. 控制页横屏（画面 + 两侧按键）
2. 指针/触摸板模式抽屉
3. 软键盘中文输入
4. 设备列表（就绪/未就绪）
5. 服务器设置页（隐去真实地址、公钥、ID）
6. 应用图标

截图不得出现真实设备 ID、服务器地址、公钥、密码或个人信息。

## 7. 审核备注模板

> 本应用为远程桌面主控端，仅用于连接用户本人或已获授权的设备。应用不预置任何公共服务器，首次使用需在设置中填写用户自建的 ID/中继服务器与公钥。应用不保存密码；勾选“记住密码”时由远控内核加密保存。应用仅申请网络与振动权限，不收集个人信息。

## 8. 常见退回原因

- 使用调试证书签名 → 换成发布证书/Profile。
- 未完成 APP 备案 → 补备案号。
- 隐私政策打不开 → 确认 URL 公网可访问。
- 截图含真实 ID/服务器信息 → 重新截图。
- 描述暗示可控制他人设备 → 改为“本人或已授权设备”。

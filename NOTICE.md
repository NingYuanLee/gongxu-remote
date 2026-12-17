# 第三方组件与来源记录

记录本工程包含或参考的第三方材料：上游版本、路径、改动、许可。

## 1. rustdesk-ohrs（随工程分发的二进制 HAR）

| 项 | 值 |
|---|---|
| 用途 | RustDesk 原生内核的鸿蒙桥接：协议通信、认证加密、直连与中继、解码与渲染 |
| 来源仓库 | https://github.com/llllliuke/ToRustDesk |
| 固定提交 | `cb6d561235303752e56c2b96b46da39eca6735e4` |
| 上游路径 | 仓库根目录 `rustdesk-ohrs.har` |
| 本工程路径 | `libs/rustdesk-ohrs.har`，原样复制，未修改 |
| 文件大小 | 7,497,764 字节 |
| SHA-256 | `0A92391045DDA0703C791904E14C5F6A7442409AE3EC147B52042EDCD2159FAE` |
| 包声明 | name `rustdesk-ohrs`，version `0.1.0`，author FrankHan，compatibleSdkVersion 12 |
| 内含原生库 | `package/libs/arm64-v8a/librustdesk_native_har.so`（17,372,504 字节）、`package/libs/arm64-v8a/libc++_shared.so`（1,262,504 字节） |
| 包内许可 | MIT，全文见 `libs/rustdesk-ohrs.LICENSE` |
| 改动 | 无。工程只通过 `import { … } from 'rustdesk-ohrs'` 调用其导出函数 |

### 许可说明

HAR 内的 `package/LICENSE` 声明为 MIT；其来源仓库 ToRustDesk 整体采用 AGPL-3.0，HAR 内的原生库由 RustDesk 上游代码构建。两处声明不一致，本工程按更严格的 AGPL-3.0 处理：根目录保留上游 `LICENSE` 全文，`oh-package.json5` 声明 `AGPL-3.0`。对外分发前需重新核对许可义务、源码提供义务与商标、签名、商店要求。

原生桥接组件的[对应源码、基线和补丁](https://github.com/llllliuke/ToRustDesk/tree/cb6d561235303752e56c2b96b46da39eca6735e4/third_party/rustdesk-harmony-source)及[构建说明](https://github.com/llllliuke/ToRustDesk/blob/cb6d561235303752e56c2b96b46da39eca6735e4/docs/build-environment.md)见固定提交。核对 Git 原始文件时，两份补丁与该目录的 SHA256SUMS 一致。未从这些补丁重建 HAR。

## 2. 参考阅读的上游文件

以下文件只在固定提交的参考副本中阅读，用于核对接口与行为，**没有复制进产品工程**。相对 `work/ToRustDesk-reference/entry/src/main/ets/`。

| 文件 | 阅读目的 |
|---|---|
| `pages/rustdesk/RustDeskNativeApi.ets` | HAR 导出函数的 ArkTS 包装与调用顺序 |
| `pages/rustdesk/NativeSessionBridge.ets` | 会话增删启停与回调处理 |
| `pages/rustdesk/RustDeskIndex.ets` | 事件处理、软键盘与按键发送、XComponent 用法 |
| `pages/rustdesk/RustDeskInputController.ets`、`RustDeskInputMapper.ets` | 键鼠载荷格式 |
| `pages/rustdesk/RustDeskSessionTypes.ets`、`RustDeskTypes.ets`、`RustDeskDirectoryTypes.ets` | 会话、事件与 `ServerConfig` 字段 |
| `pages/rustdesk/RustDeskViewportModel.ets`、`RustDeskSurfaceController.ets` | 视口换算与表面生命周期 |

## 3. 自研部分

界面（`pages/`、`view/`）、交互引擎（`engine/`）、校验（`util/`）、状态与持久化（`model/`）、适配层（`adapter/`）、测试与工具脚本均为本工程新写。

## 4. 其他

- 当前应用图标与启动图标采用灵栖形象（提交 647041f）。以 AppScope 和 entry 的实际资源为准，发布前核实原始素材使用权。
- 未使用芝麻远控或 Resk 的代码。

# Godot Mini Game 工程开发与验证规范

本文件面向维护者与 AI Agent，只记录本仓库的工程红线、架构约束与测试协议；产品介绍、安装方式、导出配置项与 SDK 用法见 [README.md](README.md)。

## 仓库边界与关键入口

- `addons/godot-minigame/`：编辑器导出插件、三平台原生导出扩展、运行时适配层与 `MiniGameSDK`（**严禁**携带或提交引擎二进制产物）。
- `support-matrix.json` 与 `addons/godot-minigame/editor/certified_templates.json`：平台契约、Godot 版本/提交与认证模板 SHA-256 真源。
- `scripts/`：引擎模板构建、认证清单同步与本地打包测试脚本。
- `test/`：Node 单元测试（`*.test.mjs`）与 Godot headless 测试（`*_test.gd`）。

## 工程红线与运行时不变量

- **三平台存储统一**：微信（`wx`）、抖音（`tt`）、TikTok（`TTMinis.game`）统一使用 `storageBackend: "files"`（基于宿主 `FileSystemManager`），不得重新引入平台专属存储分叉。
- **平台硬契约**：TikTok 导出必须移除 `eval(` token 且保留原音频驱动检测（不得启用 ScriptProcessor 驱动）；抖音 `game.json` 使用 `subPackages`，微信与 TikTok 使用 `subpackages`。
- **Emscripten 6+ 沙箱兼容**：`exporter.gd` 注入 `godot.js` 的作用域 preamble 必须同时将裸 `document`、`window`、`navigator`、`indexedDB` 绑定到 `GameGlobal.__adapter`；运行时微任务调度统一使用 `Promise.resolve().then(...)`，避免在开发者工具沙箱 Proxy 中裸调用 `queueMicrotask` 或原生 getter 触发 `Illegal invocation`。
- **IDBFS 与 VFS 不变量**：
  - 同一事务内的多条写/删操作批量落盘一次 `manifest.json`；
  - `readHostFile` 优先原始二进制 `ArrayBuffer` 读取（0 字节文件跳过宿主读），仅在宿主返回异常数据时回退 Base64；
  - 运行期 LRU 淘汰必须通过 `setEvictHook` 同步调用 `FS.unlink` 清理 MEMFS，确保再次 `forcePersistentSync()` 及冷重启后无僵尸复活；
  - `loader.js` 的 `onHide` 刷盘需联动 `idbfs.flush()`，同步落盘防抖窗口内的访问时间；
  - 遗留 `FS.__mgDirty` 脏追踪保持按需懒安装，默认 IDBFS 路径零额外 `FS.*` 包装开销。
- **导出事务与补丁幂等**：`exporter.gd` 维持 staging + 目标目录锁 + 备份 + 进程内回滚与受管产物 SHA-256 校验；修改 `godot.js` 补丁时必须保证幂等且通过 `node --check` 语法检查。
- **契约与文档联动**：改动导出配置项、平台契约、`MiniGameSDK.gd` 公开方法/信号数或 GitHub Actions 工作流名称时，同步更新 `README.md` 与 `support-matrix.json`。

## 自动化测试基线

每次代码改动后必须运行：

1. **Node 全量测试**：`node --test test/*.test.mjs`（含 `readme_homepage`、`release_contract`、`idbfs_storage`、`persistence_sync`、`sdk_bridge`、`loader_runtime`、`adapter_layout` 等）。
2. **Godot headless 测试**：修改 `exporter.gd`、导出平台或 `MiniGameSDK.gd` 时，运行 `export_platform_test.gd`、`minigame_sdk_test.gd` 及 `exporter_platform_contract_test.gd`。

## 多引擎版本测试矩阵

按 Emscripten 与 JS 胶水代码代际分为 3 条核心路径，无需每次遍历全部小版本：

| 场景 | 必测 Godot 版本 | Emscripten | 覆盖的胶水与补丁特征 |
|---|---|---|---|
| **日常改动（2 个版本）** | `4.7.2.stable` | `4.0.11` | 主力认证线；无 assertions、压缩 WASM import 键名（校验 TikTok 禁用 `eval`） |
| **日常改动（2 个版本）** | `4.8.stable` | `6.0.12` | 新一代胶水：`globalThis.window` 探测、裸标识符 `indexedDB`、新版 `instantiateWasm` / `AudioWorklet` / `isWebGLAvailable` |
| **发版 / 改 `exporter.gd` 补丁（+1 个版本）** | `4.6.3.stable` | `4.0.11` | 保留 assertions 的旧胶水形态、`connectPositionWorklet` 与 `editorCommits` 映射 |

同 minor 下的其他旧补丁版本（`4.5.x`、`4.6.0–4.6.2`、`4.7.0–4.7.1`）不要求每次手测，由自动化合约测试与 CI 兜底；仅在更新对应模板哈希或修复特定版本问题时点测。

## 版本 × 平台正交验证

避免做「版本 × 平台」全量笛卡尔测试，采用正交配对：

- **日常模拟器冒烟（2 组）**：
  - `4.8.stable` × **抖音开发者工具**（优先使用 `douyinide` CLI 验证首帧渲染、控制台零报错及 IDBFS 批量写盘/淘汰/冷重启恢复闭环；涉及 Spine 改动时使用 Spine 4.3 模板一并验收）。
  - `4.7.2.stable` × **微信开发者工具**（覆盖 `wx` 宿主与微信 `FileSystemManager` 差异）。
- **TikTok 改动或发布前回归（+1 组）**：
  - 任选 `4.7.2.stable` 或 `4.8.stable` 通过 `ttmg` 完成 **TikTok 真机验收**（重点验证 `storageBackend: "files"` 写盘与退后台重启读档）。

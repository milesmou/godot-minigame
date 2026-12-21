# 动态链接（dlink）小游戏实测工程

本目录提供一个轻量、零外部大依赖的 Godot 4 GDExtension 动态链接测试工程，用于在小游戏平台（微信 / 抖音 / TikTok）端到端验证四文件 dlink 模板与自定义 `.wasm` 扩展的动态加载和跨语言调用。

## 目录说明

- `extension/dlink_probe.c`：纯 C 编写的最小 GDExtension（不依赖 `godot-cpp` 或 Spine 资源），注册 `DlinkProbe` 类（继承 `RefCounted`），提供：
  - `ping() -> String`（返回 `"dlink-probe-ok"`）
  - `add(a: int, b: int) -> int`（返回 `a + b`）
  - `bump_counter() -> int`（实例计数递增）
  - `get_global_hits() -> int`（全局静态数据段计数）
- `bin/dlink_probe.gdextension`：Web 单线程动态链接库声明。
- `project.godot` / `main.tscn` / `probe.gd`：独立探测场景。启动时自动验证扩展加载、类注册、方法调用与状态保持，绘制 PASS/FAIL 页面并提供交互按钮反复调用 `DlinkProbe.bump_counter()`。
- `export_dlink.gd`：调用正式 `addons/godot-minigame/editor/exporter.gd` 的 `export_mini_game_with_pack` 导出目标平台产物（插件会自动发现工程 `.gdextension`、提取 `dylink.0` 头、复制扩展至 `engine/` 并注册到 `__godotDlink` 与 `.godot-mini-game-export.json`）。
- `prepare_dlink_test.py`：一键编译 C 扩展为 WebAssembly side module、准备合规四文件 dlink 模板并调用正式插件导出小游戏目录。
- `verify_dlink_runtime.mjs`：在 Node 中模拟受限的 path-only `WXWebAssembly` / `TTWebAssembly` 宿主（无 `compile` / `Module` / `Instance`，支持 `--void-grow`），离线验证 4 个 WASM 模块（`godot.dlink.callbacks.wasm`、`godot.wasm.br`、`godot.side.wasm.br`、`libdlink_probe...wasm.br`）动态链接闭环。

## 环境要求

- Node.js 22+
- Python 3.10+
- Emscripten SDK（与 dlink 模板匹配的 `emcc`，例如 `4.0.11`）
- 与四文件 dlink 模板版本及 commit 精确匹配的 Godot 编辑器（例如 `4.7.2.stable`）
- 四文件 dlink 引擎模板（含 `godot.js`、`godot.wasm.br`、`godot.side.wasm.br` 与 `template.json`；也兼容旧 `version.txt` 实验归档，脚本会自动在 `build/dlink-test/` 下转换为合规 `template.json` 模板）

## 一键构建与导出

在仓库根目录运行：

```powershell
# 导出抖音小游戏测试包（默认输出到 build/dlink-test/douyin）
python test/dlink/prepare_dlink_test.py `
  --platform douyin `
  --godot "<path-to-godot>" `
  --emsdk "<path-to-emsdk>" `
  --template "<path-to-dlink-template.zip>"

# 导出微信小游戏测试包（预览大型 godot.js 可选传入 --esbuild 降级 ES2017）
python test/dlink/prepare_dlink_test.py `
  --platform wechat `
  --appid "<your-wechat-appid>" `
  --godot "<path-to-godot>" `
  --emsdk "<path-to-emsdk>" `
  --template "<path-to-dlink-template.zip>"

# 导出 TikTok Mini Game 测试包
python test/dlink/prepare_dlink_test.py `
  --platform tiktok `
  --appid "<your-tiktok-client-key>" `
  --godot "<path-to-godot>" `
  --emsdk "<path-to-emsdk>" `
  --template "<path-to-dlink-template.zip>"
```

## Node 离线动态链接验证

验证导出产物在缺少 `WebAssembly.compile` / `Module` / `Instance` 的受限小游戏宿主下可完成四模块动态链接，同时验证 `Table.grow()` 返回 `undefined` 的兼容路径：

```powershell
node test/dlink/verify_dlink_runtime.mjs build/dlink-test/douyin
node test/dlink/verify_dlink_runtime.mjs build/dlink-test/douyin --void-grow
```

看到 `DLINK_RUNTIME_VERIFY_PASS` 即表示 4 个 WASM 模块均按路径实例化成功、回调表分配正常且扩展入口符号 `dlink_probe_library_init` 已导出。

## 开发者工具与真机验收标准

将导出目录（如 `build/dlink-test/douyin` 或 `build/dlink-test/wechat`）导入对应平台开发者工具并运行：

1. 首帧页面显示绿色背景和 `DLINK TEST PASS`；
2. 控制台依次输出：
   - `DLINK_CHECK ext=true format_ok=true class=true can_instantiate=true`
   - `DLINK_CALL ping=dlink-probe-ok add=42 counter1=1 counter2=2 global_hits=2 ok=true`
   - `DLINK_TEST_PASS`
3. 点击页面中的 `Call DlinkProbe.bump_counter()` 按钮，`counter` 与 `global_hits` 实时递增并输出 `DLINK_BUMP ...`，控制台零报错。

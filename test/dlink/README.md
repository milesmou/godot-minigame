# Godot 4.7.2 动态链接实验

在仓库根目录运行。构建使用 Emscripten 4.0.11、单线程 Release 和 `dlink_enabled=yes`。模板含 `godot.js`、`godot.wasm.br`、`godot.side.wasm.br`、`version.txt` 四个文件，`version.txt` 仍为三列（版本、提交、联合 SHA-256），校验值覆盖 JS、主模块和 Godot 侧模块。`godot-minigame` 插件现已支持导入和导出四文件 dlink 模板，同时保留旧三文件静态模板兼容。

```powershell
python scripts/build_dlink_experiment.py --emsdk "$sdk"
python scripts/prepare_dlink_spine.py --godot "$godot" --base "$base" --extension "$extension" --license "$license"
```

- `$sdk` 指向已激活的 Emscripten SDK 根目录，`$godot` 指向 Godot 4.7.2 编辑器。
- `$base` 使用当前插件导出的空白小游戏目录，只用它提供启动脚本和分包结构。默认使用抖音。测试微信时使用微信导出目录，并在第二条命令中加上 `--platform wechat`。实验脚本会使用自己的测试场景和 Web 资源包。
- `$extension` 使用 [Spine 4.3 官方扩展原包](https://spine-godot.s3.eu-central-1.amazonaws.com/4.3/4.7.2-stable/spine-godot-extension-4.3-4.7.2-stable.zip)，`$license` 指向对应 spine-runtimes 的 LICENSE。
- 已有实验模板时可跳过编译，通过 `--template` 指定实验 ZIP。默认输出在 `build/spine-check/dlink/douyin`，用抖音开发者工具以小游戏方式导入。

微信实验目录为 `build/spine-check/dlink/wechat`。从微信开发者工具的「小游戏 → 导入」选择该目录，使用测试号或有权限的小游戏 AppID。微信加载器对跨 JavaScript 环境抛出的 TypeError 也会调用 Emscripten 的函数表转换逻辑。

微信预览需要把大型 `godot.js` 的语法降级到 ES2017。使用 `npm install --prefix build/spine-check/dlink/preview-tools --save-exact esbuild@0.25.12` 安装，在 Windows 上给生成脚本传入 `--esbuild build/spine-check/dlink/preview-tools/node_modules/@esbuild/win32-x64/esbuild.exe`。如果 PATH 中已有 esbuild 可省略此参数。

实验脚本从包内路径加载引擎和官方 Spine 扩展，构建时提取 `dylink.0` 信息。正式插件导出会生成 `engine/godot.dlink.callbacks.wasm` 提供函数表转接，并在 `godot.js`/`adapter.js`/`fetch.js` 中进行 dlink 路由；实验脚本使用自己的 `wechat_no_compile.cjs` 验证缺少 `compile`、`Module` 和 `Instance` 构造器时的初始化路径。Spine 库仅做 Brotli 压缩。

测试场景使用官方 `spineboy-pro` 4.3 资源和 `walk` 动画，验证真实骨架加载、动画轨道推进、`hip` 骨骼位移以及 `SpineSprite` 绘制。`spineboy` 样例来自 [spine-runtimes 4.3](https://github.com/EsotericSoftware/spine-runtimes/tree/4.3/examples/spineboy)，许可见 `test/dlink/spineboy/SPINE_RUNTIMES_LICENSE.txt`。

运行 `node test/dlink/wechat_no_compile.cjs --void-grow` 模拟函数表扩容成功但没有返回旧长度的情况。微信加载器使用独立的数值索引分配回调和侧模块，首次扩容及每次侧模块扩容都会打印 `DLINK_WX_TABLE_V2`，方便对照真机返回值。

执行 `node test/dlink/wechat_no_compile.cjs` 验证缺少 compile、Module 和 Instance 构造器时的初始化。看到 `WX_NO_COMPILE_PASS` 表示完成动态链接。真机需额外确认日志依次出现 `DLINK_WX_INSTANTIATE_ONLY`、`DLINK_CALLBACKS_READY` 和 `SPINE_DLINK_PASS`。

通过条件为控制台出现 `DLINK_CHECK ext=true class=true`、有效的 `SpineSprite.get_update_mode()` 返回值、`DLINK_ANIM name=walk loaded=true advanced=true moved=true`、`SPINE_ANIM_PASS` 与 `SPINE_DLINK_PASS`，同时画面持续显示 Spineboy 行走动画。

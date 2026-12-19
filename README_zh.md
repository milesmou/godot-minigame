<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/banner-dark-v2.png" />
    <img src="assets/banner-light.png" width="720" alt="Godot 项目通过 Godot Mini Game 导出为微信、抖音与 TikTok 小游戏" />
  </picture>
</p>

<h1 align="center">Godot Mini Game</h1>

<p align="center">
  <strong>在 Godot 编辑器里，一键把游戏导出为微信、抖音与 TikTok 小游戏。</strong>
</p>

<p align="center">
  <a href="https://github.com/AnranS/godot_for_minigame/releases/latest"><img alt="最新版本" src="https://img.shields.io/github/v/release/AnranS/godot_for_minigame?display_name=tag&style=flat-square" /></a>
  <a href="https://github.com/AnranS/godot_for_minigame/actions/workflows/smoke-test-export.yml"><img alt="导出测试" src="https://img.shields.io/github/actions/workflow/status/AnranS/godot_for_minigame/smoke-test-export.yml?branch=main&label=export%20tests&style=flat-square" /></a>
  <img alt="Godot 4.6.1、4.6.3 与 4.7.2" src="https://img.shields.io/badge/Godot-4.6.1%20%7C%204.6.3%20%7C%204.7.2-478CBF?logo=godot-engine&logoColor=white&style=flat-square" />
  <a href="LICENSE"><img alt="MIT 许可证" src="https://img.shields.io/github/license/AnranS/godot_for_minigame?style=flat-square" /></a>
</p>

<p align="center">
  <strong><a href="https://github.com/AnranS/godot_for_minigame/releases/latest">下载 v0.3.6</a></strong> ·
  <a href="https://anrans.github.io/godot_for_minigame/quick-start/">快速开始</a> ·
  <a href="https://anrans.github.io/godot_for_minigame/guide/">接入指引</a> ·
  <a href="https://anrans.github.io/godot_for_minigame/api/">API 文档</a> ·
  <a href="https://github.com/AnranS/godot_for_minigame/releases/tag/promo-video-1">介绍视频</a> ·
  <a href="#支持作者">支持作者</a> ·
  <a href="README.md">English</a>
</p>

<table>
  <tr>
    <td align="center" width="25%"><h3>0 额外依赖</h3><sub>不装 Node.js、Emscripten、Brotli，也不下载 Godot Web 导出模板</sub></td>
    <td align="center" width="25%"><h3>3 个平台</h3><sub>微信、抖音与 TikTok，同一个 Godot 项目导出</sub></td>
    <td align="center" width="25%"><h3>230 个 SDK 方法</h3><sub>另有 86 个信号，调用前先检测宿主能力</sub></td>
    <td align="center" width="25%"><h3>3 个 Godot 版本</h3><sub>4.6.1 · 4.6.3 · 4.7.2，引擎与编辑器精确匹配</sub></td>
  </tr>
</table>

<p align="center">
  <img src="website/public/screenshots/godot-editor-dock.webp" width="560" alt="Godot 编辑器中的小游戏导出面板，已选择微信小游戏" />
  <img src="website/public/screenshots/wechat-simulator.webp" width="176" alt="导出的 Godot 示例项目在微信开发者工具模拟器中运行" />
</p>
<p align="center"><sub>在小游戏导出面板中导出（左），再用平台开发者工具运行（右）。均为真实截图。</sub></p>

<p align="center">
  <a href="https://github.com/AnranS/godot_for_minigame/releases/tag/promo-video-1"><img src="assets/promo-cover-zh.jpg" width="560" alt="观看 71 秒介绍视频（4K）" /></a>
</p>

## 核心优势

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>一键导出</h3>
      <p>在小游戏导出面板选择平台、填写 AppID，点一次导出。插件生成资源包、引擎、JS 适配层与 <code>game.json</code>，输出目录直接用平台开发者工具打开。</p>
    </td>
    <td width="50%" valign="top">
      <h3>真机能跑的引擎</h3>
      <p>官方 Web 模板依赖 SIMD、WASM 异常和多线程，小游戏真机的 WebAssembly 不支持这些特性。单独下载的单线程 WebGL 2 引擎去掉了它们，并在导出时按宿主注入兼容补丁。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>一套 SDK 覆盖三个宿主</h3>
      <p><code>MiniGameSDK</code> 通过 <code>wx</code>、<code>tt</code> 与 <code>TTMinis.game</code> 提供 230 个方法、86 个信号。调用前先检查宿主是否支持，在编辑器里开发时调用也不会报错。</p>
    </td>
    <td width="50%" valign="top">
      <h3>放心重复导出</h3>
      <p>请使用专用输出目录。预检通过后，插件先把旧导出目录的全部内容移至旁边的临时备份，再构建新版本。成功后删除备份，失败或取消时尝试恢复。</p>
    </td>
  </tr>
</table>

## 支持的 Godot 版本

每份引擎模板只对应一个 Godot 编辑器。版本号、源码提交或工具链任意一项对不上，导出会在预检阶段停下，避免引擎和编辑器不一致导致的运行时错误。

| Godot 编辑器 | 源码提交 | 引擎模板 |
|---|---|---|
| **`4.7.2.stable`**（最新） | `ed1daf0bf001` | 导出面板一键下载（[模板 Release](https://github.com/milesmou/godot-minigame/releases/tag/templates)） |
| `4.6.3.stable`（官方编辑器） | `35e80b3a8822` | 导出面板一键下载（[模板 Release](https://github.com/milesmou/godot-minigame/releases/tag/templates)） |
| `4.6.1.stable` | `14d19694e0c8` | [独立下载](https://github.com/milesmou/godot-minigame/releases/tag/templates) |

CI 会把每个已认证版本导出到全部三个平台。插件 `v0.3.6` · Emscripten `4.0.11` · 构建 `full` ·
`release` · revision `7` · 静态 `dlink_enabled=no` · Bridge ABI `1` · template schema `1` · output schema `1`。
[`support-matrix.json`](support-matrix.json) 是 Release、CI 与官网中这些数值的唯一事实源。

> [!TIP]
> 使用其它 Godot 版本？为该精确版本构建模板即可，见
> [自定义模板](docs/USAGE_zh.md#12-编译自定义引擎模板)。

## 平台

| 平台 | 运行时 API | `game.json` 分包字段 | 状态 |
|---|---|---|---|
| 微信小游戏 | `wx` | `subpackages` | ✅ 支持 |
| 抖音小游戏 | `tt` | `subPackages` | ✅ 支持 |
| TikTok Mini Game Native | `TTMinis.game` | `subpackages` | 🧪 Beta：需要 TikTok 43.4.0+，每次发布前都要通过 `ttmg` 编译与真机验证 |

> [!IMPORTANT]
> 自动化检查不能替代平台开发者工具和真机上的验收。

## 快速开始

1. **安装**：从[最新版本](https://github.com/AnranS/godot_for_minigame/releases/latest)的
   **Assets** 下载 `godot_mini_game_vX.Y.Z.zip`（不要下载 GitHub 自动生成的源码压缩包），解压到项目根目录，得到 `addons/godot-minigame/`。
2. **启用**：在 **项目 > 项目设置 > 插件** 中启用 **godot-minigame**。
   编辑器会复用已安装的匹配模板，缺失时在后台下载并校验。若下载失败，在小游戏导出预设的 **Template → 来源** 保持 `default`，点击旁边的 **重新下载**。使用 Spine 时请选择 `external` 并指定匹配的 Spine 模板 ZIP。
3. **添加 Web 预设**：在 **项目 > 导出** 中添加一个 **Web** 预设，名称随意，不需要下载标准 Web 导出模板。
4. **导出**：在 **Mini Game Export** 面板中选择平台，填写 App ID（TikTok 填 Client Key）、屏幕方向和 Web 预设，选择专用输出目录（例如 `res://build/wechat`），然后点 **导出**。
   小游戏持久化缓存容量可在对应小游戏导出预设的 **Cache → Max MB** 中设置（默认 64 MiB，仅淘汰缓存目录，不淘汰普通存档）。
5. **运行**：用微信或抖音开发者工具打开输出目录。TikTok 先运行一次 `ttmg setup` 与
   `ttmg login`，再在导出目录用同一个 Client Key 运行 `ttmg init` 和 `ttmg dev`；跳过
   `ttmg init` 会报 `Missing clientKey`。

**[带截图的分步教程 →](https://anrans.github.io/godot_for_minigame/quick-start/)**

<details>
<summary>从源码安装，用于开发调试</summary>

```bash
git clone https://github.com/AnranS/godot_for_minigame.git
mkdir -p your_project/addons
cp -R godot_for_minigame/addons/godot-minigame your_project/addons/godot-minigame
```

</details>

## 60 秒上手 SDK

插件会将 `MiniGameSDK` 注册为 Autoload。异步接口通过信号返回；在小游戏宿主之外开发时，调用任何方法也都是安全的。

```gdscript
MiniGameSDK.login_completed.connect(func(code: String, error: String) -> void:
    if error.is_empty():
        print("login code: ", code)
)
MiniGameSDK.login()

MiniGameSDK.storage_set("level", "5")
var level := MiniGameSDK.storage_get("level", "1")
MiniGameSDK.show_toast("Level %s" % level, "success")
```

**[查看全部 230 个方法、86 个信号 →](https://anrans.github.io/godot_for_minigame/api/)**
API 页面列出的是完整的桥接接口，不代表每个宿主都支持全部方法。同名能力会先检查宿主是否支持，支付等平台特有能力按平台分别映射。

## 官方 spine-godot 与 Spine 模板

小游戏 Spine 模板将 Spine 4.2 或 4.3 直接编译进引擎（`dlink_enabled=no`），编辑器和原生平台继续使用官方 GDExtension。`godot-minigame` 不包含官方运行库或引擎。维护者可运行
`Build Spine Godot Minigame` 工作流，指定 `scripts/minigame_templates.json` 中的 Godot 版本（如 `4.8.stable`），分别构建两个 Spine 版本的模板。可选的 Godot 版本不代表所有组合均已验证。

1. 如使用过旧版 `spine-godot-minigame` 插件，先禁用并关闭编辑器，移出旧插件目录，避免重复注册。把 [官方 spine-godot GDExtension](https://esotericsoftware.com/spine-godot) 的 `bin/` 复制到工程根目录，保留 `res://bin/spine_godot_extension.gdextension`。编辑器和原生导出直接使用官方扩展。
2. 将 `godot-minigame` ZIP 解压到项目根目录，在项目设置中启用 `godot-minigame` 插件；不需要单独的 `spine-godot-minigame` 插件。
3. 离线安装时，把 `godot_minigame_template_4.8-stable_spine-4.2_release.zip` 或对应的 `_spine-4.3_release.zip` 文件原样放在项目根目录下的 `godot-minigame/`，重开项目后选择 `external`。没有可用的外部模板且只有一个匹配文件时，插件会自动导入。两个版本同时存在或需要切换版本时，请在 `custom_template/release` 指定 ZIP。
4. 导出小游戏时，`godot-minigame` 读取所选模板 `template.json` 的 `third_party_modules.spine.version`（`4.2` 或 `4.3`），自动排除官方扩展并附带对应版本的许可证。未声明 Spine 时按普通模板导出。旧版 `version.txt` 模板必须重新打包，JS 注释不参与识别。普通 Web 和原生导出保留官方扩展。请确保编辑器扩展和动画资源与模板的 Spine 版本一致。

使用和分发前请阅读 [Spine Runtimes License](https://esotericsoftware.com/spine-runtimes-license)。

## 已知限制

- 引擎是单线程构建：不支持 `Thread`、GDExtension、C# 和 WebRTC。
- 小游戏环境没有系统字体：游戏里有中文时，请设置并裁剪[中文字体](docs/USAGE_zh.md#中文字体)。
- 核心导出器只生成一个主资源包；拆成本地或 CDN 资源包可使用 [godot-resource-packs](https://github.com/milesmou/godot-resource-packs)。
- TikTok beta 通过 IDBFS 将 `user://` 保存为单个键值快照，受宿主存储额度限制。存储枚举、电池读取和公开文件系统接口仍禁用。详见[本地存储](docs/USAGE_zh.md#10-本地存储与云端同步)。
- TikTok beta 不启用 Godot 的音频混音器：`AudioStreamGenerator`、Stream 模式播放和总线效果在 TikTok 上没有声音，请通过 `MiniGameSDK` 的 InnerAudio 接口播放声音。

完整的兼容性对照见[接入指引](https://anrans.github.io/godot_for_minigame/guide/)。

## 文档导航

| 我想要…… | 文档 |
|---|---|
| 导出第一个游戏 | [快速开始](https://anrans.github.io/godot_for_minigame/quick-start/) |
| 查看兼容性与发布要求 | [接入指引](https://anrans.github.io/godot_for_minigame/guide/) |
| 了解每个选项的详细用法 | [使用指南](docs/USAGE_zh.md) |
| 查找 SDK 方法或信号 | [API 文档](https://anrans.github.io/godot_for_minigame/api/) |
| 构建或导入其它版本的引擎模板 | [自定义模板](docs/USAGE_zh.md#12-编译自定义引擎模板) |
| 理解导出事务与版本管理 | [架构与版本管理](docs/ARCHITECTURE.md) |
| 发布新的插件版本 | [发布流程](docs/RELEASING.md) |
| 报告问题或提出功能建议 | [GitHub Issues](https://github.com/AnranS/godot_for_minigame/issues) |

<details>
<summary>工作原理</summary>

<p align="center">
  <a href="assets/export-architecture-zh-v3.png">
    <picture>
      <source media="(max-width: 600px)" srcset="assets/export-architecture-zh-mobile-v3.png" />
      <img src="assets/export-architecture-zh-v3.png" width="720" alt="架构：单个 wx、tt 或 TTMinis.game 目标经过精确模板门禁、同级暂存、清单、哈希、锁与受管路径发布；导出产物再使用唯一 PlatformRuntime Provider、GodotSDK 到 MiniGameSDK 的 Bridge ABI，以及精确身份发布门禁" />
    </picture>
  </a>
</p>

- **导出**：每次事务只选择微信、抖音或 TikTok Native 之一，解析一个完整引擎模板包，在目标目录之外装配，验证所有受管产物，再在锁内发布。
- **运行时**：导出器按目标平台复制适配脚本，运行时只检查目标平台的 API 能力。Loader 启动修补后的引擎与 PCK，`GodotSDK` 和 `MiniGameSDK` 协商 Bridge ABI。

发布过程支持进程内失败回滚并记录恢复证据，但它不是跨文件系统的 crash-atomic 原语。完整边界见[架构与版本管理](docs/ARCHITECTURE.md)。

</details>

## 参与贡献

欢迎提交 Issue 和 Pull Request。平台差异应保持在共享 Runtime 与 Bridge 契约之后；提交前请运行 `./scripts/test.sh`（需要 Node.js 22+ 和匹配版本的 Godot，必要时设置 `GODOT_BIN`）。维护者请遵循不可变 Tag 的[发布流程](docs/RELEASING.md)。

## 支持作者

如果这个插件帮你省下了折腾引擎编译和小游戏适配的时间，欢迎点一个 Star，或者通过微信赞赏码请作者喝杯咖啡：

<p align="center">
  <img src="assets/sponsor-wechat.jpg" width="220" alt="微信赞赏码（给安然赞赏）" />
</p>
<p align="center"><sub>微信扫一扫 · 鼓励作者持续维护</sub></p>

## 许可证

[MIT](LICENSE)。独立分发的 Godot 引擎保留上游版权声明，详见
[`GODOT_COPYRIGHT.txt`](addons/godot-minigame/GODOT_COPYRIGHT.txt) 和
[`THIRD_PARTY_NOTICES.md`](addons/godot-minigame/THIRD_PARTY_NOTICES.md)。

## Star 历史

<p align="center">
  <a href="https://www.star-history.com/#AnranS/godot_for_minigame&Date">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=anrans/godot_for_minigame&type=Date&theme=dark" />
      <img src="https://api.star-history.com/svg?repos=anrans/godot_for_minigame&type=Date" width="640" alt="AnranS/godot_for_minigame 的 Star 增长曲线" />
    </picture>
  </a>
</p>

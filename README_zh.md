<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/banner-dark-v2.png" />
    <img src="assets/banner-light.png" width="720" alt="Godot 项目通过 Godot Mini Game 导出为微信、抖音与 TikTok 小游戏" />
  </picture>
</p>

<h1 align="center">Godot Mini Game</h1>

<p align="center">
  <strong>一个 Godot 工程，直接交付微信、抖音与 TikTok 小游戏，不再手工拼装 Web 工具链。</strong>
</p>

<p align="center">
  <a href="https://github.com/milesmou/godot-minigame/releases/tag/templates"><img alt="r7 静态引擎模板" src="https://img.shields.io/badge/引擎模板-r7%20静态-2f81f7?style=flat-square" /></a>
  <a href="https://github.com/milesmou/godot-minigame/actions/workflows/smoke-test-export.yml"><img alt="导出测试" src="https://img.shields.io/github/actions/workflow/status/milesmou/godot-minigame/smoke-test-export.yml?branch=main&label=export%20tests&style=flat-square" /></a>
  <img alt="Godot 4.6.1、4.6.3 与 4.7.2" src="https://img.shields.io/badge/Godot-4.6.1%20%7C%204.6.3%20%7C%204.7.2-478CBF?logo=godot-engine&logoColor=white&style=flat-square" />
  <a href="LICENSE"><img alt="MIT 许可证" src="https://img.shields.io/github/license/milesmou/godot-minigame?style=flat-square" /></a>
</p>

<p align="center">
  <strong><a href="https://github.com/milesmou/godot-minigame">从源码安装</a></strong> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="https://github.com/milesmou/godot-minigame/releases/tag/templates">引擎模板</a> ·
  <a href="docs/USAGE_zh.md">使用指南</a> ·
  <a href="https://anrans.github.io/godot_for_minigame/api/">API 文档</a> ·
  <a href="https://github.com/AnranS/godot_for_minigame/releases/tag/promo-video-1">介绍视频</a> ·
  <a href="#支持作者">支持作者</a> ·
  <a href="README.md">English</a>
</p>

> [!IMPORTANT]
> **GitHub Releases 只发布引擎模板。** `v0.3.6` 插件源码直接从本仓库获取，不再向
> Release 上传插件压缩包。插件只包含导出器、运行时适配层和认证模板清单，不包含引擎模板二进制。
> 编辑器按清单下载并校验 Godot `4.6.1`、`4.6.3`、`4.7.2` 的 revision 7 静态模板；
> `dlink` 已关闭，认证 full 模板只包含 `template.json`、`godot.js` 与 `godot.wasm.br`。

## 为什么选择 Godot Mini Game

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>在编辑器里直接导出</h3>
      <p>在 <strong>Mini Game Export</strong> 面板选择宿主即可导出。无需安装 Node.js、Emscripten、Brotli，也无需下载 Godot 官方 Web 导出模板。</p>
    </td>
    <td width="50%" valign="top">
      <h3>引擎与编辑器精确匹配</h3>
      <p>每份认证模板锁定一个 Godot 版本、源码提交、构建配置与工具链。任意一项不匹配都会在预检阶段停止，而不是等到运行时才失败。</p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>一套运行时覆盖三个宿主</h3>
      <p><code>MiniGameSDK</code> 通过 <code>wx</code>、<code>tt</code> 与 <code>TTMinis.game</code> 提供 230 个方法、86 个信号，调用前检查宿主能力，在编辑器里调用也安全。</p>
    </td>
    <td width="50%" valign="top">
      <h3>放心地反复导出</h3>
      <p>导出器先在暂存目录构建并校验目标平台产物，再备份旧输出并发布新版本。失败或取消时会尝试恢复备份，日常迭代不会直接破坏已有目录。</p>
    </td>
  </tr>
</table>

## 真实界面

<p align="center">
  <img src="website/public/screenshots/godot-editor-dock.webp" width="560" alt="Godot 编辑器中的小游戏导出面板，已选择微信小游戏" />
  <img src="website/public/screenshots/wechat-simulator.webp" width="176" alt="导出的 Godot 示例项目在微信开发者工具模拟器中运行" />
</p>
<p align="center"><sub>在 Godot 中完成导出，再用平台开发者工具打开结果。</sub></p>

<p align="center">
  <a href="https://github.com/AnranS/godot_for_minigame/releases/tag/promo-video-1"><img src="assets/promo-cover-zh.jpg" width="560" alt="观看 71 秒 Godot Mini Game 介绍视频" /></a>
</p>

## 快速开始

1. **安装插件源码。** 克隆本仓库或下载 `main` 分支源码包，把
   `addons/godot-minigame/` 复制到项目根目录；目录名需保持不变，Godot 才能发现插件。
2. **启用插件。** 打开 **项目 > 项目设置 > 插件**，启用 **godot-minigame**。
   缺失的认证模板会自动下载并校验；需要重试时，将 **Template → 来源** 保持为
   `default`，使用旁边的下载按钮。
3. **添加 Web 预设。** 打开 **项目 > 导出**，添加一个 **Web** 预设并任意命名，
   不需要下载标准 Web 导出模板。
4. **导出。** 在 **Mini Game Export** 中选择平台，填写 App ID（TikTok 填 Client
   Key），选择 Web 预设和专用输出目录（如 `res://build/wechat`），点击 **导出**。
5. **运行产物。** 用微信或抖音开发者工具打开输出目录。TikTok 先运行一次
   `ttmg setup` 与 `ttmg login`，再在导出目录使用同一个 Client Key 执行
   `ttmg init` 和 `ttmg dev`；跳过 `ttmg init` 会报 `Missing clientKey`。

**[查看带截图的分步教程 →](https://anrans.github.io/godot_for_minigame/quick-start/)**

小游戏持久化缓存容量在对应导出预设的 **Cache → Max MB** 中设置。默认 64 MiB；
容量淘汰只作用于缓存目录，不会淘汰普通存档。

<details>
<summary>从源码安装的具体命令</summary>

```bash
git clone https://github.com/milesmou/godot-minigame.git
mkdir -p your_project/addons
cp -R godot-minigame/addons/godot-minigame your_project/addons/godot-minigame
```

发布包不再提供插件 ZIP；需要本地归档时，可运行 `scripts/package_plugin.sh` 生成。

</details>

## 支持的 Godot 版本

每份引擎模板只匹配一个 Godot 编辑器。编辑器版本、源码提交或工具链任意一项不一致，
导出都会在预检阶段停止。

| Godot 编辑器 | 源码提交 | revision 7 静态模板 |
|---|---|---|
| **`4.7.2.stable`**（最新） | `ed1daf0bf001` | 导出面板一键下载（[模板 Release](https://github.com/milesmou/godot-minigame/releases/tag/templates)） |
| `4.6.3.stable`（官方编辑器） | `35e80b3a8822` | 导出面板一键下载（[模板 Release](https://github.com/milesmou/godot-minigame/releases/tag/templates)） |
| `4.6.1.stable` | `14d19694e0c8` | [独立下载](https://github.com/milesmou/godot-minigame/releases/tag/templates) |

CI 会把每个已认证版本导出到全部三个平台。插件 `v0.3.6` · Emscripten `4.0.11` ·
构建 `full` · `release` · revision `7` · 静态 `dlink_enabled=no` · Bridge ABI `1` ·
template schema `1` · output schema `1`。
[`support-matrix.json`](support-matrix.json) 是 Release、CI 与官网中这些数值的唯一事实源。

> [!TIP]
> **其它 Godot 版本：** 按[自定义模板指南](docs/USAGE_zh.md#12-编译自定义引擎模板)
> 为该精确版本构建模板。
>
> **Spine 4.2 或 4.3：** 编辑器和原生导出继续使用官方 `spine-godot` GDExtension，
> 小游戏导出时选择对应版本的静态 Spine 模板，详见 [Spine 模板](docs/spine.md)。

## 支持平台

| 平台 | 运行时 API | `game.json` 分包字段 | 状态 |
|---|---|---|---|
| 微信小游戏 | `wx` | `subpackages` | ✅ 支持 |
| 抖音小游戏 | `tt` | `subPackages` | ✅ 支持 |
| TikTok Mini Game Native | `TTMinis.game` | `subpackages` | 🧪 Beta：TikTok 43.4.0+ |

> [!WARNING]
> 自动化导出不能替代平台开发者工具与真机验收。TikTok Native 仍为 Beta，每次发布都需要
> `ttmg` 编译和真机验证。

## 60 秒上手 SDK

`MiniGameSDK` 由插件注册为 Autoload。异步接口通过信号返回结果；不在小游戏宿主中时，
所有调用也都可以安全执行。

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
API 页面列出完整桥接接口，不代表每个宿主都支持全部能力。同名接口会先检测宿主能力，
支付等平台特有能力按平台分别映射。

## 文档导航

| 目标 | 从这里开始 |
|---|---|
| 导出第一个小游戏 | [快速开始](https://anrans.github.io/godot_for_minigame/quick-start/) |
| 查看宿主兼容性 | [接入指引](https://anrans.github.io/godot_for_minigame/guide/) |
| 配置全部导出选项 | [使用指南](docs/USAGE_zh.md) |
| 查找 SDK 方法或信号 | [API 文档](https://anrans.github.io/godot_for_minigame/api/) |
| 构建或导入引擎模板 | [自定义模板](docs/USAGE_zh.md#12-编译自定义引擎模板) |
| 使用 Spine 4.2 或 4.3 | [Spine 模板](docs/spine.md) |
| 了解导出事务和版本门禁 | [架构与版本管理](docs/ARCHITECTURE.md) |
| 发布引擎模板 | [发布流程](docs/RELEASING.md) |
| 报告问题或提出功能建议 | [GitHub Issues](https://github.com/milesmou/godot-minigame/issues) |

## 工作原理

<p align="center">
  <a href="assets/export-architecture-zh-v3.png">
    <picture>
      <source media="(max-width: 600px)" srcset="assets/export-architecture-zh-mobile-v3.png" />
      <img src="assets/export-architecture-zh-v3.png" width="720" alt="架构：单个 wx、tt 或 TTMinis.game 目标经过精确模板门禁、同级暂存、清单、哈希、锁与受管路径发布；导出产物再使用唯一 PlatformRuntime Provider、GodotSDK 到 MiniGameSDK 的 Bridge ABI，以及精确身份发布门禁" />
    </picture>
  </a>
</p>

<details>
<summary>导出与运行时保障</summary>

- **导出**：每次事务只选择微信、抖音或 TikTok Native 之一，解析一个完整引擎模板包，
  在目标目录之外装配并验证所有受管产物，再在锁内发布。
- **运行时**：导出器按目标平台复制适配脚本，运行时只检查目标平台的 API 能力。
  Loader 启动修补后的引擎与 PCK，`GodotSDK` 和 `MiniGameSDK` 协商 Bridge ABI。

发布过程支持进程内失败回滚并记录恢复证据，但它不是跨文件系统的 crash-atomic
原语。完整边界见[架构与版本管理](docs/ARCHITECTURE.md)。

</details>

## 已知限制

- 引擎为单线程构建：不支持 `Thread`、GDExtension、C# 和 WebRTC。
- 小游戏宿主没有系统字体；显示中文、日文或韩文时，请设置并裁剪[中文字体](docs/USAGE_zh.md#中文字体)。
- 核心导出器只生成一个主资源包；本地或 CDN 子包请使用 [godot-resource-packs](https://github.com/milesmou/godot-resource-packs)。
- TikTok Beta 通过 IDBFS 把 `user://` 保存为单个键值快照，受宿主配额限制；存储枚举、电池读取和公开文件系统桥仍禁用。
- TikTok Beta 不启用 Godot 音频混音器：`AudioStreamGenerator`、Stream 模式和总线效果无声，请使用 `MiniGameSDK` 的 InnerAudio 接口。

## 参与贡献

欢迎提交 Issue 和 Pull Request。平台差异应保持在共享 Runtime 与 Bridge 契约之后；
提交前运行 `./scripts/test.sh`（需要 Node.js 22+ 和匹配版本的 Godot，必要时设置
`GODOT_BIN`）。维护者的模板发布流程见 [docs/RELEASING.md](docs/RELEASING.md)。

## 支持作者

如果这个插件帮你省下了编译引擎和适配小游戏宿主的时间，欢迎点一个 Star，或者通过
微信赞赏码支持持续维护：

<p align="center">
  <img src="assets/sponsor-wechat.jpg" width="220" alt="微信赞赏码（给安然赞赏）" />
</p>
<p align="center"><sub>微信扫一扫 · 支持项目持续维护</sub></p>

## 许可证

[MIT](LICENSE)。独立分发的 Godot 引擎保留上游版权声明，详见
[`GODOT_COPYRIGHT.txt`](addons/godot-minigame/GODOT_COPYRIGHT.txt) 和
[`THIRD_PARTY_NOTICES.md`](addons/godot-minigame/THIRD_PARTY_NOTICES.md)。

<p align="center">
  <a href="https://www.star-history.com/#AnranS/godot_for_minigame&Date">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=anrans/godot_for_minigame&type=Date&theme=dark" />
      <img src="https://api.star-history.com/svg?repos=anrans/godot_for_minigame&type=Date" width="640" alt="Godot Mini Game 项目的 Star 增长曲线" />
    </picture>
  </a>
</p>

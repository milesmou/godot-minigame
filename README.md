<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/banner-dark-v2.png" />
    <img src="assets/banner-light.png" width="720" alt="Godot Mini Game：将 Godot 工程导出为微信、抖音与 TikTok 小游戏" />
  </picture>
</p>

# Godot Mini Game

> 将同一个 Godot 4 工程导出为微信、抖音和 TikTok Native 小游戏。

<p align="center">
  <a href="https://github.com/milesmou/godot-minigame/releases/tag/templates"><img alt="引擎模板 revision 7 静态构建" src="https://img.shields.io/badge/模板-revision%207%20静态-2f81f7?style=flat-square" /></a>
  <a href="https://github.com/milesmou/godot-minigame/actions/workflows/smoke-test-export.yml"><img alt="导出测试状态" src="https://img.shields.io/github/actions/workflow/status/milesmou/godot-minigame/smoke-test-export.yml?branch=main&label=导出测试&style=flat-square" /></a>
  <img alt="已认证 Godot 4.6.1、4.6.3 与 4.7.2" src="https://img.shields.io/badge/Godot-4.6.1%20%7C%204.6.3%20%7C%204.7.2-478CBF?logo=godot-engine&logoColor=white&style=flat-square" />
  <a href="LICENSE"><img alt="MIT 许可证" src="https://img.shields.io/github/license/milesmou/godot-minigame?style=flat-square" /></a>
</p>

<p align="center">
  <a href="#快速开始">快速开始</a> ·
  <a href="#支持的平台">支持的平台</a> ·
  <a href="#引擎模板与发布">引擎模板</a> ·
  <a href="#minigamesdk">MiniGameSDK</a> ·
  <a href="#文档">文档</a> ·
  <a href="#开发与验证">开发</a>
</p>

> [!IMPORTANT]
> GitHub Releases 只发布引擎模板，不发布插件源码包，也不再保留插件版本标签。插件源码从
> `main` 分支获取；当前源码版本为 `0.3.6`，仅作为兼容性与构建元数据。
>
> 插件只包含导出器、运行时适配层和认证模板清单
> [`certified_templates.json`](addons/godot-minigame/editor/certified_templates.json)，
> 不包含引擎模板二进制。引擎模板由导出面板按清单下载并校验 SHA-256。

## 项目内容

- **编辑器内导出**：在 **Mini Game Export** 面板选择平台即可完成预检、PCK 构建、模板装配和发布，日常导出不需要安装 Node.js、Emscripten 或 Brotli。
- **精确定位引擎版本**：每份认证模板绑定 Godot 版本、源码提交、构建配置和工具链；不匹配时会直接终止，不会留到运行时才报错。
- **三个平台共用运行时**：`MiniGameSDK` 通过 `wx`、`tt` 与 `TTMinis.game` 暴露统一接口，并按宿主能力执行安全检查。
- **可控的重复导出**：新产物先在暂存目录生成并验证，再替换正式输出；进程内失败会尝试恢复旧目录。

## 支持的平台

| 平台 | 运行时 API | `game.json` 分包字段 | 状态 |
|---|---|---|---|
| 微信小游戏 | `wx` | `subpackages` | 支持 |
| 抖音小游戏 | `tt` | `subPackages` | 支持 |
| TikTok Mini Game Native | `TTMinis.game` | `subpackages` | Beta，要求客户端 `43.4.0+` |

TikTok Native 使用固定版本 `ttmg` `0.4.1-beta.wasm1`。首次使用先执行 `ttmg setup` 和
`ttmg login`，再在导出目录中用同一个 Client Key 执行 `ttmg init`，最后运行
`ttmg dev`。跳过 `ttmg init` 会报 `Missing clientKey`。

> [!WARNING]
> CI 中的自动化只覆盖目标解析、导出和产物契约，不等同于平台开发者工具编译或真机认证。
> TikTok Native 仍为 Beta，每次发布都必须用 `ttmg` 编译并完成真机验证。

## 快速开始

### 1. 安装插件源码

克隆仓库，并把插件目录复制到自己的 Godot 项目。目录名需保持为
`addons/godot-minigame/`。

```bash
git clone https://github.com/milesmou/godot-minigame.git
mkdir -p your_project/addons
cp -R godot-minigame/addons/godot-minigame your_project/addons/
```

也可以直接下载 `main` 分支源码包后复制 `addons/godot-minigame/`。仓库不提供插件 Release
或官方插件 ZIP；`scripts/package_plugin.sh` 仅用于生成本地测试归档。

### 2. 启用并准备 Web 预设

1. 打开 **项目 > 项目设置 > 插件**，启用 **godot-minigame**。
2. 确认 `MiniGameSDK` 已注册为 Autoload，编辑器中出现 **Mini Game Export** 面板。
3. 打开 **项目 > 导出**，添加一个 **Web** 预设，名称任意；不需要单独安装 Godot 标准 Web 导出模板。
4. 缺失认证模板时，插件会自动下载并校验。需要重试时，将 **Template → 来源** 保持为
   `default`，然后使用下载按钮。

### 3. 导出并运行

在 **Mini Game Export** 中选择平台，填写 App ID（TikTok 填写 Client Key），选择 Web
预设和独立输出目录，例如 `res://build/wechat`，然后点击 **导出**。

- 微信与抖音产物可直接用对应开发者工具打开。
- TikTok 产物按前文顺序执行 `ttmg init` 与 `ttmg dev`。

小游戏持久化缓存容量由导出预设的 **Cache → Max MB** 控制，默认 `64 MiB`。缓存淘汰只作用于
缓存目录，不会删除普通存档。

## 引擎模板与发布

GitHub 上的唯一 Release 是
[`templates`](https://github.com/milesmou/godot-minigame/releases/tag/templates)，其中只保存各
Godot 版本的引擎模板与 `templates.json`。当前没有插件 Release，也没有插件版本标签。

插件自动提供给已认证编辑器的模板如下：

| Godot 编辑器 | 源码提交 | 模板 |
|---|---|---|
| `4.7.2.stable` | `ed1daf0bf001` | revision 7 静态模板，自动下载 |
| `4.6.3.stable` | `35e80b3a8822` | revision 7 静态模板，自动下载 |
| `4.6.1.stable` | `14d19694e0c8` | revision 7 静态模板，自动下载 |

认证模板统一使用 Emscripten `4.0.11`、构建配置 `full`、目标 `release`、`dlink` 关闭，
Bridge ABI 为 `1`，template schema 与 output schema 均为 `1`。关闭 `dlink` 后，认证 full
模板的引擎文件为 `template.json`、`godot.js` 与 `godot.wasm.br`，不包含动态链接 side 模块。

[`support-matrix.json`](support-matrix.json) 是插件版本、平台能力、模板身份和 CI 组合的唯一
事实源。其它 Godot 版本需要按[自定义模板指南](docs/USAGE_zh.md#12-编译自定义引擎模板)
构建对应模板；Spine 4.2 或 4.3 使用[专用静态模板](docs/spine.md)。

## MiniGameSDK

`MiniGameSDK` 由插件注册为 Autoload。异步调用通过信号返回结果；在编辑器或非小游戏宿主中
调用也是安全的。当前源码包含 230 个公开方法与 86 个信号，完整接口见
[`MiniGameSDK.gd`](addons/godot-minigame/runtime/MiniGameSDK.gd)。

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

SDK 暴露的是完整桥接表面，不表示每个宿主都支持全部能力。共享接口会检查宿主能力，支付等平台
特有能力按平台映射。

## 实际界面

<p align="center">
  <img src="website/public/screenshots/godot-editor-dock.webp" width="560" alt="Godot 编辑器中的 Mini Game Export 面板" />
  <img src="website/public/screenshots/wechat-simulator.webp" width="176" alt="导出工程在微信开发者工具模拟器中运行" />
</p>

## 工作原理

<p align="center">
  <a href="assets/export-architecture-zh-v3.png">
    <picture>
      <source media="(max-width: 600px)" srcset="assets/export-architecture-zh-mobile-v3.png" />
      <img src="assets/export-architecture-zh-v3.png" width="720" alt="Godot Mini Game 的模板门禁、暂存、验证、发布与运行时 Bridge 架构" />
    </picture>
  </a>
</p>

- **导出事务**：每次事务只选择微信、抖音或 TikTok Native 之一，解析一个完整引擎模板，在目标目录之外装配并验证受管产物，最后在锁内发布。
- **运行时**：导出器按目标平台复制适配脚本。运行时只检查目标平台能力，Loader 启动引擎与 PCK，`GodotSDK` 和 `MiniGameSDK` 协商 Bridge ABI。
- **发布回滚**：进程内失败会尝试恢复旧输出并记录证据，但这不是跨文件系统的 crash-atomic 原语。锁定、暂存和备份边界见[架构文档](docs/ARCHITECTURE.md)。

## 已知限制

- 小游戏引擎采用单线程构建，不支持 `Thread`、C#、WebRTC 或加载普通 GDExtension；Spine 通过专用静态模板编译到引擎中。
- 小游戏宿主不提供系统字体。显示中文、日文或韩文时，需要设置并裁剪[中文字体](docs/USAGE_zh.md#中文字体)。
- 核心导出器只生成一个主资源包；本地或 CDN 子包使用 [godot-resource-packs](https://github.com/milesmou/godot-resource-packs)。
- TikTok Beta 通过 IDBFS 保存 `user://`，受宿主配额限制；存储枚举、电池读取和公开文件系统桥仍禁用。
- TikTok Beta 不启用 Godot 音频混音器；`AudioStreamGenerator`、Stream 模式与总线效果无声，请使用 `MiniGameSDK` 的 InnerAudio 接口。

## 文档

| 目标 | 文档 |
|---|---|
| 安装、导出选项、SDK 与常见问题 | [中文使用指南](docs/USAGE_zh.md) |
| 导出事务、模板身份与运行时边界 | [架构与版本管理](docs/ARCHITECTURE.md) |
| 在 GitHub Actions 构建并发布模板 | [发布流程](docs/RELEASING.md) |
| Spine 4.2 与 4.3 静态模板 | [Spine 模板](docs/spine.md) |
| 版本、提交、哈希与平台契约 | [`support-matrix.json`](support-matrix.json) |
| 问题与功能建议 | [GitHub Issues](https://github.com/milesmou/godot-minigame/issues) |

## 开发与验证

本地验证需要 Node.js 22+ 和与模板精确匹配的 Godot 编辑器；必要时通过 `GODOT_BIN` 指定
Godot 可执行文件。

```bash
./scripts/test.sh
```

提交前应通过 JavaScript 测试、GDScript 测试与导出冒烟测试。主分支会运行
[`Smoke Test Export`](https://github.com/milesmou/godot-minigame/actions/workflows/smoke-test-export.yml)，
遍历所有已认证的自动化平台与 Godot 版本组合。

平台差异应放在共享 Runtime、`PlatformRuntime` 与 Bridge 契约之后。模板发布和仓库版本规则见
[发布流程](docs/RELEASING.md)。如果需要验证本地插件归档，可运行
`scripts/package_plugin.sh`；该归档不会上传到 Release，也不会包含引擎模板。

## 许可证

插件使用 [MIT 许可证](LICENSE)。独立分发的 Godot 引擎保留上游版权声明，详见
[`GODOT_COPYRIGHT.txt`](addons/godot-minigame/GODOT_COPYRIGHT.txt) 与
[`THIRD_PARTY_NOTICES.md`](addons/godot-minigame/THIRD_PARTY_NOTICES.md)。

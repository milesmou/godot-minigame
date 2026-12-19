# Godot Mini Game

Godot 4 小游戏导出插件与引擎模板构建仓库。当前源码版本为 `0.3.6`，用于把 Godot 工程导出为
微信小游戏、抖音小游戏和 TikTok Mini Game Native 工程。
仓库同时维护插件源码、模板构建脚本、GitHub Actions、认证清单、[编译配置网站](https://milesmou.github.io/godot-minigame/)与文档：
`addons/godot-minigame/` 包含编辑器插件、三个原生导出平台、运行时适配层和 `MiniGameSDK`；
`scripts/` 负责模板构建、认证同步与本地打包；`.github/workflows/` 负责测试和模板发布；
`support-matrix.json` 与 `certified_templates.json` 定义平台契约、Godot 提交、模板版本和哈希。

## 发布渠道

GitHub Releases 只发布引擎模板，不发布插件源码包，也不再保留插件版本 Release 或标签。
当前唯一 Release 和 Git 标签都是
[`templates`](https://github.com/milesmou/godot-minigame/releases/tag/templates)。

- 插件源码从 `main` 分支安装；`plugin.cfg` 中的 `0.3.6` 只表示源码版本和兼容性元数据。
- 插件源码只包含导出器、平台导出扩展、运行时适配层和认证模板清单，不包含引擎二进制。
- 引擎模板由插件从 `templates` Release 下载，并按 `certified_templates.json` 中的 SHA-256 校验。
- `scripts/package_plugin.sh` 可生成供本地测试的插件 ZIP，但该 ZIP 不会上传到 GitHub Release，也不会携带引擎模板。

## 支持的平台

| 平台 | 运行时 API | `game.json` 分包字段 | 当前状态 |
|---|---|---|---|
| 微信小游戏 | `wx` | `subpackages` | 自动化导出覆盖 |
| 抖音小游戏 | `tt` | `subPackages` | 自动化导出覆盖 |
| TikTok Mini Game Native | `TTMinis.game` | `subpackages` | Beta，自动化导出覆盖 |

TikTok Native 要求客户端 `43.4.0+`，并固定使用 `ttmg` `0.4.1-beta.wasm1`。平台契约规定总包
上限 `30 MiB`、主包上限 `4 MiB`、独立分包上限 `4 MiB`；导出后仍需 `ttmg` 编译验证，正式发布
前必须完成真机验证。

`support-matrix.json` 中的 `automated` 只表示自动导出测试，不代表开发者工具或真机认证。

## 安装插件

插件不通过 Release 分发。将仓库中的 `addons/godot-minigame/` 复制到目标 Godot 项目的
`addons/` 目录，并保持目录名不变：

```bash
git clone https://github.com/milesmou/godot-minigame.git
mkdir -p your_project/addons
cp -R godot-minigame/addons/godot-minigame your_project/addons/
```

在 **项目 > 项目设置 > 插件** 中启用 **godot-minigame**。插件会注册 `MiniGameSDK`
Autoload，并在 Godot 导出系统中注册 `WeChat Mini Game`、`Douyin Mini Game` 和
`TikTok Mini Game` 三个原生导出平台。当前编辑器缺少默认模板时会自动下载匹配版本的认证模板；
编辑器工具菜单中也提供 **下载当前版本 Minigame 默认模板**。

## 创建导出预设

1. 打开 **项目 > 导出**。
2. 点击 **Add...**，选择 `WeChat Mini Game`、`Douyin Mini Game` 或 `TikTok Mini Game`。
3. 为该预设命名，并配置平台字段。
4. 点击 **导出项目**，选择独立输出目录。

原生导出平台提供以下配置项：

| 配置项 | 说明 |
|---|---|
| `application/appid` | 微信或抖音项目 App ID |
| `application/client_key` | TikTok Client Key，必填 |
| `display/orientation` | `portrait` 或 `landscape` |
| `splash/show_game_logo` | 是否在小游戏加载页显示 Logo |
| `splash/game_logo` | 自定义 PNG Logo |
| `template/source` | `default` 或 `external` |
| `custom_template/release` | `external` 模式下使用的模板 ZIP |
| `cache/max_mb` | 持久化缓存上限，范围 `1-4096 MiB`，默认 `64 MiB` |

`default` 模式会查找与当前 Godot 编辑器版本和提交精确匹配的模板；缺少模板时可由插件下载。
`external` 模式使用指定 ZIP，导出前仍会检查模板身份和文件哈希。

每次导出应使用独立目录，例如 `res://build/wechat`。成功发布时会整体替换该输出目录，因此不要
直接指向需要保留其它内容的目录。

### TikTok 运行步骤

首次使用先执行：

```bash
ttmg setup
ttmg login
```

在导出目录中使用与预设相同的 Client Key 执行：

```bash
ttmg init
ttmg dev
```

跳过 `ttmg init` 会报 `Missing clientKey`。微信和抖音工程分别使用对应的开发者工具打开。

## 引擎模板

插件当前认证的引擎模板如下：

| Godot 编辑器 | 源码提交 | 模板 |
|---|---|---|
| `4.7.2.stable` | `ed1daf0bf001` | revision 7 静态模板 |
| `4.6.3.stable` | `35e80b3a8822` | revision 7 静态模板 |
| `4.6.1.stable` | `14d19694e0c8` | revision 7 静态模板 |

当前认证模板共同使用：

- Emscripten `4.0.11`；
- 构建目标 `release`；
- Bridge ABI `1`；
- template schema `1`；
- output schema `1`；
- `dlink` 关闭。

关闭 `dlink` 的认证 full 模板在引擎部分只包含 `template.json`、`godot.js` 和
`godot.wasm.br`。`templates` Release 还包含统一的 `templates.json` 清单，记录各 Godot
版本模板名称与 SHA-256。

`scripts/minigame_templates.json` 定义可构建的 Godot 版本，当前覆盖 `4.5` 到 `4.8` 的多个
`stable` 版本。只有列入 `support-matrix.json` 和插件认证清单的组合才会被当前插件自动选择。

## 导出与运行时

导出器将一次导出作为一个受校验的事务处理：

1. 在预检阶段验证 Godot 版本、编辑器提交、预设平台、模板清单、模板文件哈希和
   `dlink` 状态。
2. 通过所选 Godot 导出预设生成 PCK，并在目标目录旁创建 staging 目录。
3. 装配引擎文件、通用运行时、对应平台的适配脚本、平台配置、占位文件和输出清单。
4. 写入平台配置并验证所有受管产物的 SHA-256。
5. 获取目标目录旁的发布锁，将旧目录移入备份，再发布 staging。
6. 发布失败时执行进程内回滚；成功后清理备份。

该流程提供目标目录锁、发布日志和进程内回滚，但不是跨文件系统的 crash-atomic 原语。异常中断后
留下的 lock、backup 或 staging 需要人工比对处理。

导出后包含：

- `wx`、`tt` 或 `TTMinis.game` 平台入口与平台配置；
- 与所选目标平台对应的 `platform_runtime.js` 和共享 `adapter.js`；
- 经补丁处理的 `godot.js`、`godot.wasm.br` 与 `engine/godot.bin`；
- 输出清单及平台分包入口；
- 默认加载页 Logo 或项目指定的 PNG Logo。

插件支持导入 Spine 4.2 与 4.3 专用静态模板。模板清单声明 Spine 版本后，导出器会将对应许可证
加入产物，并从 PCK 中排除运行时不加载的 `spine_godot_extension.gdextension`。普通模板继续使用
标准导出流程。

如果项目没有配置默认字体，导出过滤插件会自动加入仓库自带的 `MiniGameSans.ttf` 和 OFL
许可证；项目已有自定义字体时保留项目设置。

## MiniGameSDK

`MiniGameSDK` 通过 Bridge ABI `1` 与 JavaScript 运行时通信。当前源码提供 230 个公开方法和
86 个信号，覆盖：

- 登录、用户信息、隐私授权、设置与权限；
- 本地存储、文件系统、子包、Worker 与云存储；
- 广告、支付、分享、订阅消息、客服与小程序导航；
- HTTP、WebSocket、文件上传下载；
- 相机、图片、视频、录屏、InnerAudio 与媒体解码；
- 传感器、网络状态、电量、剪贴板、屏幕与系统事件。

接口在不同宿主上的可用性由平台能力决定。非小游戏环境中调用会返回安全默认值或错误信息，不会
直接访问不存在的宿主对象。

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

完整接口定义见
[`addons/godot-minigame/runtime/MiniGameSDK.gd`](addons/godot-minigame/runtime/MiniGameSDK.gd)。

## GitHub Actions

仓库包含以下工作流：

| 工作流 | 用途 |
|---|---|
| `Smoke Test Export` | 运行 JavaScript 测试、GDScript 测试，并按平台和 Godot 版本矩阵执行无界面导出 |
| `Release Minigame Templates` | 在 GitHub Actions 中编译全部模板，合并并发布到 `templates` Release |
| `Build Mini-Game WASM Template` | 手动构建指定 Godot 标签、Emscripten 版本和 revision 的单个模板 |
| `Build Spine Godot Minigame` | 构建 Spine 4.2 与 4.3 静态模板 |
| `Deploy Website to GitHub Pages` | 将 `website/` 中的编译配置静态站点发布到 GitHub Pages |

模板发布工作流由 `templates-vX.Y.Z` 标签或手动触发。它会读取现有 `templates.json`，复用未变化
的资产，在 Ubuntu runner 上安装 Emscripten SDK、SCons 与校验工具，编译新模板，更新
`templates.json`，并通过 GitHub CLI 上传到 `templates` Release。

## 本地开发

运行完整本地测试需要：

- Node.js 22+；
- 与 `support-matrix.json` 中版本匹配的 Godot 编辑器；
- 已安装对应版本的认证模板。

执行：

```bash
./scripts/test.sh
```

也可以通过 `NODE_BIN` 和 `GODOT_BIN` 指定可执行文件路径。

本地构建模板时还需要 Python 3、SCons、Emscripten SDK，以及发布工作流中使用的 Brotli、jq 和
wabt 等工具。模板构建入口是 `scripts/build_minigame_release.py`。

## 已知边界

- 小游戏 WebAssembly 模板以 `nothreads` 特性构建，不支持 Thread。
- `scripts/minigame_templates.json` 禁用了 `webrtc`、`webxr`、`openxr`、`mobile_vr`、`camera`、`enet` 和 `upnp` 引擎模块；平台相机能力通过 `MiniGameSDK` 调用宿主接口。
- 使用现有认证模板导出时不需要在本地安装 Emscripten 或 Node.js；这些工具只用于构建模板和运行部分开发测试。
- 模板必须与 Godot 编辑器版本和提交精确匹配，不能跨版本复用。
- 自动导出测试不等于平台开发者工具编译或真机验收；微信、抖音和 TikTok 发布前都应在目标平台完成验证。

## 文档

| 文档 | 内容 |
|---|---|
| [中文使用指南](docs/USAGE_zh.md) | 安装、导出选项、SDK、平台流程与常见问题 |
| [架构与版本管理](docs/ARCHITECTURE.md) | 导出事务、模板身份、运行时与 Bridge 边界 |
| [发布流程](docs/RELEASING.md) | 模板编译、认证、资产不可变规则与 Release 发布 |
| [Spine 模板](docs/spine.md) | Spine 4.2 与 4.3 静态模板的构建和使用 |
| [`support-matrix.json`](support-matrix.json) | 平台、Godot 版本、模板与 CI 的机器可读契约 |
| [GitHub Issues](https://github.com/milesmou/godot-minigame/issues) | 问题报告与功能建议 |

## 许可证

插件代码使用 [MIT 许可证](LICENSE)。独立分发的 Godot 引擎保留上游版权声明，详见
[`GODOT_COPYRIGHT.txt`](addons/godot-minigame/GODOT_COPYRIGHT.txt) 与
[`THIRD_PARTY_NOTICES.md`](addons/godot-minigame/THIRD_PARTY_NOTICES.md)。

# Godot Mini Game

Godot 4 小游戏导出插件与引擎模板构建仓库。当前源码版本为 `0.3.6`，用于把 Godot 工程导出为
微信小游戏、抖音小游戏和 TikTok Mini Game Native 工程。

- `addons/godot-minigame/`：编辑器插件、三个原生导出平台、运行时适配层和 `MiniGameSDK`；
- `scripts/`：模板构建、认证同步与本地打包脚本；
- `.github/workflows/`：自动化测试与模板发布工作流；
- `support-matrix.json` 与 `certified_templates.json`：平台契约、Godot 提交、模板版本和哈希；
- [编译配置网站](https://milesmou.github.io/godot-minigame/)：在线生成引擎编译配置。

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
前必须完成真机验证。`support-matrix.json` 中的 `automated` 只表示自动导出测试，不代表开发者工具或真机认证。

## 安装插件

将仓库中的 `addons/godot-minigame/` 复制到目标 Godot 项目的 `addons/` 目录，并保持目录名不变：

```bash
git clone https://github.com/milesmou/godot-minigame.git
mkdir -p your_project/addons
cp -R godot-minigame/addons/godot-minigame your_project/addons/
```

在 **项目 > 项目设置 > 插件** 中启用 **godot-minigame**。插件会注册 `MiniGameSDK`
Autoload，并在导出系统中注册 `WeChat Mini Game`、`Douyin Mini Game` 和 `TikTok Mini Game`
三个原生导出平台。缺少默认模板时插件会自动下载匹配版本的认证模板；也可从编辑器工具菜单触发
**下载当前版本 Minigame 默认模板**。

## 创建导出预设

1. 打开 **项目 > 导出**，点击 **Add...**，选择 `WeChat Mini Game`、`Douyin Mini Game` 或 `TikTok Mini Game`。
2. 配置预设字段并选择独立输出目录（例如 `res://build/wechat`）。成功导出会整体替换该目录，请勿指向需保留其他内容的目录。
3. 点击 **导出项目**。

| 配置项 | 说明 |
|---|---|
| `application/appid` | 微信或抖音项目 App ID |
| `application/client_key` | TikTok Client Key，必填 |
| `display/orientation` | `portrait` 或 `landscape` |
| `splash/show_game_logo` | 是否在小游戏加载页显示 Logo |
| `splash/game_logo` | 自定义 PNG Logo |
| `template/source` | `default`（自动匹配当前 Godot 版本和提交）或 `external`（使用指定模板 ZIP） |
| `custom_template/release` | `external` 模式下使用的模板 ZIP |
| `cache/max_mb` | 持久化缓存上限，范围 `1-4096 MiB`，默认 `64 MiB` |

### 导出产物与运行

导出产物包含平台入口与配置、`platform_runtime.js`、共享 `adapter.js`、补丁处理后的 `godot.js` / `godot.wasm.br` / `engine/godot.bin`、分包入口及加载页资源。支持 Spine 4.2/4.3 专用静态模板（自动附带许可证并排除运行期不加载的 `.gdextension`）；项目未设置默认字体时自动附带内置 `MiniGameSans.ttf`（OFL）。

- **微信 / 抖音**：直接使用对应平台的开发者工具打开导出目录。
- **TikTok Native**：首次执行 `ttmg setup` 与 `ttmg login`，在导出目录用与预设相同的 Client Key 执行 `ttmg init` 和 `ttmg dev`（跳过 `ttmg init` 会报 `Missing clientKey`）。

## 引擎模板

自定义编译引擎模板请使用 [GitHub Pages 编译配置工具](https://milesmou.github.io/godot-minigame/)，选择 Godot 版本、目标平台和模块，生成 `scons` 命令、`custom.py`、`.gdbuild` 或 Agent 编译规格后再构建。

## MiniGameSDK

`MiniGameSDK` 通过 Bridge ABI `1` 与 JavaScript 运行时通信，提供 230 个公开方法和 86 个信号，覆盖登录与隐私授权、本地/云存储、文件系统、子包、Worker、广告、支付、分享、网络、音视频媒体、传感器与系统事件。非小游戏环境调用会安全回退，完整接口见 [`MiniGameSDK.gd`](addons/godot-minigame/runtime/MiniGameSDK.gd)。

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

## GitHub Actions 与本地开发

| 工作流 | 用途 |
|---|---|
| `Smoke Test Export` | 运行 JavaScript / GDScript 测试并按平台与版本矩阵执行无界面导出 |
| `Release Minigame Templates` | 在 `templates-vX.Y.Z` 标签或手动触发时编译模板并发布到 `templates` Release |
| `Build Mini-Game WASM Template` | 手动构建指定 Godot 标签、Emscripten 版本和 revision 的单个模板 |
| `Build Spine Godot Minigame` | 构建 Spine 4.2 与 4.3 静态模板 |
| `Deploy Website to GitHub Pages` | 发布 `website/` 编译配置静态站点 |

本地运行完整测试需要 Node.js 22+、与 `support-matrix.json` 匹配的 Godot 编辑器及对应认证模板：

```bash
./scripts/test.sh
```

本地构建模板的入口为 `scripts/build_minigame_release.py`（需要 Python 3、SCons、Emscripten SDK、Brotli、jq 与 wabt）。面向维护者与 AI Agent 的工程约束、多引擎版本测试矩阵和验收规范见 [`AGENTS.md`](AGENTS.md)。

## 已知边界

- 小游戏 WebAssembly 模板以 `nothreads` 构建，不支持 Thread。
- `scripts/minigame_templates.json` 禁用了 `webrtc`、`webxr`、`openxr`、`mobile_vr`、`camera`、`enet` 和 `upnp` 引擎模块；平台相机能力通过 `MiniGameSDK` 调用宿主接口。
- 模板必须与 Godot 编辑器版本和提交精确匹配，不能跨版本复用。
- 导出失败会执行进程内回滚；若发生强杀等异常中断，残留在目标目录旁的 lock / backup / staging 需人工核对清理。
- 自动导出测试不等于开发者工具编译或真机验收；正式发布前请在目标平台完成验证。

## 许可证

插件代码使用 [MIT 许可证](LICENSE)。独立分发的 Godot 引擎保留上游版权声明，详见
[`GODOT_COPYRIGHT.txt`](addons/godot-minigame/GODOT_COPYRIGHT.txt) 与
[`THIRD_PARTY_NOTICES.md`](addons/godot-minigame/THIRD_PARTY_NOTICES.md)。

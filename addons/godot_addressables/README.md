# Godot Addressables

将 `addons/godot_addressables/` 复制到 Godot 工程，在「项目设置 → 插件」启用 **Godot Addressables**。编辑器右侧会出现 **Addressables** 侧栏。需要导出微信小游戏时，再安装 Godot Mini Game Export。

## 配置

在侧栏顶部选择启动预设对应的配置，或用 **+** 新建。创建资源组并填入导出预设后，可以从 Godot 文件系统面板拖入资源，也可以选中文件后点击 **加入选中资源**。双击资源可以改地址或换组，也可把地址项直接拖到另一组。双击组可以设置依赖，**验证** 会检查地址、依赖和预设冲突。

面板会直接保存到工程根目录的 `addressables.json`。每个 `profiles` 键对应启动导出预设的名称，每个资源组使用同平台的独立预设。双击地址即可编辑标签。示例工程配置了 Windows 和微信两个入口。

```json
{
  "profiles": {
    "Windows Base": [
      {
        "id": "chapter_two",
        "preset": "Windows Chapter Two",
        "addresses": {"level/02": "res://levels/chapter_two.tscn"},
        "labels": {"level/02": ["levels"]}
      }
    ]
  }
}
```

启动预设选「导出所选资源及其依赖」，包含启动场景和 `res://addons/godot_addressables/addressables.gd`。资源组预设选该组的场景或资源及其依赖。启动场景通过地址引用可选场景。资源组之间共享资源时，将共享组写在前面，并在使用方的 `dependencies` 数组声明其 ID。导出会检查重复路径和 Godot 能识别的静态依赖。通过拼接字符串形成的路径由业务代码维护。

## 运行时

在 Inspector 中为 `@export var level: GodotAssetReference` 创建资源，然后将 Addressables 面板中的地址项或已登记的文件拖到该引用的地址字段。引用只保存地址。

```gdscript
@export var level: GodotAssetReference
var level_instance: GodotAddressables.Operation

func open_level() -> void:
    var preload_operation := GodotAddressables.download_dependencies_async("levels")
    await preload_operation.completed
    if not preload_operation.error.is_empty():
        push_warning(preload_operation.error)
        return
    level_instance = GodotAddressables.instantiate_async(level, self)
    await level_instance.completed
    if not level_instance.error.is_empty():
        push_warning(level_instance.error)

func close_level() -> void:
    if level_instance:
        GodotAddressables.release_instance(level_instance)
        level_instance = null
```

- `load_asset_async(key)` 获取通用资源。 `load_scene_async(key)` 获取 `PackedScene`，可以用 `activate_scene(operation)` 切换场景。
- `get_download_size_async(key)` 统计未缓存的 CDN 依赖字节数。微信平台分包由宿主下载，大小不计入这个值。预下载用地址或标签查找依赖，加载用地址或 `GodotAssetReference`。
- 句柄提供 `completed`、`result`、`error` 和 `progress`。预下载进度按已完成的组计数，资源加载按阶段更新。
- `release(operation)` 清除句柄持有的结果，`release_instance(operation)` 也会销毁节点。已挂载的包在当前进程中保持可用。编辑器运行时直接读取工程中的源资源。

## 原生平台

先用启动预设导出游戏，再在侧栏点击 **构建原生包**，也可以通过「项目 → 工具 → Godot Addressables: Build Native Packs」或命令行构建。命令行接收启动预设名称和一个尚未创建的输出目录。

```sh
godot --headless --path . --script res://addons/godot_addressables/build_native.gd -- "Windows Base" build/windows-content
```

输出目录包含 `addressables/catalog.json` 和 `addressables/<group>/content.zip`。把生成的 `addressables/` 放在桌面可执行文件旁，或者由应用部署到 `user://addressables/`。运行时优先读取 `user://addressables/`，因此移动端可走应用自己的文件交付流程。请将游戏和资源包用同一工程版本及匹配的目标平台预设一起构建。

## 微信小游戏

使用已配置的 Web 启动预设在 Godot Mini Game Export 中导出微信小游戏。导出器会把 Catalog 写入 `engine/godot.zip`，使用本地交付的组各生成一个微信平台分包。用 `Addressables WeChat` 预设导出后，可在示例面板按标签预下载，并打开和关闭 `level/demo`。示例预设位于 `test/fixtures/web_export_presets.cfg`。

## CDN 和内容更新

在资源组里填入 **CDN 基础 URL**，例如 `https://cdn.example.com/game/levels`。构建后将 `addressables/cdn/` 中该组的文件上传到对应 URL 目录。微信导出会将此目录加入上传忽略配置，CDN 资源不占小游戏安装包。微信后台需配置对应的 HTTPS 请求合法域名。

如需后续发内容版本，在配置的 **Catalog** 里填写远程 Catalog 的 HTTPS URL，文件名以 `.json` 结尾。首次发布需一起发布启动包、CDN 资源包和远程 Catalog。之后在同一个启动预设下构建，保持应用版本、Godot 版本和本地组内容一致，先上传版本化资源包，再更新 Catalog。Catalog 在进程首次使用 Addressables 时检查一次，检查失败时继续使用内置 Catalog。若代码需要提前查询远程地址，请先等待 `initialize_async()` 完成。

旧版 Godot 场景如果缺少稳定节点 ID，建议在 Godot 4.6 或更高版本重新保存，避免同一场景每次导出都生成不同的包哈希。

运行时按大小和 SHA-256 校验包。原生平台使用 `user://addressables-cache/`，微信小游戏在当前会话中复用 CDN 文件。

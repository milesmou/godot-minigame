# Godot 小游戏导出插件分支

当前基线与 [上游 v0.3.4](https://github.com/AnranS/godot_for_minigame/releases/tag/v0.3.4) 对齐。以下仅记录本分支的改动。

## 引擎模板

- 导出面板可选择「兼容模板」或「自定义模板」。兼容模板自动匹配当前 Godot 编辑器，可下载已认证模板。自定义模板可在编辑器内勾选模块后编译。
- 模块按功能分组，支持整组选中或取消，悬停可查看说明。可单独保存配置，也可在保存后立即编译。面板会显示编译阶段和已用时间。
- Windows 使用原生构建工具，首次构建会自动准备依赖。编译使用全部逻辑核心，并缓存编译产物和近期成功的模板。macOS 和 Linux 通过 Bash 构建。
- 下载及编译的模板、模块选项和导出面板配置都保存在工程的 `godot_mini_game/` 目录，由 `.gdignore` 排除在 Godot 资源扫描之外。

## 导出面板

- 输出可以放在项目内，例如 `res://build/wx/`。可在面板打开输出目录，也可清除面板日志。
- 重新导出时跳过旧文件的完整性检查。新包准备成功后替换输出目录的全部内容，包括开发者工具写入的配置。打包失败时保留上一次的输出。

[下载插件](https://github.com/milesmou/godot_for_minigame/releases/latest) · [使用说明](docs/USAGE_zh.md)

## Godot Addressables

独立的 [Godot Addressables 插件](addons/godot_addressables/README.md) 支持分组、标签、Inspector 资源引用、预下载和按地址实例化。支持原生资源包、微信平台分包及 HTTPS CDN 交付。

## 纹理压缩管理

在 Godot 4.6 编辑器的「项目 → 工具 → 纹理压缩管理」中选择压缩格式，设置排除规则，预览后批量重导入项目纹理。此仓库的示例项目已启用插件。用于其他工程时，将 `addons/texture_compression_manager/` 复制到工程的 `addons/`，并在「项目设置 → 插件」启用 **Texture Compression Manager**。

排除规则每行一条，命中任意一条就跳过，匹配时忽略大小写。

| 规则 | 排除范围 |
| --- | --- |
| `res://assets/ui/` | UI 目录及其子目录 |
| `res://icon.svg` | 项目根目录下的 `icon.svg` |
| `*_normal.png` | 所有目录中以 `_normal.png` 结尾的文件 |
| `*.svg` | 所有 SVG 文件 |

点击「保存配置」或「应用并重导入」会把规则保存到项目根目录的 `texture_compression.cfg`。新增纹理后可再次应用。插件默认锁定所选格式，关闭被修改纹理的 3D 压缩自动切换。显存压缩的目标平台变体由项目的纹理导入设置决定。

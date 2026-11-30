@tool
extends RefCounted

enum Stage { PREPARING, COMPILING, LINKING, PACKAGING, INSTALLING }

const STAGE_LABELS := ["准备源码和编译环境", "正在编译源码", "正在链接和优化 WASM", "正在校验和打包模板", "正在安装模板"]
const TemplateBundle = preload("res://addons/godot_mini_game/core/template_bundle.gd")
const TemplateDownload = preload("res://addons/godot_mini_game/core/template_download.gd")
const TOOLS_DIR := "res://addons/godot_mini_game/build_tools"
const LEGACY_MODULES := {
	"csg": "CSG",
	"gltf": "glTF",
	"gridmap": "GridMap",
	"mp3": "MP3",
	"theora": "Theora 视频",
	"svg": "SVG",
	"webp": "WebP",
}
const OPTION_GROUPS := {
	"引擎功能": {
		"disable_3d": "3D 场景",
		"disable_physics_2d": "2D 物理",
		"disable_physics_3d": "3D 物理",
		"disable_navigation_2d": "2D 导航",
		"disable_navigation_3d": "3D 导航",
		"disable_advanced_gui": "高级 GUI",
		"disable_xr": "XR 节点与服务",
	},
	"图像与纹理": {
		"astcenc": "ASTC",
		"basis_universal": "Basis Universal",
		"bcdec": "BC 纹理解码",
		"bmp": "BMP",
		"dds": "DDS",
		"etcpak": "ETC 纹理压缩",
		"hdr": "Radiance HDR",
		"jpg": "JPEG",
		"ktx": "KTX",
		"svg": "SVG",
		"tga": "TGA",
		"tinyexr": "OpenEXR",
		"webp": "WebP",
	},
	"音频与视频": {
		"interactive_music": "互动音乐",
		"mp3": "MP3",
		"ogg": "Ogg 容器",
		"vorbis": "Vorbis 音频",
		"theora": "Theora 视频",
	},
	"3D 与渲染": {
		"csg": "CSG",
		"fbx": "FBX",
		"gltf": "glTF",
		"gridmap": "GridMap",
		"jolt_physics": "Jolt 物理",
		"meshoptimizer": "网格优化",
		"mobile_vr": "移动 VR",
		"vhacd": "凸包分解",
	},
	"网络": {
		"enet": "ENet",
		"mbedtls": "TLS",
		"multiplayer": "高层多人联机",
		"upnp": "UPnP",
		"websocket": "WebSocket",
	},
	"文本与工具": {
		"text_server_adv": "高级文本排版",
		"msdfgen": "MSDF 字体",
		"noise": "FastNoiseLite",
	},
}
const OPTION_DESCRIPTIONS := {
	"disable_3d": "提供 3D 节点、相机、灯光和模型渲染。\n关闭后也会移除 3D 物理、3D 导航和 XR。",
	"disable_physics_2d": "提供 2D 刚体、碰撞检测和区域触发。\n使用 CharacterBody2D、RigidBody2D 或 Area2D 的场景需要它。",
	"disable_physics_3d": "提供 3D 刚体、碰撞检测和区域触发。\n使用 CharacterBody3D、RigidBody3D 或 Area3D 的场景需要它。",
	"disable_navigation_2d": "提供 2D 导航区域、代理和寻路服务。\n使用 NavigationAgent2D 或 NavigationServer2D 的项目需要它。",
	"disable_navigation_3d": "提供 3D 导航网格、代理和寻路服务。\n使用 NavigationAgent3D 或 NavigationServer3D 的项目需要它。",
	"disable_advanced_gui": "提供富文本、菜单、树形列表和对话框等控件。\n使用 RichTextLabel、OptionButton、Tree 或 TextEdit 的场景需要它。",
	"disable_xr": "提供 XR 相机、控制器、追踪与 XRServer。\n使用这些节点或接口的 VR/AR 项目需要它。",
	"astcenc": "处理 ASTC 压缩纹理的编码与解码。\n运行时转换 ASTC 图像时需要它。",
	"basis_universal": "将 Basis Universal 通用压缩纹理转码为设备支持的纹理格式。\n使用 Basis Universal 纹理压缩或 KTX 模块时需要它。",
	"bcdec": "将 BC 系列块压缩纹理解码为像素。\n运行时在 CPU 上读取或转换这类纹理时需要它。",
	"bmp": "加载 BMP 位图。运行时直接读取 .bmp 文件时需要它。",
	"dds": "加载 DDS 纹理容器，常用于 BC 压缩纹理和立方体贴图。\n运行时直接读取 .dds 文件时需要它。",
	"etcpak": "提供 ETC 系列纹理的压缩处理。\n运行时将图像转换为 ETC 压缩纹理时需要它。",
	"hdr": "加载 Radiance HDR 图像，常用于高动态范围天空和环境贴图。\n运行时直接读取 .hdr 文件时需要它。",
	"jpg": "处理 JPEG 图像的读取和写入。\n运行时加载 JPEG 图片或将图像另存为 JPEG 时需要它。",
	"ktx": "加载 KTX 纹理容器，可用于存放压缩纹理。\n此模块依赖 Basis Universal。",
	"svg": "将 SVG 矢量图栅格化为像素图像。\n运行时读取 SVG 文件或 SVG 字符串时需要它。",
	"tga": "加载 Targa 图像。运行时直接读取 .tga 文件时需要它。",
	"tinyexr": "加载 OpenEXR 高动态范围图像。\n运行时直接读取 .exr 文件时需要它。",
	"webp": "解码和编码 WebP 图像。\n直接读取 WebP 或使用 WebP 编码的导入纹理时需要它。",
	"interactive_music": "提供片段切换、随机播放和分层同步等音乐流。\n使用 AudioStreamInteractive、AudioStreamPlaylist\n或 AudioStreamSynchronized 时需要它。",
	"mp3": "提供 MP3 音频流的解码和播放。\n使用 AudioStreamMP3 时需要它。",
	"ogg": "解析 Ogg 容器中的数据包。\nVorbis 音频和 Theora 视频都依赖它。",
	"vorbis": "解码并播放 Ogg Vorbis 音频。\n使用 AudioStreamOggVorbis 或 Theora 视频时需要它。",
	"theora": "解码 Ogg Theora 视频，通常是 .ogv 文件。\n使用 VideoStreamPlayer 播放 Theora 时需要它。",
	"csg": "通过并集、差集和交集组合 3D 几何体。\n场景包含 CSGBox3D、CSGSphere3D 等节点时需要它。",
	"fbx": "提供 FBXDocument，用于读取 FBX 模型和动画。\n在游戏运行时动态读取 FBX 时需要它。",
	"gltf": "提供 GLTFDocument，用于读取和生成 glTF、GLB 场景。\n运行时动态处理这些模型格式时需要它。",
	"gridmap": "用 MeshLibrary 的网格沿 3D 网格摆放模型。\n场景包含 GridMap 节点时需要它。",
	"jolt_physics": "提供 Jolt 3D 物理后端。\n项目的 3D 物理引擎设置为 Jolt 时需要它。",
	"meshoptimizer": "提供网格简化和 LOD 生成。\n运行时调用相关网格处理功能时需要它。",
	"mobile_vr": "提供 MobileVRInterface，用移动设备传感器支持基础头部追踪。\n通过该接口实现移动 VR 时需要它。",
	"vhacd": "将复杂 3D 网格拆分为多个凸包。\n在运行时为网格生成多个凸碰撞体时需要它。",
	"visual_shader": "提供基于节点的 VisualShader 资源。\n材质直接引用 VisualShader 时需要它。",
	"enet": "提供基于 UDP 的可靠传输和 ENetMultiplayerPeer。\n通过 ENet 连接的联机代码需要它。",
	"mbedtls": "为 Godot 的 TLS 连接提供加密和证书校验。\n使用 StreamPeerTLS 等引擎 TLS 接口时需要它。",
	"multiplayer": "提供高层联机功能，包括 RPC、场景节点生成和属性同步。\n使用 SceneMultiplayer、MultiplayerSpawner\n或 MultiplayerSynchronizer 时需要它。",
	"upnp": "通过 UPnP 发现路由器并申请端口映射。\n主动调用 Godot UPNP 接口时需要它。",
	"websocket": "提供 WebSocket 客户端连接和联机传输。\n使用 WebSocketPeer 或 WebSocketMultiplayerPeer 时需要它。",
	"text_server_adv": "处理复杂文字塑形、双向文字和高级排版。\n关闭后使用基础文本服务器，阿拉伯文等复杂文字的排版会受影响。",
	"msdfgen": "生成 MSDF 字体图集，使文字缩放时保持清晰。\n字体启用多通道有符号距离场时需要它。",
	"noise": "提供 FastNoiseLite 噪声和基于噪声的纹理。\n使用它做地形、云雾或程序生成时需要它。",
}

var pid := -1
var job_dir := ""
var last_error := ""


static func option_groups(version: Dictionary) -> Dictionary:
	if int(version.major) == 4 and int(version.minor) < 6:
		return {"可选模块": LEGACY_MODULES}
	var groups := OPTION_GROUPS.duplicate(true)
	if int(version.major) > 4 or int(version.minor) >= 7:
		groups["3D 与渲染"]["visual_shader"] = "视觉着色器"
	return groups


static func option_tooltip(option: String) -> String:
	var build_switch := option if option.begins_with("disable_") else "module_%s_enabled" % option
	var description := str(OPTION_DESCRIPTIONS.get(option, ""))
	return "%s\n\n构建选项 %s" % [description, build_switch] if not description.is_empty() else build_switch


func start(disabled_modules: PackedStringArray) -> Error:
	var info := Engine.get_version_info()
	var version := "%d.%d.%d.%s" % [info.major, info.minor, info.patch, info.status]
	var editor_commit := TemplateBundle.normalize_commit(str(info.get("hash", "")))
	if editor_commit.length() != 40:
		last_error = "当前编辑器没有完整的 Godot commit，无法确认编译源码。"
		return ERR_INVALID_DATA
	var certified := TemplateDownload.find_for_editor(
		TemplateDownload.load_catalog(), version, editor_commit)
	var source_commit := str(certified.get("godotCommit", editor_commit))
	var emscripten := str(certified.get("emscriptenVersion", "4.0.3"))
	var tag := "%d.%d.%d-%s" % [info.major, info.minor, info.patch, info.status]
	if info.patch == 0:
		tag = "%d.%d-%s" % [info.major, info.minor, info.status]
	job_dir = OS.get_cache_dir().path_join(
		"godot_mini_game/build-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var dir_err := DirAccess.make_dir_recursive_absolute(job_dir)
	if dir_err != OK:
		last_error = "无法创建编译目录：%s" % job_dir
		return dir_err

	var executable := "bash"
	var tools := ProjectSettings.globalize_path(TOOLS_DIR)
	var args := PackedStringArray([tools.path_join("build_from_editor.sh")])
	if OS.get_name() == "Windows":
		executable = "powershell.exe"
		args = ["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
			"-File", tools.path_join("build_from_editor.ps1")]
	args.append_array([job_dir.replace("\\", "/"), tag, emscripten, editor_commit, source_commit])
	args.append_array(disabled_modules)
	pid = OS.create_process(executable, args)
	if pid <= 0:
		last_error = "无法启动 Windows 构建脚本。" if OS.get_name() == "Windows" else "无法启动 Bash。"
		return ERR_CANT_FORK
	return OK


func log_path() -> String:
	return job_dir.path_join("build.log")


func log_tail() -> String:
	var file := FileAccess.open(log_path(), FileAccess.READ)
	if not file:
		return ""
	var start_offset := maxi(0, file.get_length() - 4096)
	file.seek(start_offset)
	if start_offset > 0:
		file.get_line()
	return file.get_buffer(file.get_length() - file.get_position()).get_string_from_utf8().strip_edges()


func poll_stage(current: Stage) -> Stage:
	var tail := log_tail()
	if "scons: done building targets." in tail or "Validating WebAssembly" in tail or "Validated template bundle:" in tail:
		return Stage.PACKAGING
	if current < Stage.LINKING and "Linking Program " in tail:
		return Stage.LINKING
	if current < Stage.COMPILING and "Compiling " in tail:
		return Stage.COMPILING
	return current


func bundle_path() -> String:
	for filename in DirAccess.get_files_at(job_dir):
		if filename.ends_with(".zip"):
			return job_dir.path_join(filename)
	return ""

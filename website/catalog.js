import { builtInWithoutSwitch, releases } from "./godot-options.js";

export const versions = Object.keys(releases);

const groups = [
  ["场景与界面", [
    ["disable_2d", "2D 场景", "Sprite2D、Camera2D 等二维节点"],
    ["disable_3d", "3D 场景", "三维节点、模型、灯光和相机"],
    ["tilemap", "瓦片地图", "TileMapLayer 和 TileSet"],
    ["gridmap", "三维网格地图", "GridMap 和 MeshLibrary"],
    ["disable_advanced_gui", "高级界面控件", "Tree、TextEdit 等高级控件"],
    ["deprecated", "旧 API 兼容层", "保留已弃用的类、方法和属性"],
  ]],
  ["物理、导航与 XR", [
    ["disable_physics_2d", "2D 物理系统", "二维刚体、碰撞和区域"],
    ["godot_physics_2d", "Godot 2D 物理后端", "Godot 内置二维物理引擎"],
    ["disable_physics_3d", "3D 物理系统", "三维刚体、碰撞和区域"],
    ["godot_physics_3d", "Godot 3D 物理后端", "Godot 内置三维物理引擎"],
    ["jolt_physics", "Jolt 3D 物理后端", "使用 Jolt 作为三维物理引擎"],
    ["disable_navigation_2d", "2D 导航系统", "二维寻路节点和服务器"],
    ["disable_navigation_3d", "3D 导航系统", "三维导航网格和寻路"],
    ["disable_xr", "XR 节点与服务", "XRServer、控制器和空间追踪节点"],
    ["webxr", "WebXR", "通过浏览器 WebXR API 访问 XR 设备"],
    ["mobile_vr", "移动 VR", "基于设备传感器的基础头部追踪"],
  ]],
  ["3D 资源与着色器", [
    ["csg", "CSG 布尔几何", "CSGBox3D、CSGCombiner3D 等节点"],
    ["fbx", "FBX", "通过 FBXDocument 加载模型和动画"],
    ["gltf", "glTF / GLB", "通过 GLTFDocument 读写模型和场景"],
    ["meshoptimizer", "网格简化与 LOD", "网格压缩、简化和细节层级"],
    ["vhacd", "凸包分解", "将三维网格拆成凸碰撞体"],
    ["visual_shader", "视觉着色器", "加载和使用 VisualShader 资源"],
    ["noise", "FastNoiseLite", "生成噪声纹理和程序化数据"],
  ]],
  ["图片格式", [
    ["bmp", "BMP", "加载 BMP 位图"],
    ["jpg", "JPEG", "读取和写入 JPEG"],
    ["svg", "SVG", "将 SVG 矢量图栅格化"],
    ["tga", "TGA", "加载 Targa 图片"],
    ["webp", "WebP", "读取和写入 WebP 纹理"],
    ["hdr", "Radiance HDR", "加载高动态范围图像"],
    ["tinyexr", "OpenEXR", "加载 EXR 图像"],
  ]],
  ["压缩纹理", [
    ["astcenc", "ASTC", "ASTC 纹理的编码和解码"],
    ["basis_universal", "Basis Universal", "通用压缩纹理转码"],
    ["bcdec", "BC 纹理解码", "读取和转换 BC 压缩纹理"],
    ["dds", "DDS 容器", "加载 DDS 纹理和立方体贴图"],
    ["etcpak", "ETC 纹理压缩", "ETC 系列纹理压缩"],
    ["ktx", "KTX 容器", "读取 KTX 压缩纹理"],
  ]],
  ["音频与视频", [
    ["interactive_music", "互动音乐", "分层播放、同步和片段切换"],
    ["mp3", "MP3", "解码和播放 MP3 音频"],
    ["ogg", "Ogg 容器", "读取 Ogg 容器数据包"],
    ["vorbis", "Ogg Vorbis", "解码和播放 Vorbis 音频"],
    ["theora", "Theora 视频", "播放 Ogg Theora 视频"],
  ]],
  ["网络与联机", [
    ["mbedtls", "TLS", "TLS 加密传输和证书校验"],
    ["websocket", "WebSocket", "WebSocketPeer 等长连接接口"],
    ["webrtc", "WebRTC", "浏览器实时通信和数据通道"],
    ["enet", "ENet", "ENetMultiplayerPeer 和底层可靠传输"],
    ["multiplayer", "高层多人联机", "RPC、节点生成和属性同步"],
    ["upnp", "UPnP", "路由器发现与端口映射"],
    ["jsonrpc", "JSON-RPC", "JSONRPC 消息处理接口"],
  ]],
  ["脚本、文字与归档", [
    ["gdscript", "GDScript", "执行游戏中的 GDScript 脚本"],
    ["regex", "正则表达式", "RegEx 和 RegExMatch"],
    ["text_server_adv", "高级文本排版", "复杂文字塑形、双向排版和字体支持"],
    ["msdfgen", "MSDF 字体", "生成适合缩放的 MSDF 字体图集"],
    ["brotli", "Brotli / WOFF2", "Brotli 解压与 WOFF2 字体支持"],
    ["zip", "ZIP 读写", "ZIPReader 和 ZIPPacker"],
    ["minizip", "Minizip 归档支持", "用于 ZIP 模块和引擎中的 ZIP 归档"],
    ["disable_overrides", "项目设置覆盖", "读取 override.cfg 覆盖项目设置"],
  ]],
];

export const knownOptions = new Set(groups.flatMap(([, items]) => items.map(([key]) => key)));

export function disableArgument(key, version) {
  if (key.startsWith("disable_")) return `${key}=yes`;
  if (["deprecated", "brotli", "minizip"].includes(key)) return `${key}=no`;
  const module = key === "mp3" && version.startsWith("4.5.") ? "minimp3" : key;
  return `module_${module}_enabled=no`;
}

export function moduleGroups(version) {
  const switches = releases[version];
  return groups.map(([title, items]) => [title, items.map(([key, name, description]) => {
    const trimmable = switches.has(key);
    return { key, name, description, trimmable, builtIn: !trimmable && builtInWithoutSwitch.has(key) };
  })]);
}

const optimizeChoices = [
  ["size", "size"],
  ["size_extra", "size_extra"],
  ["speed", "speed"],
  ["speed_trace", "speed_trace"],
  ["debug", "debug"],
  ["none", "none"],
];

const ltoChoices = [
  ["none", "none"],
  ["thin", "thin"],
  ["full", "full"],
];

const yesNoChoices = [
  ["yes", "yes"],
  ["no", "no"],
];

export const defaultSpineVersion = "4.3";
export const spineVersions = {
  "4.2": { commit: "0cc0803ea7003a51a1939b87262c8bedb4986494" },
  "4.3": { commit: "1ca7201c3649668686c5a091423cdf6d726fc49d" },
};

export function resolveModule(key, settings = {}) {
  const module = thirdPartyModules[key];
  if (key !== "spine") return module;
  const version = typeof settings.spine_version === "string" && Object.hasOwn(spineVersions, settings.spine_version)
    ? settings.spine_version : defaultSpineVersion;
  const source = spineVersions[version];
  return {
    ...module, ...source, version,
    description: `官方 spine-godot ${version} 引擎模块`,
    customModules: version === "4.3" ? "../spine_godot" : `../spine-${version}/spine_godot`,
  };
}

export const thirdPartyModules = {
  spine: {
    key: "spine",
    label: "Spine",
    versionRange: "4.5–4.8",
    versions,
    sourceOnlyVersions: ["4.8.stable"],
    repository: "https://github.com/EsotericSoftware/spine-runtimes",
    license: "Spine Runtimes License",
  },
};

export const platformPresets = {
  web: {
    label: "Web",
    shortLabel: "Web",
    sconsPlatform: "web",
    archs: ["wasm32"],
    fixedArgs: [],
    options: [
      { key: "optimize", label: "优化级别", engineDefault: t => t === "template_release" ? "size" : "speed_trace", default: t => t === "template_release" ? "size" : "speed_trace", choices: optimizeChoices },
      { key: "lto", label: "LTO", engineDefault: () => "none", default: () => "none", choices: ltoChoices },
      { key: "debug_symbols", label: "调试符号", engineDefault: () => "yes", default: t => t === "template_release" ? "no" : "yes", choices: yesNoChoices },
      { key: "threads", label: "多线程", engineDefault: () => "no", default: () => "no", choices: yesNoChoices },
      { key: "wasm_simd", label: "WASM SIMD", engineDefault: () => "yes", default: () => "yes", choices: yesNoChoices },
      { key: "dlink_enabled", label: "动态链接", engineDefault: () => "no", default: () => "no", choices: yesNoChoices },
      { key: "javascript_eval", label: "JS Eval", engineDefault: () => "yes", default: () => "yes", choices: yesNoChoices },
    ],
  },
  minigame: {
    label: "Minigame",
    shortLabel: "Minigame",
    sconsPlatform: "web",
    archs: ["wasm32"],
    fixedArgs: ["wasm_simd=no", "threads=no", "javascript_eval=yes"],
    thirdPartyModules: ["spine"],
    options: [
      { key: "optimize", label: "优化级别", engineDefault: t => t === "template_release" ? "size" : "speed_trace", default: () => "size_extra", choices: optimizeChoices },
      { key: "lto", label: "LTO", engineDefault: () => "none", default: () => "full", choices: ltoChoices },
      { key: "debug_symbols", label: "调试符号", engineDefault: () => "yes", default: t => t === "template_release" ? "no" : "yes", choices: yesNoChoices },
      { key: "dlink_enabled", label: "动态链接", engineDefault: () => "no", default: () => "no", choices: yesNoChoices },
    ],
  },
  windows: {
    label: "Windows",
    shortLabel: "Windows",
    sconsPlatform: "windows",
    archs: ["x86_64", "x86_32", "arm64"],
    fixedArgs: [],
    options: [
      { key: "production", label: "生产模式", engineDefault: () => "no", default: t => t === "template_release" ? "yes" : "no", choices: yesNoChoices },
      { key: "debug_symbols", label: "调试符号", engineDefault: () => "yes", default: t => t === "template_release" ? "no" : "yes", choices: yesNoChoices },
      { key: "optimize", label: "优化级别", engineDefault: t => t === "template_release" ? "speed" : "speed_trace", default: t => t === "template_release" ? "speed" : "speed_trace", choices: optimizeChoices },
      { key: "lto", label: "LTO", engineDefault: () => "none", default: () => "none", choices: ltoChoices },
      { key: "use_mingw", label: "编译器", engineDefault: () => "no", default: () => "no", choices: [["no", "MSVC"], ["yes", "MinGW"]] },
      { key: "use_llvm", label: "LLVM/Clang", engineDefault: () => "no", default: () => "no", choices: yesNoChoices },
      { key: "vulkan", label: "Vulkan", engineDefault: () => "yes", default: () => "yes", choices: yesNoChoices },
      { key: "d3d12", label: "Direct3D 12", engineDefault: () => "yes", default: () => "yes", choices: yesNoChoices },
      { key: "opengl3", label: "OpenGL 3", engineDefault: () => "yes", default: () => "yes", choices: yesNoChoices },
    ],
  },
  android: {
    label: "Android",
    shortLabel: "Android",
    sconsPlatform: "android",
    archs: ["arm64", "arm32", "x86_64", "x86_32"],
    fixedArgs: ["generate_android_binaries=no"],
    options: [
      { key: "production", label: "生产模式", engineDefault: () => "no", default: t => t === "template_release" ? "yes" : "no", choices: yesNoChoices },
      { key: "debug_symbols", label: "调试符号", engineDefault: () => "yes", default: t => t === "template_release" ? "no" : "yes", choices: yesNoChoices },
      { key: "optimize", label: "优化级别", engineDefault: t => t === "template_release" ? "speed" : "speed_trace", default: t => t === "template_release" ? "speed" : "speed_trace", choices: optimizeChoices },
      { key: "lto", label: "LTO", engineDefault: () => "none", default: () => "none", choices: ltoChoices },
      { key: "vulkan", label: "Vulkan", engineDefault: () => "yes", default: () => "yes", choices: yesNoChoices },
      { key: "opengl3", label: "OpenGL 3", engineDefault: () => "yes", default: () => "yes", choices: yesNoChoices },
    ],
  },
  macos: {
    label: "macOS",
    shortLabel: "macOS",
    sconsPlatform: "macos",
    archs: ["arm64", "x86_64", "universal"],
    fixedArgs: [],
    options: [
      { key: "production", label: "生产模式", engineDefault: () => "no", default: t => t === "template_release" ? "yes" : "no", choices: yesNoChoices },
      { key: "debug_symbols", label: "调试符号", engineDefault: () => "yes", default: t => t === "template_release" ? "no" : "yes", choices: yesNoChoices },
      { key: "optimize", label: "优化级别", engineDefault: t => t === "template_release" ? "speed" : "speed_trace", default: t => t === "template_release" ? "speed" : "speed_trace", choices: optimizeChoices },
      { key: "lto", label: "LTO", engineDefault: () => "none", default: () => "none", choices: ltoChoices },
      { key: "metal", label: "Metal", engineDefault: () => "yes", default: () => "yes", choices: yesNoChoices },
      { key: "vulkan", label: "Vulkan", engineDefault: () => "yes", default: () => "yes", choices: yesNoChoices },
      { key: "opengl3", label: "OpenGL 3", engineDefault: () => "yes", default: () => "yes", choices: yesNoChoices },
    ],
  },
  linux: {
    label: "Linux",
    shortLabel: "Linux",
    sconsPlatform: "linuxbsd",
    archs: ["x86_64", "arm64", "x86_32"],
    fixedArgs: [],
    options: [
      { key: "production", label: "生产模式", engineDefault: () => "no", default: t => t === "template_release" ? "yes" : "no", choices: yesNoChoices },
      { key: "debug_symbols", label: "调试符号", engineDefault: () => "yes", default: t => t === "template_release" ? "no" : "yes", choices: yesNoChoices },
      { key: "optimize", label: "优化级别", engineDefault: t => t === "template_release" ? "speed" : "speed_trace", default: t => t === "template_release" ? "speed" : "speed_trace", choices: optimizeChoices },
      { key: "lto", label: "LTO", engineDefault: () => "none", default: () => "none", choices: ltoChoices },
      { key: "use_llvm", label: "编译器", engineDefault: () => "no", default: () => "no", choices: [["no", "GCC"], ["yes", "Clang"]] },
      { key: "x11", label: "X11", engineDefault: () => "yes", default: () => "yes", choices: yesNoChoices },
      { key: "wayland", label: "Wayland", engineDefault: () => "yes", default: () => "yes", choices: yesNoChoices },
      { key: "vulkan", label: "Vulkan", engineDefault: () => "yes", default: () => "yes", choices: yesNoChoices },
      { key: "opengl3", label: "OpenGL 3", engineDefault: () => "yes", default: () => "yes", choices: yesNoChoices },
    ],
  },
  ios: {
    label: "iOS",
    shortLabel: "iOS",
    sconsPlatform: "ios",
    archs: ["arm64"],
    fixedArgs: [],
    options: [
      { key: "production", label: "生产模式", engineDefault: () => "no", default: t => t === "template_release" ? "yes" : "no", choices: yesNoChoices },
      { key: "debug_symbols", label: "调试符号", engineDefault: () => "yes", default: t => t === "template_release" ? "no" : "yes", choices: yesNoChoices },
      { key: "optimize", label: "优化级别", engineDefault: t => t === "template_release" ? "speed" : "speed_trace", default: t => t === "template_release" ? "speed" : "speed_trace", choices: optimizeChoices },
      { key: "lto", label: "LTO", engineDefault: () => "none", default: () => "none", choices: ltoChoices },
      { key: "metal", label: "Metal", engineDefault: () => "yes", default: () => "yes", choices: yesNoChoices },
      { key: "vulkan", label: "Vulkan", engineDefault: () => "yes", default: () => "yes", choices: yesNoChoices },
    ],
  },
};

const archDescriptions = {
  x86_64: "64 位 x86",
  x86_32: "32 位 x86",
  arm64: "64 位 ARM",
  arm32: "32 位 ARM",
  universal: "macOS 通用二进制（arm64 + x86_64）",
  wasm32: "32 位 WebAssembly",
};

export function describeArch(archs) {
  const lines = archs.map(arch => `${arch}：${archDescriptions[arch] ?? arch}`);
  return "目标 CPU / 运行时指令集架构：\n" + lines.join("\n");
}

export function describeOption(key, format) {
  if (key === "use_llvm") {
    return format === "linux"
      ? "Linux 编译器工具链：\nGCC（no）：使用 GCC\nClang（yes）：使用 Clang / LLVM"
      : "是否使用 Clang / LLVM 编译器后端：\nyes：启用 Clang / LLVM（配合 MinGW 即 LLVM-MinGW）\nno：使用默认编译器";
  }
  if (key === "dlink_enabled" && format === "minigame") {
    return "小游戏 GDExtension 动态链接支持：\nno（默认）：关闭动态链接，生成三文件静态模板，体积更小、兼容性更好\nyes：开启动态链接，生成四文件模板（含 godot.side.wasm.br），用于运行期加载 GDExtension";
  }
  return optionDescriptions[key] ?? "可自定义 SCons 编译选项。";
}

export const optionDescriptions = {
  platform: "目标平台标识，决定 SCons 使用哪一套平台构建脚本。",
  target: "构建模式：\ntemplate_release：发布导出模板\ntemplate_debug：含调试信息的导出模板",
  optimize: "编译器优化策略：\nsize：体积优先\nsize_extra：极致体积压缩\nspeed：运行速度优先\nspeed_trace：速度优先并保留栈追踪\ndebug：便于调试\nnone：关闭优化",
  lto: "链接时优化（Link-Time Optimization）：\nnone：关闭 LTO\nthin：增量 LTO（速度与体积折中）\nfull：全量 LTO（体积最小但编译更慢）",
  debug_symbols: "是否在二进制中保留调试符号：\nyes：保留调试符号\nno：剥离调试符号（大幅减小体积）",
  production: "原生平台生产模式快捷开关：\nyes：开启发布级优化并关闭开发期检查\nno：不启用生产模式预设",
  threads: "Web 多线程支持（依赖 SharedArrayBuffer 与 COOP/COEP 响应头）：\nyes：开启多线程\nno：单线程模式（兼容性最好）",
  wasm_simd: "WebAssembly SIMD 向量指令加速：\nyes：开启 SIMD\nno：关闭 SIMD（小游戏等受限环境需关闭）",
  dlink_enabled: "Web 平台 GDExtension 动态链接支持：\nyes：开启动态链接\nno：关闭动态链接（更小体积、更好兼容）",
  javascript_eval: "通过 JavaScriptBridge 执行宿主 JS 代码：\nyes：允许 JS 桥接调用（小游戏必需）\nno：禁用 JS eval",
  use_mingw: "Windows 编译器工具链：\nMSVC（no）：使用 Visual Studio MSVC\nMinGW（yes）：使用 MinGW-w64",
  vulkan: "Vulkan 渲染后端（Forward+ / Mobile）：\nyes：编入 Vulkan\nno：移除 Vulkan",
  d3d12: "Windows Direct3D 12 渲染后端：\nyes：编入 Direct3D 12\nno：移除 Direct3D 12",
  metal: "Apple 平台原生 Metal 渲染后端：\nyes：编入 Metal\nno：移除 Metal",
  opengl3: "OpenGL 3 / Compatibility 兼容性渲染后端：\nyes：编入 OpenGL 3\nno：移除 OpenGL 3",
  generate_android_binaries: "编译完成后是否自动调用 Gradle 打包 APK：\nyes：自动生成 APK 与 android_source.zip\nno：仅编译原生 .so 库",
  x11: "Linux X11 窗口系统支持：\nyes：编入 X11\nno：移除 X11",
  wayland: "Linux Wayland 窗口系统支持：\nyes：编入 Wayland\nno：移除 Wayland",
};

export function platformEnvironmentNote(format, version) {
  const emsdk = version.startsWith("4.8.") ? "6.0.12" : "4.0.11";
  const notes = {
    web: `需要 Python、SCons 与 Emscripten SDK（推荐 ${emsdk}）。`,
    minigame: `需要 Python、SCons 与 Emscripten SDK（推荐 ${emsdk}），且固定禁用 OpenXR 与 Camera 模块、保留 JavaScriptBridge。`,
    windows: "需要 Python、SCons 以及本机 MSVC（Visual Studio Build Tools）或 MinGW-w64 编译器。",
    android: "需要 Python、SCons、Android SDK、Android NDK 与 JDK 17+。",
    macos: "需要在 macOS 系统上配合 Python、SCons 与 Xcode / Command Line Tools 编译。",
    linux: "需要 Python、SCons 与 GCC 或 Clang 工具链。",
    ios: "需要在 macOS 系统上配合 Python、SCons 与 Xcode（iOS SDK）编译。",
  };
  return notes[format] ?? "";
}

export function platformToolchainSpec(format, version, settings = {}) {
  const emsdk = version.startsWith("4.8.") ? "6.0.12" : "4.0.11";
  const node = version.startsWith("4.8.") ? "24.19.0+" : "22.16.0+";
  const common = [
    { name: "Python", version: ">=3.8 (推荐 3.12+)", required: true },
    { name: "SCons", version: ">=4.5 (推荐 4.10.1)", required: true },
  ];
  switch (format) {
    case "web":
      return {
        hostRequirement: "Windows / macOS / Linux",
        tools: [
          ...common,
          { name: "Emscripten SDK (emsdk)", version: emsdk, required: true },
          { name: "Node.js", version: node, required: true, note: "emsdk 通常自带" },
        ],
      };
    case "minigame":
      return {
        hostRequirement: "Windows / macOS / Linux",
        tools: [
          ...common,
          { name: "Emscripten SDK (emsdk)", version: emsdk, required: true, note: "含 upstream/bin/wasm-opt" },
          { name: "Node.js", version: node, required: true, note: "用于 JS 语法校验与 Brotli 压缩打包" },
        ],
      };
    case "windows": {
      const compiler = settings.use_mingw === "yes"
        ? (settings.use_llvm === "yes"
          ? { name: "LLVM-MinGW", version: "Clang 17+ (x86_64-w64-mingw32)", required: true }
          : { name: "MinGW-w64 (g++)", version: "GCC 13+ (x86_64-w64-mingw32)", required: true })
        : { name: "Visual Studio Build Tools (MSVC)", version: "VS 2022 (17.x) + Windows SDK", required: true };
      return {
        hostRequirement: settings.use_mingw === "yes" ? "Windows / Linux (交叉编译)" : "Windows",
        tools: [...common, compiler],
      };
    }
    case "android":
      return {
        hostRequirement: "Windows / macOS / Linux",
        tools: [
          ...common,
          { name: "Android SDK", version: "API 35+ (platforms / platform-tools)", env: ["ANDROID_HOME", "ANDROID_SDK_ROOT"], required: true },
          { name: "Android NDK", version: "r28b (28.1.13356709) 或 r27+", env: ["ANDROID_NDK_ROOT"], required: true },
          { name: "JDK", version: "17+", env: ["JAVA_HOME"], required: false, note: "当前仅编译 .so；后续执行 Gradle 打包 APK 时必需" },
        ],
      };
    case "macos":
      return {
        hostRequirement: "macOS",
        tools: [
          ...common,
          { name: "Xcode / Command Line Tools", version: "Xcode 15+", required: true },
        ],
      };
    case "ios":
      return {
        hostRequirement: "macOS",
        tools: [
          ...common,
          { name: "Xcode (含 iOS SDK)", version: "Xcode 15+", required: true },
        ],
      };
    case "linux": {
      const compiler = settings.use_llvm === "yes"
        ? { name: "Clang / LLVM", version: "16+", required: true }
        : { name: "GCC (g++)", version: "11+", required: true };
      return {
        hostRequirement: "Linux",
        tools: [
          ...common,
          compiler,
          { name: "pkg-config 与系统开发库", version: "发行版默认", required: true, note: "X11 / Wayland / ALSA / PulseAudio / Vulkan 等对应头文件" },
        ],
      };
    }
    default:
      return { hostRequirement: "Windows / macOS / Linux", tools: common };
  }
}

export const formats = Object.keys(platformPresets);

export function thirdPartyOptions(format, version = "", settings = {}) {
  const preset = platformPresets[format] ?? platformPresets.web;
  const dlinkEnabled = format === "minigame" && settings?.dlink_enabled === "yes";
  return (preset.thirdPartyModules ?? []).map(key => {
    const module = resolveModule(key, settings);
    const versionAvailable = !version || module.versions.includes(version);
    const blockedByDlink = dlinkEnabled && key === "spine";
    return {
      ...module,
      available: versionAvailable && !blockedByDlink,
      note: blockedByDlink
        ? "动态链接模式下请直接使用官方 Spine GDExtension，无需静态编入引擎"
        : (version ? thirdPartyVersionNote(module, version) : ""),
    };
  });
}

export function availableThirdPartyModules(format, version = "", settings = {}) {
  return thirdPartyOptions(format, version, settings).filter(module => module.available);
}

export function thirdPartyVersionNote(module, version = "") {
  return module?.sourceOnlyVersions?.includes(version) ? "没有官方预构建，需要源码编译验证" : "";
}

export function customModulesArgument(settings = {}) {
  const modules = (settings.third_party_modules ?? [])
    .map(key => resolveModule(key, settings)?.customModules)
    .filter(Boolean);
  return modules.length ? `custom_modules=${modules.join(",")}` : "";
}

export function defaultPlatformSettings(format, target = "template_release") {
  const preset = platformPresets[format] ?? platformPresets.web;
  const settings = { arch: preset.archs[0] };
  for (const option of preset.options) settings[option.key] = option.default(target);
  if (preset.thirdPartyModules?.length) settings.third_party_modules = [];
  if (preset.thirdPartyModules?.includes("spine")) settings.spine_version = defaultSpineVersion;
  return settings;
}

export function normalizePlatformSettings(format, raw = {}, target = "template_release", version = "") {
  const preset = platformPresets[format] ?? platformPresets.web;
  const defaults = defaultPlatformSettings(format, target);
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return defaults;
  const result = { ...defaults };
  if (typeof raw.arch === "string" && preset.archs.includes(raw.arch)) {
    result.arch = raw.arch;
  }
  for (const option of preset.options) {
    const allowed = option.choices.map(([value]) => value);
    if (typeof raw[option.key] === "string" && allowed.includes(raw[option.key])) {
      result[option.key] = raw[option.key];
    }
  }
  if (preset.thirdPartyModules?.length) {
    const allowed = new Set(availableThirdPartyModules(format, version, result).map(module => module.key));
    if (preset.thirdPartyModules.includes("spine")) result.spine_version = resolveModule("spine", raw).version;
    const requested = Array.isArray(raw.third_party_modules) ? raw.third_party_modules : [];
    result.third_party_modules = [...new Set(
      requested.filter(key => typeof key === "string" && allowed.has(key)),
    )];
  }
  return result;
}

export function syncTargetDefaults(format, settings, previousTarget, nextTarget) {
  const preset = platformPresets[format] ?? platformPresets.web;
  for (const option of preset.options) {
    if (settings[option.key] === option.default(previousTarget)) {
      settings[option.key] = option.default(nextTarget);
    }
  }
}

export function buildArguments(version, target, disabled, format = "web", lockedModules = [], platformSettings = null) {
  const preset = platformPresets[format] ?? platformPresets.web;
  const settings = normalizePlatformSettings(format, platformSettings, target, version);
  const options = disabled.filter((key) => releases[version].has(key)).map((key) => disableArgument(key, version));
  if (options.includes("module_text_server_adv_enabled=no")) options.push("module_text_server_fb_enabled=yes");
  const args = [
    `platform=${preset.sconsPlatform}`,
    `target=${target}`,
    `arch=${settings.arch}`,
  ];
  for (const option of preset.options) {
    const value = settings[option.key];
    if (value !== option.engineDefault(target)) {
      args.push(`${option.key}=${value}`);
    }
  }
  args.push(...preset.fixedArgs);
  const customModules = customModulesArgument(settings);
  if (customModules) args.push(customModules);
  if (format === "minigame") {
    for (const module of lockedModules) args.push(`module_${module}_enabled=no`);
  }
  for (const option of options) {
    if (!args.includes(option)) args.push(option);
  }
  return args;
}

export function unavailableOptions(version, disabled) {
  const available = releases[version];
  return groups.flatMap(([, items]) =>
    items.filter(([key]) => disabled.includes(key) && !available.has(key)).map(([, label]) => label));
}

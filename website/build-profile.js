import {
  buildArguments,
  customModulesArgument,
  disableArgument,
  formats,
  knownOptions,
  normalizePlatformSettings,
  platformPresets,
  platformToolchainSpec,
  resolveModule,
  thirdPartyVersionNote,
} from "./catalog.js";

const extraKeys = await fetch(new URL("./profile-options.json", import.meta.url)).then(r => r.json());

export function readTypes(raw = {}) {
  const { disabled_classes: names = [], disabled_build_options: options = {}, force_detect_classes: force = "" } = raw;
  if (!Array.isArray(names) || names.length > 4096 ||
      names.some(name => typeof name !== "string" || !/^[A-Za-z_][A-Za-z0-9_]{0,127}$/.test(name)) ||
      typeof force !== "string" || !options || Array.isArray(options) || typeof options !== "object") {
    throw new Error("类型裁剪配置无效");
  }
  for (const [key, value] of Object.entries(options)) {
    if (!extraKeys.includes(key) || typeof value !== "boolean") throw new Error("不支持的构建选项 " + key);
  }
  return {
    disabled_classes: [...new Set(names)].sort(), disabled_build_options: { ...options },
    ...(force ? { force_detect_classes: force } : {}),
  };
}

export function fromGodot(raw, name, version, format, target, locked) {
  const options = raw.disabled_build_options ?? {};
  if (raw.type !== "build_profile" || typeof options !== "object" || Array.isArray(options)) {
    throw new Error("无效的 Godot 构建配置");
  }
  const remaining = { ...options };
  const disabled = [];
  // The MP3 module changed name in Godot 4.6.
  const currentMP3 = disableArgument("mp3", version).split("=")[0];
  const otherMP3 = currentMP3 === "module_mp3_enabled" ? "module_minimp3_enabled" : "module_mp3_enabled";
  if (Object.hasOwn(remaining, otherMP3) && !Object.hasOwn(remaining, currentMP3)) {
    remaining[currentMP3] = remaining[otherMP3];
    delete remaining[otherMP3];
  }
  for (const key of knownOptions) {
    const [flag, value] = disableArgument(key, version).split("=");
    if (!Object.hasOwn(remaining, flag)) continue;
    if (typeof remaining[flag] !== "boolean") throw new Error("无效的布尔选项 " + flag);
    if (remaining[flag] === (value === "yes")) disabled.push(key);
    delete remaining[flag];
  }
  if (format === "minigame") {
    for (const key of locked) {
      const flag = "module_" + key + "_enabled";
      if (remaining[flag] === false) delete remaining[flag];
    }
  }
  const types = readTypes({ ...raw, disabled_build_options: remaining });
  if (format === "minigame" && (
      types.disabled_classes.some(name => ["JavaScriptBridge", "JavaScriptObject"].includes(name)) ||
      locked.some(key => options["module_" + key + "_enabled"] === true))) {
    throw new Error("配置与 Minigame 必需选项冲突，请切换到其他目标后再导入");
  }
  return {
    name,
    version,
    format,
    target,
    options: normalizePlatformSettings(format, {}, target, version),
    disabled,
    types,
  };
}

export function toGodot(plan, locked) {
  const types = readTypes(plan.types);
  const mini = plan.format === "minigame";
  const disabled = plan.disabled ?? [];
  const flags = disabled.map(key => disableArgument(key, plan.version));
  if (disabled.includes("text_server_adv")) flags.push("module_text_server_fb_enabled=yes");
  for (const option of flags) {
    const [key, value] = option.split("=");
    types.disabled_build_options[key] = value === "yes";
  }
  if (mini) for (const key of locked) types.disabled_build_options["module_" + key + "_enabled"] = false;
  return { type: "build_profile", ...types };
}

export function encodeConfig(plan, locked) {
  const { name, version, format, target, options } = plan;
  return {
    name,
    version,
    format,
    target,
    options: normalizePlatformSettings(format, options, target, version),
    buildProfile: toGodot(plan, locked),
  };
}

export function decodeConfig(raw, locked) {
  if (raw?.buildProfile?.type !== "build_profile") {
    throw new Error("仅支持含 buildProfile 的 JSON 配置或 .gdbuild 文件");
  }
  const { name, version, target } = raw;
  const format = formats.includes(raw.format) ? raw.format : "web";
  // Support migrating legacy multi-platform profiles that stored <format>BuildProfile.
  const legacyKey = format === "web" ? "buildProfile" : `${format}BuildProfile`;
  const sourceProfile = raw[legacyKey]?.type === "build_profile" ? raw[legacyKey] : raw.buildProfile;
  const parsed = fromGodot(sourceProfile, name, version, format, target, locked);
  const rawOptions = raw.options ?? raw.platformOptions?.[format];
  return {
    ...parsed,
    options: normalizePlatformSettings(format, rawOptions, target, version),
  };
}

export function hasCustomBuildProfile(plan) {
  const types = readTypes(plan.types);
  return types.disabled_classes.length > 0 ||
    Object.keys(types.disabled_build_options).length > 0 ||
    Boolean(types.force_detect_classes);
}

export function buildSconsCommand(plan, locked, gdbuildFile = "custom.gdbuild") {
  const disabled = plan.disabled ?? [];
  const args = buildArguments(plan.version, plan.target, disabled, plan.format, locked, plan.options);
  if (hasCustomBuildProfile(plan)) args.push(`build_profile=${gdbuildFile}`);
  return "scons " + args.join(" ");
}

export function buildCustomPy(plan, locked, gdbuildFile = "custom.gdbuild") {
  const preset = platformPresets[plan.format] ?? platformPresets.web;
  const disabled = plan.disabled ?? [];
  const args = buildArguments(plan.version, plan.target, disabled, plan.format, locked, plan.options);
  if (hasCustomBuildProfile(plan)) args.push(`build_profile=${gdbuildFile}`);
  const lines = [
    `# Godot ${plan.version} · ${preset.label}`,
    "# 将本文件保存为 custom.py 并放到 Godot 源码根目录，然后直接运行: scons",
    ...(hasCustomBuildProfile(plan) ? [`# 同时将导出的 ${gdbuildFile} 放到 Godot 源码根目录`] : []),
    "",
  ];
  for (const arg of args) {
    const [key, value] = arg.split("=");
    lines.push(`${key} = ${JSON.stringify(value)}`);
  }
  return lines.join("\n") + "\n";
}

const MINIGAME_TEMPLATE_REVISION = 3;
const MINIGAME_BRIDGE_ABI = 1;

function normalizeFourPartVersion(version) {
  if (typeof version !== "string") return "";
  const parts = version.split(".");
  if (parts.length === 3 && parts[2] === "stable") {
    return `${parts[0]}.${parts[1]}.0.stable`;
  }
  return version;
}

function recommendedEmsdk(version) {
  return version.startsWith("4.8.") ? "6.0.12" : "4.0.11";
}

function safeFileSlug(name) {
  const raw = String(name || "godot").trim().replace(/[\\/:*?"<>|\s]+/g, "-").replace(/^-+|-+$/g, "");
  return raw || "custom";
}

function selectedThirdPartyModules(plan, settings) {
  if (plan.format !== "minigame") return [];
  return (settings.third_party_modules ?? [])
    .map(key => resolveModule(key, settings))
    .filter(Boolean);
}

function spineSourceCommands(module) {
  const { version, repository, commit, customModules: dir } = module;
  const runtime = "../spine-" + version + "/runtime";
  const cpp = version === "4.3" ? "spine-cpp" : "spine-cpp/spine-cpp";
  return [
    "set -e",
    `test ! -e ${dir}`,
    `git -c core.autocrlf=false clone --filter=blob:none --no-checkout ${repository}.git ${runtime}`,
    `git -C ${runtime} sparse-checkout set ${cpp} spine-godot/spine_godot`,
    `git -C ${runtime} -c core.autocrlf=false checkout --detach ${commit}`,
    `cp -R ${runtime}/spine-godot/spine_godot ${dir}`,
    `cp -R ${runtime}/${cpp} ${dir}/spine-cpp`,
    ...(version === "4.3" ? [] : [
      `sed -i.bak 's|#../spine_godot/|#${dir}/|g' ${dir}/SCsub`,
    ]),
  ];
}

function buildDeliverableLines(plan, settings, minigameMeta) {
  const target = plan.target;
  const targetShort = target === "template_release" ? "release" : "debug";
  const arch = settings.arch;
  const gitTag = plan.version.replace(/\.stable$/, "-stable");
  const normalizedVersion = normalizeFourPartVersion(plan.version);
  const slug = safeFileSlug(plan.name);

  switch (plan.format) {
    case "minigame": {
      const selectedModules = selectedThirdPartyModules(plan, settings);
      const spine = selectedModules.find(module => module.key === "spine");
      const dlink = settings.dlink_enabled === "yes";
      const preserveWasmExceptions = dlink && plan.version.startsWith("4.8.");
      const emsdk = recommendedEmsdk(plan.version);
      const variant = spine ? "spine-" + spine.version : (dlink ? "dlink" : "full");
      const officialArchiveName = `godot_minigame_template_${gitTag}_${variant}_${targetShort}.zip`;
      const customArchiveName = spine
        ? officialArchiveName
        : `${slug}-minigame-${gitTag}${dlink ? "-dlink" : ""}-${targetShort}.zip`;
      const commitSha = minigameMeta?.commit ?? "<40位小写源码commit SHA>";
      const wasmFiles = dlink ? ["godot.wasm", "godot.side.wasm"] : ["godot.wasm"];
      const wasmBrFiles = wasmFiles.map(name => `${name}.br`);
      const extractedFiles = ["godot.js", ...wasmFiles];
      const finalFiles = ["godot.js", ...wasmBrFiles, "template.json"];
      const wasmOptFlags = [
        "--all-features",
        "--disable-simd",
        "--disable-relaxed-simd",
        "--disable-threads",
        preserveWasmExceptions ? "--enable-exception-handling" : "--disable-exception-handling",
      ];
      const wasmOptCommands = wasmFiles.map(name =>
        `      wasm-opt stage/${name} ${wasmOptFlags.join(" ")}`);
      const brotliFiles = wasmFiles.map(name => `stage/${name} → stage/${name}.br`).join("、");
      const digestInputs = ["godot.js", ...wasmBrFiles].join(" + ");
      const templateManifest = {
        schema_version: 1,
        engine: {
          name: "Godot",
          version: normalizedVersion.split(".").slice(0, 3).join("."),
          status: normalizedVersion.split(".")[3],
          commit: commitSha,
        },
        build: {
          platform: "web", target, minigame: true, threads_enabled: false,
          dlink_enabled: dlink, emscripten_version: emsdk,
        },
        third_party_modules: Object.fromEntries(
          selectedModules.map(({ key, version }) => [key, { version }]),
        ),
        artifacts: Object.fromEntries(
          ["godot.js", ...wasmBrFiles].map(name => [name, { sha256: "<" + name + " SHA-256>" }]),
        ),
        bundle_sha256: "<联合 SHA-256>",
      };

      const lines = [
        "1. SCons 原始编译产物：",
        `   - 路径：bin/godot.web.${target}.wasm32*.zip（bin/ 目录下应生成 1 个匹配的 ZIP 文件）`,
        `   - 从该 ZIP 中提取 ${extractedFiles.join("、")} 到临时打包目录（stage/）。`,
        ...(dlink
          ? [
            "   - 已启用动态链接（dlink_enabled=yes），同时提取主模块 godot.wasm 与侧模块 godot.side.wasm。",
            "   - 若 stage/godot.js 体积超过 3 MiB，请在编译时附加 use_closure_compiler=yes（配合关闭 debug_symbols）。",
          ]
          : []),
        ...(spine
          ? [
            `   - 启用 Spine ${spine.version}。确认 stage/godot.wasm 中包含 SpineSprite。`,
          ]
          : []),
        "",
        "2. 编译后校验与压缩（必须全部通过，任一步失败即中止）：",
        "   a) WASM 特性校验（使用 emsdk 的 upstream/bin/wasm-opt，Windows 为 wasm-opt.exe）：",
        ...wasmOptCommands,
        "   b) JS 语法校验：",
        "      node --check stage/godot.js",
        "   c) JavaScriptBridge 完整性校验：",
        "      - stage/godot.js 必须包含以下标识：GodotJSWrapper、copyToFS、godot_js_wrapper_interface_get、godot_js_wrapper_create_cb。",
        `      - 解析 ${wasmFiles.map(name => `stage/${name}`).join(" / ")} 的 WebAssembly.Module.imports，确认 godot_js_wrapper_interface_get 与 godot_js_wrapper_create_cb 对应的导入函数均存在，且与 godot.js 中的导入映射一致。`,
        ...(dlink
          ? [
            "   d) 动态链接元数据注入与 Brotli 压缩：",
            "      - 执行 `node scripts/package_minigame.cjs stage/`，提取 godot.wasm 与 godot.side.wasm 的 dylink.0 头写入 stage/godot.js（`__godotDlink`），并按 Brotli quality=11 压缩为 godot.wasm.br 与 godot.side.wasm.br。",
            `      - 注意：不要将未压缩的 ${wasmFiles.join("、")} 打入最终 ZIP。`,
          ]
          : [
            "   d) Brotli 压缩：",
            `      - 使用 Brotli quality=11 压缩：${brotliFiles}。`,
            "      - 示例（Node.js）：zlib.brotliCompressSync(wasmBuf, { params: { [zlib.constants.BROTLI_PARAM_QUALITY]: 11 } })。",
            `      - 注意：不要将未压缩的 ${wasmFiles.join("、")} 打入最终 ZIP。`,
          ]),
        "",
        "3. 最终交付物（压缩包）规范：",
        "   - 交付格式：标准 ZIP 压缩包（DEFLATED 压缩）。",
        `   - 推荐文件名：${customArchiveName}`,
        ...(!spine ? [`     （若按 godot-minigame 官方发布命名，则为：${officialArchiveName}）`] : []),
        `   - 压缩包目录结构：扁平根目录（不要额外嵌套一层父文件夹），必须且仅包含以下 ${finalFiles.length} 个文件：`,
        ...finalFiles.map((name, index) => {
          const descriptions = {
            "godot.js": dlink
              ? "经校验且已注入 __godotDlink 元数据的 Emscripten JS 胶水代码"
              : "经校验的 Emscripten JS 胶水代码",
            "godot.wasm.br": "godot.wasm 经 Brotli (quality=11) 压缩后的二进制",
            "godot.side.wasm.br": "godot.side.wasm 经 Brotli (quality=11) 压缩后的动态链接侧模块",
            "template.json": "必需的引擎、编译选项、第三方模块与校验清单",
          };
          return `     ${index + 1}) ${name.padEnd(20)} — ${descriptions[name]}`;
        }),
        "",
        "4. 在 stage/ 生成 template.json（UTF-8，无 BOM）：",
        JSON.stringify(templateManifest, null, 2),
        "   - 将占位符替换为实际值，核对 engine.commit 为完整 40 位小写十六进制源码提交，emscripten_version 为实际 SDK 版本。",
        "   - artifacts 中分别计算各文件的 SHA-256，使用最终压缩后的 .br 文件。",
        `   - bundle_sha256 按顺序拼接 ${digestInputs} 的原始字节后计算。所有 SHA-256 均为 64 位小写十六进制。`,
        "   - 仅在 third_party_modules 中声明实际编入引擎的模块，未启用时保留空对象 {}。",
        ...(dlink
          ? [
            "   - 在 godot-minigame 导出预设中选择 external 并指定该四文件 dlink ZIP。导出时插件会自动生成回调表并打包工程中的 Web GDExtension。",
          ]
          : []),
        ...(spine
          ? [
            `   - 在 godot-minigame 导出预设中选择 external 并指定该 ZIP。插件根据 template.json 中的 third_party_modules.spine.version 识别 Spine ${spine.version}，请使用匹配的编辑器扩展和资源。`,
          ]
          : []),
        ...(target !== "template_release"
          ? ["   - 注意：当前是调试模板，正式发布请改用 template_release。"]
          : []),
      ];
      return lines;
    }

    case "web": {
      const suffixParts = [];
      if (settings.threads === "no") suffixParts.push("nothreads");
      if (settings.dlink_enabled === "yes") suffixParts.push("dlink");
      const exactZip = `bin/godot.web.${target}.wasm32${suffixParts.length ? "." + suffixParts.join(".") : ""}.zip`;
      return [
        "1. SCons 原始编译产物：",
        `   - 路径：${exactZip}（或匹配 bin/godot.web.${target}.wasm32*.zip）`,
        "",
        "2. 最终交付物规范：",
        "   - 交付格式：ZIP 压缩包（SCons 已直接打包生成，无需二次封装）。",
        `   - 推荐文件名：${slug}-web-${gitTag}-${targetShort}.zip（或保留原名 ${exactZip.replace(/^bin\//, "")}）。`,
        "   - 压缩包内应包含：godot.js、godot.wasm、godot.audio.worklet.js、godot.html" +
          (settings.threads === "yes" ? "、godot.worker.js" : "") + " 等运行时模板文件。",
        "   - 验收与使用：可在 Godot 编辑器 Web 导出预设的「自定义模板（Custom Template）」中直接指定该 ZIP。",
      ];
    }

    case "windows": {
      const exePath = `bin/godot.windows.${target}.${arch}.exe`;
      const consoleExePath = `bin/godot.windows.${target}.${arch}.console.exe`;
      return [
        "1. SCons 原始编译产物：",
        `   - 主模板：${exePath}`,
        `   - 控制台包装（可选，仅在额外使用 windows_subsystem=console 编译时生成）：${consoleExePath}`,
        "",
        "2. 最终交付物规范：",
        "   - 交付格式：直接交付 .exe 可执行文件（Godot 自定义模板可直接选择 .exe；如需归档分发，可打为 ZIP 并将 .exe 放在根目录）。",
        `   - 验收与使用：在 Godot 编辑器 Windows 导出预设的「自定义模板」中指定 ${exePath.replace(/^bin\//, "")}。`,
      ];
    }

    case "android": {
      const abiMap = { arm64: "arm64-v8a", arm32: "armeabi-v7a", x86_64: "x86_64", x86_32: "x86" };
      const abi = abiMap[arch] ?? arch;
      const soPath = `bin/libgodot.android.${target}.${arch}.so`;
      return [
        "1. SCons 原始编译产物（当前固定 generate_android_binaries=no，仅编译原生库）：",
        `   - 路径：${soPath}（对应 Android ABI：${abi}）`,
        "",
        "2. 最终交付物规范（按使用场景二选一）：",
        "   - 场景 A（仅交付原生 .so）：",
        `     直接交付 ${soPath}，或按标准 ABI 目录 lib/${abi}/libgodot_android.so 打包。`,
        "   - 场景 B（生成完整 Godot Android 导出模板 APK / Gradle 包）：",
        "     完成所需架构的 SCons 编译后，确保已配置 JDK 17+ 与 Android SDK，进入 platform/android/java 目录执行：",
        "       ./gradlew generateGodotTemplates   （Windows 执行 gradlew.bat generateGodotTemplates）",
        `     最终产物位于 bin/android_${targetShort}.apk 与 bin/android_source.zip。`,
      ];
    }

    case "macos": {
      const binPath = `bin/godot.macos.${target}.${arch}`;
      const macosBinName = `godot_macos_${targetShort}.${arch === "universal" ? "universal" : arch}`;
      return [
        "1. SCons 原始编译产物：",
        `   - 路径：${binPath}`,
        ...(arch === "universal"
          ? ["   - 注意：universal 通用二进制需分别以 arch=arm64 与 arch=x86_64 编译，再使用 lipo -create 合并为同一二进制。"]
          : []),
        "",
        "2. 最终交付物（压缩包）规范：",
        "   - 交付格式：ZIP 压缩包（推荐文件名：macos.zip 或 " + `${slug}-macos-${gitTag}-${arch}-${targetShort}.zip` + "）。",
        "   - 打包步骤：",
        "     1) 从 Godot 源码复制 misc/dist/macos_template.app 到临时目录；",
        "     2) 创建目录 macos_template.app/Contents/MacOS/；",
        `     3) 将编译产物复制为 macos_template.app/Contents/MacOS/${macosBinName} 并执行 chmod +x；`,
        "     4) 将 macos_template.app 打包为 ZIP（ZIP 根目录直接为 macos_template.app/）。",
        "   - 验收与使用：在 Godot 编辑器 macOS 导出预设的「自定义模板」中直接选择该 ZIP。",
      ];
    }

    case "linux": {
      const binPath = `bin/godot.linuxbsd.${target}.${arch}`;
      return [
        "1. SCons 原始编译产物：",
        `   - 路径：${binPath}`,
        "",
        "2. 最终交付物规范：",
        "   - 交付格式：直接交付该 ELF 可执行文件（确保已赋予可执行权限 chmod +x；如需分发可压缩为 .zip 或 .tar.gz）。",
        `   - 验收与使用：在 Godot 编辑器 Linux 导出预设的「自定义模板」中直接选择 ${binPath.replace(/^bin\//, "")}。`,
      ];
    }

    case "ios": {
      const libPath = `bin/libgodot.ios.${target}.${arch}.a`;
      return [
        "1. SCons 原始编译产物：",
        `   - 路径：${libPath}`,
        "",
        "2. 最终交付物（压缩包）规范：",
        "   - 交付格式：ZIP 压缩包（推荐文件名：ios.zip 或 " + `${slug}-ios-${gitTag}-${arch}-${targetShort}.zip` + "）。",
        "   - 打包步骤：",
        "     1) 从 Godot 源码复制 misc/dist/ios_xcode 目录内容到临时目录；",
        `     2) 将静态库按 Godot iOS 模板结构放入对应 libgodot.ios.${targetShort}.xcframework（或 libgodot.ios.a）；`,
        "     3) 将临时目录内容打包为 ZIP（不要额外套一层无关父目录）。",
        "   - 验收与使用：在 Godot 编辑器 iOS 导出预设的「自定义模板」中直接选择该 ZIP。",
      ];
    }

    default:
      return ["无特定打包要求，请交付 bin/ 目录下对应目标平台的 SCons 编译产物。"];
  }
}

export function buildAgentSpecText(plan, locked, minigameVersions = {}, gdbuildFile = "custom.gdbuild") {
  const preset = platformPresets[plan.format] ?? platformPresets.web;
  const settings = normalizePlatformSettings(plan.format, plan.options, plan.target, plan.version);
  const selectedModules = selectedThirdPartyModules(plan, settings);
  const disabled = plan.disabled ?? [];
  const sconsArgs = buildArguments(plan.version, plan.target, disabled, plan.format, locked, settings);
  const useBuildProfile = hasCustomBuildProfile(plan);
  if (useBuildProfile) sconsArgs.push(`build_profile=${gdbuildFile}`);
  const gitTag = plan.version.replace(/\.stable$/, "-stable");
  const normalizedVersion = normalizeFourPartVersion(plan.version);
  const minigameMeta = plan.format === "minigame" ? minigameVersions[plan.version] : null;
  const sourceRef = minigameMeta?.commit ? minigameMeta.commit : `refs/tags/${gitTag}`;
  const sourceArchiveUrl = `https://codeload.github.com/godotengine/godot/tar.gz/${sourceRef}`;
  const toolchain = platformToolchainSpec(plan.format, plan.version, settings);
  const buildProfile = toGodot(plan, locked);
  const disabledClasses = buildProfile.disabled_classes ?? [];
  const customModules = customModulesArgument(settings);

  const resolvedOptionPairs = [
    `platform=${preset.sconsPlatform}`,
    `target=${plan.target}`,
    `arch=${settings.arch}`,
    ...preset.options.map(option => `${option.key}=${settings[option.key]}`),
    ...preset.fixedArgs,
    ...(customModules ? [customModules] : []),
  ];

  const sections = [];
  let sectionIndex = 1;
  const addSection = (title, bodyLines) => {
    sections.push(`[${sectionIndex++}. ${title}]\n${bodyLines.join("\n")}`);
  };

  // 1. 引擎与目标
  const engineLines = [
    `- 引擎版本: ${plan.version}${normalizedVersion !== plan.version ? ` (4 段规范化版本: ${normalizedVersion})` : ""}`,
    `- Git Tag: ${gitTag}`,
    ...(minigameMeta?.commit ? [`- 源码 Commit: ${minigameMeta.commit}`] : []),
    ...(minigameMeta?.editorCommits?.length ? [`- 兼容编辑器 Commit (editorCommits): ${minigameMeta.editorCommits.join(", ")}`] : []),
    `- 源码压缩包: ${sourceArchiveUrl}`,
    `- 目标格式: ${preset.label} (${plan.format})`,
    `- SCons 平台: ${preset.sconsPlatform}`,
    `- 构建类型: ${plan.target}`,
    `- 目标架构: ${settings.arch}`,
    `- 宿主系统要求: ${toolchain.hostRequirement}`,
    ...selectedModules.map(module =>
      `- 第三方模块: ${module.label} ${module.version}（源码 ${module.repository}，commit ${module.commit}）`),
  ];
  addSection("引擎与目标", engineLines);

  // 2. 工具链要求
  const toolchainLines = toolchain.tools.map(tool => {
    const req = tool.required ? "必需" : "可选";
    const envPart = tool.env?.length ? `，环境变量: ${tool.env.join(" / ")}` : "";
    const notePart = tool.note ? ` — ${tool.note}` : "";
    return `- ${tool.name}: ${tool.version} [${req}]${envPart}${notePart}`;
  });
  addSection("工具链要求", toolchainLines);

  // 3. 源码补丁（仅在需要时输出）
  if (plan.format === "minigame") {
    const dlink = settings.dlink_enabled === "yes";
    const preserveWasmExceptions = dlink && plan.version.startsWith("4.8.");
    const patchLines = preserveWasmExceptions
      ? [
        "1. Godot 4.8+ 动态链接模式保留 platform/web/detect.py 默认的 Wasm 异常设置（无需改写 SUPPORT_LONGJMP='wasm'）。",
      ]
      : [
        "1. 编辑 platform/web/detect.py：",
        "   将 SUPPORT_LONGJMP='wasm' 替换为 SUPPORT_LONGJMP='emscripten'（禁用 WASM 原生异常以兼容小游戏运行环境）。",
        "   校验：若文件中已是 SUPPORT_LONGJMP='emscripten' 则跳过；若两者均未找到则中止并检查源码版本。",
      ];
    if (selectedModules.some(module => module.key === "spine")) {
      patchLines.push(
        "2. 编辑 core/extension/gdextension_manager.cpp：",
        '   在 `LoadStatus err = load_extension(s);` 前加入 `if (s == "res://bin/spine_godot_extension.gdextension") { continue; }`，避免内置 Spine 模块与官方 GDExtension 重复注册。',
        "   校验：若该调用不存在或有多个匹配，则中止并检查源码版本。",
      );
    }
    addSection("源码补丁（编译前必须应用）", patchLines);
  }

  // 4. 第三方模块准备（仅在选择时输出）
  if (selectedModules.length) {
    const moduleLines = ["需要 Git 与网络访问 GitHub。"];
    let moduleStep = 1;
    for (const module of selectedModules) {
      const versionNote = thirdPartyVersionNote(module, plan.version);
      if (versionNote) {
        moduleLines.push(`注意（Godot ${plan.version}）：${versionNote}。`);
      }
      if (module.key === "spine") {
        moduleLines.push(
          `${moduleStep++}. 准备 Spine ${module.version} 源码。在 Godot 源码根目录执行以下 Bash 命令，使用全新的工作目录。`,
          ...spineSourceCommands(module).map(line => "   " + line),
          ...(module.version === "4.3" && plan.version.startsWith("4.8.") ? [
            `${moduleStep++}. 适配 Godot 4.8 的 Web 渲染接口。编辑 ${module.customModules}/SpineSprite.cpp，在 tint_to_render_colors 函数内，用 #ifdef RD_ENABLED 和 #endif 包住调用 RS::get_singleton()->get_rendering_device() 的完整 if 块（含两行 srgb_to_linear 转换）。保留函数定义，未找到唯一匹配时停止构建。`,
          ] : []),
          `${moduleStep++}. 检查 ${module.customModules}/spine-cpp/include/spine 和 ${module.customModules}/spine-cpp/src/spine，确保使用同一版本的头文件与源码。`,
          `${moduleStep++}. 确认 gdextension_manager.cpp 补丁已按上方要求应用。`,
          `${moduleStep++}. 编译参数需包含 custom_modules=${module.customModules}（下方 scons 命令和 custom.py 已包含）。`,
          `${moduleStep++}. 使用和分发前请阅读 ${module.license}：https://esotericsoftware.com/spine-runtimes-license`,
        );
      }
    }
    addSection("第三方模块（编译前准备）", moduleLines);
  }

  // 5. 编译参数与执行步骤
  const buildLines = [
    `- 关键编译选项: ${resolvedOptionPairs.join(", ")}`,
    ...(plan.format === "minigame" ? [`- 平台固定禁用模块 (${locked.length}): ${locked.join(", ")}`] : []),
    ...(selectedModules.length ? [`- 第三方模块 (${selectedModules.length}): ${selectedModules.map(module => `${module.label} ${module.version}`).join(", ")}`] : []),
    `- 自定义禁用模块 (${disabled.length}): ${disabled.length ? disabled.join(", ") : "无"}`,
    `- 自定义禁用类 (${disabledClasses.length}): ${disabledClasses.length ? disabledClasses.join(", ") : "无"}`,
    "",
    "执行方式 A — 在 Godot 源码根目录直接执行 scons 命令：",
    ...(useBuildProfile ? [`（执行前请先将下方 ${gdbuildFile} 保存到 Godot 源码根目录）`] : []),
    "scons " + sconsArgs.join(" "),
    "",
    "执行方式 B — 将下方内容保存为 Godot 源码根目录下的 custom.py，再执行 `scons`：",
    "--- BEGIN custom.py ---",
    buildCustomPy(plan, locked, gdbuildFile).trimEnd(),
    "--- END custom.py ---",
  ];
  if (useBuildProfile) {
    buildLines.push(
      "",
      `构建配置文件（保存到 Godot 源码根目录，文件名：${gdbuildFile}）：`,
      `--- BEGIN ${gdbuildFile} ---`,
      JSON.stringify(buildProfile, null, 2),
      `--- END ${gdbuildFile} ---`,
    );
  }
  addSection("编译参数与执行步骤", buildLines);

  // 6. 后处理、校验与最终产物规范
  addSection("后处理、校验与最终产物规范", buildDeliverableLines(plan, settings, minigameMeta));

  const header = [
    "================================================================================",
    "Godot 引擎编译与打包规格 (Agent Spec)",
    "================================================================================",
    `配置名称: ${plan.name || "未命名配置"}`,
    `生成时间: ${new Date().toISOString()}`,
    "执行顺序: 请严格按下方章节顺序准备源码、应用补丁、执行编译，并按最终产物规范完成校验与打包。",
  ].join("\n");

  return `${header}\n\n${sections.join("\n\n")}\n`;
}

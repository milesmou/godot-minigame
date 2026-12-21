import { editClasses, fullyTrimmedModules } from "./class-editor.js";
import {
  buildAgentSpecText,
  buildCustomPy,
  buildSconsCommand,
  decodeConfig,
  encodeConfig,
  fromGodot,
  readTypes,
  toGodot,
} from "./build-profile.js";
import {
  availableThirdPartyModules,
  describeArch,
  describeOption,
  disableArgument,
  formats,
  knownOptions,
  moduleGroups,
  normalizePlatformSettings,
  optionDescriptions,
  platformEnvironmentNote,
  platformPresets,
  spineVersions,
  syncTargetDefaults,
  thirdPartyOptions,
  unavailableOptions,
  versions,
} from "./catalog.js";

const { minigame } = await fetch(new URL("./minigame.json", import.meta.url)).then(response => response.json());
const minigameLockedModules = new Set(minigame.disabled);

const defaults = [
  {
    id: "2d",
    name: "Web 2D 轻量版",
    version: "4.6.stable",
    format: "web",
    target: "template_release",
    disabled: ["disable_3d", "disable_advanced_gui", "astcenc", "tinyexr", "mp3", "theora", "enet", "multiplayer"],
  },
  {
    id: "windows-2d",
    name: "Windows 2D 轻量版",
    version: "4.6.stable",
    format: "windows",
    target: "template_release",
    disabled: ["disable_3d", "gridmap", "disable_physics_3d", "godot_physics_3d", "jolt_physics", "disable_navigation_3d", "disable_xr", "webxr", "mobile_vr", "csg", "fbx", "gltf", "meshoptimizer", "vhacd"],
  },
  {
    id: "android-2d",
    name: "Android 2D 轻量版",
    version: "4.6.stable",
    format: "android",
    target: "template_release",
    disabled: ["disable_3d", "gridmap", "disable_physics_3d", "godot_physics_3d", "jolt_physics", "disable_navigation_3d", "disable_xr", "webxr", "mobile_vr", "csg", "fbx", "gltf", "meshoptimizer", "vhacd", "theora"],
  },
  {
    id: "full",
    name: "完整功能版",
    version: "4.6.stable",
    format: "web",
    target: "template_release",
    disabled: [],
  },
];

const storageKey = "godot-template-builder.profiles.v1";
const byID = (id) => document.getElementById(id);
const versionField = byID("engine-version");
const targetField = byID("build-target");
const exportField = byID("export-target");
const archField = byID("arch-field");
const archSelect = byID("build-arch");
const buildOptionsEl = byID("build-options");
const profileList = byID("profile-list");
const profileMenu = byID("profile-menu");
const grid = byID("module-grid");
const status = byID("status");
const deleteDialog = byID("delete-dialog");
const optionsDialog = byID("options-dialog");
const optionsDialogBody = byID("options-dialog-body");

let profiles = structuredClone(defaults);
let profile;
let classEditor;

exportField.replaceChildren(...formats.map(key => new Option(platformPresets[key].label, key)));
versionField.replaceChildren(...versions.map(version => new Option(version, version)));

function setStatus(message, error = false) {
  status.textContent = message;
  status.classList.toggle("error", error);
  if (message) status.title = message;
  else status.removeAttribute("title");
}

function editableModules(version, format) {
  const entries = moduleGroups(version).flatMap(([, options]) => options)
    .filter(option => option.trimmable && !(format === "minigame" && minigameLockedModules.has(option.key)));
  return new Map(entries.map(option => [option.key, option.name]));
}

function syncDisabledModules(config) {
  const available = editableModules(config.version, config.format);
  for (const key of fullyTrimmedModules(config.types.disabled_classes)) {
    if (available.has(key) && !config.disabled.includes(key)) config.disabled.push(key);
  }
}

function syncThirdPartyModules(config) {
  if (config.format !== "minigame") return;
  const available = new Set(availableThirdPartyModules(config.format, config.version).map(module => module.key));
  config.options.third_party_modules = (config.options.third_party_modules ?? [])
    .filter(key => available.has(key));
}

function validate(data) {
  const format = data?.format ?? "web";
  const disabled = data?.disabled ?? [];
  if (!data || typeof data.name !== "string" || !data.name.trim() || data.name.length > 80 ||
      !versions.includes(data.version) || !["template_release", "template_debug"].includes(data.target) ||
      !formats.includes(format) || !Array.isArray(disabled) || !disabled.every(key => knownOptions.has(key))) {
    throw new Error("配置包含无效的版本、目标平台、构建类型或裁剪选项");
  }
  const types = readTypes(data.types);
  if (format === "minigame") {
    types.disabled_classes = types.disabled_classes.filter(name => name !== "JavaScriptBridge" && name !== "JavaScriptObject");
  }
  const config = {
    name: data.name.trim(),
    version: data.version,
    target: data.target,
    format,
    options: normalizePlatformSettings(format, data.options, data.target, data.version),
    disabled: [...new Set(format === "minigame" ? disabled.filter(key => !minigameLockedModules.has(key)) : disabled)],
    types,
  };
  syncDisabledModules(config);
  syncThirdPartyModules(config);
  return config;
}

function persist(next, activeID) {
  const saved = next.map(item => ({ ...encodeConfig(validate(item), minigame.disabled), id: item.id }));
  localStorage.setItem(storageKey, JSON.stringify({ profiles: saved, activeID }));
  profiles = next;
}

function load() {
  try {
    const saved = JSON.parse(localStorage.getItem(storageKey));
    if (Array.isArray(saved?.profiles)) {
      const current = saved.profiles.filter(item => item?.buildProfile?.type === "build_profile");
      if (saved.profiles.length && !current.length) return profiles[0].id;
      const imported = current.map((item) => ({ ...validate(decodeConfig(item, minigame.disabled)), id: item.id }));
      const ids = imported.map(({ id }) => id);
      if (ids.some((id) => typeof id !== "string" || !id) || new Set(ids).size !== ids.length) {
        throw new Error("配置编号无效");
      }
      profiles = imported;
      return saved.activeID;
    }
  } catch {
    setStatus("无法读取已保存的配置，已载入示例");
  }
  return profiles[0].id;
}

function selectProfile(id) {
  const saved = profiles.find((item) => item.id === id) ?? profiles[0];
  byID("delete-profile").disabled = !saved;
  byID("export").disabled = !saved;
  byID("editor").hidden = !saved;
  byID("empty-state").hidden = Boolean(saved);
  if (!saved) {
    classEditor = null;
    profile = null;
    renderProfiles();
    return;
  }
  profile = { ...validate(saved), id: saved.id };
  persist(profiles, profile.id);
  renderBuildSettings();
  renderProfiles();
  renderModules();
}

function saveProfile() {
  const updated = { ...validate(profile), id: profile.id };
  persist(profiles.map((item) => item.id === updated.id ? updated : item), updated.id);
}

function openOptionsDialog() {
  const preset = platformPresets[profile.format] ?? platformPresets.web;
  byID("options-dialog-title").textContent = `${preset.label} · 参数说明`;

  const makeList = (items) => {
    const dl = document.createElement("dl");
    dl.className = "options-doc-list";
    for (const { title, code, desc } of items) {
      const box = document.createElement("div");
      box.className = "options-doc-item";
      const dt = document.createElement("dt");
      dt.append(document.createTextNode(title));
      if (code) {
        const tag = document.createElement("code");
        tag.textContent = code;
        dt.append(tag);
      }
      const dd = document.createElement("dd");
      dd.textContent = desc;
      box.append(dt, dd);
      dl.append(box);
    }
    return dl;
  };

  const fixedItems = [
    { title: "目标平台", code: `platform=${preset.sconsPlatform}`, desc: optionDescriptions.platform },
  ];
  if (preset.archs.length === 1) {
    fixedItems.push({ title: "目标架构", code: `arch=${preset.archs[0]}`, desc: describeArch(preset.archs) });
  }
  for (const arg of preset.fixedArgs) {
    const [key] = arg.split("=");
    fixedItems.push({ title: key, code: arg, desc: describeOption(key, profile.format) });
  }

  const optionalItems = [
    { title: "构建类型", code: "target=template_release | template_debug", desc: optionDescriptions.target },
  ];
  if (preset.archs.length > 1) {
    optionalItems.push({ title: "目标架构", code: `arch=${preset.archs.join(" | ")}`, desc: describeArch(preset.archs) });
  }
  for (const option of preset.options) {
    optionalItems.push({
      title: option.label,
      code: option.key,
      desc: describeOption(option.key, profile.format),
    });
  }
  for (const module of thirdPartyOptions(profile.format, profile.version, profile.options)) {
    optionalItems.push({
      title: `第三方模块 · ${module.label}`,
      code: `custom_modules=${module.customModules}`,
      desc: `${module.description}\n支持的 Godot 版本：${module.versionRange ?? module.versions.join(" / ")}`
        + (module.note ? `\n当前版本：${module.note}` : "")
        + (module.available ? "" : "\n当前引擎版本不可用"),
    });
  }

  const fixedSection = document.createElement("section");
  const fixedHeading = document.createElement("h3");
  fixedHeading.textContent = "固定参数（自动写入）";
  const envNote = document.createElement("p");
  envNote.textContent = platformEnvironmentNote(profile.format, profile.version);
  fixedSection.append(fixedHeading, envNote, makeList(fixedItems));

  const optionalSection = document.createElement("section");
  const optionalHeading = document.createElement("h3");
  optionalHeading.textContent = "可选参数含义";
  optionalSection.append(optionalHeading, makeList(optionalItems));

  optionsDialogBody.replaceChildren(fixedSection, optionalSection);
  optionsDialog.showModal();
  optionsDialogBody.scrollTop = 0;
}

function renderBuildSettings() {
  const preset = platformPresets[profile.format] ?? platformPresets.web;
  const settings = profile.options;
  exportField.value = profile.format;
  versionField.value = profile.version;
  targetField.disabled = false;
  targetField.value = profile.target;
  targetField.parentElement.title = `target\n${optionDescriptions.target}`;

  const hasMultipleArchs = preset.archs.length > 1;
  archField.hidden = !hasMultipleArchs;
  if (hasMultipleArchs) {
    archField.title = `arch\n${describeArch(preset.archs)}`;
    archSelect.replaceChildren(...preset.archs.map(arch => new Option(arch, arch)));
    archSelect.value = settings.arch;
  }

  const optionNodes = preset.options.map(option => {
    const label = document.createElement("label");
    const desc = describeOption(option.key, profile.format);
    label.title = desc ? `${option.key}\n${desc}` : option.key;
    label.append(document.createTextNode(option.label));
    const select = document.createElement("select");
    select.setAttribute("aria-label", option.label);
    select.title = label.title;
    select.replaceChildren(...option.choices.map(([val, text]) => {
      const item = new Option(text, val);
      if (desc) item.title = `${option.key}=${val}\n${desc}`;
      return item;
    }));
    select.value = settings[option.key];
    select.onchange = () => {
      settings[option.key] = select.value;
      if (profile.format === "minigame" && option.key === "dlink_enabled") {
        profile.options = normalizePlatformSettings(profile.format, settings, profile.target, profile.version);
        renderThirdPartyModules();
      }
      markChanged();
    };
    label.append(select);
    return label;
  });

  const aboutButton = document.createElement("button");
  aboutButton.type = "button";
  aboutButton.className = "build-options-about";
  aboutButton.textContent = "关于";
  aboutButton.title = "查看当前平台的固定参数与可选参数含义";
  aboutButton.onclick = openOptionsDialog;
  optionNodes.push(aboutButton);

  buildOptionsEl.replaceChildren(...optionNodes);
}

function renderThirdPartyModules() {
  const settings = profile.options;
  const thirdParty = thirdPartyOptions(profile.format, profile.version, profile.options);
  if (thirdParty.length) {
    const group = document.createElement("section");
    group.className = "module-group third-party-options";
    const header = document.createElement("h3");
    const groupCheck = checkbox("第三方模块", "切换所有可用的第三方模块");
    const selected = new Set(settings.third_party_modules);
    const available = thirdParty.filter(module => module.available);
    const enabled = available.filter(module => selected.has(module.key)).length;
    groupCheck.input.disabled = !available.length;
    groupCheck.input.checked = enabled > 0 && enabled === available.length;
    groupCheck.input.indeterminate = enabled > 0 && enabled < available.length;

    const updateSelection = keys => {
      settings.third_party_modules = available.filter(module => keys.has(module.key)).map(module => module.key);
      markChanged();
      renderThirdPartyModules();
    };
    groupCheck.input.onchange = () => {
      updateSelection(new Set(groupCheck.input.checked ? available.map(module => module.key) : []));
    };
    header.append(groupCheck.label);
    const list = document.createElement("div");
    list.className = "module-options";
    group.append(header, list);
    for (const module of thirdParty) {
      const row = document.createElement("div");
      row.className = "third-party-item";
      const item = checkbox(module.label, `${module.label} 第三方模块`);
      item.input.checked = selected.has(module.key);
      item.input.disabled = !module.available;
      item.label.title = [
        `${module.key} · ${module.description}`,
        `编译参数：custom_modules=${module.customModules}`,
        `支持的 Godot 版本：${module.versionRange ?? module.versions.join(" / ")}`,
        module.note ? `当前版本：${module.note}` : "",
        module.available ? "" : "当前引擎版本不可用",
      ].filter(Boolean).join("\n");
      item.input.onchange = () => {
        if (item.input.checked) selected.add(module.key);
        else selected.delete(module.key);
        updateSelection(selected);
      };
      row.append(item.label);
      list.append(row);
      if (module.key === "spine") {
        const select = document.createElement("select");
        select.setAttribute("aria-label", "Spine 版本");
        for (const version of Object.keys(spineVersions)) {
          select.add(new Option(version, version));
        }
        select.value = module.version;
        select.disabled = !item.input.checked || !module.available;
        select.title = item.label.title;
        select.onchange = () => {
          settings.spine_version = select.value;
          markChanged();
          renderThirdPartyModules();
        };
        row.append(select);
      }
    }
    const previous = grid.querySelector(".third-party-options");
    if (previous) previous.replaceWith(group);
    else grid.append(group);
  }
}

function safeFileBase() {
  const raw = (profile?.name || "godot").trim().replace(/[\\/:*?"<>|\s]+/g, "-").replace(/^-+|-+$/g, "");
  return raw || "custom";
}

function gdbuildFilename() {
  return `${safeFileBase()}-${profile.format}.gdbuild`;
}

function exportText(kind) {
  if (!profile) return "";
  const filename = gdbuildFilename();
  if (kind === "customPy") return buildCustomPy(profile, minigame.disabled, filename);
  if (kind === "gdbuild") return JSON.stringify(toGodot(profile, minigame.disabled), null, 2) + "\n";
  return buildSconsCommand(profile, minigame.disabled, filename);
}

function showProfileMenu(event, button, id) {
  event.preventDefault();
  const rename = profileMenu.querySelector("button");
  rename.onclick = () => {
    profileMenu.hidePopover();
    renameProfile(button, id);
  };
  profileMenu.showPopover();
  const bounds = button.getBoundingClientRect();
  const x = event.clientX || bounds.left;
  const y = event.clientY || bounds.bottom;
  profileMenu.style.left = Math.min(x, innerWidth - profileMenu.offsetWidth - 4) + "px";
  profileMenu.style.top = Math.min(y, innerHeight - profileMenu.offsetHeight - 4) + "px";
  rename.focus({ preventScroll: true });
}

function renameProfile(button, id) {
  const label = button.querySelector("strong");
  const input = document.createElement("input");
  input.setAttribute("aria-label", "配置名称");
  input.maxLength = 80;
  input.value = label.textContent;
  const row = document.createElement("div");
  row.className = "profile-row";
  row.append(input, button.querySelector("small").cloneNode(true));
  button.replaceWith(row);
  input.onblur = () => {
    const name = input.value.trim();
    row.replaceWith(button);
    if (!name || name === label.textContent) return;
    try {
      persist(profiles.map(saved => saved.id === id ? { ...saved, name } : saved), profile.id);
      if (profile.id === id) profile.name = name;
      label.textContent = name;
    } catch (error) {
      setStatus(error.message, true);
    }
  };
  input.onkeydown = event => {
    if (event.isComposing || !["Enter", "Escape"].includes(event.key)) return;
    event.preventDefault();
    if (event.key === "Escape") input.value = label.textContent;
    input.blur();
    button.focus();
  };
  input.focus();
  input.select();
}

function renderProfiles() {
  profileMenu.hidePopover();
  profileList.replaceChildren(...profiles.map((item) => {
    const button = document.createElement("button");
    button.type = "button";
    button.className = "profile-row";
    if (item.id === profile?.id) button.setAttribute("aria-current", "true");
    const name = document.createElement("strong");
    name.textContent = item.name.trim() || "未命名配置";
    const note = document.createElement("small");
    const label = platformPresets[item.format]?.shortLabel ?? "Web";
    note.textContent = `${item.version} · ${label}`;
    button.append(name, note);
    button.setAttribute("aria-haspopup", "menu");
    button.oncontextmenu = event => showProfileMenu(event, button, item.id);
    button.onkeydown = event => {
      if (event.key === "F2") renameProfile(button, item.id);
    };
    button.onclick = run(() => {
      if (item.id === profile?.id) return;
      setStatus("");
      selectProfile(item.id);
    });
    return button;
  }));
}

function markChanged() {
  try {
    saveProfile();
    setStatus("");
  } catch (error) {
    setStatus(`自动保存失败：${error.message}`, true);
  }
  renderProfiles();
}

function checkbox(text, name = text) {
  const label = document.createElement("label");
  label.className = "check";
  const input = document.createElement("input");
  input.type = "checkbox";
  input.setAttribute("aria-label", name);
  const caption = document.createElement("span");
  caption.textContent = text;
  label.append(input, caption);
  return { label, input, caption };
}

function renderModules(focusOption) {
  const types = profile.types;
  if (classEditor?.types !== types) {
    const editable = editableModules(profile.version, profile.format);
    classEditor = editClasses(types, checkbox, () => renderModules(), (previous, current) => {
      for (const key of new Set([...previous, ...current])) {
        if (editable.has(key)) setModule(key, !current.includes(key), false);
      }
      markChanged();
    }, editable, key => setModule(key, true, false));
  }
  classEditor.render();
  const visible = new Map();
  const isMinigame = profile.format === "minigame";
  const selected = profile.disabled;
  const isLocked = (key) => isMinigame && minigameLockedModules.has(key);
  const groups = moduleGroups(profile.version);
  if (isMinigame) {
    groups.push(["设备", [{
      key: "camera", name: "摄像头", description: "CameraServer 设备输入", trimmable: false, builtIn: false,
    }]]);
  }
  const sections = new Map(groups);
  function addTypes(title, key, name) {
    sections.get(title).push({ key, name, virtual: true, description: "批量切换匹配的类型" });
  }
  addTypes("场景与界面", "controls", "基础界面控件");
  addTypes("场景与界面", "animation", "动画与混合");
  addTypes("图片格式", "textures", "程序化纹理");
  if (!isMinigame) addTypes("图片格式", "camera", "摄像头纹理");
  addTypes("音频与视频", "effects", "音频效果器");
  addTypes("音频与视频", "video", "视频播放");
  addTypes("网络与联机", "network", "网络请求与传输");
  groups.unshift(["导入配置", [{ key: "imported", name: "其他类型", virtual: true, description: "导入的类型" }]]);
  const isTrimmed = ({ key, trimmable }) =>
    isLocked(key) ? minigame.disabled.includes(key) : trimmable && selected.includes(key);
  const unavailable = unavailableOptions(profile.version, selected);
  const warning = byID("unavailable-options");
  warning.hidden = unavailable.length === 0;
  warning.textContent = `当前版本跳过以下裁剪项，配置会保留原设置：${unavailable.join("、")}`;
  grid.replaceChildren();
  for (const [title, options] of groups) {
    const matches = [];
    for (const option of options) {
      const names = classEditor.children(option.key);
      if (!option.virtual || names.length) matches.push({ ...option, names });
    }
    if (!matches.length) continue;

    const section = document.createElement("section");
    section.className = "module-group";
    const header = document.createElement("h3");
    const groupCheck = checkbox(title, `切换${title}中显示的模块`);
    const editable = matches.filter(({ key, trimmable, virtual }) => virtual || (trimmable && !isLocked(key)));
    const optionState = (option) => {
      if (option.virtual) {
        const trimmedCount = option.names.filter(n => classEditor.selected.has(n)).length;
        return {
          allEnabled: trimmedCount === 0,
          allDisabled: trimmedCount === option.names.length,
        };
      }
      const trimmed = isTrimmed(option);
      const classes = classEditor.moduleClasses(option.key);
      const trimmedCount = classes.filter(n => classEditor.selected.has(n)).length;
      return {
        allEnabled: !trimmed && trimmedCount === 0,
        allDisabled: trimmed || (classes.length > 0 && trimmedCount === classes.length),
      };
    };
    const states = editable.map(optionState);
    const allEnabled = editable.length > 0 && states.every(s => s.allEnabled);
    const allDisabled = states.every(s => s.allDisabled);
    groupCheck.input.disabled = editable.length === 0;
    groupCheck.input.checked = allEnabled;
    groupCheck.input.indeterminate = editable.length > 0 && !allEnabled && !allDisabled;
    groupCheck.input.onchange = () => {
      for (const option of editable) {
        if (option.virtual) classEditor.setGroup(option.names, groupCheck.input.checked);
        else setModule(option.key, groupCheck.input.checked);
      }
      markChanged();
      renderModules(title);
    };
    visible.set(title, groupCheck.input);
    if (editable.length) header.append(groupCheck.label);
    else header.textContent = title;
    section.append(header);
    const list = document.createElement("div");
    list.className = "module-options";

    for (const option of matches) {
      const { key, name, description, trimmable, builtIn, names } = option;
      const locked = isLocked(key);
      const trimmed = isTrimmed(option);
      const item = checkbox(name);
      item.input.disabled = locked || !trimmable;
      item.input.checked = (locked || trimmable || builtIn) && !trimmed;
      const details = [description];
      if (option.virtual) {
        const count = names.filter(n => classEditor.selected.has(n)).length;
        item.input.checked = !count;
        item.input.indeterminate = count > 0 && count < names.length;
        item.input.disabled = false;
      } else {
        const classes = classEditor.moduleClasses(key);
        const count = classes.filter(n => classEditor.selected.has(n)).length;
        if (classes.length) {
          item.input.checked = !trimmed && count === 0;
          item.input.indeterminate = !trimmed && count > 0 && count < classes.length;
        }
        if (locked || trimmable) {
          if (locked) details.push("Minigame 固定关闭");
          details.push(`裁剪参数：${disableArgument(key, profile.version)}`);
        } else if (builtIn) {
          const note = document.createElement("small");
          note.className = "module-built-in";
          note.textContent = "（内置）";
          item.caption.append(note);
          details.push("当前引擎版本内置，无法单独裁剪");
        } else {
          details.push("当前引擎版本不支持");
        }
      }
      item.label.title = details.join("\n");
      item.input.onchange = () => {
        if (option.virtual) classEditor.setGroup(names, item.input.checked);
        else setModule(key, item.input.checked);
        markChanged();
        renderModules(key);
      };
      visible.set(key, item.input);
      list.append(classEditor.moduleRow(key, name, item, trimmed));
    }
    section.append(list);
    grid.append(section);
  }
  renderThirdPartyModules();
  byID("no-modules").hidden = grid.childElementCount > 0;
  if (focusOption) visible.get(focusOption)?.focus();
}

function setModule(key, enabled, updateTypes = true) {
  if (profile.format === "minigame" && minigameLockedModules.has(key)) return;
  if (updateTypes) classEditor.setModuleTypes(key, enabled);
  if (enabled) profile.disabled = profile.disabled.filter(option => option !== key);
  else if (!profile.disabled.includes(key)) profile.disabled.push(key);
}

function addProfile(data, notice) {
  const next = { ...validate(data), id: crypto.randomUUID() };
  persist([...profiles, next], next.id);
  selectProfile(next.id);
  setStatus(notice);
  return true;
}

function run(action) {
  return async () => {
    try {
      await action();
    } catch (error) {
      const target = profile ? status : byID("empty-status");
      target.textContent = error instanceof Error ? error.message : String(error);
    }
  };
}

function downloadText(content, filename, mime = "text/plain;charset=utf-8") {
  const url = URL.createObjectURL(new Blob([content], { type: mime }));
  const link = document.createElement("a");
  link.href = url;
  link.download = filename;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}

byID("copy-scons").onclick = run(async () => {
  const text = exportText("scons");
  if (!text) return;
  await navigator.clipboard.writeText(text);
  setStatus("已复制 scons 命令到剪贴板");
});

byID("download-custom-py").onclick = run(() => {
  downloadText(exportText("customPy"), "custom.py", "text/x-python;charset=utf-8");
  setStatus("已导出 custom.py");
});

byID("download-gdbuild").onclick = run(() => {
  const name = gdbuildFilename();
  downloadText(exportText("gdbuild"), name, "application/json");
  setStatus(`已导出 ${name}`);
});

byID("download-agent-spec").onclick = run(() => {
  const text = buildAgentSpecText(profile, minigame.disabled, minigame.versions, gdbuildFilename());
  const filename = `${safeFileBase()}-${profile.format}-agent-spec.txt`;
  downloadText(text, filename, "text/plain;charset=utf-8");
  setStatus(`已导出 ${filename}`);
});

exportField.onchange = () => {
  profile.format = exportField.value;
  profile.options = normalizePlatformSettings(profile.format, {}, profile.target, profile.version);
  if (profile.format === "minigame") {
    profile.disabled = profile.disabled.filter(key => !minigameLockedModules.has(key));
    profile.types.disabled_classes = profile.types.disabled_classes.filter(
      name => name !== "JavaScriptBridge" && name !== "JavaScriptObject"
    );
  }
  syncDisabledModules(profile);
  classEditor = null;
  renderBuildSettings();
  markChanged();
  renderModules();
};

versionField.onchange = () => {
  profile.version = versionField.value;
  syncThirdPartyModules(profile);
  syncDisabledModules(profile);
  classEditor = null;
  renderBuildSettings();
  markChanged();
  renderModules();
};

targetField.onchange = () => {
  const previousTarget = profile.target;
  profile.target = targetField.value;
  syncTargetDefaults(profile.format, profile.options, previousTarget, profile.target);
  renderBuildSettings();
  markChanged();
};

archSelect.onchange = () => {
  profile.options.arch = archSelect.value;
  markChanged();
};

byID("new-profile").onclick = run(() => {
  addProfile({
    ...defaults[3],
    name: "新建配置",
    version: profile?.version ?? versions[0],
    format: profile?.format ?? "web",
  }, "");
  renameProfile(profileList.querySelector("[aria-current]"), profile.id);
});

byID("delete-profile").onclick = () => {
  const name = profile.name.trim() || "未命名配置";
  byID("delete-description").textContent = `确定删除「${name}」？删除后无法恢复这份配置。`;
  byID("delete-error").hidden = true;
  deleteDialog.showModal();
};

byID("confirm-delete").onclick = () => {
  const id = profile.id;
  const index = profiles.findIndex((item) => item.id === id);
  const remaining = profiles.filter((item) => item.id !== id);
  const nextID = remaining[index]?.id ?? remaining[index - 1]?.id ?? null;
  try {
    persist(remaining, nextID);
  } catch (error) {
    const message = byID("delete-error");
    message.textContent = `无法删除配置：${error.message}`;
    message.hidden = false;
    return;
  }
  deleteDialog.close();
  selectProfile(nextID);
  const notice = profile ? status : byID("empty-status");
  notice.textContent = "配置已删除";
  (profile ? profileList.querySelector("[aria-current]") : byID("new-profile")).focus();
};

const fileField = byID("import-file");
byID("import").onclick = () => fileField.click();
fileField.onchange = run(async () => {
  const file = fileField.files[0];
  fileField.value = "";
  if (!file) return;
  const raw = JSON.parse((await file.text()).replace(/^\uFEFF/, ""));
  if (/\.gdbuild$/i.test(file.name)) {
    const name = file.name.replace(/\.[^.]+$/, "").slice(0, 80) || "Godot";
    const imported = fromGodot(raw, name, profile?.version ?? versions[0], profile?.format ?? "web",
      profile?.target ?? "template_release", minigame.disabled);
    addProfile(imported, "已导入 .gdbuild，沿用当前引擎版本和目标平台");
  } else {
    addProfile(decodeConfig(raw, minigame.disabled), "配置已导入");
  }
});

byID("export").onclick = run(() => {
  const portable = encodeConfig(validate(profile), minigame.disabled);
  const filename = `${safeFileBase()}-${profile.format}.json`;
  downloadText(JSON.stringify(portable, null, 2) + "\n", filename, "application/json");
  setStatus(`已导出 ${filename}`);
});

selectProfile(load());

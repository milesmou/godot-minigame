export const groups = await fetch(new URL("./classes.json", import.meta.url)).then(r => r.json());
const standard = Object.values(groups).flatMap(group => Object.keys(group));
const el = id => document.getElementById(id);

export function fullyTrimmedModules(names) {
  const disabled = new Set(names);
  return Object.keys(groups).filter(key => {
    const entries = Object.keys(groups[key]);
    return entries.length && entries.every(name => disabled.has(name));
  });
}

export function setClassEnabled(target, name, enabled) {
  if (enabled) target.delete(name);
  else target.add(name);
  if (name === "Tree" && !enabled) target.add("FileDialog");
  if (name === "FileDialog" && enabled) target.delete("Tree");
}

export function editClasses(types, checkbox, refresh, commit, moduleNames, activateModule = () => {}) {
  const forced = new Set((types.force_detect_classes || "").split(",").map(s => s.trim()).filter(Boolean));
  const extra = [...new Set([...types.disabled_classes, ...forced])].filter(name => !standard.includes(name));
  const catalog = { ...groups, imported: Object.fromEntries(extra.map(name => [name, "导入类型"])) };
  const selected = new Set(types.disabled_classes);

  function change() {
    const previous = fullyTrimmedModules(types.disabled_classes);
    types.disabled_classes = [...selected].sort();
    commit(previous, fullyTrimmedModules(selected));
    refresh();
  }

  function setEnabled(name, enabled, target = selected) {
    setClassEnabled(target, name, enabled);
  }

  function render() {
    const invalid = selected.has("Tree") && !selected.has("FileDialog");
    const options = Object.entries(types.disabled_build_options).map(([key, value]) => key + "=" + value);
    el("analysis").textContent = [
      extra.length ? "裁剪父类也会移除子类。" : "",
      options.length ? "导入的附加选项 · " + options.join("、") : "",
      forced.size ? "强制检测 · " + [...forced].join("、") : "",
      invalid ? "请保留 Tree 或同时裁剪 FileDialog。" : "",
    ].filter(Boolean).join("\n");
    el("analysis").hidden = !el("analysis").textContent;
  }

  function children(key) {
    return Object.keys(catalog[key] ?? {});
  }

  function setGroup(names, enabled) {
    for (const name of names) setEnabled(name, enabled);
    types.disabled_classes = [...selected].sort();
  }

  function moduleRow(key, title, item, off) {
    const names = Object.keys(catalog[key] ?? {});
    if (!names.length) return item.label;
    const row = document.createElement("div");
    row.className = "module-row";
    const button = document.createElement("button");
    button.type = "button";
    button.id = "types-" + key;
    button.className = "module-types";
    button.setAttribute("aria-haspopup", "dialog");
    button.setAttribute("aria-label", title + "类型设置");
    button.title = item.label.title + "\n点击设置类型";
    const count = names.filter(name => selected.has(name)).length;
    const badge = document.createElement("span");
    badge.textContent = (count ? "已裁剪 " + count + "/" : "") + names.length + " 类  ›";
    button.append(item.caption, badge);
    button.onclick = () => openDialog(key, title, names, off, button.id);
    row.append(item.label, button);
    return row;
  }

  function openDialog(key, title, names, off, trigger) {
    const dialog = el("type-dialog");
    const draft = new Set(selected);
    if (off) for (const name of names) draft.add(name);
    const list = el("type-options");
    const search = el("type-search");
    const all = el("type-all");
    const apply = el("type-apply");
    el("type-title").textContent = title + " · 类型裁剪";
    search.value = "";

    function draw() {
      const term = search.value.trim().toLowerCase();
      const visible = names.filter(name =>
        (name + catalog[key][name]).toLowerCase().includes(term));
      const kept = visible.filter(name => !draft.has(name)).length;
      all.disabled = !visible.length;
      all.checked = kept > 0 && kept === visible.length;
      all.indeterminate = kept > 0 && kept < visible.length;
      all.onchange = () => {
        for (const name of visible) setEnabled(name, all.checked, draft);
        draw();
      };
      el("type-count").textContent = "共 " + names.length + " 类 · 已裁剪 " + names.filter(name => draft.has(name)).length;
      const allDisabled = names.every(name => draft.has(name));
      el("type-hint").textContent = allDisabled && moduleNames.has(key) ? "应用后将关闭「" + title + "」模块。勾选任一类型会重新启用模块。" :
        off ? "模块已关闭。勾选任一类型会重新启用模块。" :
        "勾选保留，取消勾选裁剪。" + (key === "disable_advanced_gui" ? "保留 FileDialog 会同时保留 Tree。" : "");
      apply.disabled = names.every(name => draft.has(name) === selected.has(name)) ||
        (key === "disable_advanced_gui" && draft.has("Tree") && !draft.has("FileDialog"));
      list.replaceChildren();
      for (const name of visible) {
        const row = checkbox(name);
        const detail = document.createElement("small");
        detail.textContent = catalog[key][name];
        row.caption.append(detail);
        row.input.checked = !draft.has(name);
        row.input.id = "type-" + name;
        row.input.onchange = () => {
          setEnabled(name, row.input.checked, draft);
          draw();
          el(row.input.id)?.focus({ preventScroll: true });
        };
        list.append(row.label);
      }
      if (!visible.length) list.textContent = "没有匹配的类型";
    }
    search.oninput = draw;
    el("type-cancel").onclick = () => dialog.close();
    apply.onclick = () => {
      dialog.close();
      for (const name of names) {
        if (draft.has(name)) selected.add(name);
        else selected.delete(name);
      }
      if (off && names.some(name => !draft.has(name))) activateModule(key);
      change();
      el(trigger)?.focus({ preventScroll: true });
    };
    draw();
    dialog.showModal();
    list.scrollTop = 0;
  }
  function setModuleTypes(key, enabled) {
    if (groups[key]) setGroup(Object.keys(groups[key]), enabled);
  }
  function moduleClasses(key) {
    return Object.keys(catalog[key] ?? {});
  }
  return { render, types, children, moduleRow, moduleClasses, selected, setGroup, setModuleTypes, total: standard.length + extra.length };
}

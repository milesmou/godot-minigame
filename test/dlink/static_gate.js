// Only the isolated comparison project uses this entry point.
const key = "spine.static.probe.stage";
let previous = "";
try { previous = wx.getStorageSync(key) || ""; } catch (_) {}
function stage(value) {
  console.log("STATIC_STAGE " + value);
  try { wx.setStorageSync(key, value); } catch (_) {}
}
console.log("STATIC_GATE previous=" + previous);
if (typeof wx.onMemoryWarning === "function") {
  wx.onMemoryWarning(event => console.warn("STATIC_MEMORY_WARNING", event.level));
}
wx.showModal({
  title: "Spine 静态对照测试",
  content: "此包不使用动态链接。确认后才加载引擎。若上次意外退出，请取消并记录阶段。" +
    (previous ? "\n上次阶段：" + previous : ""),
  confirmText: "启动测试",
  cancelText: "取消",
  success(result) {
    if (!result.confirm) return;
    GameGlobal.spineControlStage = stage;
    stage("加载脚本");
    require("./static_start.js");
  },
});


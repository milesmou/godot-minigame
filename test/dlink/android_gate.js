// Keep native iOS out of this experiment before loading the adapter or engine.
let platform = "unknown";
try {
  const info = wx.getDeviceInfo ? wx.getDeviceInfo() : wx.getSystemInfoSync();
  platform = String(info.platform).toLowerCase();
} catch (error) {
  console.warn("DLINK_PLATFORM_UNKNOWN", String(error));
}
console.log("DLINK_ANDROID_V3 " + platform);
if (platform === "android" || platform === "devtools") {
  require("./android_start.js");
} else {
  wx.showModal({
    title: "仅供 Android 测试",
    content: "已停止动态链接引擎启动。请在 iOS 上使用静态对照包。",
    showCancel: false,
  });
}

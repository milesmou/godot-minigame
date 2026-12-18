import { createPlatformRuntime } from "./platform_provider";
export * from "./platform_provider";

const host = globalThis.wx;
export const PlatformRuntime = createPlatformRuntime({
  platform: "wechat",
  apiPrefix: "wx",
  host,
  api: host,
  wasmName: "WXWebAssembly",
  paymentMethod: "requestMidasPayment",
  storageBackend: "files",
});

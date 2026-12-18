import { createPlatformRuntime } from "./platform_provider";
export * from "./platform_provider";

const host = globalThis.TTMinis?.game ? globalThis.TTMinis : globalThis.GameGlobal?.TTMinis;
export const PlatformRuntime = createPlatformRuntime({
  platform: "tiktok",
  apiPrefix: "TTMinis.game",
  host,
  api: host?.game,
  wasmName: "TTWebAssembly",
  paymentMethod: "pay",
  storageBackend: "storage",
});

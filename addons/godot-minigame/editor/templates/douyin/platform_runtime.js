import { createPlatformRuntime } from "./platform_provider";
export * from "./platform_provider";

const host = globalThis.tt;
export const PlatformRuntime = createPlatformRuntime({
  platform: "douyin",
  apiPrefix: "tt",
  host,
  api: host,
  wasmName: "TTWebAssembly",
  paymentMethod: "requestGamePayment",
  storageBackend: "files",
});

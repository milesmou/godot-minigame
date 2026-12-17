/**
 * Persistent cache policy for the mini-game IDBFS backend.
 *
 * cacheDirectories are relative to user://. Ordinary files outside these
 * directories are never selected by LRU eviction.
 */
export default Object.freeze({
  cacheMaxMb: 64,
  cacheWarningPercent: 0.85,
  cacheTargetPercent: 0.70,
  cacheDirectories: [
    ".godot-minigame-cache",
    "resource-packs-cache",
  ],
});

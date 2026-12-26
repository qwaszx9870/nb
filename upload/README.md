# Zegion 中文界面版

Zegion 游戏脚本的中文界面版，119 个脚本。

## 内容

- `games/` — 119 个中文界面脚本（`zh_*.lua`）
- `zegion_zh_anime_farm.lua` — 单个示例脚本
- `zegion_zh_all.tar.gz` — 全部脚本打包

## 说明

原脚本来自 odessan/Zegion。本版仅把界面上的英文文案（Text / Title / Tooltip）翻成中文，
并让脚本改用内嵌的中文面板（WindUI 版 / Obsidian 版）。玩法逻辑、键名、回调、网络请求均未改动。

## 用法

仍然粘贴原本那一行入口，或直接粘单个脚本：

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/odessan/Zegion/main/loader.lua?t=" .. tick()))()
```

单个中文脚本可直接粘贴运行（已内嵌中文面板）。

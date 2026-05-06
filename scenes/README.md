# Godot Scenes 目录

> 所有 Godot 场景文件（`.tscn`）按功能分目录存放。
>
> **设计原则**：1 个场景 = 1 个 `.tscn` + 1 个 `.gd` 脚本。脚本逻辑放在 `scripts/` 对应目录，场景文件只描述节点树结构。

## 目录约定

| 目录 | 用途 | 示例 |
|---|---|---|
| `ui/` | 全局 UI 场景 | `main_menu.tscn` / `settings.tscn` / `pause_menu.tscn` |
| `base/` | 大本营相关场景 | `main_base.tscn` / `build_panel.tscn` / `tech_tree_ui.tscn` |
| `battle/` | 战斗场景 | `battle_scene.tscn` / `battle_hud.tscn` / `battle_result.tscn` |
| `worldmap/` | 大地图场景 | `world_map.tscn` / `army_panel.tscn` |
| `test_battles/` | 测试用战斗关卡（M1 用）| `test_battle_small.tscn` 等 |
| `campaigns/` | 主线战役（M4）| `mission_01.tscn` ~ `mission_15.tscn` |
| `expedition/` | 远征模式（M4）| `expedition_main.tscn` |

## 命名规范

- 全部小写下划线：`main_menu.tscn`
- 不用驼峰：❌ `MainMenu.tscn`
- 复数 / 单数按场景内容自然命名

## 主场景

`scenes/ui/main_menu.tscn` 设为项目主场景（`project.godot` 配置 `run/main_scene`）。

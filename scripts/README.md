# Godot Scripts 目录

> 所有 GDScript 业务逻辑代码。
>
> **设计原则**：脚本与场景分离，逻辑可独立单测。

## 目录约定

| 目录 | 用途 |
|---|---|
| `core/` | 全局基础设施：EventBus / GameState / TimeManager / SaveManager |
| `units/` | 单位相关：unit_base / movement / combat / hero |
| `buildings/` | 建筑相关：building_base / production_queue |
| `abilities/` | 技能系统：ability_base / cost / cooldown / range |
| `buffs/` | Buff 系统：buff_base / stack / duration / tick |
| `economy/` | 资源经济：resource_manager / cost_calculator |
| `tech/` | 科技树：tech_manager / research_queue |
| `production/` | 生产系统：production_queue（与 buildings/ 协作） |
| `army/` | 队伍系统：army_manager / squad |
| `worldmap/` | 大地图：world_map / fog_of_war / hex_grid |
| `battle/` | 战斗逻辑：auto_battle_simulator / damage_calculator |
| `timing/` | 时间管理：turn_scheduler / countdown |
| `notifications/` | 通知系统：notification_manager |
| `iap/` | 内购：iap_manager / google_billing |
| `ads/` | 广告：ad_manager / admob |
| `save/` | 存档：save_manager / migration |

## 命名规范

| 类型 | 规则 | 示例 |
|---|---|---|
| 文件名 | 小写下划线 | `unit_base.gd` |
| 类名 | PascalCase | `class_name UnitBase` |
| 函数 / 变量 | 小写下划线 | `func attack_target()` |
| 信号 | 过去时小写下划线 | `signal unit_died(unit)` |
| 常量 | 全大写下划线 | `const MAX_HP = 100` |

## 全局单例（Autoload）

在 `project.godot` 中注册以下 Autoload：

| 单例名 | 路径 | 用途 |
|---|---|---|
| `EventBus` | `scripts/core/event_bus.gd` | 全局事件总线 |
| `GameState` | `scripts/core/game_state.gd` | 全局游戏状态 |
| `TimeManager` | `scripts/core/time_manager.gd` | 暂停 / 慢放 / 加速 |
| `SaveManager` | `scripts/core/save_manager.gd` | 存档读写 |
| `AudioManager` | `scripts/core/audio_manager.gd` | BGM / SFX 调度 |

## 编码风格

- 严格类型注解：`func attack(target: UnitBase) -> int:`
- 用 `@export` 而非全局变量
- 用 `Resource` 数据驱动（避免硬编码数值）
- 单元测试放在 `tests/` 目录

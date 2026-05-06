# Godot Resources 目录

> 所有数据驱动型 Resource 文件（`.tres`）。
>
> **设计原则**：数值从代码中剥离，全部用 Resource 描述。策划改数值不需要改代码。

## 目录约定

| 目录 | 用途 | 关联脚本 |
|---|---|---|
| `units/` | 兵种数据 | `scripts/units/unit_data.gd` (UnitData) |
| `units/human/` | 铁誓人族 8 兵种 + 2 英雄 | |
| `units/orc/` | 狂啸兽族（v1.x 追加）| |
| `units/undead/` | 腐影亡灵（v1.x 追加）| |
| `buildings/` | 15 建筑数据 | `scripts/buildings/building_data.gd` |
| `tech/` | 25 科技数据 | `scripts/tech/tech_data.gd` |
| `buffs/` | 30+ Buff 数据 | `scripts/buffs/buff_data.gd` |
| `items/` | 30 装备 / 商店道具 | `scripts/economy/item_data.gd` |
| `abilities/` | 技能数据 | `scripts/abilities/ability_data.gd` |
| `resource_nodes/` | 资源点数据 | `scripts/worldmap/resource_node_data.gd` |

## Resource 子类约定

每种类型对应 1 个 Resource 子类（`@tool` + `class_name`），如：

```gdscript
# scripts/units/unit_data.gd
@tool
class_name UnitData
extends Resource

@export var name: String = ""
@export var max_hp: int = 100
@export var attack: int = 10
@export var armor: int = 0
@export var move_speed: float = 1.0
@export var cost_gold: int = 100
@export var cost_food: int = 1
@export_file("*.png") var sprite_path: String = ""
@export var abilities: Array[AbilityData] = []
```

## 命名规范

| 类型 | 规则 | 示例 |
|---|---|---|
| 文件名 | 小写下划线 | `militia.tres` / `barracks.tres` |
| Resource 类名 | PascalCase + Data 后缀 | `UnitData` / `BuildingData` |

## 编辑方式

- 在 Godot Editor 的 FileSystem 右键 → New Resource → 选择 Resource 子类
- 或用 GDScript 直接生成（适合批量）：
  ```gdscript
  var data = UnitData.new()
  data.name = "Militia"
  data.max_hp = 80
  ResourceSaver.save(data, "res://resources/units/human/militia.tres")
  ```

## 数据校验

`tests/` 目录下有自动化数据校验脚本，会检查：
- 引用的 sprite 文件存在
- 数值在合理范围（HP > 0 / cost >= 0 等）
- 没有循环依赖（科技 A 解锁需要科技 B，B 解锁需要 A）

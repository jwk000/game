# Data 数据目录

> 非 Resource 类型的数据文件（JSON / CSV / 文本）。
>
> Resource 数据（兵种 / 建筑 / 科技 / Buff）放在 `resources/`，不在这里。

## 目录约定

| 目录 | 用途 | 格式 |
|---|---|---|
| `campaigns/` | 主线战役关卡定义 | JSON：关卡目标 / 兵力配置 / 剧情 |
| `expedition_seeds/` | 远征模式种子模板 | JSON：地图生成参数 |

## 命名规范

| 类型 | 规则 | 示例 |
|---|---|---|
| 战役关卡 | `mission_{NN}.json` | `mission_01.json` ~ `mission_15.json` |
| 远征种子 | `seed_{name}.json` | `seed_forest.json` / `seed_ruins.json` |

## 战役关卡 JSON 模板

```json
{
  "id": "mission_01",
  "title": "Iron Pact's First Stand",
  "description": "Defend the village from the orc raiders",
  "story": {
    "intro_text": "...",
    "outro_text": "..."
  },
  "objectives": {
    "primary": "Defeat all orc raiders",
    "secondary": ["No civilian casualties", "Complete in 5 minutes"]
  },
  "map": {
    "tilemap": "campaign_01_village.tres",
    "size": [20, 15]
  },
  "player_starting": {
    "units": ["militia x5", "spearman x3"],
    "resources": {"gold": 100, "wood": 50, "food": 20}
  },
  "enemy_waves": [
    {"time": 30, "units": ["orc_grunt x4"], "spawn": [10, 5]},
    {"time": 90, "units": ["orc_grunt x6", "orc_raider x2"], "spawn": [10, 5]}
  ],
  "rewards": {
    "gold": 200,
    "exp": 100,
    "unlock_next": "mission_02"
  }
}
```

## 远征种子 JSON 模板

```json
{
  "id": "seed_forest",
  "name": "Whispering Forest",
  "biome": "forest",
  "size": [30, 30],
  "resource_density": {
    "gold_mine": 0.05,
    "lumber_camp": 0.10,
    "ruins": 0.02
  },
  "enemy_density": {
    "easy": 0.10,
    "medium": 0.05,
    "hard": 0.02
  },
  "fog_initial_visible": [[15, 15]],
  "boss": "orc_warlord",
  "min_player_level": 5
}
```

## 编辑方式

- 文本编辑器直接改（VSCode / Sublime / Vim）
- 或用 Godot 自定义 JSON Editor 插件

## 数据校验

`tests/data_validation.gd` 会检查：
- JSON 格式合法
- 引用的 Resource / 单位 / 建筑存在
- 数值在合理范围

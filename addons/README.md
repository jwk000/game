# Addons 插件目录

> Godot 第三方插件。

## 计划安装的插件（M0.1 阶段）

参考 `docs/09-technical/README.md` §推荐插件清单：

| 插件 | 来源 | 用途 | 状态 |
|---|---|---|---|
| **GUT** (Godot Unit Testing) | [bitwes/Gut](https://github.com/bitwes/Gut) | 单元测试框架 | ⏳ |
| **Hex TileMap** | Asset Library | 六边形网格地图（大地图核心）| ⏳ |
| **Gameplay Attributes System** | Asset Library | RPG 属性 / Buff 框架 | ⏳ |
| **Ability System** | Asset Library | 技能 / 冷却 / 资源消耗 | ⏳ |
| **Beehave** | [bitbrain/beehave](https://github.com/bitbrain/beehave) | AI 行为树（敌人 AI）| ⏳ |
| **Dialogue Manager** | [nathanhoad/godot_dialogue_manager](https://github.com/nathanhoad/godot_dialogue_manager) | 战役剧情对话系统 | ⏳ |

## 安装方式

### 方式 1：Godot Asset Library（推荐）
1. Godot Editor → AssetLib Tab
2. 搜索插件名 → Install
3. 在 Project Settings → Plugins 启用

### 方式 2：手动 Git Clone
```bash
cd /Users/happyelements/game/addons
git clone https://github.com/bitwes/Gut.git gut
```

### 方式 3：Godot Plugin Manager（可选）
用 [godot-plugin-installer](https://github.com/...) 集中管理。

## 启用顺序（避免依赖冲突）

1. 先装 GUT（独立）
2. 再装 Gameplay Attributes System（独立）
3. 再装 Ability System（依赖 Attributes）
4. 再装 Hex TileMap（独立）
5. 再装 Beehave（独立）
6. 再装 Dialogue Manager（独立）

## .gitignore 注意

`.gitignore` 中**不要**忽略 `addons/`，必须连插件代码一起提交（保证团队 / CI 可重现）。

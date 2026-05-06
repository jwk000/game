# Addons 插件目录

> Godot 第三方插件。所有插件代码**随仓库提交**（保证可重现构建）。

## 已安装插件（M0 完成）

| 插件 | 版本 | 用途 | 状态 | M? |
|---|---|---|---|---|
| **GUT** (Godot Unit Testing) | 9.6.0 | 单元测试框架 | ✅ Enabled | M0 |
| **Beehave** | 2.9.3-dev | AI 行为树（单位/敌人 AI）| ✅ Enabled | M1 |
| **Dialogue Manager** | 3.10.1 | 战役剧情对话系统 | ✅ Enabled | M3 |

启用方式：`project.godot` → `[editor_plugins]` → `enabled=PackedStringArray(...)`

## 已规划但延后的插件（按需在后续 M 引入）

| 插件 | 用途 | 计划 M |
|---|---|---|
| **Hex TileMap** | 六边形大地图（如启用六边形战场）| M2 |
| **Gameplay Attributes System** | RPG 属性 / Buff 框架（评估自研 vs 第三方）| M1 评估 |
| **Ability System** | 技能 / 冷却 / 资源消耗（评估自研 vs 第三方）| M1 评估 |

> ⚠️ **决策原则**：先评估自研成本。RTS 战斗循环对属性/技能系统通常需要**深度定制**，第三方框架可能反而成为束缚。M1 实现单位基类时再决定。

## 安装记录

### M0 (T005)

通过 GitHub tarball 下载（避免 git clone 在慢速网络下挂起）：

```bash
# GUT
curl -fL -o gut.tar.gz https://github.com/bitwes/Gut/archive/refs/heads/main.tar.gz
tar xzf gut.tar.gz
cp -R Gut-main/addons/gut <project>/addons/gut

# Beehave
curl -fL -o beehave.tar.gz https://github.com/bitbrain/beehave/archive/refs/heads/godot-4.x.tar.gz
tar xzf beehave.tar.gz
cp -R beehave-godot-4.x/addons/beehave <project>/addons/beehave

# Dialogue Manager
curl -fL -o dialogue.tar.gz https://github.com/nathanhoad/godot_dialogue_manager/archive/refs/heads/main.tar.gz
tar xzf dialogue.tar.gz
cp -R godot_dialogue_manager-main/addons/dialogue_manager <project>/addons/dialogue_manager
```

## Autoloads 注入

Dialogue Manager 需要 `DialogueManager` 全局单例，已在 `project.godot` 手动注册：

```ini
[autoload]
DialogueManager="*res://addons/dialogue_manager/dialogue_manager.gd"
```

> 注意：插件第一次启用时，需要执行一次 `godot --headless --editor --quit-after 30` 让 Godot 扫描所有 `class_name` 注册到 `global_script_class_cache.cfg`，否则 headless 启动会因 `DMConstants` 等类未注册而 parse 失败。

## .gitignore 注意

`.gitignore` 中**不要**忽略 `addons/`，必须连插件代码一起提交。

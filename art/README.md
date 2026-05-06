# Art 美术资源目录

> 所有美术资产（PNG / 帧序列 / Aseprite 源文件）。
>
> **设计原则**：基准参考图与派生资产分离。

## 目录约定

| 目录 | 用途 |
|---|---|
| `_references/` | **基准参考图**（每个角色 / 建筑的标准图，不可缺失）|
| `_seedreams/` | 高分辨率创意大图（Loading / 标题 / 战役插画，2048×2048）|
| `units/human/` | 铁誓人族单位帧动画 |
| `units/orc/` | 狂啸兽族（v1.x） |
| `units/undead/` | 腐影亡灵（v1.x） |
| `buildings/` | 15 建筑 × 3 阶 = 45 帧 |
| `vfx/` | 战斗特效帧序列（每个特效 4-12 帧）|
| `ui/` | UI 元素（按钮 / 边框 / 图标 / 头像）|
| `worldmap/` | 大地图 hex tile + 资源点图标 |

## 命名规范

| 类型 | 规则 | 示例 |
|---|---|---|
| 单位帧 | `{name}_{action}_{frame}.png` | `militia_walk_0.png` ~ `militia_walk_3.png` |
| 单位静帧 | `{name}_{action}.png` | `militia_idle.png` |
| 建筑阶段 | `{name}_stage{N}.png` | `barracks_stage1.png` ~ `_stage3.png` |
| 特效帧 | `{vfx_id}_{frame}.png` | `vfx_001_attack_hit_0.png` ~ `_3.png` |
| UI 图标 | `icon_{category}_{name}.png` | `icon_resource_gold.png` / `icon_skill_heal.png` |
| 大图 | `bg_{scene}.png` 或 `cg_{event}.png` | `bg_main_menu.png` / `cg_intro.png` |

## 基准参考图协议

详见 `docs/art-prompt-library.md` §2 与 `_references/README.md`。

**铁律**：永远不在 `units/` `buildings/` 等工作目录直接生成资产。必须先有 `_references/` 中的基准图。

## 文件格式

| 类型 | 格式 |
|---|---|
| Sprite | PNG 32-bit (alpha) |
| 大图 / 背景 | PNG 24-bit 或 JPG（无 alpha 时）|
| 源文件（如有）| `.aseprite`（Aseprite）|

## 导入到 Godot 的设置

- **Sprite**：Filter = Off（保持像素感）/ Mipmaps = Off
- **UI 图标**：Filter = On（缩放平滑）
- **大图**：Filter = On / Compress = Lossy

具体在 Godot 的 `Import` Tab 配置。

## Tier 划分（开发阶段）

| Tier | 时期 | 来源 |
|---|---|---|
| Tier 1 占位 | M0-M2 | itch.io 免费 / AI 快速生成 / OpenGameArt |
| Tier 2 工作版 | M3-M4 | AI 生成（base ref + 派生）|
| Tier 3 商业版 | M5 | AI 生成精修 / 外包像素美术师 |

> 用户决策：v1.0 全程 AI 生成（含帧动画），不外包。

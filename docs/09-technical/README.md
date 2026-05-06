# 09 - Godot 4 技术实现要点

> 本文档总结实现本游戏所需的关键技术模块、推荐插件、性能预算与风险点。
> 所有方案均经过开源项目验证，可行性高。

---

## 9.1 引擎选型与版本

- **引擎**：Godot 4.4+（首选 4.4 LTS / 4.5）
- **语言**：GDScript（核心逻辑） + 必要时 GDExtension C++（性能瓶颈）
- **目标平台**：iOS 13+、Android 7+（覆盖 95%+ 移动设备）
- **渲染管线**：Mobile（Forward+ 仅在高端设备）
- **导出**：手动 + GitHub Actions 自动构建

---

## 9.2 关键技术模块

### 9.2.1 战争迷雾 Fog of War

**方案**：基于 Viewport + Shader 的迷雾系统

**参考实现**：
- [TABmk/godot-4-fog-of-war](https://github.com/TABmk/godot-4-fog-of-war) ⭐15
  - Viewport 渲染光圆 → CanvasItemMaterial Multiply 混合
- [Godot Shaders - Hexagon TileMap Fog of War](https://godotshaders.com/shader/hexagon-tilemap-fog-of-war/)
  - 直接 Shader on TileMap，使用可见性遮罩贴图

**实现要点**：
1. 三态迷雾（未探索 / 已探索 / 可见）→ 用 RGB 通道存储遮罩贴图
   - R 通道：是否被探索过
   - G 通道：当前是否可见（动态更新）
   - B 通道：保留
2. 单位移动时更新本地局部遮罩（不重画整图）
3. 移动端性能：30×30 hex grid，移动端可达 60 FPS

**风险**：低
**预估工时**：5-7 天

---

### 9.2.2 六边形网格 + A* 寻路

**方案**：使用 Godot 4 插件

**首选插件**：[Zehir/godot-hexagon-tile-map-layer](https://github.com/Zehir/godot-hexagon-tile-map-layer)（4.4+ 兼容）
- 内置 A* 寻路
- 立方体坐标系（hex 数学优雅）
- 支持多种 hex 布局

**备选插件**：[OmarQurashi868/a-star-hex-grid-2d](https://github.com/OmarQurashi868/a-star-hex-grid-2d)
- 轻量、无依赖

**实现要点**：
1. 30×30 = 900 格规模，A* 单次寻路 < 5ms
2. 多单位寻路使用「flow field」+ 局部避障（参考 Boids 算法）
3. 路径缓存（重复出征同目标无需重算）

**风险**：低（成熟方案）
**预估工时**：3-5 天

---

### 9.2.3 兵种 / 单位控制

**方案**：基于 Component-Entity 架构

**参考实现**：
- [philipbeaucamp/godot-rts-entity-controller](https://github.com/philipbeaucamp/godot-rts-entity-controller) ⭐50
  - 模块化组件：SelectableComponent / MovableComponent / AttackableComponent
- [rluders/rts-framework](https://github.com/rluders/rts-framework) ⭐47
  - 信号驱动架构：RTSController / SelectionManager / CommandManager

**实现要点**：
1. 单位基类 `Unit extends CharacterBody2D`
2. 行为组件挂载（移动 / 攻击 / 受伤 / 技能）
3. 状态机驱动（Idle / Moving / Attacking / Casting / Dead）
4. 信号驱动协作（`died`, `target_reached`, `skill_cast`）

**性能预算**：
- 单场战斗最多 50 单位（双方各 25）
- 单位 `_physics_process` 频率：10Hz（不需要 60Hz）
- 群体行为：使用 Boids 算法批量计算

**风险**：中（需要架构经验）
**预估工时**：14-21 天（核心架构）

---

### 9.2.4 技能 / Buff 系统

**方案**：基于现成插件 + 定制化

**首选插件**：
- [OctoD/godot-gameplay-abilities](https://github.com/OctoD/godot-gameplay-abilities)（技能系统）
- [OctoD/godot_gameplay_attributes](https://github.com/OctoD/godot_gameplay_attributes)（属性 + Buff 叠加）

**架构**：
```
Ability (Resource)         # 技能蓝图
  ├─ id, name, icon
  ├─ cooldown, mana_cost
  ├─ targeting_type
  ├─ effects: Array[Effect]

Effect (Resource)          # 单个效果（伤害 / 治疗 / Buff / Debuff）
  ├─ apply(target)
  ├─ duration

BuffStack (Node)           # 单位身上的 Buff 集合
  ├─ add_buff(buff)
  ├─ remove_buff(buff_id)
  ├─ tick() (每秒调用)
```

**实现要点**：
1. 数据驱动设计：所有技能/Buff 用 Resource 文件定义（设计师可改）
2. Buff 叠加规则：同源 / 异源 / 加法 / 乘法（详见 [06-combat-skills](../06-combat-skills/)）
3. 性能：单位身上 Buff 上限 8（防止失控）

**风险**：低（插件成熟）
**预估工时**：10-14 天（含定制）

---

### 9.2.5 触控输入与 UI

**方案**：Godot 原生 InputEvent + 自制控件

**关键 Input 事件**：
- `InputEventScreenTouch`（点击）
- `InputEventScreenDrag`（拖拽）
- `InputEventPanGesture`（双指平移）
- `InputEventMagnifyGesture`（双指缩放）

**项目设置**：
```
Project Settings > Input Devices > Pointing:
  - Emulate Touch From Mouse: ON  (开发期模拟)
  - Emulate Mouse From Touch: ON  (兼容鼠标控件)
```

**关键交互**：
- 大本营建筑点击 → 弹出菜单
- 大地图拖拽 → 平移视野
- 双指 → 缩放
- 队伍长按 → 操作菜单

**UI 适配**：
- 触控目标 ≥ 44×44 pt（iOS 标准）
- 主操作按钮放在拇指可达区（屏幕底部 30%）
- 横竖屏自适应（首发主推竖屏）

**参考**：
- [scottpetrovic/godot-mobile-example](https://github.com/scottpetrovic/godot-mobile-example)
- [KidsCanCode - Multi Unit Select](https://kidscancode.org/godot_recipes/4.x/input/multi_unit_select/index.html)

**风险**：低
**预估工时**：7-10 天

---

### 9.2.6 存档与离线产出

**方案**：FileAccess + Resource 序列化 + 时间戳

**架构**：
```gdscript
# 存档结构
class_name SaveData extends Resource
@export var version: int = 1
@export var last_save_timestamp: int  # Unix 时间
@export var player_data: PlayerData
@export var base_camp: BaseCampData
@export var expedition_queue: Array[ExpeditionData]
@export var map_state: MapData

# 离线产出计算
func calculate_offline_progress(elapsed_sec: int) -> Dictionary:
    var capped = min(elapsed_sec, 8 * 3600)  # 8h 封顶
    return {
        "gold": gold_rate * capped / 3600,
        "lumber": lumber_rate * capped / 3600,
        ...
    }
```

**关键点**：
1. 用 `user://` 路径（不能用 `res://`）
2. 原子写入：先写 `.tmp` → 完成后 rename，防止中断损坏
3. 备份：保留前一次存档 `.bak`
4. 模式版本号：未来升级版本时迁移
5. 异步保存（避免帧率影响）

**云端同步**（可选 P1）：
- 玩家账号系统（Game Center / Google Play 登录）
- 云存档（每次进游戏前下载，每次出游戏前上传）
- 冲突处理：以本地最新为准 + 二级备份

**风险**：中（云同步逻辑复杂）
**预估工时**：本地 5-7 天 + 云端 14-20 天

---

### 9.2.7 网络与多人对战（P2）

**方案**：客户端-服务器架构（不做 P2P）

**架构**：
- **服务器**：Node.js / Go 后端 + Redis + MongoDB
- **客户端 ↔ 服务器**：WebSocket（异步指令）
- **战斗同步**：客户端本地战斗 + 服务器验证（防作弊）

**关键交互**：
- 玩家发起 PvP 攻击 → 提交到服务器
- 服务器调度防御方（离线则 AI 战斗，在线则推送）
- 战斗结果服务器记录 + 双方收到通知

**风险**：高（首发可仅做异步 PvP）
**预估工时**：30-60 天（首发 P2 不做）

---

## 9.3 性能预算

### 帧率目标
- **大本营场景**：60 FPS（视觉静态）
- **野外大地图**：30 FPS（30×30 网格 + 队伍图标）
- **战斗场景**：30-60 FPS（单位上限 50）

### 内存预算
- 单场景 ≤ 200 MB（中端机型）
- 全程纹理总计 ≤ 500 MB

### 包体目标
- iOS：< 200 MB
- Android：< 150 MB（基础包）+ 资源在线下载

### 关键优化点
1. **TileMap 批渲染**：地图所有静态元素用 TileMap（比 Sprite 数组快 10x）
2. **对象池**：兵种、特效、UI 弹窗都使用对象池
3. **粒子限制**：同屏特效粒子 ≤ 200
4. **音频压缩**：BGM Ogg、SFX MP3 / WAV
5. **纹理压缩**：移动端 ETC2 / ASTC

---

## 9.4 推荐插件清单

### 必备插件
| 插件 | 功能 | 状态 |
|---|---|---|
| [Zehir/godot-hexagon-tile-map-layer](https://github.com/Zehir/godot-hexagon-tile-map-layer) | 六边形寻路 | 必备 |
| [OctoD/godot-gameplay-abilities](https://github.com/OctoD/godot-gameplay-abilities) | 技能系统 | 必备 |
| [OctoD/godot_gameplay_attributes](https://github.com/OctoD/godot_gameplay_attributes) | 属性 / Buff | 必备 |

### 强烈推荐
| 插件 | 功能 |
|---|---|
| [philipbeaucamp/godot-rts-entity-controller](https://github.com/philipbeaucamp/godot-rts-entity-controller) | 单位控制 |
| Godot Localization Editor | 多语言 |

### 学习参考（不直接使用）
| 项目 | 用途 |
|---|---|
| [lampe-games/godot-open-rts](https://github.com/lampe-games/godot-open-rts) ⭐998 | RTS 架构参考 |
| [spicylobstergames/shotcaller-godot](https://github.com/spicylobstergames/shotcaller-godot) ⭐287 | 2D MOBA / 英雄技能参考 |
| [rluders/rts-framework](https://github.com/rluders/rts-framework) | 信号驱动架构 |

---

## 9.5 项目结构建议

```
res://
├── addons/                  # 第三方插件
│   ├── godot-hexagon-tile-map-layer/
│   ├── godot-gameplay-abilities/
│   └── godot-gameplay-attributes/
│
├── scenes/                  # 场景文件 (.tscn)
│   ├── main/
│   ├── base_camp/
│   ├── world_map/
│   ├── battle/
│   └── ui/
│
├── scripts/                 # GDScript 代码
│   ├── core/                # 单例 / 全局服务
│   │   ├── game_state.gd
│   │   ├── save_manager.gd
│   │   ├── time_manager.gd
│   │   └── event_bus.gd     # 全局信号总线
│   │
│   ├── camp/                # 大本营
│   ├── world_map/           # 野外大地图
│   ├── battle/              # 战斗
│   ├── units/               # 兵种 / 英雄
│   ├── abilities/           # 技能
│   ├── buffs/               # Buff 系统
│   └── ui/                  # UI 控件
│
├── resources/               # 数据驱动 Resources
│   ├── units/               # 兵种数据 (.tres)
│   ├── heroes/              # 英雄数据
│   ├── abilities/           # 技能数据
│   ├── buffs/               # Buff 数据
│   ├── items/               # 装备数据
│   ├── buildings/           # 建筑数据
│   └── tech/                # 科技数据
│
├── art/                     # 美术资源
│   ├── sprites/             # 单位贴图（含动画帧）
│   ├── icons/               # 技能 / 物品图标
│   ├── tilemaps/            # 地图瓦片
│   ├── ui/                  # UI 美术
│   └── particles/           # 特效粒子贴图
│
├── audio/                   # 音频资源
│   ├── bgm/
│   ├── sfx/
│   └── voice/
│
├── localization/            # 多语言文件
│   └── lang.csv
│
└── project.godot            # 工程文件
```

---

## 9.6 数据驱动设计（关键）

### 所有可平衡数据放 .tres 文件

**示例：兵种数据**
```gdscript
# resources/units/squire.tres
[gd_resource type="Resource" script_class="UnitData"]

[resource]
script = ExtResource("UnitData.gd")
id = "squire"
name = "见习骑士"
hp = 220
dps = 12
armor = 4
armor_type = "Heavy"
attack_type = "Normal"
move_speed = 270
food_cost = 2
gold_cost = 60
lumber_cost = 15
training_time = 20.0  # seconds
icon = "res://art/icons/squire.png"
sprite_scene = "res://scenes/units/squire.tscn"
```

**好处**：
- 设计师可直接修改 `.tres` 文件，无需开发员
- 数值平衡迭代快
- 支持热更新（不需要重新编译）

---

## 9.7 关键风险与应对

### 风险 1: 多线作战 + 实时战斗的状态管理复杂
**应对**：
- 使用全局状态管理 + 事件总线（参考 Redux 思想）
- 每个出征队伍独立状态机
- 进入战斗时锁定其他队伍的"行军时间"（继续推进）

### 风险 2: 离线 + 多线行军的时间同步
**应对**：
- 服务器时间为权威（防作弊）
- 客户端启动时与服务器同步
- 离线累积逻辑全部在客户端首次回到游戏时计算

### 风险 3: 战斗 AI 难以做到"既不傻又不无敌"
**应对**：
- AI 决策树：3-4 层规则（详见 [06-combat-skills](../06-combat-skills/) 6.7 节）
- 提供"难度等级"调控，根据玩家段位
- 可选：玩家可手动接管 AI

### 风险 4: 移动端性能瓶颈
**应对**：
- 单场战斗单位 ≤ 50（双方各 25）
- 30×30 网格地图（不要 100×100）
- 资源池 + 对象池
- 测试覆盖：iPhone 8 / 红米 Note 8 等中低端机型

### 风险 5: 网络延迟（PvP）
**应对**：
- 首发 PvP 仅做"异步攻防"（不需要同步）
- 实时 PvP 推迟到 P2（用户量足够后再做）

---

## 9.8 开发里程碑（建议 6-9 个月首发）

### Phase 1: 原型 (Month 1-2)
- 引擎选型 + 项目搭建
- 单种族（人族）兵种 + 英雄基本可用
- 基础战斗循环（手动控制）
- 大本营建筑 1-3 个原型

### Phase 2: 核心系统 (Month 3-4)
- 完整 3 种族 × 8 兵种 + 6 英雄
- 完整大本营建筑 / 训练 / 研究系统
- 野外大地图 + 战争迷雾
- 多线出征队列 + 异步定时
- 技能 + Buff 系统

### Phase 3: 内容填充 (Month 5-6)
- 完整 30×30 地图（含 25-35 Creep 营地）
- 装备 + 商店 + 经济系统
- 主线剧情前 5 章
- 每日任务 + 成就

### Phase 4: 调优 + 测试 (Month 7-8)
- 数值平衡调整（5+ 轮）
- 性能优化（中低端机型）
- 美术资源完整化
- 引导教学
- 多语言（中 / 英 / 日 / 韩）

### Phase 5: 上线 (Month 9)
- 内测 / 公测
- 上线前最后的服务器压力测试
- 商业化系统（钻石、月卡）
- 上线发版 + 数据监控

---

## 9.9 团队规模建议（参考）

| 角色 | 人数 | 主要职责 |
|---|---|---|
| 主程 | 1 | 架构 + 核心系统 |
| 程序员 | 2-3 | 战斗 / 大本营 / UI / 网络 |
| 美术 | 2-3 | 角色 / 场景 / UI |
| 动画 | 1 | 角色动画（可外包部分） |
| 策划 | 1-2 | 数值 + 系统设计 |
| 音效 | 0-1 | 可外包 |
| 测试 | 1-2 | 上线前 |

**总计**：8-13 人

---

## 9.10 附录：开发资源链接

### 文档
- [Godot 4.x 官方文档](https://docs.godotengine.org/en/4.x/)
- [Godot 4 Saving Games](https://docs.godotengine.org/en/4.5/tutorials/io/saving_games.html)
- [Godot 4 Mobile Export Guide](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_android.html)

### 社区
- [Godot Forum](https://godotforums.org/)
- [Reddit r/godot](https://www.reddit.com/r/godot/)
- [Godot Discord](https://discord.gg/godotengine)

### 参考开源项目
- [lampe-games/godot-open-rts](https://github.com/lampe-games/godot-open-rts)
- [spicylobstergames/shotcaller-godot](https://github.com/spicylobstergames/shotcaller-godot)
- [rluders/rts-framework](https://github.com/rluders/rts-framework)
- [TABmk/godot-4-fog-of-war](https://github.com/TABmk/godot-4-fog-of-war)

### 美术 / 音效素材
- [Kenney Assets](https://kenney.nl/) - 免费 RTS 美术素材
- [OpenGameArt](https://opengameart.org/) - 角色 / 图标
- [Freesound](https://freesound.org/) - 音效

---

## 9.11 总结

**技术上完全可行**。所有核心系统都有开源参考实现：
- ✅ 战争迷雾（Shader 方案，移动端可用）
- ✅ 六边形寻路（成熟插件）
- ✅ 单位控制（多个开源 RTS 框架）
- ✅ 技能 / Buff（OctoD 插件成熟）
- ✅ 触控 UI（Godot 原生）
- ✅ 离线存档（FileAccess + 时间戳）

**风险点集中在网络层**（PvP 多人），首发可仅做异步 PvP，避免实时同步的复杂性。

**建议的最小可行团队**：3 程序员 + 2 美术 + 1 策划 + 1 测试 = **7 人核心团队**，6 个月可做出可玩 Demo。

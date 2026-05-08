# M2 大本营建筑系统 - 开发设计文档

> **作用范围**：里程碑 M2（W7-W10），将 GDD `docs/02-base-camp/README.md` 中的设计落地为可玩的核心循环。
> **本文档不是 GDD**：GDD 写"是什么/为什么"，本文档写"怎么实现/怎么验收"。
> **状态**：📋 v0.2 - 用户已批准 4 项关键决策，待最终拍板开工。
> **作者**：Sisyphus（制作人助手） · 2026-05-08

### 用户已批准决策（2026-05-08）
1. ✅ **范围**：9 座建筑（裁掉仓库/铁匠铺/防御塔到 v1.5+）
2. ✅ **节奏**：经济门 E1-E3 收紧到 **3/20/45 分钟**（强化早期反馈密度）
3. ✅ **美术**：T220 用 AI 生成 64×64 占位 ×9（与 M1 风格统一），M5 重做
4. ✅ **存档**：v0.0.2 不写迁移代码，开发期 `rm -rf user://saves` 即可

---

## 0. 文档导航

- 上游 GDD：[`./README.md`](./README.md)（建筑列表、数值表、布局、UX）
- 上游里程碑：[`../10-development-plan/milestones.md`](../10-development-plan/milestones.md) §M2
- 上游任务包：[`../10-development-plan/task-backlog.md`](../10-development-plan/task-backlog.md) §M2 任务包
- 上游 MVP 范围：[`../10-development-plan/mvp-scope.md`](../10-development-plan/mvp-scope.md)
- 已有底座：
  - `scripts/buildings/building_data.gd`（Resource 数据类，已就位）
  - `scripts/core/event_bus.gd`（已声明 `building_constructed` / `building_upgraded` / `production_started` / `production_completed` / `resource_changed` / `resource_capped` / `tech_research_started` / `tech_researched` / `unit_unlocked`）
  - `scripts/core/game_state.gd`（`buildings` / `resources` / `researched_tech` / `tech_in_progress` 字段已就位 + 序列化已就位）
  - `scripts/core/save_manager.gd`（JSON 存档 + 60s 自动保存 + on-pause/quit 保存已就位）

---

## 1. M2 范围声明（要做什么 / 不做什么）

### 1.1 本里程碑必做（v1.0 必备）

| 类别 | 内容 | 备注 |
|---|---|---|
| 场景 | 大本营主场景 + 摄像机控制 | 8×8 网格 + 拖拽平移 + 双指/滚轮缩放 |
| 数据 | **9 个建筑** Resource (.tres) | 见 §2.1 范围裁剪 |
| 运行时 | 建筑实例运行时 + 4 阶段（占位/建造中/正常/损坏） | "损坏"仅用于 PvP，MVP 仅占位 |
| 队列 | 建造队列（1 → 3 队，随城堡升级解锁） | 与升级队列共用 |
| 队列 | 兵种训练队列（每兵营 5 排队上限） | 各自独立，不占建造队列 |
| 队列 | 研究队列（独立 1 队） | 不占建造队列 |
| 经济 | 资源管理（金 / 木 / 食物 / 人口） | 食物=人口上限，"魔法水晶/特殊"占位但不消耗 |
| 经济 | 离线产出累积（8 小时封顶） | 单建筑产出 ≤ 仓库容量 |
| 经济 | 食物压力（>50/-25%, >80/-50% 金矿产出） | 魔兽 3 Upkeep |
| 科技 | 科技树运行时 + **5 个 T1 科技** | T2/T3 在 M4 补 |
| UI | 顶栏（金/木/人口/钻石） | 永远可见 |
| UI | 建造菜单 / 升级面板 / 详情弹窗 | 单击建筑、长按看下一级 |
| UI | 队列状态栏（建造/训练/研究 倒计时 + 完成红点） | 底部 |
| UI | 科技树面板 | 简化树状视图 |
| UI | 商店面板 | 5-10 件道具占位即可，深度细节 M4 |
| 集成 | 大本营 ↔ 战斗 跳转（重用 M1 BattleScene） | 战斗结束 → 资源/经验入仓 |
| 存档 | 离线产出在 load_game 时一次性结算 + 队列状态正确恢复 | 不阻塞主线程 |
| 调优 | 经济曲线 v1（前 1 小时玩家不卡死） | M4 还会再调一轮 |

### 1.2 本里程碑不做（明确推迟）

| 砍掉 | 推迟到 | 理由 |
|---|---|---|
| ❌ 多存档槽 | v1.1 | MVP 范围已声明 `single slot` |
| ❌ 钻石加速（道具加速保留） | M5 商业化 | 商业化集成阶段统一做 |
| ❌ PvP 防御阵容 / 仓库保护比例运行时 | v1.5 | MVP 是 PvE-only |
| ❌ 防御塔 / 攻城类建筑战斗逻辑 | M3+ | M2 仅放占位建筑、不接战斗 |
| ❌ 铁匠铺装备打造 | M4 装备系统 | 仅放建筑外观、灰色"敬请期待" |
| ❌ 建筑自由摆放 | 永不做 | GDD §2.1 已锁"预设位置" |
| ❌ 横滑切换三族 | v1.2+ | MVP 仅人族 |
| ❌ 建筑 HP / 被破坏可视化 | v1.5 PvP | MVP 大本营建筑不可被破坏 |
| ❌ 推送通知（建造完成等） | M5 | 需要 Android 推送 SDK，与商业化合并 |
| ❌ T2/T3 科技 | M4 | M2 仅 T1 即可解锁主路径 |

### 1.3 范围裁剪 - 9 个建筑（不是 GDD 全部 12 个）

| 建筑 | M2 必做 | 理由 |
|---|---|---|
| 城堡 Hold | ✅ | 整个解锁链的根 |
| 农场 Farm | ✅ | 人口建筑，必须 |
| 金矿 Gold Mine | ✅ | 经济建筑，必须 |
| 伐木场 Lumber Mill | ✅ | 经济建筑，必须 |
| 兵营 Barracks | ✅ | 训练 4 个 M1 兵种 (h1-h4) |
| 英雄祭坛 Altar | ✅ | 召唤 M1 圣骑士 + 准备召唤 M4 大法师 |
| 魔法圣所 Arcane Sanctum | ✅ | 训练 h3 牧师 / h4 女巫 |
| 商店 General Store | ✅ | UI 占位 + 5-10 件道具，配合资源消耗 |
| 研究所 Research Lab | ✅ | T1 科技解锁 |
| ❌ 仓库 Warehouse | M5+ | 仅 PvP 抢资源时有意义 |
| ❌ 铁匠铺 Blacksmith | M4 | 装备系统 M4 才做 |
| ❌ 防御塔 Watchtower | v1.5 | PvP 防御 |

**MVP 必做：9 座 ×（最多 5/8 级）= 实测约 35 个建筑 .tres 数据条目**（用 PackedArray 存每级数值，1 个 .tres 即覆盖 1 个建筑全等级）。

---

## 2. 系统架构

### 2.1 模块职责图

```
┌────────────────────────────────────────────────────────────────────┐
│                       大本营场景 BaseCampScene                       │
│  ┌──────────────────────────────────────────────────────────────┐  │
│  │  BaseGrid (8×8) — 建筑实例 BuildingNode × N                   │  │
│  │  ↑ 监听 EventBus.building_constructed / _upgraded / _destroyed │  │
│  └──────────────────────────────────────────────────────────────┘  │
│  ┌──────────────────────────────────────────────────────────────┐  │
│  │  BaseHud (顶栏 + 队列状态栏 + 红点)                            │  │
│  │  ↑ 监听 EventBus.resource_changed / production_completed       │  │
│  └──────────────────────────────────────────────────────────────┘  │
└────────────────────────────────────────────────────────────────────┘
                            │ EventBus
                            ▼
┌────────────────────────────────────────────────────────────────────┐
│  Autoload 单例（新增）                                              │
│  ┌────────────────────┐  ┌────────────────────┐                    │
│  │ ResourceManager    │  │ BuildingManager    │                    │
│  │ - 产出 tick        │  │ - 建造队列         │                    │
│  │ - 消耗/获取        │  │ - 升级队列         │                    │
│  │ - 仓库容量校验     │  │ - 4 阶段状态机     │                    │
│  │ - 食物压力计算     │  │ - 离线追平         │                    │
│  └────────────────────┘  └────────────────────┘                    │
│  ┌────────────────────┐  ┌────────────────────┐                    │
│  │ ProductionManager  │  │ TechManager        │                    │
│  │ - 训练队列(每兵营) │  │ - 研究队列         │                    │
│  │ - 生产完成派发     │  │ - 解锁链           │                    │
│  └────────────────────┘  └────────────────────┘                    │
└────────────────────────────────────────────────────────────────────┘
                            │ 读写 GameState
                            ▼
┌────────────────────────────────────────────────────────────────────┐
│  GameState (已存在，本里程碑扩展存档字段)                           │
│  + offline_baseline_unix: int  (新增，离线追平基准)                 │
│  + active_queues: Dictionary    (新增，建造/训练/研究队列序列化)    │
└────────────────────────────────────────────────────────────────────┘
                            │
                            ▼
                    SaveManager (60s autosave 已存在)
```

### 2.2 关键设计决策

#### D1：4 个 Manager 全部走 Autoload，不走场景树
- **理由**：玩家进战斗场景时，资源仍在产出、队列仍在跑。Autoload 确保跨场景持久。
- **TimeManager / EventBus / GameState** 已是 Autoload，新增 4 个保持一致。
- **`process_mode = PROCESS_MODE_ALWAYS`**：确保暂停（TimeManager）时建造队列也暂停 ✓ 但离线追平在 load 时执行（一次性数学结算）。

#### D2：建造队列 = 升级队列（共享 1-3 槽）
- 单一 `ConstructionJob` 数据结构，区别只是 `target_level`：建造=1，升级=N+1。
- 队列槽数：城堡 Lv1=1, Lv3=2, Lv5=3。新增槽时自动开放。
- 加速符道具仅在 M5 接通；本里程碑仅留 `accelerate(seconds: int)` 接口。

#### D3：训练队列 = 每个兵营独立，不共享
- 兵营 / 魔法圣所 / 英雄祭坛 各自一个 `TrainingQueue`。
- 队列容量上限：兵营容量 × 2（参考 COC，GDD §2.2）。
- 排队时**只扣资源**，**不占人口**；人口在生成单位时校验+占用。
- **若人口已满**：完成的单位停在队列末端（变灰 "等待人口"），不丢失。

#### D4：离线产出 = 一次性数学结算
- 不开后台线程也不模拟 tick。
- `load_game()` 后，对所有产出建筑：
  ```
  elapsed = min(now - last_tick_unix, 8h_seconds)
  produced = floor(rate_per_minute * elapsed / 60)
  resource += min(produced, capacity - current)
  ```
- 队列同理：完成时间 ≤ now → 该 job 移除并触发完成事件；未完成 → 进度条按比例缩短。
- **首次启动**：`offline_baseline_unix = now`，无离线产出。

#### D5：食物压力 = ResourceManager 内静态函数
- `get_upkeep_tier(used_pop) → {NONE, LOW(>50), HIGH(>80)}`
- 金矿/伐木场产出在产出前乘以系数 `{1.0, 0.75, 0.50}`。
- 公开 EventBus 信号：`upkeep_tier_changed(new_tier: int)`（**新增**），HUD 显示食物压力图标（黄/红）。

#### D6：建造位置 = 预设，不允许玩家拖动
- 每个建筑 .tres 增加 `@export var grid_origin: Vector2i = Vector2i(-1,-1)`（覆盖默认）。
- 多座同类建筑（如金矿 ×3、伐木场 ×3、农场 ×6）在 BaseGrid 中**预先放好若干"建造槽位"**，每个槽位标识 `slot_id: "gold_mine_2"`。
- 玩家只能在解锁的槽位上"建造"，不能任意移动。

---

## 3. 数据契约

### 3.1 BuildingData 字段（已存在，本里程碑只增不改）

补充字段（向 `building_data.gd` 添加）：
```gdscript
@export_group("Placement")
## 在 BaseGrid 中预设的槽位 ID。同类建筑用后缀区分（"gold_mine_1", "gold_mine_2", ...）
@export var slot_id: StringName = &""
## 同类建筑数量上限（GDD: 金矿/伐木场=3, 农场=6, 商店/研究所=1）
@export_range(1, 8, 1) var max_instances: int = 1

@export_group("Unlock")
## 解锁此建筑所需的城堡等级（与 requires_hold_level 区分：这是"出现在建造菜单"的门槛）
@export_range(1, 8, 1) var unlock_at_hold_level: int = 1
```

### 3.2 ConstructionJob（建造队列项，运行时数据，新增）

```gdscript
class_name ConstructionJob
extends RefCounted

var job_id: StringName       # 唯一 ID："job_<unix>_<rand>"
var building_id: StringName  # 引用的 BuildingData
var slot_id: StringName      # 用哪个槽位
var target_level: int        # 建造=1，升级到 N=N
var start_unix: int          # 入队时刻（用于离线追平）
var duration_sec: float      # 该等级 build_time
var paused_sec: float = 0.0  # 累计已暂停时间（TimeManager 暂停期间）

func progress(now_unix: int) -> float:
    return clamp(float(now_unix - start_unix - paused_sec) / duration_sec, 0.0, 1.0)
```

### 3.3 TrainingJob（训练队列项，新增，结构类似）

```gdscript
class_name TrainingJob
extends RefCounted

var job_id: StringName
var unit_id: StringName       # 引用的 UnitData
var building_slot_id: StringName  # 哪个兵营/圣所/祭坛在产
var start_unix: int
var duration_sec: float
var batch_size: int = 1       # MVP: 始终 1，留扩展位
var blocked_by_pop: bool = false  # 完成但人口满 → 变灰
```

### 3.4 序列化（SaveManager 增量字段）

`GameState.to_dict()` 增加：
```python
"offline_baseline_unix": int,
"active_queues": {
  "construction": [ConstructionJob.to_dict(), ...],
  "training": {
    "barracks_1": [TrainingJob.to_dict(), ...],
    "altar_1": [...],
  },
  "research": [ResearchJob.to_dict(), ...]
}
"buildings": {
  "hold_1":      {"slot_id": "hold_1",      "level": 3, "completed_unix": 1234567890},
  "farm_1":      {"slot_id": "farm_1",      "level": 2, ...},
  "gold_mine_1": {"slot_id": "gold_mine_1", "level": 1, "last_tick_unix": 1234567890, "stored": 850},
  ...
}
```

**版本兼容**：`SAVE_FORMAT_VERSION` 升级到 `0.0.2`。
- **用户 2026-05-08 决策：不写迁移代码，直接破坏旧存档**。
- T271 实施时：旧存档版本号不匹配 → SaveManager 已有的 `push_warning + EventBus.load_completed.emit(false)` 即可（现有行为正确）。
- 开发期手动 `rm -rf user://saves` 重置即可。
- v1.0 上架前会做一次完整迁移机制（v1.0 → v1.1）。

### 3.5 EventBus 信号增量

已存在，照搬使用：
- `building_constructed(building_id, location)` ✓
- `building_upgraded(building_id, new_stage)` ✓
- `production_started(building_id, item_id)` ✓
- `production_completed(building_id, item_id)` ✓
- `resource_changed(resource_type, new_amount, delta)` ✓
- `tech_researched(tech_id)` ✓
- `unit_unlocked(unit_id)` ✓

新增（在 event_bus.gd 追加，遵循"过去时小写下划线"约定）：
```gdscript
# ─── Base Camp Queue Signals (M2) ────────────────────────────────────────────
signal construction_enqueued(job_id: StringName, building_id: StringName, slot_id: StringName)
signal construction_progress(job_id: StringName, progress: float)  # 节流到 1Hz
signal construction_completed(job_id: StringName, building_id: StringName, slot_id: StringName)
signal construction_cancelled(job_id: StringName, refund: Dictionary)
signal training_enqueued(job_id: StringName, unit_id: StringName, building_slot_id: StringName)
signal training_completed(job_id: StringName, unit_id: StringName)
signal training_blocked_by_pop(job_id: StringName, unit_id: StringName)
signal research_enqueued(tech_id: StringName)
signal upkeep_tier_changed(tier: int)  # 0=NONE, 1=LOW, 2=HIGH
signal offline_progress_settled(summary: Dictionary)  # 离线追平结算时一次
signal queue_slot_unlocked(queue_type: String, total_slots: int)
```

### 3.6 GameEnums 增量

```gdscript
# scripts/core/game_enums.gd 追加：
enum UpkeepTier { NONE = 0, LOW = 1, HIGH = 2 }
enum BuildingStage { EMPTY = 0, CONSTRUCTING = 1, NORMAL = 2, DAMAGED = 3 }  # DAMAGED v1.5 PvP 用
enum QueueType { CONSTRUCTION = 0, TRAINING = 1, RESEARCH = 2 }
```

---

## 4. 任务拆解

> **格式与现有 task-backlog 一致**：T### + Owner + Inputs + Outputs(DoD) + Depends + Effort + Skills + Category。
> **任务编号沿用 task-backlog T200-T250 + 新增 T260+**（避免与已分配编号冲突）。
> **总工时估算**：实测下限 ~140 小时，上限 ~210 小时。

### M2.1 数据 + 资源（W7 前 3 天）

```
T200  扩展 BuildingData 字段（slot_id / max_instances / unlock_at_hold_level）
  Owner:    Lead Architect
  Inputs:   现有 building_data.gd + GDD §2.3
  Outputs:  scripts/buildings/building_data.gd 新增 3 字段 + validate() 更新
            tests/unit/test_building_data.gd（5+ case 覆盖新字段）
  Depends:  无
  Effort:   2 小时
  Skills:   []
  Category: quick

T201  实现 9 座建筑 .tres 数据 (人族)
  Owner:    Gameplay Designer
  Inputs:   T200 + GDD §2.3 数值表
  Outputs:  resources/buildings/human/{hold,farm,gold_mine,lumber_mill,
            barracks,altar,arcane_sanctum,general_store,research_lab}.tres × 9
            scripts/gen_human_buildings.py（可复用生成器，模仿 gen_iron_pact_resources.py）
            tests/unit/test_human_buildings.gd（9 个加载 + 字段 + cross-ref 测试）
  Depends:  T200
  Effort:   4-6 小时
  Skills:   []
  Category: unspecified-low
  Notes:    数值严格按 GDD 表；偏差仅允许 ±10%，记录到 .tres 注释。

T202  GameEnums + EventBus 信号扩展
  Owner:    Lead Architect
  Inputs:   §3.5 §3.6 本文档
  Outputs:  scripts/core/game_enums.gd 新增 UpkeepTier/BuildingStage/QueueType
            scripts/core/event_bus.gd 新增 11 个 signal（§3.5）
            tests/unit/test_event_bus_m2_signals.gd（11 个信号 emit/connect 单测）
  Depends:  无
  Effort:   2 小时
  Skills:   []
  Category: quick
```

### M2.2 资源经济（W7 后 4 天）

```
T210  ResourceManager Autoload
  Owner:    Gameplay Engineer
  Inputs:   T201 + T202 + GDD §2.5 离线公式
  Outputs:  scripts/economy/resource_manager.gd（class_name ResourceManager, autoload）
            - tick(delta) 每 1s 累积产出
            - try_spend(cost: Dict) -> bool / gain(reward: Dict)
            - get_upkeep_tier(used_pop) -> UpkeepTier
            - settle_offline(elapsed_sec: int) -> Dict（返回结算摘要）
            - apply_upkeep_modifier(rate, tier) static helper
            project.godot 注册 autoload
            tests/unit/test_resource_manager.gd（25+ case：产出/消耗/上限/食物压力/离线公式）
  Depends:  T201, T202
  Effort:   10-14 小时
  Skills:   []
  Category: deep
  Notes:    Engine.time_scale 与 TimeManager 已存在 — 用 _process(delta) 即自动暂停。
            食物压力切换时 emit upkeep_tier_changed。

T211  HUD 顶栏（金/木/食物-人口/钻石 + 食物压力图标）
  Owner:    UI Designer
  Inputs:   T210 + GDD §2.7
  Outputs:  scripts/ui/base_hud_top_bar.gd（class_name BaseHudTopBar）
            scenes/ui/base_hud.tscn（顶栏 Control 节点）
            - 4 个资源标签 + 钻石占位（v1.0 显示但不可获取）
            - 食物显示 used/cap，超 50/80 阈值变黄/红
            - 监听 resource_changed + upkeep_tier_changed
            tests/unit/test_base_hud_top_bar.gd（10+ case）
  Depends:  T210
  Effort:   6-8 小时
  Skills:   [frontend-ui-ux]
  Category: visual-engineering
```

### M2.3 建筑系统 + 建造队列（W8）

```
T220  BuildingNode 运行时（4 阶段 + 视觉）
  Owner:    Gameplay Engineer + Pixel Artist
  Inputs:   T201 + GDD §2.1 布局
  Outputs:  scripts/buildings/building_node.gd（class_name BuildingNode, Node2D）
            scenes/base/building_node.tscn（基类场景）
            - 加载 BuildingData + 当前 level + stage
            - stage=CONSTRUCTING 时显示进度条 + 半透明 sprite
            - stage=NORMAL 时显示 sprite_per_level[level-1]
            - 单击 → emit base_camp_building_clicked(slot_id)（新增信号）
            art/buildings/_placeholders/{hold,farm,gold_mine,...}_lv1.png × 9 (占位 64×64)
            tests/unit/test_building_node.gd（10+ case：阶段切换/点击/视觉）
  Depends:  T201
  Effort:   12-16 小时
  Skills:   [animal-mediakit]   # 占位美术用
  Category: visual-engineering
  Notes:    占位美术 9 张 64×64 PNG 即可（M5 阶段会全部替换）。
            sprite_per_level 在 .tres 中可暂时只放 Lv1 占位，其他级数 fallback 到 Lv1 但加灰度滤镜。

T221  BuildingManager Autoload + 建造/升级队列
  Owner:    Gameplay Engineer
  Inputs:   T220 + GDD §2.2 队列规则
  Outputs:  scripts/buildings/building_manager.gd（class_name BuildingManager, autoload）
            scripts/buildings/construction_job.gd（class_name ConstructionJob, RefCounted）
            - enqueue_construction(building_id, slot_id) -> Result(ok/err_reason)
            - enqueue_upgrade(slot_id) -> Result
            - cancel_job(job_id) -> Dict (refund 50%)
            - try_unlock_queue_slot()（监听 building_upgraded + 城堡升级）
            - tick(delta) 推进所有 in-progress jobs
            - settle_offline(elapsed_sec) -> Array[completed_jobs]
            - to_dict / from_dict 序列化
            project.godot 注册 autoload
            tests/unit/test_building_manager.gd（25+ case：入队/出队/槽位解锁/取消退款/离线追平）
            tests/unit/test_construction_job.gd（8+ case）
  Depends:  T210, T220
  Effort:   14-18 小时
  Skills:   []
  Category: deep
  Notes:    建造完成 → emit construction_completed → BuildingNode 切到 NORMAL 阶段。
            建筑数据写入 GameState.buildings dict。

T222  建造菜单 UI
  Owner:    UI Designer
  Inputs:   T221 + T201
  Outputs:  scripts/ui/build_menu.gd（class_name BuildMenu）
            scenes/ui/build_menu.tscn（弹窗 Control，列表 Card 布局）
            - 列出当前可建造的 BuildingData（按 unlock_at_hold_level 过滤）
            - 显示成本 / 时间 / 当前实例数 / max_instances 上限
            - 单击空槽位 → 打开此菜单 + slot_id 上下文
            tests/unit/test_build_menu.gd（10+ case）
  Depends:  T221
  Effort:   8-10 小时
  Skills:   [frontend-ui-ux]
  Category: visual-engineering

T223  建筑详情/升级面板
  Owner:    UI Designer
  Inputs:   T221
  Outputs:  scripts/ui/building_detail_panel.gd（class_name BuildingDetailPanel）
            scenes/ui/building_detail_panel.tscn
            - 当前等级数据（产出/容量/HP）
            - 下一级预览（diff 着色：绿色=变好）
            - "升级"按钮（资源不足时变灰 + tooltip 缺什么）
            - "取消建造"按钮（仅 stage=CONSTRUCTING 时可见）
            - 长按整个面板 → 显示原始数值（QoL）
            tests/unit/test_building_detail_panel.gd（10+ case）
  Depends:  T221, T222
  Effort:   10-12 小时
  Skills:   [frontend-ui-ux]
  Category: visual-engineering
```

### M2.4 训练队列 + 大本营场景（W9 前半）

```
T230  ProductionManager Autoload + 训练队列
  Owner:    Gameplay Engineer
  Inputs:   T221 + GDD §2.2 训练队列
  Outputs:  scripts/production/production_manager.gd（class_name ProductionManager, autoload）
            scripts/production/training_job.gd（class_name TrainingJob, RefCounted）
            - enqueue_training(unit_id, building_slot_id) -> Result
            - cancel_training(job_id) -> Dict (refund 50%)
            - tick(delta)
            - settle_offline(elapsed_sec) -> Dict（已完成单位入仓）
            - 完成时校验人口；不足则 blocked_by_pop=true + emit training_blocked_by_pop
            - 队列容量上限 = barracks 容量 × 2（GDD）
            project.godot 注册 autoload
            tests/unit/test_production_manager.gd（20+ case：人口阻塞/退款/离线追平/容量上限）
            tests/unit/test_training_job.gd（5+ case）
  Depends:  T221, T210
  Effort:   12-16 小时
  Skills:   []
  Category: deep

T231  训练队列 UI（兵营/圣所/祭坛通用）
  Owner:    UI Designer
  Inputs:   T230
  Outputs:  scripts/ui/training_panel.gd（class_name TrainingPanel）
            scenes/ui/training_panel.tscn
            - 上半：可训练单位列表（卡片：图标/成本/时间）
            - 下半：当前队列（最多 5 卡，倒计时 + 取消按钮 + 人口阻塞标记）
            - 监听 training_enqueued / training_completed / training_blocked_by_pop
            tests/unit/test_training_panel.gd（10+ case）
  Depends:  T230
  Effort:   8-10 小时
  Skills:   [frontend-ui-ux]
  Category: visual-engineering

T240  BaseCampScene + 8×8 网格 + 摄像机
  Owner:    Gameplay Engineer
  Inputs:   T220, T222, T223, T231
  Outputs:  scripts/base/base_camp_scene.gd（class_name BaseCampScene）
            scenes/base/base_camp_scene.tscn
            - 8×8 网格 + 12 个预设槽位（hold×1, farm×6, gold_mine×3, lumber_mill×3,
              barracks×1, altar×1, arcane_sanctum×1, general_store×1, research_lab×1）
              注：实际槽位数 18，含未解锁的"灰色占位"
            - 摄像机：拖拽平移（Camera2D + InputEventScreenDrag）+ 滚轮/双指缩放（0.5x-2x）
            - 单击空槽 → BuildMenu(slot_id)
            - 单击建好的建筑 → BuildingDetailPanel
            - 兵营/圣所/祭坛点击 → TrainingPanel
            - 顶部挂 BaseHudTopBar
            tests/integration/test_base_camp_scene.gd（5+ case：场景加载/点击路由/摄像机边界）
  Depends:  T211, T220, T222, T223, T231
  Effort:   14-18 小时
  Skills:   [frontend-ui-ux]
  Category: visual-engineering
  Notes:    布局严格按 GDD §2.1 ASCII 图（军事区左上 / 中央城堡 / 经济区右下 / 服务区下方）。
            槽位通过 Marker2D 节点放在 .tscn 中，BaseCampScene._ready 时遍历挂 BuildingNode。
```

### M2.5 科技 + 商店（W9 后半）

```
T250  TechManager Autoload + 5 个 T1 科技
  Owner:    Gameplay Engineer + Designer
  Inputs:   现有 scripts/tech/tech_data.gd + GDD 04-tech-tree
  Outputs:  scripts/tech/tech_manager.gd（class_name TechManager, autoload）
            - enqueue_research(tech_id) -> Result（校验前置/资源/研究所等级）
            - tick(delta) / settle_offline(elapsed)
            - apply_tech_effect(tech_id) → 对单位/建筑加 modifier
            - is_unit_unlocked(unit_id) -> bool
            resources/tech/human/{
              t1_iron_weapons,         # 兵种攻击 +10%
              t1_steel_armor,          # 兵种护甲 +2
              t1_advanced_archery,     # 弓箭手射程 +1
              t1_priest_training,      # 解锁 h3 牧师在魔法圣所
              t1_arcane_studies        # 解锁 h4 女巫在魔法圣所
            }.tres × 5
            scripts/gen_tech_t1.py（可复用生成器）
            project.godot 注册 autoload
            tests/unit/test_tech_manager.gd（15+ case：前置/科技效果/解锁单位）
            tests/unit/test_human_tech.gd（5 个 .tres 加载验证）
  Depends:  T210, T221（研究所建筑数据来自 T201）
  Effort:   10-14 小时
  Skills:   []
  Category: deep
  Notes:    Tech effect 系统简化版：tech_data.gd 加 modifiers: Dict
            （e.g. {"unit_attack_pct": 0.10}），战斗系统读取并应用。
            完整 Tech effect 重构留 M4。

T251  科技树 UI
  Owner:    UI Designer
  Inputs:   T250
  Outputs:  scripts/ui/tech_tree_panel.gd（class_name TechTreePanel）
            scenes/ui/tech_tree_panel.tscn
            - 树状视图（5 节点扁平布局，前置箭头）
            - 节点状态：可研究 / 研究中 / 已完成 / 锁定
            - 单击 → 弹研究确认（成本/时间/效果）
            tests/unit/test_tech_tree_panel.gd（8+ case）
  Depends:  T250
  Effort:   8-10 小时
  Skills:   [frontend-ui-ux]
  Category: visual-engineering

T260  商店 UI + 5-10 件占位道具
  Owner:    UI Designer + Designer
  Inputs:   现有 scripts/economy/item_data.gd + T210
  Outputs:  scripts/ui/shop_panel.gd（class_name ShopPanel）
            scenes/ui/shop_panel.tscn
            resources/items/{healing_potion, wood_pack_small, gold_pack_small,
              construction_speedup_5min, training_speedup_5min, ...}.tres × 5-10
            - 列表 Card 布局，单击购买 → 资源消耗 + 道具入库占位
            - 真正的道具效果（加速符等）M5 接通；MVP 仅消耗资源 + emit item_purchased
            tests/unit/test_shop_panel.gd（8+ case）
  Depends:  T210
  Effort:   6-8 小时
  Skills:   [frontend-ui-ux]
  Category: visual-engineering
  Notes:    道具背包 v1.0 不做完整 UI；商店购买后存到 GameState.inventory: Dict 即可。
```

### M2.6 队列状态栏 + 集成（W10 前半）

```
T270  底部队列状态栏（建造/训练/研究 倒计时 + 红点）
  Owner:    UI Designer
  Inputs:   T221, T230, T250
  Outputs:  scripts/ui/queue_status_bar.gd（class_name QueueStatusBar）
            scenes/ui/queue_status_bar.tscn
            - 3 段：建造 / 训练 / 研究
            - 每段显示当前 in-progress job 进度条 + 倒计时 + 完成红点
            - 点击 → 跳转对应 UI 面板
            - 监听 construction_progress / training_completed / research_completed
            tests/unit/test_queue_status_bar.gd（10+ case）
  Depends:  T221, T230, T250
  Effort:   8-10 小时
  Skills:   [frontend-ui-ux]
  Category: visual-engineering

T271  存档系统扩展（offline_baseline_unix + active_queues）
  Owner:    Lead Architect
  Inputs:   T210, T221, T230, T250
  Outputs:  scripts/core/save_manager.gd: SAVE_FORMAT_VERSION → "0.0.2"
            scripts/core/game_state.gd: 增加 offline_baseline_unix + active_queues 字段
              + 序列化 + 反序列化
            scripts/economy/offline_settler.gd（class_name OfflineSettler, RefCounted）
              - settle_all(elapsed_sec) → Summary
                调用 ResourceManager / BuildingManager / ProductionManager / TechManager
              - 各 Manager 提供 to_dict/from_dict
            game_state.from_dict 后自动调用 OfflineSettler
            scenes/ui/offline_summary_modal.tscn（玩家看到结算摘要：金+X / 木+Y / N 个建筑完工）
            tests/unit/test_offline_settler.gd（10+ case：≤8h / 跨 8h 截断 / 队列追平 / 仓库满）
            tests/integration/test_save_load_roundtrip.gd（5+ case：完整 base 状态保存→重启→恢复）
  Depends:  T210, T221, T230, T250
  Effort:   8-12 小时
  Skills:   []
  Category: deep
  Notes:    8 小时上限 = 28800 秒，硬编码常量 OFFLINE_CAP_SEC（M5 月卡可扩 12h）。

T272  大本营 ↔ 战斗 集成
  Owner:    Gameplay Engineer
  Inputs:   T240 + 现有 BattleScene（M1）
  Outputs:  scripts/ui/main_menu.gd 改造：
              - 主菜单加 "进入大本营" 按钮
              - 大本营内 "出征" 按钮 → 暂时跳现有 SQUAD_PRESETS 进战斗
              - 战斗结束（battle_ended 信号） → 回到 BaseCampScene + 战利品入仓
            tests/integration/test_base_to_battle_flow.gd（3+ case：进出循环 / 资源结算）
  Depends:  T240
  Effort:   4-6 小时
  Skills:   []
  Category: unspecified-low
  Notes:    M3 才做完整大地图 → 大本营 → 出征链；M2 仅做最简打通。
```

### M2.7 平衡 + Quality Gate（W10 后半）

```
T280  数值平衡 v1（前 1 小时 + 5 小时游戏曲线）
  Owner:    Gameplay Designer + 你（监理）
  Inputs:   全部 M2 + GDD §2.5 成长曲线
  Outputs:  docs/02-base-camp/balance-v1-notes.md
              - 实测 5 小时游戏录屏（每 30 分钟一次截图）
              - 资源/人口/建造时间观察记录
              - 调整提案 + 调整后再实测
            resources/buildings/human/*.tres + resources/tech/human/*.tres 调整 commit
  Depends:  T270, T271, T272
  Effort:   12-20 小时
  Skills:   [review-work]
  Category: artistry
  Acceptance:
    - **3 分钟内完成第一次训练 + 第一场战斗**（含 M1 BattleScene）
    - **20 分钟内能升级到城堡 Lv.3**
    - **45 分钟内能解锁科技树**（研究所建好 + 进 1 项研究）
    - 玩家任何时候都有 ≥1 件可做的事（不会卡死）
    - 8 小时离线 ≈ 1 次升级所需资源（±20%）
  ⚠️ Note: 时间数比 milestones.md 原稿 5/30/60 更紧凑，是用户 2026-05-08
            决策：强化多巴胺反馈密度。需在 T280 调优阶段把
            初始建筑/科技耗时下调（农场 Lv1 60s→30s, 城堡 Lv2 5min→3min,
            研究所 Lv1 资源 1000金→500金 等）。具体调整在 T280 实测。

T290  M2 Quality Gate 验收
  Owner:    QA Engineer + 你
  Inputs:   T280 + 全部 M2
  Outputs:  docs/02-base-camp/m2-quality-gate-report.md
            - 5 道质量门评估表（功能/经济/UX/稳定/性能）
            - 1 小时压力测试录屏
            - 切后台 30 分钟回来验证
            - 数据：FPS / 内存 / APK 大小
  Depends:  T280
  Effort:   6-8 小时
  Skills:   [review-work]
  Category: deep
```

---

## 5. 依赖图与关键路径

```
W7:  T200 → T201 → T202        (数据底座)
              ↓
              T210 → T211      (经济 + HUD)
W8:           ↓
              T220 → T221 → T222 → T223  (建筑 + 队列 + 菜单)
W9:           ↓                   ↓
              T230 → T231         (训练队列)
                  ↓
                  T240            (BaseCampScene 集成)
                  ↓
                  T250 → T251     (科技)
                  ↓
                  T260            (商店)
W10:              ↓
                  T270 → T271 → T272  (队列栏 + 存档 + 战斗集成)
                            ↓
                            T280 → T290  (平衡 + QG)
```

**关键路径关键节点**（任一延期=整体延期）：
- T210（ResourceManager）：所有经济功能依赖
- T221（BuildingManager）：所有建造/升级 UI 依赖
- T240（BaseCampScene）：所有 UI 整合点
- T271（OfflineSettler）：M2 经济门核心
- T280（数值平衡）：决定能否过 M2 Quality Gate

**总工时**：
| 类别 | 工时下限 | 工时上限 |
|---|---|---|
| 数据 + Resource | 8 | 10 |
| 后端 Manager × 4 | 46 | 62 |
| UI × 8 | 60 | 76 |
| 集成 + 存档 | 12 | 18 |
| 平衡 + QG | 18 | 28 |
| **合计** | **144** | **194** |

与 task-backlog 原 M2 估算（180-260h）一致 ✓

---

## 6. 验收标准（Quality Gate）

> 沿用 `milestones.md` §M2 的 5 道质量门，本节做**可验证、可量化、可执行**化。

### 6.1 功能门（Definition of Done）

| # | 条目 | 验证方式 | 通过标准 |
|---|---|---|---|
| F1 | 9 座建筑都能建造+升级到上限 | GUT 集成测试 + 手测录屏 | 100% 建筑可推到 max_level |
| F2 | 兵种能训练并出现在结果中 | 训练 4 个 h1 squires → 进 BattleScene 验证 | 队列 → BattleScene 可视 |
| F3 | 科技研究后效果生效 | 研究 t1_iron_weapons → 同兵种伤害 +10% | 代码断言 + 战斗实测 |
| F4 | 离线产出正确（关闭 30 分钟） | 关游戏 30 min → 重开看资源 | 金/木 ≈ 30/60 × rate × upkeep_mod ±5% |
| F5 | 存档能在重启后恢复 | 重启 godot → 进 BaseCampScene | 建筑/队列/资源 100% 一致 |
| F6 | 队列槽位随城堡升级解锁 | 城堡 Lv1→3→5 | 1→2→3 队 |
| F7 | 取消建造退款 50% | 取消进度 30% 的 job | 资源 +cost×0.5 |
| F8 | 食物压力正确触发 | 训练超过 50/80 人口 | 金矿 -25%/-50% 显示 + EventBus emit |

### 6.2 经济门（M2 最关键，**用户 2026-05-08 决策：紧凑节奏**）

| # | 条目 | 验证方式 | 通过标准 |
|---|---|---|---|
| E1 | **3 分钟**内首次训练 + 战斗 | 新存档实测 | 含教程指引 ≤ 3 min |
| E2 | **20 分钟**内城堡 Lv.3 | 新存档实测 | ≤ 20 min |
| E3 | **45 分钟**内解锁科技树 | 新存档实测 | ≤ 45 min |
| E4 | 资源不卡死 | 5 小时盲测 | 任何时刻有 ≥1 件可做（建造/训练/研究） |
| E5 | 8 小时离线 ≈ 1 次升级 | 设系统时间 +8h 后 load | 资源够升 1 个建筑 ±20% |
| E6 | 食物压力强度合理 | 50/80 阈值实测 | 玩家感受到压力但不"必须" |

> 注：E1-E3 比 milestones.md 原文档（5/30/60 min）更紧凑，是用户决策强化早期反馈密度。
> 需在 T280 调优时把建筑初始耗时整体下调约 30-40%（数值在 T280 实测确定）。

### 6.3 UX 门

| # | 条目 | 验证方式 | 通过标准 |
|---|---|---|---|
| U1 | 主界面 3 秒找到所有功能 | 自测 | 9 座建筑+顶栏+底栏全部可达 |
| U2 | 升级所需资源一目了然 | 升级面板设计 | 红色高亮缺哪种资源 |
| U3 | 红点提示精准 | 完成事件实测 | 无误报 + 无遗漏 |
| U4 | 操作目标 ≥ 44pt（移动端 GDD §1.5 原则 1） | UI 设计审查 | 100% 可点击元素 ≥ 44pt |
| U5 | 单手可玩（竖屏） | 在真机上单手实测 | 拇指可达全部按钮 |

### 6.4 稳定门

| # | 条目 | 验证方式 | 通过标准 |
|---|---|---|---|
| S1 | 切后台 30 min 恢复 | 真机 home + 30 min 后切回 | 队列状态 + 资源正确 |
| S2 | 连续 1 小时游戏不卡顿 | 持续游戏 60 min | FPS ≥ 30 + 无明显卡顿 |
| S3 | 1 小时无崩溃 / 无 push_error | 持续游戏 + 控制台监控 | 0 crash / 0 push_error |
| S4 | 内存 < 600 MB | Godot Profiler | 峰值 < 600 MB |
| S5 | 存档损坏不丢档 | 故意写入半个 JSON | 优雅 fail + 提示 + 不卡住 |

### 6.5 性能门

| # | 条目 | 验证方式 | 通过标准 |
|---|---|---|---|
| P1 | BaseCampScene 启动 < 2s | 真机冷启动 | < 2s |
| P2 | 大本营 ↔ 战斗切换 < 3s | 真机实测 | < 3s |
| P3 | APK 大小未爆增 | 对比 M1 末 APK | ≤ +20% |
| P4 | 单元测试通过率 100% | GUT run all | 0 fail |
| P5 | 总测试数 ≥ 700（M1 末 520 + M2 增量 ≥ 180） | wc -l tests/ | ≥ 700 |

---

## 7. 风险登记

| # | 风险 | 概率 | 影响 | 缓解措施 |
|---|---|---|---|---|
| R1 | Autoload 数量增加导致启动慢 | 中 | 中 | 各 Manager 的 _ready 仅注册 signal，重活 lazy 化 |
| R2 | 离线追平算错（边界 case） | 中 | 高 | T271 单测覆盖 ≥10 case + 集成测试  |
| R3 | 数值曲线不平衡，前 1 小时卡死 | 高 | 高 | T280 预留 12-20h 调优 + 5h 盲测 |
| R4 | UI 在小屏 Android 上挤爆 | 中 | 中 | T211/T222/T223 在 720×1280 真机验收 |
| R5 | 存档版本升级破坏 M0/M1 测试存档 | 低 | 低 | 开发期，无玩家存档；删 user://saves 即可 |
| R6 | 占位美术风格与 M1 不一致 | 中 | 低 | T220 用统一 prompt（参考 art-prompt-library.md），M5 重做 |
| R7 | EventBus 信号风暴（产出 tick 高频 emit） | 中 | 中 | resource_changed 节流到 1Hz + dirty flag |
| R8 | 训练队列在人口阻塞时丢失 job | 中 | 中 | blocked_by_pop 标志 + 不出队，单测覆盖 |

---

## 8. 委派计划（Sisyphus 模式）

> **本节定义"我作为制作人助手如何派活"**。每个 T### 都标注了 Owner / Skill / Category，使用方式：

| 任务类型 | 委派方式 |
|---|---|
| 数据/简单逻辑（T200, T201, T202, T260） | `category="quick"` 或 `unspecified-low` |
| 后端 Manager（T210, T221, T230, T250, T271） | `category="deep"` 或 `ultrabrain` |
| UI 全部（T211, T220, T222, T223, T231, T240, T251, T260, T270） | `category="visual-engineering" + load_skills=["frontend-ui-ux"]` |
| 占位美术（T220 sprite） | `load_skills=["animal-mediakit"]` |
| 平衡调优（T280） | `category="artistry" + load_skills=["review-work"]` |
| Quality Gate 验收（T290） | `category="deep" + load_skills=["review-work"]` + 我亲自跑录屏 |

**强制要求每个 task() 委派必须包含**：
1. TASK / EXPECTED OUTCOME / REQUIRED TOOLS / MUST DO / MUST NOT DO / CONTEXT
2. 验收 Acceptance（≥ 3 条可执行的 GUT 测试或手测断言）
3. 输出物列表（与本文档 §4 的 Outputs 一致）

---

## 9. 我的"开工 Checklist"（用户审阅本文档后）

实施开始前必须完成：
- [ ] 用户批准本文档
- [ ] 用户确认 §1.3 范围裁剪（9 座建筑而非 12 座）
- [ ] 用户确认 §1.2 推迟项（钻石加速 / 仓库 / 铁匠铺 / 防御塔）
- [ ] 用户确认 §6 验收标准（特别是经济门 E1-E3 的具体时间数）
- [ ] Momus 评审通过本文档（计划评审）

实施第一日开工：
- [ ] 创建 `git checkout -b m2-base-camp`
- [ ] todowrite 把 T200-T290 全部入清单
- [ ] T200 + T202 并行起跑（互不依赖）

---

## 10. 自我审阅 - 潜在风险与未决问题

> 在 Momus 评审输出不可用的情况下，Sisyphus 自行做了一次批判性审阅。
> 以下是发现的潜在 gap 与未决问题，**用户在开工前应明确决策或确认接受风险**。

### 10.1 潜在 gap（开工前应确认）

| # | gap | 描述 | 建议处理 |
|---|---|---|---|
| G1 | **新手引导未列入 M2** | 经济门 E1（3 min 首训）暗含"含教程指引"前提，但 milestones 把引导推到 M4（T450-T454）。无引导玩家 3 min 内能完成首训吗？ | **决策**：M2 给 T280 加 1-2 个最简引导提示（"点击空地建兵营"等悬浮箭头），不写完整教程系统。M4 完整重做。 |
| G2 | **战斗结束→资源入仓的具体规则未定** | T272 写"战利品入仓"，但战利品计算公式（杀敌数×N？怪物等级×M？）未在本文档锁定 | **决策**：M2 仅做"固定胜利奖励 100 金 + 50 木"占位（写在 BattleScene 配置）。完整战利品系统 M3+M4 接通。 |
| G3 | **英雄祭坛召唤英雄的成本/时间未在 GDD 锁定** | GDD §2.3 仅说"首个英雄免费"，但英雄重生时间/费用未具体化 | **决策**：M2 仅做"召唤圣骑士（免费，5 人口）"按钮，复活机制留 M3。 |
| G4 | **离线追平 8 小时上限的"开始计时点"** | 玩家关游戏的瞬间是 baseline，还是最后一次 autosave？时差可达 60s | **决策**：用最后 autosave 时刻（已记录在 save 文件 `timestamp` 字段），简单且可重现。 |
| G5 | **取消建造退款 50% 是否含已经过的时间？** | 玩家造了 80% 时取消，退 50% 全成本 还是 50% × (1 - 0.8) = 10%？ | **决策**：固定 50% 全成本（COC 标准），简单不需暗算。在 §3.2 ConstructionJob 加注释。 |
| G6 | **TimeManager 暂停期间的 paused_sec 累积逻辑** | §3.2 写了字段但没说明谁负责更新 | **决策**：BuildingManager 监听 TimeManager 的 paused/resumed 信号，在 pause 时记录开始时刻，resume 时累加到所有 in-progress jobs。T221 单测覆盖。 |
| G7 | **建筑数量上限（max_instances）的 UI 反馈** | §3.1 加了 max_instances，但当玩家想造第 4 个金矿时 UI 怎么提示？ | **决策**：BuildMenu 中变灰 + tooltip "已达上限 3/3"。T222 实施。 |
| G8 | **食物压力对训练时间是否有影响？** | GDD 只说影响金矿产出 -25%/-50%，没说影响训练 | **决策**：仅影响金矿+伐木场产出，不影响训练（保持简单）。 |

### 10.2 实施过程中需要警惕的"AI Slop 倾向"

基于 M1 实施经验：
- **不要**给所有建筑做 ConstructionJob 子类（统一一个 RefCounted 即可）
- **不要**把 4 个 Manager 全部挂大量计算到 `_process(delta)` 里（用 timer + 节流 + dirty flag）
- **不要**为占位美术写大量风格匹配代码（M5 反正全替换）
- **不要**给离线追平做"模拟 60 帧/秒推进"实现（一次性数学结算即可）

### 10.3 应该但本文档未深入的内容（接受风险）

- ❓ **建筑被拆除的资源退款** - GDD 未提，本文档未含，假设"建筑不可拆除"；如玩家反馈强烈 v1.x 加。
- ❓ **多个建筑同时升级到城堡 Lv3 时队列槽位的解锁先后** - 边界 case，T221 实施时按 EventBus 触发顺序处理即可。
- ❓ **HUD 钻石资源** - 本文档显示但不可获取（v1.0 商业化 M5 才接通）。

---

## 11. 文档变更日志

| 版本 | 日期 | 变更 |
|---|---|---|
| v0.1 | 2026-05-08 | 首版。Sisyphus 起草。 |
| v0.2 | 2026-05-08 | 用户决策应用：(1) 经济门 E1-E3 收紧到 3/20/45 分钟（原 5/30/60）；(2) 9 座建筑范围确认；(3) 占位美术走 AI 生成 64×64；(4) 旧存档不写迁移代码，直接破坏。 |
| v0.3 | 2026-05-08 | Sisyphus 自我审阅：补 §10 自我审阅章节，列 G1-G8 潜在 gap 与建议决策；标注 AI slop 倾向警惕项。 |

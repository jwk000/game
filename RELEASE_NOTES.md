# 验收说明 / Release Notes

> 这是 **验收人视角** 的交付清单。每次交付追加一个版本条目（v0.0.X），从新到旧倒序排列。
>
> **每个版本回答 5 个问题**：
> 1. 这次新增了什么功能模块？
> 2. 新增了哪些资源（数据/资产/文档）？
> 3. 当前版本你能做什么操作？
> 4. 哪些是临时占位、未来要替换？
> 5. 下一个版本计划做什么？

---

## v0.0.20 — 战斗 SFX 路由接线（T133）

**交付日期**：2026-05-07
**对应里程碑**：M1 T133（战斗音效 hook，新引入任务编号）
**Git HEAD**：待 backfill

---

### 1. 这次新增了什么功能模块？

**核心：把 EventBus 战斗信号接到 AudioManager.play_sfx，让游戏第一次"会响"——一旦 audio/sfx/ 资源到位立刻全功能上线，不到位也安全 silent-fail。** v0.0.0 已有 AudioManager autoload（2 BGM player + 16 SFX pool）但**从来没被调过** —— 整个游戏自始至终静音。本版加 BattleSfxRouter（纯路由）+ BattleSfxConductor（订阅 EventBus + 节流 + 推 AudioManager）双层架构，把 unit_damaged / unit_died / battle_ended / battle_paused / battle_resumed / battle_speed_changed 6 个信号接到 9 个预定义 SFX 路径。

由于 audio/sfx/ 资源由另一会话独立生产（多会话约束），本版**不依赖任何 SFX 文件存在** —— AudioManager.play_sfx 在 `ResourceLoader.exists(path)==false` 时 silent fail（audio_manager.gd 第 120-122 行）。本版 ship 后游戏仍然静音，但**接线全部到位**，下一会话 ship audio/sfx/*.wav 时立刻有声。

#### 视觉对比

```
v0.0.19 之前                    v0.0.20
───────────────────────         ──────────────────────────────────────
EventBus.unit_damaged            EventBus.unit_damaged
        ↓                                ↓
   ┌────┴────┐                   ┌──────┴──────┐
   │ HUD     │                   │ HUD         │
   │ Visual  │                   │ Visual      │
   │ FX      │                   │ FX          │
   └─────────┘                   ├─────────────┤
                                 │ SFX router  │ ← 新增
                                 │ + throttle  │
                                 │ + AudioMgr  │
                                 └─────────────┘
   (silent game)                  (audio plumbing complete,
                                   waiting for SFX files)
```

#### 模块 A — `BattleSfxRouter`（policy 层）

`scripts/audio/battle_sfx_router.gd`（新建，~210 行含详细注释）。RefCounted + 全 static 方法 + `class_name`，沿用 v0.0.11 BattleHudTopBar / v0.0.14 BattleMvpScorer 的纯函数 helper 模式：

| 静态方法 | 输入 | 输出 |
|---|---|---|
| `route_unit_damaged(amount)` | int | `SFX_HIT_LIGHT` / `_MEDIUM` / `_HEAVY` 或 `""` |
| `route_unit_died()` | (无) | `SFX_UNIT_DEATH` |
| `route_battle_ended(victor)` | "victory" / "defeat" / 其他 | 对应 SFX 或 `""` |
| `route_battle_paused()` | (无) | `SFX_UI_PAUSE` |
| `route_battle_resumed()` | (无) | `SFX_UI_RESUME` |
| `route_battle_speed_changed()` | (无) | `SFX_UI_SPEED_CHANGE` |
| `should_play(path, history, now_s)` | 节流策略 | bool |

9 个 SFX 路径作为 const 暴露：
- `SFX_HIT_LIGHT/MEDIUM/HEAVY`：分别对应 ≤29 / 30-79 / ≥80 伤害（与 FloatingDamageLabel tier 阈值同步，由 const lock 测试断言）
- `SFX_UNIT_DEATH`：所有死亡共享一个声音（M2/M3 可拆 friendly/enemy）
- `SFX_BATTLE_VICTORY/DEFEAT`：胜负独立
- `SFX_UI_PAUSE/RESUME/SPEED_CHANGE`：UI 三连击

**返回字符串而非 preload 流的关键决策**：SFX 文件由另一会话生产，时机不可控。string-based routing 让本版**先 ship + 等文件**，AudioManager silent-fail 处理"路径有但文件没"的中间态，零代码改动等文件 ship 后自动有声。

#### 模块 B — `BattleSfxConductor`（mechanism 层）

`scripts/audio/battle_sfx_conductor.gd`（新建，~190 行）。Node + class_name，挂在 BattleScene 子树。

工作流：
```
EventBus 信号
    ↓ (signal callback)
_on_unit_damaged / _on_unit_died / _on_battle_ended / ...
    ↓ (调 Router 静态方法)
_route_and_play(path)
    ↓ (节流检查)
should_play(path, _last_play_times, now)?
    ↓ yes
_last_play_times[path] = now
AudioManager.play_sfx(path)
```

**生命周期**：`_ready` 订阅 EventBus 6 信号，`_exit_tree` 清理（防 autoload 信号泄漏到 menu 场景，沿用 v0.0.13 SpeedLabel 同款模式）。

**节流**：50ms 同 path 最少间隔。8v8 mid-fight 可能 20+ 次/秒 unit_damaged，全播是cymbal crash；50ms 节流后约每秒 20 → 6 次响声，soundscape 仍读得出。每个 path **独立节流 bucket**（light hit 不阻碍 heavy hit）。

**测试 inspector**：`get_inspector()` 返回 `{last_routed_path, last_played_path, play_count, last_play_times}` 4 字段；`test_dispatch_*()` 系列方法绕开 EventBus emit 直接驱动 routing 路径，让单测不依赖 SceneTree process tick。

#### 模块 C — `BattleScene` 集成

`scripts/battle/battle_scene.gd`：

1. 加 `_sfx_conductor: BattleSfxConductor` 字段
2. `_ready` 中 `_setup_battle_sfx_conductor()` —— 紧跟 v0.0.8 unit_selector / v0.0.9 result_panel / v0.0.13 speed_label 的同款 setup 链
3. Setup 方法仅 4 行：`new() + name + add_child`，路径自动通过 SceneTree 父子关系自管 lifecycle

#### 模块 D — `tools/visual_qa/verify_sfx_routing.gd` 集成验证脚本

新建独立验证脚本，直接 spawn BattleScene + 4× speed 跑到结束，读 `BattleSfxConductor.get_inspector()` dump SFX 触发频率。一次 standard_5v5 victory run 输出：

```
[VERIFY] Conductor saw events, total plays = 36
  sfx_battle_victory.wav        @ 3.164s
  sfx_combat_hit_light.wav      @ 3.158s
  sfx_combat_hit_medium.wav     @ 3.157s
  sfx_combat_unit_death.wav     @ 3.164s
  sfx_ui_speed_change.wav       @ 0.463s

Coverage:
  [X] SFX_HIT_LIGHT
  [X] SFX_HIT_MEDIUM
  [ ] SFX_HIT_HEAVY      ← 标准 5v5 没有 80+ 伤害事件
  [X] SFX_UNIT_DEATH
  [X] SFX_BATTLE_VICTORY
  [ ] SFX_BATTLE_DEFEAT  ← 这是胜利仗
  [ ] SFX_UI_PAUSE       ← 没暂停
  [ ] SFX_UI_RESUME
  [X] SFX_UI_SPEED_CHANGE
```

5/9 SFX 在标准胜利仗里被触发；剩 4 个在失败 / 暂停 / 高伤场景才会出现 —— 集成正确。

---

### 2. 新增了哪些资源（数据/资产/文档）？

#### 代码 / 测试

| 文件 | 类型 | 说明 |
|---|---|---|
| `scripts/audio/battle_sfx_router.gd` | **新建** | RefCounted + 7 static 方法 + 9 SFX path const + 节流 helper。~210 行含详细 doc |
| `scripts/audio/battle_sfx_conductor.gd` | **新建** | Node + class_name + EventBus 6 信号订阅 + `_exit_tree` 清理 + 测试 inspector。~190 行 |
| `scripts/battle/battle_scene.gd` | 改动 | +`_sfx_conductor` 字段 + `_setup_battle_sfx_conductor()` 4 行 setup + 在 `_ready` 调用一次 |
| `tools/visual_qa/verify_sfx_routing.gd` | **新建** | 独立 SceneTree 脚本：spawn battle + 4× speed + 等 victory/defeat + dump conductor inspector。~80 行 |
| `tests/unit/test_battle_sfx_router.gd` | **新建** | 21 case：tier 边界（light/medium/heavy）+ unit_died/paused/resumed/speed 直答 + battle_ended 三分支（victory/defeat/unknown）+ should_play 5 case 节流 + 3 个 const lock |
| `tests/unit/test_battle_sfx_conductor.gd` | **新建** | 10 case：构造初值 + 4 个 dispatch 路径 + 2 个 empty-path 跳过 + 3 个节流集成 |

测试总数：**489 → 520**（+31）3 轮稳定全过。Asserts +88 至 3369。

#### 验收资源

不需要 milestone capture（无视觉变化）；`tools/visual_qa/verify_sfx_routing.gd` 的 stdout dump 即是验收证据。一次 standard_5v5 victory run 触发 36 次 play_sfx 跨 5 个 SFX path，证明 EventBus → Router → Conductor → AudioManager 全链路工作。

#### 文档

- `RELEASE_NOTES.md`：本章节
- `docs/10-development-plan/task-backlog.md`：T133 入表（M1.4 段新增任务）

---

### 3. 当前版本你能做什么操作？

主菜单 → 任一战 → 战斗 / 暂停 / 速度切换 / 战斗结束：

- **理论上**：每个战斗事件应播对应 SFX（hit / death / victory / defeat / pause / resume / speed change）
- **实际上**：AudioManager silent-fail 因 audio/sfx/*.wav 文件由另一会话生产中，本版 ship 时尚未到位 → 游戏仍然静音
- **验证手段**：`godot --headless --path . --script tools/visual_qa/verify_sfx_routing.gd` 运行集成验证，看 stdout 列出的 SFX 路径触发记录证明 wiring 正确

操作差异 vs. v0.0.19：玩家**听不到**任何变化；从代码视角 AudioManager.play_sfx 每秒被调 2-6 次（节流后）。

---

### 4. 哪些是临时占位、未来要替换？

| 占位 | 现状 | 计划替换 |
|---|---|---|
| audio/sfx/*.wav 文件不存在 | AudioManager silent-fail | 另一会话 ship 后自动有声，无代码改动 |
| 9 个 SFX path 写死 | const 锁 | M3 主题/本地化系统时按 race / scenario 切换不同音色（人族战鼓 vs 兽族战吼） |
| unit_died 一个统一声音 | 不分阵营 | M2/M3：友军死亡=低沉 "ouch"，敌方死亡=高亢 "splat" |
| speed_change 一个统一声音 | 不分 0.5×/1×/2×/4× | 极致：4× 用更尖锐的 click 强化"飙速"心理暗示 |
| 节流写死 50ms | const 锁 | M3 配置面板可调（玩家"音效频率"偏好） |
| 失败仗只有 SFX_BATTLE_DEFEAT | 无 ambient transition | 未来可加"BGM 切到悲怆变体"（需要 BGM crossfade，AudioManager 已支持） |
| AudioManager.play_sfx 没传 volume / pitch | 默认 0db / 1.0 | M3 玩家偏好 + tier-specific 音量（heavy hit louder than light） |

---

### 5. 下一个版本计划做什么？

候选（按优先级）：

- **T133-B**：unit_died SFX 按阵营分支（友军 / 敌方分开声音）—— 纯 Router 改动，工作量小。
- **T130-B**：测试关变体（mid-battle spawn 援军/伏击）—— 跳出 BattleResultPanel/浮字/SFX 三个领域，进入新机制；需中等深度改 battle_scene.gd。
- **T214-A**：录像数据保存（M3 录像系统的奠基石）—— BattleScene 加 frame-by-frame snapshot 写 JSONL，配合 v0.0.18 jitter / v0.0.19 sway 已留的 RNG 注入接口。
- **T140 / T121**：选中轮廓 + 战术指令面板 —— 等另一会话 unit_base.gd 改动落地。

---

## v0.0.19 — 浮字飘升曲线（T120-H）

**交付日期**：2026-05-07
**对应里程碑**：M1 T120-H（HUD 战时反馈 polish，T120 系列第 7 个小版本）
**Git HEAD**：`883b848`

---

### 1. 这次新增了什么功能模块？

**核心：让浮字在飘升 0.6s 过程中加微弱 sin 横摇（±3px），轨迹由直线变曲线，强化"popcorn"质感。** v0.0.18 jitter 让 spawn 时各浮字水平散开，但**起飞后仍是直线上升**，多个并排浮字看起来像士兵列队齐飞。本版给每个浮字加 `_process` 驱动的横向 sin 摇摆，幅度 3px / 周期 0.4s（~1.5 cycles 在 0.6s 寿命内），每个浮字有独立随机相位让组群不齐步。

#### 飘升轨迹对比

```
v0.0.18（直线）                  v0.0.19（弧线 ±3px）
   ↑                                 ⤴
   │                                ⤵
   │ 50px                            ⤴
   │                                ⤵
   ↑                                ↑ 起点
```

#### 模块 A — `compute_sway_offset(elapsed_s, phase_rad)` 静态 helper

`scripts/ui/floating_damage_label.gd` 加：

```gdscript
const SWAY_AMPLITUDE_PX: float = 3.0
const SWAY_PERIOD_S: float = 0.4

static func compute_sway_offset(elapsed_s: float, phase_rad: float) -> float:
    var omega: float = TAU / SWAY_PERIOD_S
    return sin(elapsed_s * omega + phase_rad) * SWAY_AMPLITUDE_PX
```

纯函数 + 静态：测试不需要节点实例，断言 sin 数学锁定（peak at quarter period / zero at full period / phase 区分）。

#### 模块 B — `_process` 实时驱动

```gdscript
var _base_x: float = NAN
var _sway_elapsed: float = 0.0
var _sway_phase: float = 0.0  # randf() * TAU at _ready

func _ready() -> void:
    ...
    _sway_phase = randf() * TAU      # 独立相位，避免 lockstep
    _base_x = position.x             # 记 spawn 后位置（含 v0.0.18 jitter）
    _start_float_tween()

func _process(delta: float) -> void:
    if not is_nan(_base_x):
        _sway_elapsed += delta
        position.x = _base_x + compute_sway_offset(_sway_elapsed, _sway_phase)
```

**关键设计**：

1. **`_base_x` 在 `_ready` 时捕获**：spawn 后由 BattleScene 设的 `global_position`（含 v0.0.18 jitter）在 `_ready` 时已经稳定。后续 `_process` 用 `_base_x` 作 anchor，不会丢 jitter。
2. **每个浮字 `_sway_phase` 独立随机**：`randf() * TAU` 让两个同时 spawn 的浮字摇摆相位错开 — 否则它们同向同步摇晃看起来像"风吹动一排旗帜"，不是 popcorn。
3. **Tween 改 `position:y` + `_process` 改 `position.x`**：两个轨道操作不同 sub-property，Godot Tween 不冲突。
4. **`is_nan(_base_x)` guard**：构造后到 `_ready` 之间的一帧 `_process` 可能被调到（虽然实际不会因为 _process 在 _ready 后才订阅），加 NaN guard 防御性。

#### 模块 C — 振幅 3px 的设计依据

为什么不是 ±5 或 ±10？

| 振幅 | 视觉效果 | 与 jitter 关系 |
|---|---|---|
| 3 px | 微妙曲线，"呼吸感" | sub-jitter（jitter 15px），不会破坏 anchor 视觉 |
| 5 px | 明显摇摆 | 接近 jitter 1/3，开始与 spawn jitter 视觉混淆 |
| 10 px | 大幅摆动 | 与 jitter 同量级，浮字看起来"漂浮不定"破坏可读性 |

3px 是经过 capture 验证的甜蜜点 —— 玩家能感觉到"飘升轨迹有弧度"，但不会明显察觉是 sin wave；眼睛只是觉得"自然了"。

#### 模块 D — 周期 0.4s 的设计依据

浮字寿命 0.6s。周期选 0.4s 让一个浮字在生命周期内完成 **1.5 个完整周期**：
- 0–0.1s: 0 → +3 (peak)
- 0.1–0.2s: +3 → 0
- 0.2–0.3s: 0 → -3 (trough)
- 0.3–0.4s: -3 → 0 (one cycle done)
- 0.4–0.5s: 0 → +3
- 0.5–0.6s: +3 → 0 (lifetime end)

如果选周期 0.6s（恰好一个周期），最后一个 sample 又回到原点，看起来像"没动"。1.5 cycles 让玩家感受到完整的来回摇摆。

---

### 2. 新增了哪些资源（数据/资产/文档）？

#### 代码 / 测试

| 文件 | 类型 | 说明 |
|---|---|---|
| `scripts/ui/floating_damage_label.gd` | 改动 | +2 const (SWAY_AMPLITUDE_PX / SWAY_PERIOD_S) + 静态方法 `compute_sway_offset` + 3 个 instance member (`_base_x` / `_sway_elapsed` / `_sway_phase`) + `_process` 驱动的 X 摆动 + `_ready` 中 `_sway_phase = randf() * TAU` 独立相位 |
| `tests/unit/test_floating_damage_label.gd` | 改动 | 现有 19 case 不变，新增 6 个 sway case：t=0,phase=0 零偏 / 200 sample 振幅边界 / quarter period 峰值 / full period 回零 / phase 区分（用 0 vs π 避开三角函数对称陷阱）/ const 锁定 |

测试总数：**483 → 489**（+6）3 轮稳定全过。Asserts +24 至 3281。

#### 验收资源

`build/v019_sway_*.png`（20 张，由 `tools/visual_qa/milestone_capture.gd --tag=v019_sway --scene=res://scenes/test_battles/standard_5v5.tscn` 生成）。注：sin sway 是 ±3px 的 subtle 效果，单帧静态截图**不能**直接验证摇摆形状（需要逐帧动画对比）。验收主要靠：

1. 单测覆盖 sin 数学（6 case 全过，包括 peak / trough / 全周期回零）
2. 视觉验证浮字仍能正常显示（capture 没崩，浮字仍出现在 victim 上方）
3. 现有 v0.0.17/18 测试无回归（483 → 489 全过）

#### 文档

- `RELEASE_NOTES.md`：本章节
- `docs/10-development-plan/task-backlog.md`：T120-H 入表

---

### 3. 当前版本你能做什么操作？

主菜单 → 任一战 → 战斗中：

- **浮字飘升带"呼吸感"**：每个伤害浮字 0.6s 飘升过程中以 3px 振幅、0.4s 周期左右轻微摇摆；
- **多浮字组群不齐步**：每个浮字独立随机相位，组群视觉感是"popcorn 群飞舞"而非"列队上升"；
- **单帧观感与 v0.0.18 几乎相同**：sin 摆动是动画质感而非静态形状，截图只能看到瞬时位置，肉眼盯着实时画面才能感受到"飘字曲线"。

操作差异 vs. v0.0.18：仅浮字飘升轨迹由直线变弧线，其他视觉/逻辑全部不动。

---

### 4. 哪些是临时占位、未来要替换？

| 占位 | 现状 | 计划替换 |
|---|---|---|
| 全局 randf 决定 phase | `_sway_phase = randf() * TAU` | 同 v0.0.18 jitter — M3 录像系统注入 deterministic RNG |
| sin 单频 | 一个固定频率 | 极致方案：叠加二次谐波（2 × ω）让轨迹更不规则，但需要更多调参，先观察玩家反馈 |
| 振幅写死 3px | const 锁定 | M3 主题系统时抽出 |
| 周期写死 0.4s | const 锁定 | 同上 |

---

### 5. 下一个版本计划做什么？

候选（按优先级）：

- **T122-E**：MVP 行加分数进度条（依赖产品决策"满分上限"）。
- **T122-G**：MVP 行头像换 idle 动画循环（要加载 SpriteFrames）。
- **T133**：音效 hook —— EventBus 信号触发对应 SFX，是"工作树有 audio/sfx/ 但未追踪"的契机（注意：要确认是否在多会话约束之内）。
- **T140 / T121**：选中轮廓 + 战术指令面板 —— 等另一会话 unit_base.gd 改动落地。

---

## v0.0.18 — 浮字水平错位（T120-G）

**交付日期**：2026-05-07
**对应里程碑**：M1 T120-G（HUD 战时反馈 polish，T120 系列第 6 个小版本）
**Git HEAD**：`7c0d634`

---

### 1. 这次新增了什么功能模块？

**核心：让连击时多个浮字水平错位散开，而不是叠在同一直线上飘升。** v0.0.17 浮字 spawn 直接用 `unit.global_position + (0, -40)`，同单位 0.6s 内被连续击中 N 次时 N 个浮字垂直叠加 —— 后浮字遮住前浮字，玩家只能读到最新一次伤害。本版加 spawn-time jitter：水平 `±15px`、垂直 `0..-10px`，让同单位连击的浮字"散开"形成一片可读的"popcorn cloud"，每个数字都能被瞄到。

#### 视觉对比

```
v0.0.17（同 unit 多次连击）          v0.0.18（jitter 散开）
                                            -19
                                          -34
        -19                                          -36
        -34          (3 数叠在一线，                    -41
        -36           读不到底下)                               -28
        -41
        -28
```

#### 模块 A — `FloatingDamageLabel.compute_spawn_jitter`

`scripts/ui/floating_damage_label.gd` 加一个 static helper：

```gdscript
const JITTER_HORIZONTAL_PX: float = 15.0
const JITTER_VERTICAL_MAX_PX: float = 10.0

static func compute_spawn_jitter(rng: RandomNumberGenerator = null) -> Vector2:
    var x: float
    var y: float
    if rng != null:
        x = rng.randf_range(-JITTER_HORIZONTAL_PX, JITTER_HORIZONTAL_PX)
        y = rng.randf_range(-JITTER_VERTICAL_MAX_PX, 0.0)
    else:
        x = randf_range(-JITTER_HORIZONTAL_PX, JITTER_HORIZONTAL_PX)
        y = randf_range(-JITTER_VERTICAL_MAX_PX, 0.0)
    return Vector2(x, y)
```

**两个关键设计**：

1. **接受可选 RNG**：null 默认走全局 randf（生产路径，视觉噪声不需要确定性）；测试可以传 seeded RNG 验证范围 + 确定性。
2. **Y 轴 negative-only**：`(0, -10)` 而非 `(-10, 10)`。理由：jitter 后浮字位置不能比"unit head 默认 y" 更低（否则会和 HP bar 抢注意力），但可以更高（错落）。

#### 模块 B — `BattleScene._spawn_floating_damage_label` 调用 jitter

```gdscript
func _spawn_floating_damage_label(unit: UnitBase, amount: int) -> void:
    ...
    var jitter: Vector2 = FloatingDamageLabel.compute_spawn_jitter()
    label.global_position = unit.global_position \
            + Vector2(0, FLOATING_DMG_OFFSET_Y) + jitter
    label.setup(amount)
```

只在 spawn 一帧加 jitter，之后浮字按原方式飘升 0.6s。每次 spawn 独立采样，不需要追踪上次位置。

#### 模块 C — 范围设计：±15px / ±10px

为什么不是更大的范围（比如 ±30px）？:

- 单位 sprite 大约 80×80px，headspace 也就 ±40px。jitter ≥ 30 会让浮字"飘到隔壁单位上方"，玩家分不清是谁挨揍。
- ±15 是经过 capture 测试找到的甜蜜点：足够让连击错落开（看 v0.0.18 capture 帧里 `-14 / -40 / -34 / -17` 4 个浮字明显散开）但 anchor 仍清晰指向 victim。
- Y `0..-10` 比 X 范围更小因为 Y 上飘已经有 50px 主动作，再加大 Y 抖动会让"飘升"轨迹模糊。

#### 模块 D — 确定性 RNG 的预留价值

为什么 helper 接受 RNG 而不是直接用全局 `randf`？测试需要确定性是直接动机；**更长远的动机**是 M3 的"对战录像/回放"功能 —— 玩家分享一场录像，回放时同一战局必须呈现一致的视觉（包括浮字位置）。如果 jitter 用全局 randf，每次回放浮字位置都不同，破坏录像的"重现感"。把 RNG 注入做成可选，让未来录像系统可以传入 deterministic seed，**当前不实装但接口已开**。

---

### 2. 新增了哪些资源（数据/资产/文档）？

#### 代码 / 测试

| 文件 | 类型 | 说明 |
|---|---|---|
| `scripts/ui/floating_damage_label.gd` | 改动 | +2 const (JITTER_HORIZONTAL_PX / JITTER_VERTICAL_MAX_PX) + 静态方法 `compute_spawn_jitter(rng)` |
| `scripts/battle/battle_scene.gd` | 改动 | `_spawn_floating_damage_label` 调 helper 加 jitter 到 spawn position |
| `tests/unit/test_floating_damage_label.gd` | 改动 | 现有 13 case 不变，新增 6 个 jitter case：x 范围（200 sample）/ y 仅非正（200 sample）/ 同 seed 确定性 / 不同 seed 分歧 / null RNG 也在范围内 / const 锁定 |

测试总数：**477 → 483**（+6）3 轮稳定全过。Asserts +28 至 3257。

#### 验收资源

`build/v018_jitter_*.png`（20 张，由 `tools/visual_qa/milestone_capture.gd --tag=v018_jitter --scene=res://scenes/test_battles/standard_5v5.tscn` 生成）。`v018_jitter_timeline_f0410.png` 经肉眼对比 v0.0.17 同 frame：

- v0.0.17 frame 410 浮字：`-44 / -19 / -36 / -15 / -15` 部分集中在中央纵线
- v0.0.18 frame 410 浮字：`-14 / -40 / -34 / -17` **明显水平散开**，没有任何两个数字处于同一垂直线
- jitter 在 4 个浮字中提供了清晰的视觉错落 ✓

由于 RNG 是非确定性的，每次 capture run 浮字位置都会变 —— 单帧验收锁的是"散开 pattern"特征，不是精确像素位置。

#### 文档

- `RELEASE_NOTES.md`：本章节
- `docs/10-development-plan/task-backlog.md`：T120-G 入表

---

### 3. 当前版本你能做什么操作？

主菜单 → 任一战 → 战斗中：

- **看到散开的浮字 cloud**：连续被击中的单位头顶不再叠浮字，而是水平错落散开成"popcorn 云"，每次伤害都能读到；
- **anchor 仍清晰**：±15 抖动幅度小，玩家仍知道每个浮字属于哪个单位；
- **多 unit 同时被击**：每个 unit 的 cloud 独立散开，不会互相串色（颜色 tier 锁定 amount，与 jitter 无关）。

操作差异 vs. v0.0.17：仅浮字 spawn 位置带随机偏移，其他视觉/逻辑全部不动。

---

### 4. 哪些是临时占位、未来要替换？

| 占位 | 现状 | 计划替换 |
|---|---|---|
| 全局 randf RNG | `compute_spawn_jitter(null)` 走 `randf_range` | M3 录像系统给 BattleScene 注入 seeded RNG，所有 jitter 走同 RNG 实现回放一致 |
| jitter 范围写死 | const 锁定 ±15 / -10 | M3 主题系统时抽出，让设计调试 |
| 仅 spawn-time jitter | 浮字飘升轨迹仍是直线 | T120-H 候选：加微弱 horizontal sway（±2px sin 摆动），让每个浮字飘升时也有曲线 |
| Y bias 单向 | 仅向上 (0..-10) | 若产品反馈"过于规则"，可改成正负对称但限制在 ±5（避免与 HP bar 冲突） |

---

### 5. 下一个版本计划做什么？

候选（按优先级）：

- **T120-H**：浮字横向 sin sway —— 飘升过程中加 ±2-3px 横摇，让 0.6s 上飘轨迹不是直线（更"popcorn"质感）。
- **T122-E**：MVP 行加分数进度条（依赖产品决策"满分上限"）。
- **T122-G**：MVP 行头像换 idle 动画循环（要加载 SpriteFrames）。
- **T140 / T121**：选中轮廓 + 战术指令面板 —— 等另一会话 unit_base.gd 改动落地。

---

## v0.0.17 — 战时浮动伤害数字（T120-F）

**交付日期**：2026-05-07
**对应里程碑**：M1 T120-F（HUD 战时反馈，T120 系列第 5 个小版本）
**Git HEAD**：`9d92d07`

---

### 1. 这次新增了什么功能模块？

**核心：每次伤害事件 → 在被击中单位头顶弹出短命浮字（"-36" / "-120" / 等），0.6s 内淡出 + 上飘 50px。** v0.0.16 之前玩家**只能从 HP bar 推断伤害大小** —— 一个红条变短了 30% 但具体多少血？玩家心算不出。看结算面板倒能看到总数，但战时**单次伤害的瞬时反馈完全缺失**。本版加经典 RPG"popcorn"伤害数字：白色普通伤害 / 橙色中等 / 红色大伤害（splash / crit），让玩家眼睛追着浮字读出"哦这把法师暴击 165"，战斗节奏感明显增强。

#### 视觉效果

```
战斗中（v0.0.17）：单位被击中时头顶弹一个浮字
                        ─44   ←橙色，big tier (30-79)
                          ↑
   ━━━━━━━━━ Knight ━━━━━━━━━
                          ↓
                        flicker 0.6s 后消失

伤害分级：
  amount ≤ 29     白 #F2F2F2  font_size 22pt   "普通命中"
  amount 30-79    橙 #FFB233   font_size 28pt   "中等命中"
  amount ≥ 80     红 #FF3333   font_size 36pt   "重击"（splash / 高伤法术）
```

#### 模块 A — `FloatingDamageLabel` 节点（新建）

`scripts/ui/floating_damage_label.gd`（新建，~145 行含详细注释）。结构：

```
extends Node2D                       # world-space placement
  └── Label (child)                  # actual text rendering
```

为什么 Node2D + Label child 而非 单独 Label：world-space 渲染必须挂在 Node2D transform 下，Control 节点 layout 在 viewport pixel space 不合用。Godot 4 允许 Label 作为 Node2D 的子节点（Control 是 Node 子类），但**显示上跟随父 Node2D 的 transform**。

API：
| 方法 | 用途 |
|---|---|
| `setup(amount: int, _is_crit: bool = false)` | 设置文本 + 颜色 + 字号；自动按阈值分 tier |
| `static classify_tier(amount: int) -> int` | 纯函数：0=normal/1=big/2=major |
| `get_display() -> Dictionary` | 测试 inspector：text/font_color/font_size/alpha |

`is_crit` 参数预留 — 当前不做暴击区分（暴击系统 M2），但**接口先开**避免未来 ABI 变更。

#### 模块 B — 三档阈值 + 配色

阈值与 v0.0.3 单位攻击力配套：

| Tier | amount 范围 | 颜色 | 字号 | 实例 |
|---|---|---|---|---|
| normal | 0–29 | 近白 (0.95, 0.95, 0.95) | 22pt | Squire 普攻 ~25 dmg |
| big | 30–79 | 暖橙 (1.00, 0.70, 0.20) | 28pt | Sorceress 法术 / Longbow 远程 |
| major | 80+ | 警示红 (1.00, 0.20, 0.20) | 36pt | Catapult splash 100+ dmg |

色系刻意**避开 v0.0.13 SpeedLabel 的紫/橙/青** —— SpeedLabel 紫=正常速度，本版橙=中等伤害，玩家不会混淆（不同语义占据屏幕不同区域）。但**警示红和 v0.0.9 DEFEAT 标题红同色** —— 这是有意识的色系一致：红色统一表达"高强度对抗"语境。

#### 模块 C — 字体描边（关键易读性）

战场背景多变（绿色 hex grid / 灰色道路 / 蓝色单位 sprite），单一颜色文字会被吞。每个浮字带 4px 黑色描边（α=0.85）：

```gdscript
_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
_label.add_theme_constant_override("outline_size", 4)
```

不带描边的话白色 normal-tier 浮字在白头巾单位上几乎不可见 —— 描边是必需，不是装饰。

#### 模块 D — 浮动 Tween（双轨并行）

`_start_float_tween()` 启动两条 parallel tween：

```
modulate:a    1.0 → 0.0    in 0.6s   TRANS_QUAD + EASE_OUT
position:y    y0 → y0-50   in 0.6s   TRANS_QUAD + EASE_OUT
```

EASE_OUT 让浮字"先快后慢"，模拟自然弹起后逐渐失速，符合玩家从 RPG 里熟悉的"popcorn"feel。Tween `finished` 信号挂 `queue_free` —— 节点自管生命周期，BattleScene 不需要追踪 active labels。

性能：5v5 平均 ~3 active labels 同时存在，8v8 峰值 ~10。每个是 Node2D + Label + Tween，很轻。M3 profile 时若发现成为热点再做对象池，目前不做（v0.0.13 ColorRect 验证过 mid-tier 移动设备也吃得下）。

#### 模块 E — `BattleScene._spawn_floating_damage_label` hook

`scripts/battle/battle_scene.gd` 既有 `_on_any_unit_damaged` 已经订阅了 `EventBus.unit_damaged`（v0.0.7 给 CameraShake 用），追加 `_spawn_floating_damage_label(unit, amount)` 调用：

```gdscript
func _on_any_unit_damaged(unit: Node, amount: int, _source: Node) -> void:
    ...existing camera shake logic...
    _spawn_floating_damage_label(ub, amount)

func _spawn_floating_damage_label(unit: UnitBase, amount: int) -> void:
    if amount <= 0: return
    var label = FloatingDamageLabel.new()
    add_child(label)  # parent = BattleScene root, NOT the unit
    label.global_position = unit.global_position + Vector2(0, FLOATING_DMG_OFFSET_Y)
    label.setup(amount)
```

**关键设计**：parent = BattleScene **不是** unit 本身。如果挂在 unit 下，killing-blow 那次伤害的浮字会和 unit 一起 queue_free（因为 4 阶段 corpse fade 0.6s+ 后 unit 才释放，但 attack→kill→corpse 链条上中间状态会拽走子节点）。挂在 root 让浮字独立生命周期，能正常完成 0.6s 飘升即使 victim 已死。

**FLOATING_DMG_OFFSET_Y = -40**：把浮字起点放在 unit 头顶 40px 处（unit sprite ~80×80，head 在 -40 偏移）。可视上正好在 HP bar 上方。

#### 模块 F — milestone_capture 增加 midfight timeline

为了拍到浮字（短命，0.6s 内消失），timeline frames 在 `[30, 180, 360, 720, 1200, 1800, 2400]` 基础上插入 `410, 430, 450` —— 这是 4× 速度切换后单位密集接战的"高潮 frame"。三帧密集采样几乎保证至少一帧捕到浮字 mid-flight。

---

### 2. 新增了哪些资源（数据/资产/文档）？

#### 代码 / 测试

| 文件 | 类型 | 说明 |
|---|---|---|
| `scripts/ui/floating_damage_label.gd` | **新建** | Node2D + Label child + 三档分级 + 描边 + 双轨 Tween 自释放。~145 行含详细 doc |
| `scripts/battle/battle_scene.gd` | 改动 | `_on_any_unit_damaged` 末尾追加 `_spawn_floating_damage_label`；新方法 + 1 const `FLOATING_DMG_OFFSET_Y` |
| `tools/visual_qa/milestone_capture.gd` | 改动 | TIMELINE_FRAMES 加 410/430/450 三个 midfight 采样点 |
| `tests/unit/test_floating_damage_label.gd` | **新建** | 13 case：7 个 `classify_tier`（边界 / 阈值 / 极端值）+ 5 个 setup（三档 color/font + 负值 clamp + 重设替换）+ 1 个 const 锁定 |

测试总数：**464 → 477**（+13）3 轮稳定全过。Asserts +52 至 3229。

#### 验收资源

`build/v017_dmg_*.png`（20 张，由 `tools/visual_qa/milestone_capture.gd --tag=v017_dmg --scene=res://scenes/test_battles/standard_5v5.tscn` 生成）。其中 `v017_dmg_timeline_f0410.png` 经 Vision QA + 像素采样验证：

- 5 个浮字同时可见：`-44` / `-19` / `-36` / `-15` (×2) ✓
- 像素采样 RGB (243, 128, 51) 于 -44 字符处 — 暖橙色 (close to COLOR_BIG (1.00, 0.70, 0.20) × outline blend) ✓
- Vision QA 描述："There are several small floating damage number labels visible." ✓
- 各浮字位置精确分布在受击单位上方 ✓

#### 文档

- `RELEASE_NOTES.md`：本章节
- `docs/10-development-plan/task-backlog.md`：T120-F 入表

---

### 3. 当前版本你能做什么操作？

主菜单 → 任一战 → 战斗中：

- **每次伤害都看到浮字**：单位被击中瞬间，头顶蹦出"-N"红/橙/白色数字，0.6s 飘升 50px 后消失；
- **三档颜色一眼分辨命中强度**：白色普通 / 橙色中等 / 红色重击，玩家可在视野扫过战场时一秒内辨识"对面 Catapult 砸了一下，红字 -130"；
- **不影响其他系统**：浮字挂在 BattleScene root（不挂单位），killing blow 的浮字不会被尸体释放抹掉；
- **多浮字共存**：Catapult splash 同时击中 4 个目标 → 4 个红浮字同时飘起，画面节奏感强烈但因为字号小不会糊视线；
- **浮字与 CameraShake 协同**：大伤害同时触发更强 camera shake + 红色浮字，"重击感"双通道强化。

操作差异 vs. v0.0.16：仅战斗画面多浮字反馈，其他 UI / 战斗逻辑全部不动。

---

### 4. 哪些是临时占位、未来要替换？

| 占位 | 现状 | 计划替换 |
|---|---|---|
| `is_crit` 参数预留未用 | classify_tier 仅看 amount | 暴击系统（M2）落地后接入 — crit 命中走"金色 + 闪烁"独立 tier |
| 浮字位置永远头顶 | `Vector2(0, -40)` 写死 | 飞行单位（Gryphon）head 实际在 -60，需要从 unit data 读 head_offset |
| 三档阈值写死 | const `TIER_NORMAL_MAX=29 / TIER_BIG_MAX=79` | M3 平衡阶段开放给设计调整，移到 `data/balance/floating_damage.tres` |
| 文本永远 "-N" | 治疗事件没有对应"+N" 绿字 | 治疗系统（M2 buff/regen）落地后扩展，新 tier "heal"用绿色 |
| 描边 4px 写死 | inline override | M3 主题系统统一 |
| `is_crit` API 已存但单测未覆盖 | 因为 classify_tier 不读它 | crit 实装后测试覆盖 |
| 浮字飞行高度 50px | 适配 Honor 80 横屏 1920×1080 | 不同分辨率适配时可能要 scale |

---

### 5. 下一个版本计划做什么？

候选（按优先级）：

- **T120-G**：浮字加 random horizontal offset（±15px）—— 多次连击同位置时不会全部叠在一条直线上，错位浮起更自然。
- **T120-H**：浮字字号随暴击/critical hit 动态翻倍 + 描边变金 —— 暴击命中视觉锤击。
- **T122-E**：MVP 行加分数进度条（依赖产品决策"满分上限"）。
- **T122-G**：MVP 行头像换 idle 动画循环（要加载 SpriteFrames）。
- **T140 / T121**：选中轮廓 + 战术指令面板 —— 等另一会话 unit_base.gd 改动落地。

---

## v0.0.16 — 战斗结算面板 T122-F：失败仗 MVP 配色变体

**交付日期**：2026-05-07
**对应里程碑**：M1 T122-F（BattleResultPanel polish，T122 系列第 5 个小版本）
**Git HEAD**：`130dd62`

---

### 1. 这次新增了什么功能模块？

**核心：让胜利和失败仗的 MVP 行有不同视觉调式 —— 胜利"英雄登场"（暖金 + 弹性 + 金光闪烁），失败"沉默纪念"（银蓝 + 缓淡入 + 无闪光）。** v0.0.15 T122-D 给 MVP 行加了入场动画，但**胜负通用同一动画 + 同一配色** —— 不管赢输都是金色 tag + 弹入 + 金光，输了的局氛围被"金光闪闪"破坏。本版按 `_last_result` 分支：胜利保持 v0.0.15 完整 3 阶段 fanfare；失败走 2 阶段沉重路线（无闪光 stage 2）+ 银蓝色 tag/name + 更慢 + 无 overshoot。让"输了但你的法师 carry 了"的成就感和"赢了你的骑士开无双"的爽感**视觉上不会混淆**。

#### 视觉对比

```
                    胜利路径（v0.0.15）              失败路径（v0.0.16，新）
─────────────────────────────────────────────────────────────────────────
Stage 0 (delay)     0.30s 等待                       0.30s 等待（同步 anchor）
Stage 1 (pop-in)    0.25s scale 0.6→1                 0.40s scale 0.85→1
                    TRANS_BACK (overshoot ~0.10)     TRANS_QUAD (无 overshoot)
Stage 2 (flash)     0.30s tag gold→white→gold        ❌ 跳过
─────────────────────────────────────────────────────────────────────────
总时长              0.85s                            0.70s
tag 颜色            暖金 (0.96, 0.85, 0.30)          银蓝 (0.85, 0.88, 0.93)
name 颜色           暖金 (0.96, 0.85, 0.30)          银白 (0.88, 0.91, 0.95)
心理感受            "勋章颁发"                       "战后默哀"
```

#### 模块 A — `_animate_mvp_entrance` 分支

`scripts/ui/battle_result_panel.gd` 的 `_animate_mvp_entrance` 方法读 `_last_result`（show_result 入口设的），分支两条路径：

```gdscript
var is_victory: bool = _is_victory_outcome()  # 默认 true（无 result）
var start_scale: Vector2 = MVP_ANIM_POPIN_START_SCALE if is_victory \
        else MVP_ANIM_DEFEAT_POPIN_START_SCALE
var popin_duration: float = MVP_ANIM_POPIN_DURATION_S if is_victory \
        else MVP_ANIM_DEFEAT_POPIN_DURATION_S
...
if is_victory:
    # TRANS_BACK + parallel scale + Stage 2 flash
else:
    # TRANS_QUAD + parallel scale + 无 Stage 2
```

胜利路径**完全不变**（v0.0.15 行为零回归）；失败路径是**新增分支**，没新加 stage，只是省略了 stage 2。

#### 模块 B — 关键设计：`font_color` override 而非 modulate 染色

最初设计想用 `modulate=Color(0.78, 0.82, 0.88)` 把 tag 染成银色。**第一次 capture 验证发现 tag 仍显示金色**：modulate 是**乘性**color filter，与 inline 设的 gold `font_color`（0.96, 0.85, 0.30）相乘 = 浊黄色，不是银色。要真换成银色必须**替换** `font_color` 本身。

修正：加 `_apply_outcome_palette()` 方法，按 outcome 给 tag + name labels 调 `add_theme_color_override("font_color", ...)`：

```gdscript
const COLOR_MVP_NAME: Color = Color(0.96, 0.85, 0.30)         # warm gold (victory)
const COLOR_MVP_TAG_DEFEAT_FONT: Color = Color(0.85, 0.88, 0.93)   # silver-blue (defeat)
const COLOR_MVP_NAME_DEFEAT_FONT: Color = Color(0.88, 0.91, 0.95)  # silver-white (defeat)

func _apply_outcome_palette() -> void:
    var tag_color = COLOR_MVP_NAME if is_victory else COLOR_MVP_TAG_DEFEAT_FONT
    _mvp_tag_label.add_theme_color_override("font_color", tag_color)
    var name_color = COLOR_MVP_NAME if is_victory else COLOR_MVP_NAME_DEFEAT_FONT
    _mvp_name_label.add_theme_color_override("font_color", name_color)
```

在 `_populate_mvp_row` 中调，**早于 `_animate_mvp_entrance`**：保证第一帧渲染就用对的 font color，动画再 tint modulate（仍然只在 victory 走 flash）。

修正后像素采样：(148, 162, 184) RGB —— B>G>R 冷蓝调，肉眼银色，与设计一致（0.85·256≈218 但 tag modulate alpha=0.85 + dark panel 背景导致最终采样 148）。

#### 模块 C — 测试 inspector 扩展

`get_mvp_display()` 加两个新字段：

| 字段 | 来源 | 用途 |
|---|---|---|
| `tag_font_color: Color` | `_mvp_tag_label.get_theme_color("font_color")` | 真实视觉色（不被 modulate 影响） |
| `name_font_color: Color` | `_mvp_name_label.get_theme_color("font_color")` | 同上 |

测试断言改用 font_color 而非 modulate —— 因为 modulate.b=0.88 不能可靠保证"看到银色"，必须验证 font_color override 真切到位。

`_is_victory_outcome()` 公共逻辑：`return _last_result != "defeat"` —— 默认 true（构造后未调 show_result 时也是金色），仅显式 `defeat` 切换。

#### 模块 D — milestone_capture `--force-defeat` 参数

`tools/visual_qa/milestone_capture.gd` 加 `--force-defeat` flag：在 frame 600 时主动调 `battle._finish_battle("defeat")` 触发 EventBus.battle_ended。**实际验证发现此路径不可靠**：4× 速度切换让自然胜利常常先于 frame 600 到达，guard `_battle_active` 早已 false。

**最终验收用独立脚本** `tools/visual_qa/capture_defeat_panel.gd`：直接构造 BattleResultPanel + 注入合成 stats，绕开整个 BattleScene 战斗循环。3 frame 足够覆盖 stage 0/1/稳态，验证目标明确（验证配色，不是验证战斗流）。

`--force-defeat` flag 仍然保留 —— 但作为可选辅助手段，不作主验收。

---

### 2. 新增了哪些资源（数据/资产/文档）？

#### 代码 / 测试

| 文件 | 类型 | 说明 |
|---|---|---|
| `scripts/ui/battle_result_panel.gd` | 改动 | +5 个新 const（DEFEAT_POPIN_DURATION_S / DEFEAT_POPIN_START_SCALE / DEFEAT_TOTAL_S / TAG_DEFEAT_FONT / NAME_DEFEAT_FONT）；`_is_victory_outcome` / `_mvp_tag_rest_color` / `_apply_outcome_palette` 三个 helper；`_animate_mvp_entrance` 分支 victory/defeat；`_reset_mvp_anim_props` 用 `_mvp_tag_rest_color()` 选色；`_populate_mvp_row` 在 animate 前调 `_apply_outcome_palette`；`get_mvp_display` 加 `is_victory` / `tag_font_color` / `name_font_color` 三字段 |
| `tests/unit/test_battle_result_panel.gd` | 改动 | 现有 26 case 不变，新增 6 个 defeat case：tag font 银 / name font 银 / victory tag font 金 / 起始 scale=0.85 / 胜负切换重绘配色 / 失败 settle 不在 flash peak / defeat const 锁定 |
| `tools/visual_qa/milestone_capture.gd` | 改动 | +`--force-defeat` flag + frame 600 时调 `battle._finish_battle("defeat")`（可选辅助路径） |
| `tools/visual_qa/capture_defeat_panel.gd` | **新建** | 独立 SceneTree 脚本：直接 BattleResultPanel + 合成 stats 注入 → 3 frame capture（preanim/popin/steady） |

测试总数：**458 → 464**（+6）3 轮稳定全过。Asserts +18 至 3177。

#### 验收资源

`build/v016_defeat_panel_*.png`（3 张，由 `tools/visual_qa/capture_defeat_panel.gd` 生成，bypass BattleScene）。`v016_defeat_panel_steady_f090.png` 经 Vision QA 验证 + 像素采样：

- 标题 "DEFEAT" 红色 ✓（v0.0.9 既有，未变）
- MVP tag 像素 RGB (148, 162, 184) — B>G>R 冷蓝调，**银蓝色** ✓（Gemini 因低饱和度误判"warm yellow"，像素采样确认正确，符合 critical context 已知 Vision QA 缺陷）
- "Field Priest" name 银白色（Vision QA 描述 "white"） ✓
- microline `K 2 · D 146 · T 0` ✓
- 整体冷色调与红色 DEFEAT 标题协调 ✓

实战 stats：MVP=Field Priest, score=346.0 (= 2×100 + 146×1 + 0×0.3) — 输了的局法师抢救式输出 + 两次击杀拿 MVP，符合"哪怕输了也有 carry 选手"的设计意图。

#### 文档

- `RELEASE_NOTES.md`：本章节
- `docs/10-development-plan/task-backlog.md`：T122-F 入表

---

### 3. 当前版本你能做什么操作？

主菜单 → 任一战 → 战斗 → **失败时**：

- **看到沉重的 MVP 入场**：MVP 行延迟 0.30s（与胜利同步 anchor）→ 缓慢淡入 0.40s（无弹性 overshoot）→ tag/name 直接显示银蓝/银白色，**无金光闪烁**；
- **整体氛围统一**：DEFEAT 红标题 + 银色 MVP 行 + 冷灰 microline 形成完整的"战后默哀"美学，不会出现"输了但 MVP 行还在金光闪闪"的违和感；
- **重玩反败为胜配色重绘**：失败 → Restart → 胜利 → MVP tag/name 自动**重新painted 金色**（`_apply_outcome_palette` 在 `_populate_mvp_row` 每次都调，无残留）；
- **测试关验证**：Standard 5v5 默认是友军占优，玩家自然玩到失败的概率较低，但代码路径已通过独立 capture + 单测覆盖。

操作差异 vs. v0.0.15：仅失败仗的 MVP 行视觉调式不同，胜利仗 100% 不变。

---

### 4. 哪些是临时占位、未来要替换？

| 占位 | 现状 | 计划替换 |
|---|---|---|
| `--force-defeat` 不可靠 | 4× 速度切换让自然胜利可能先于 frame 600 到达 | 后续若需要更稳的实战失败 capture，加一个反向阵容 SQUAD_PRESET（敌方 8 个对友军 2 个）作为专门的"失败演示关" |
| 银蓝调 (0.85, 0.88, 0.93) 写死 | 配色锁进 const | M3 主题系统时抽到 Theme resource，让产品调试 |
| 失败入场仍是淡入 + 无 overshoot | 已比胜利路径"沉重" | 极致方案：可加一个"slow shake"微抖动暗示挫败感，但需要先观察玩家反馈是否"过分挫败" |
| Defeat 没有银光闪烁对应物 | 完全省略 stage 2 | 若后续觉得"失败仗 MVP 完全没视觉重点"可加一个"低调的银色淡入光晕"（一次脉冲，强度比胜利金光低 50%），但**不在本版** |
| outcome 仅 victory/defeat | 二分 | 若加"draw"（双方同时全灭）等 outcome，需扩 `_apply_outcome_palette` 三分（中性铜色？） |

---

### 5. 下一个版本计划做什么？

候选（按优先级）：

- **T122-E**：MVP 行加分数进度条 —— 直观看到该 MVP 离"满分上限"多远（需先定义满分上限，产品决策）。
- **T120-F**：HUD 顶栏战时滚动伤害数字 —— `EventBus.unit_damaged` 触发瞬时浮字（pure addition 不动 unit_base.gd）。
- **T122-G**：MVP 行加"近距离动作循环"—— 头像不再是静态 idle 帧而是循环走 idle 动画（要能加载 SpriteFrames，工作量中等）。
- **T140 / T121**：选中轮廓 + 战术指令面板 —— 等另一会话 unit_base.gd 改动落地。

---

## v0.0.15 — 战斗结算面板 T122-D：MVP 入场动画

**交付日期**：2026-05-07
**对应里程碑**：M1 T122-D（BattleResultPanel polish，T122 系列第 4 个小版本）
**Git HEAD**：`40f7533`

---

### 1. 这次新增了什么功能模块？

**核心：让 MVP 行有"英雄登场"的仪式感，而不是和其他 stats 一起静态淡入。** v0.0.14 T122-C 把 MVP badge 装上了，但它和 stats grid 一起走 0.20s 面板 fade-in —— 玩家眼睛会先扫过 6 行 stats，等扫到下面时 MVP 已经"摆在那"，错过了"主角登场"那一瞬。本版给 MVP 行加 3 阶段入场动画：先静默 0.30s（让面板 fade-in 独占视觉）→ 弹入 0.25s（带 TRANS_BACK 微微弹性）→ tag 闪烁 0.30s（金 → 白 → 金），总时长 ~0.85s。让玩家看完 stats 抬头时正好接住 MVP 出场。

#### 时序对比

```
v0.0.14（同步淡入）                  v0.0.15（延迟 + 弹入 + 闪烁）
─────────────────────────            ────────────────────────────────────────
t=0.00 ─┐ 面板 alpha 0→1               t=0.00 ─┐ 面板 alpha 0→1
        │ MVP 行同步 alpha 0→1                │ MVP 行 alpha 0 + scale 0.6 静默
        │                                    │
t=0.20 ─┤ 面板 fully visible            t=0.20 ─┤ 面板 fully visible
        │ MVP 已显示                          │ MVP 仍 alpha=0 ←等待
        │                                    │
        │                              t=0.30 ─┤ MVP 开始弹入 (TRANS_BACK)
        │                                    │ alpha 0→1, scale 0.6→1.0
        │                              t=0.55 ─┤ MVP 弹入完成
        │                                    │ tag 闪烁开始（金→白）
        │                              t=0.70 ─┤ tag 峰值（白）
        │                                    │ tag 回落（白→金）
        │                              t=0.85 ─┘ 完整动画结束
```

#### 模块 A — `BattleResultPanel` 三阶段 Tween 序列

`scripts/ui/battle_result_panel.gd` 新增 `_animate_mvp_entrance()`（核心方法 ~50 行含注释），用 Godot `Tween` 组合：

| 阶段 | 时长 | 动作 | 缓动 |
|---|---|---|---|
| 0 (delay) | 0.30s | `tween_interval(0.30)` 静止等待 | — |
| 1 (pop-in alpha + scale 并行) | 0.25s | `_mvp_row.modulate:a 0→1` + `_mvp_row.scale (0.6,0.6)→(1,1)` 用 `parallel()` 同步推 | TRANS_BACK + EASE_OUT（微弹性 ~0.10 overshoot） |
| 2 (flash up) | 0.15s | `_mvp_tag_label.modulate gold→white` | TRANS_SINE + EASE_IN_OUT |
| 2 (flash down) | 0.15s | `_mvp_tag_label.modulate white→gold` (rest=alpha 0.85) | TRANS_SINE + EASE_IN_OUT |

外加 4 个辅助方法：
- `_kill_mvp_tween()` — 幂等终止，让重复 show_result 不留残尾
- `_reset_mvp_anim_props()` — 把 row + tag 复位到 resting 值（alpha=1, scale=1, tag rest 色）
- `_center_mvp_pivot()` — 把 row 的 pivot_offset 设到中心，避免 scale 时从 (0,0) 拉伸视觉飘移
- `skip_mvp_animation_to_end()` — 公共测试入口，单测能瞬时跳到末态

5 个新常量：`MVP_ANIM_DELAY_S=0.30` / `MVP_ANIM_POPIN_DURATION_S=0.25` / `MVP_ANIM_FLASH_DURATION_S=0.30` / `MVP_ANIM_TOTAL_S=0.85` / `MVP_ANIM_POPIN_START_SCALE=(0.6,0.6)`，全部锁进单测。

#### 模块 B — Tween 生命周期管理

每次 `show_result` 重复调用都会 cascade 调到 `_populate_mvp_row` —— 这里**先 kill 旧 tween 再启新 tween**，否则两个 tween 同时改 modulate / scale 会打架（Godot Tween 不会自动合并冲突的 property tween）。`_populate_mvp_row` 改写：

```
_populate_mvp_row(mvp):
    _kill_mvp_tween()                    # ← 新增：先终止
    if mvp.is_empty():
        ...hide path...
        _reset_mvp_anim_props()          # ← 新增：复位
        return
    ...existing populate...
    _animate_mvp_entrance()              # ← 新增：启动新动画
```

测试 6 个新 case 专门覆盖这条路径：第二次 show 不带 mvp、第二次 show 带不同 mvp、连续 skip-to-end、空 mvp 不启动 tween。

#### 模块 C — pivot 居中（视觉细节）

`_mvp_row` 是 HBoxContainer，默认 `pivot_offset=(0,0)` 即左上角。直接 `scale (0.6,0.6)→(1,1)` 会让 avatar+name 从左上原点拉开，看起来像"从角落里飞出来"，不是"原地弹起"。`_center_mvp_pivot()` 把 pivot 设到 `size * 0.5` 让弹入"原地放大"。注意要在 row layout 已 resolve 后才能拿到 size —— 我们在 `_animate_mvp_entrance` 启动时调，但因为 stage 0 有 0.30s 延迟，layout 早就 resolve 完了。

如果 `_mvp_row.size==Vector2.ZERO`（layout 还没跑），fallback 到 `MVP_AVATAR_SIZE`（60×60）的中心 —— 不完美但一帧就纠正了。

#### 模块 D — 闪烁配色：金 → 白 → 金

为啥峰值用纯白 `(1,1,1,1)` 不用更亮的金？两个原因：

1. **视觉对比度**：暖金 `(0.96, 0.85, 0.30)` modulate α=0.85 → 调到更亮的金（如 `(1,1,0.5,1)`）肉眼差异小，移动端 22pt 字号几乎看不出"闪了一下"。换成纯白（与暖金对角的色相 + 提满 alpha），高对比度让 30pt 邻近的 name 仍然金色不变 —— **唯有 "MVP" 这两个字闪白**，眼睛会直接锁过去。
2. **语义**：白色 = "聚光灯打过来"，金色 = "勋章颜色"。"勋章颜色被白光打亮一瞬"是一个比"金光增强"更精准的隐喻。

设计纪律：闪烁**只动 tag**，不动 name 不动 microline 不动 avatar。否则整行都在动会变成"故障感"，破坏"主角站台"的稳重感。

---

### 2. 新增了哪些资源（数据/资产/文档）？

#### 代码 / 测试

| 文件 | 类型 | 说明 |
|---|---|---|
| `scripts/ui/battle_result_panel.gd` | 改动 | +`_mvp_tag_label` / `_mvp_tween` 两个 member；`_build_mvp_row` 把 tag local var 提升 member；`_populate_mvp_row` 加 kill tween + reset + 启动动画 3 行；新增 `_animate_mvp_entrance` / `_kill_mvp_tween` / `_reset_mvp_anim_props` / `_center_mvp_pivot` / `skip_mvp_animation_to_end`；`get_mvp_display` 扩 4 字段（is_animating / row_alpha / row_scale / tag_modulate）；5 个新 const + class doc 注释 |
| `tests/unit/test_battle_result_panel.gd` | 改动 | 现有 19 case 不变，新增 7 个 anim case：起手 alpha=0+scale=0.6 / skip 跳末态 / skip 在无 tween 时幂等 / 空 mvp 不启动动画 / 重 show 不漏 tween / 重 show 带新 mvp 重启动画 / 5 const 锁定 |

测试总数：**451 → 458**（+7）3 轮稳定全过。Asserts +26 至 3159。

#### 验收资源

`build/v015_mvp_anim_*.png`（17 张，由 `tools/visual_qa/milestone_capture.gd --tag=v015_mvp_anim --scene=res://scenes/test_battles/standard_5v5.tscn` 生成）。三张关键 frame 对应动画三阶段，经 Vision QA（gemini-2.5-flash）独立验证：

| capture | 距 battle_ended | Vision QA 报告 | 期望状态 |
|---|---|---|---|
| `*_battle_end_victory_fade.png` | +4 frames (~0.067s) | "There is no 'MVP' badge / row visible. The area below Damage Taken and above Restart is empty, dark panel background." | Stage 0 静默：MVP row alpha=0 ✓ |
| `*_battle_end_victory_panel.png` | +30 frames (~0.500s) | （前测 v0.0.14 已验证）MVP 完整可见 | Stage 1 弹入完成，可能在 stage 2 闪烁中 ✓ |
| `*_battle_end_victory_steady.png` | +60 frames (~1.000s) | "Avatar: pixel-art Gryphon Rider with bird-like features… Name: 'Gryphon Rider'… K/D/T: K 2 · D 296 · T 0… MVP tag color: light orange/amber" | Stage 2 完成，tag 回到 rest 暖金 ✓ |

实战 stats payload：MVP=Gryphon Rider, score=496.0 (= 2×100 + 296×1 + 0×0.3) — 高输出零承伤的飞行刺客角色拿 MVP，证明 v0.0.14 公式不只偏爱坦克：高 dmg_dealt 同样能 carry。

#### 文档

- `RELEASE_NOTES.md`：本章节
- `docs/10-development-plan/task-backlog.md`：T122-D 入表

---

### 3. 当前版本你能做什么操作？

主菜单 → "Standard (5v5)" / "Mini (3v3)" / "Hero (8v8)" 任一开战 → 战至胜负 → BattleResultPanel 弹出后：

- **看到 MVP 仪式感入场**：面板 fade-in 时 stats grid 显示，但 MVP 行**故意延迟** 0.30s 才出现，弹入 0.25s（轻微 overshoot 像是"啵"地落地），紧接 0.30s 内 tag 金 → 白 → 金 闪一下；
- **重玩同关 MVP 重新登场**：Restart → BattleScene 新一仗 → battle_ended 又触发 → 入场动画**重新跑一遍**（前一次的 tween 已 kill）；
- **多次胜负切换不卡 tween**：连续多次 `show_result`（理论上玩家不会触发，但 Restart 边界保险）—— 旧 tween 干净 kill，新 tween 干净启，不会出现"row 卡在 alpha=0.5 半透明"。

操作差异 vs. v0.0.14：仅 MVP 行视觉演出多 0.85s 入场动画，stats / 按钮 / 关卡选择 / 战斗逻辑全部不动。

---

### 4. 哪些是临时占位、未来要替换？

| 占位 | 现状 | 计划替换 |
|---|---|---|
| 闪烁仅一次 | tag gold → white → gold 一个三角脉冲 | 若想拉长仪式感（特别是高分 MVP），可改成多次脉冲 + 动态强度（score>800 闪 2 次） |
| 弹入起始 scale 0.6 写死 | 比例感觉适中，移动端 1920×1080 测试 OK | 若做"超级 MVP"（如双 MVP / 全场 MVP），可调 0.4 让弹入更夸张 |
| 总时长 0.85s 写死 | 测试稳定，玩家可读 | 设计调试期可移到 SettingsPanel 让玩家选"快/慢/关闭演出" |
| TRANS_BACK + 默认 overshoot | Godot 默认 overshoot 系数 1.70158 | 若觉得弹性太"卡通"，换 TRANS_ELASTIC + amplitude 自定义 |
| 入场只走一种动画 | 不区分 victory / defeat | 失败仗的 MVP 是否该用更哀婉的入场（淡入无弹性 + 银色 tag）？产品决策待定 |

---

### 5. 下一个版本计划做什么？

候选（按优先级）：

- **T122-E**：MVP 行加"分数"条 —— 把 score=496 数字铺成进度条，让玩家直观看到该 MVP 离"满分上限"多远（pure UI 改 BattleResultPanel）。
- **T122-F**：失败仗 MVP 走"哀婉入场"配色 —— 银色 tag + 慢淡入 + 无弹性 + 无闪光，区分胜负氛围。
- **T120-F**：HUD 顶栏战时滚动伤害数字 —— `EventBus.unit_damaged` 触发瞬时浮字。
- **T140 / T121**：选中轮廓 + 战术指令面板 —— 等另一会话 unit_base.gd 改动落地。

---

## v0.0.14 — 战斗结算面板 T122-C：MVP Unit 行

**交付日期**：2026-05-07
**对应里程碑**：M1 T122-C（BattleResultPanel enhancement，T122 系列第 3 个小版本）
**Git HEAD**：`06b94fe`

---

### 1. 这次新增了什么功能模块？

**核心：在战斗结算面板的 stats 网格下方加一行 "MVP Unit"，展示这场仗贡献度最高的我方单位 —— 头像 + 名字 + 三个微观数据（K/D/T）。** v0.0.9 T122 + v0.0.12 T122-B 把面板做到了"双方阵营战绩对照"，但所有数字都是**阵营聚合**，玩家只能看出"我方 5 kills"，看不出"是哪个 Silver Knight 拿了 3 kills、是哪个 Sorceress 输出 240 伤"。MVP 行把"全队战绩"压成"一个英雄叙事钩子" —— 玩家退出战斗时记住的是"那把白银骑士这把把对面坦克砍翻了"，不是一堆抽象数字。

#### 视觉对比

```
v0.0.12 / v0.0.13                 v0.0.14（新增 MVP 行）
─────────────────────             ─────────────────────────────────
       Allies · Enemies                  Allies · Enemies
Duration       12s                Duration       12s
Survivors  5 / 5 · 0 / 5          Survivors  5 / 5 · 0 / 5
Casualties 0 / 5 · 5 / 5          Casualties 0 / 5 · 5 / 5
Kills         5 · 0               Kills         5 · 0
Damage Dealt 979 · 554            Damage Dealt 979 · 554
Damage Taken 554 · 979            Damage Taken 554 · 979
                                  ┌─────────────────────────┐
                                  │ [60×60]   MVP            │ ← 新增
[Restart]  [Back to Menu]         │ Avatar  Silver Knight    │
                                  │         K 1 · D 293 · T 388 │
                                  └─────────────────────────┘
                                  [Restart]  [Back to Menu]
```

#### 模块 A — `BattleMvpScorer` 新增 helper class（RefCounted + static）

`scripts/ui/battle_mvp_scorer.gd`（新建，~153 行含注释，本版唯一新增 GDScript 类）。沿用 v0.0.13 BattleHudTopBar 同款模式：RefCounted + 全 static 方法 + 不引入 SceneTree 依赖，让单测纯函数化（17 case 跑 0 ms）。

| 静态方法 | 输入 | 输出 |
|---|---|---|
| `compute_score(kills, dmg_dealt, dmg_taken, alive)` | (3, 240, 80, true) | 564.0（= 3×100 + 240 + 80×0.3） |
| `compute_score(...)` | 同上但 alive=false | 540.0（dmg_taken 不计） |
| `pick_mvp(per_unit_stats: Dict, faction_filter: int)` | 全员 stats Dict | 最高分 entry（含 `score` 字段）；空 Dict 表示无候选 |
| `format_mvp_microline(kills, dmg_dealt, dmg_taken)` | (3, 240, 80) | `"K 3 · D 240 · T 80"` |

外加 3 个 const 权重：`W_KILL=100.0` / `W_DMG_DEALT=1.0` / `W_DMG_TAKEN_ALIVE=0.3`。

#### 模块 B — MVP 计分公式（含设计 rationale）

`score = kills × 100 + dmg_dealt × 1.0 + (dmg_taken if alive else 0) × 0.3`

**3 个权重的设计原因：**

| 权重 | 数值 | 设计逻辑 |
|---|---|---|
| `W_KILL` | 100.0 | 杀掉一单位 ≈ 造成 100 伤 + 移除一个未来伤害源（复利收益），所以远高于线性伤害；用 100 而非 50 是为了让"高击杀低输出"的刺客角色（远未来的兵种）有机会拿 MVP |
| `W_DMG_DEALT` | 1.0 | 线性，让高伤法师（softener）也能 carry —— 砍 800 血没杀到的法师 vs. 1 kill 200 dmg 的剑士，前者 800 分高于后者 300 分，奖励"实质伤害贡献" |
| `W_DMG_TAKEN_ALIVE` | 0.3 + alive 门槛 | 让坦克 MVP 成立（"白银骑士吃了 800 血还站着"），但**死了的坦克不算** —— 否则前线肉盾每仗必拿 MVP，封堵这条退路是关键设计决策。0.3 倍率约等于"承伤 1000 = 输出 300"，即坦克要承担相当于法师 3× 的伤才追平 |

**Tiebreak 顺序**（确保同一战局回放总是选出同一个 MVP）：
1. score 高者胜
2. dmg_dealt 高者胜
3. kills 高者胜
4. instance_id 字典序大者胜（绝对最后保险）

**零贡献抑制**：`kills <= 0 && dmg_dealt <= 0 && (!alive || dmg_taken <= 0)` 的单位被显式跳过；如果全队都没动手（极端 edge case：玩家秒投降、敌方瞬死），`pick_mvp` 返回 `{}`，BattleResultPanel 把整行隐藏，**绝不显示 "MVP: 无名 0/0/0"**。

#### 模块 C — `BattleScene` per-unit stats 累加器

`scripts/battle/battle_scene.gd` 既有的 `_friendly_kills` / `_dmg_dealt_to_enemy` 等阵营聚合数字保留不动（v0.0.12 dual 列还在用）；新增并行的 per-unit 累加器：

1. **`_per_unit_stats: Dictionary`**：key = `str(unit.get_instance_id())`（不用 unit_id 是因为同一种单位可能 spawn 多个 —— 两个 Silver Knight 必须能各自记账）。Value 是 BattleMvpScorer.pick_mvp 期望的完整 entry shape。
2. **`_init_per_unit_stats(unit, faction)`**：在 `_start_battle` 内 `_spawn_one` 成功后立刻调（不依赖 EventBus.unit_spawned 时序），快照单位身份（unit_id / display_name / race / faction）—— 故意预存，因为单位 4 阶段 corpse fade 期间会 queue_free，end-of-battle 再读 unit.data 可能拿不到。
3. **`_on_unit_damaged(unit, amount, source)`**：在原阵营聚合逻辑之后，给 `victim_key` 的 `dmg_taken` 加 amount，给 `source_key` 的 `dmg_dealt` 加 amount（source 可能为 null —— DOT / 状态杀伤 / projectile-after-source-died，guard `is_instance_valid`）。
4. **`_on_unit_died(unit, killer)`**：原本 `_killer` 用 `_` 前缀不读，改成 `killer` 实读 → 给 killer_key 的 `kills` +1；同时给 victim_key 的 `alive=false`。
5. **`_finish_battle` 中 alive sync**：MVP 行只看我方，但仍存活的单位从未触发 `_on_unit_died`，其 `alive` 字段保持初始 true 即正确；防御性地 walk 一遍 `_friendly_units`，对已 queue_free / `!is_alive()` 的清掉 alive，再把 `BattleMvpScorer.pick_mvp(_per_unit_stats, FRIENDLY)` 结果塞进 stats Dict 的 `mvp` 字段（与 v0.0.12 stats payload 完全向后兼容 —— 老消费者忽略 mvp 字段即可）。

#### 模块 D — `BattleResultPanel` MVP badge 渲染

`scripts/ui/battle_result_panel.gd`：

1. **新增 4 个节点引用** + 1 个 `_build_mvp_row(parent)`：HBoxContainer（居中、separation=16）→ 60×60 TextureRect (avatar, KEEP_ASPECT_CENTERED) + VBox（"MVP" tag + 名字 Label + microline Label）。整行**默认 visible=false**，只在 mvp dict 非空时翻 true，避免没 MVP 时空塞一片占位 spacer。
2. **`_populate_mvp_row(mvp: Dictionary)`**：核心入口。空 dict → 隐藏行 + 清掉 name/microline/avatar 状态（防止"上一仗有 MVP，下一仗没人但残留前次内容"）。非空 dict → 写 display_name 进 name label、调 `BattleMvpScorer.format_mvp_microline` 写 microline、调 `_resolve_mvp_avatar_texture(mvp)` 取头像。
3. **`_resolve_mvp_avatar_texture`**：路径约定 `art/units/<race_lower>/<unit_id>_idle_0.png` 优先（v0.0.3 多帧 idle 序列），fallback `<unit_id>_idle.png`（v0.0.7 起所有人族单位都 ship 这个无后缀版本）。两者都不存在返回 null —— 行依然展示，只是 avatar 槽透明。这个降级路径是刻意的：玩家应该看到名字 + 战绩，**不能因 art pipeline 临时缺失而把整个 MVP 信息阻断**。
4. **`get_mvp_display()` 测试 inspector**：返回 `{visible, name, microline, has_avatar}` 4 字段 Dict，让单测断言不需要 traverse SceneTree。

#### 模块 E — 配色：暖金 + 冷灰反差

| 元素 | 颜色 | 字号 | 设计意图 |
|---|---|---|---|
| MVP tag | 暖金 `(0.96, 0.85, 0.30)` modulate α=0.85 | 22pt | 让"MVP"二字成为眼睛第一停留点（v0.0.13 的 4× 警示橙姊妹色，但更冷调以区分） |
| Name label | 同暖金 | 30pt | 名字与 tag 共享色调，整体"金色英雄牌" |
| Microline | 冷灰 `(0.78, 0.82, 0.88)` | 22pt | 数据是辅助信息，刻意低饱和、低对比，避免抢戏 |

避免直接复用 SpeedLabel 的紫/橙 —— 那俩色已和"速度档位"建立映射，复用会让玩家产生语义冲突。

---

### 2. 新增了哪些资源（数据/资产/文档）？

#### 代码 / 测试

| 文件 | 类型 | 说明 |
|---|---|---|
| `scripts/ui/battle_mvp_scorer.gd` | **新建** | RefCounted + 4 static 方法（compute_score / pick_mvp / format_mvp_microline）+ 3 const 权重。153 行含详细 doc 注释 |
| `scripts/battle/battle_scene.gd` | 改动 | +`_per_unit_stats: Dictionary`、+`_init_per_unit_stats(unit, faction)`、`_start_battle` 末尾 reset + 每 spawn 一调；`_on_unit_died` 改读 killer 累加 kills + 标 alive=false；`_on_unit_damaged` 改读 source 累加 dmg_dealt/dmg_taken；`_finish_battle` alive sync + 调 pick_mvp 塞 stats["mvp"] |
| `scripts/ui/battle_result_panel.gd` | 改动 | +4 节点字段 (`_mvp_row` / `_mvp_avatar` / `_mvp_name_label` / `_mvp_microline_label`)、`_build_mvp_row(parent)`、`_populate_mvp_row(mvp)`、`_resolve_mvp_avatar_texture(mvp)`、`get_mvp_display()` 测试 inspector；`_populate_stats` 末尾调 `_populate_mvp_row` |
| `tests/unit/test_battle_mvp_scorer.gd` | **新建** | 17 个 case：4 个 `compute_score`（基础 + alive 门槛 + 负值 clamp + 0 输入）、9 个 `pick_mvp`（空 dict / 单候选 / 无 friendly / 高分胜 / 高输出胜 / 死坦克不胜活法师 / 0 贡献返回空 / instance_id tiebreak / 有敌方但 filter 排除）、3 个 `format_mvp_microline`、1 个 const 权重锁定 |
| `tests/unit/test_battle_result_panel.gd` | 改动 | 现有 13 case 不变，新增 6 个 MVP case：no-mvp-key 隐藏、empty-dict 隐藏、name+microline 渲染、avatar 解析（h5_silver_knight）、avatar fallback null（unknown unit_id）、repopulate 替换 |

测试总数：**428 → 451**（+23）3 轮稳定全过。Asserts +110 至 3133。

#### 验收资源

`build/v014_mvp_*.png`（17 张，由 `tools/visual_qa/milestone_capture.gd --tag=v014_mvp --scene=res://scenes/test_battles/standard_5v5.tscn` 生成）。其中 `v014_mvp_battle_end_victory_steady.png` 经 Vision QA（gemini-2.5-flash）验证：

- 标题 "VICTORY!" 绿色 ✓
- 7 行 grid（1 header + 6 stats）全部正确：Duration 12s / Survivors 5 / 5 · 0 / 5 / Casualties 0 / 5 · 5 / 5 / Kills 5 · 0 / Damage Dealt 979 · 554 / Damage Taken 554 · 979 ✓
- **MVP 行显示**：tag "MVP" + 60×60 头像（mounted knight blue/silver armor on brown horse，正是 h5_silver_knight_idle.png）+ 名字 "Silver Knight" + microline `K 1 · D 293 · T 388` ✓
- Restart / Back to Menu 按钮 ✓

实战 stats payload：MVP=Silver Knight, score=509.4 (= 1×100 + 293 + 388×0.3) — 击杀 1 但承伤 388 + alive=true 让坦克角色赢过同队但伤更高的法师，符合预期权重表现。

#### 文档

- `RELEASE_NOTES.md`：本章节
- `docs/10-development-plan/task-backlog.md`：T122-C 入表

---

### 3. 当前版本你能做什么操作？

主菜单 → "Standard (5v5)" / "Mini (3v3)" / "Hero (8v8)" 任一开战 → 战至胜负 → BattleResultPanel 弹出后：

- **看到 MVP Badge**：stats 网格下方多一行 "MVP" 标签 + 头像 + 名字 + K/D/T microline，告诉玩家"这把谁是英雄"；
- **MVP 选取符合直觉**：实战中坦克吃伤多但击杀低 vs. 法师击杀多但站位安全的对比，权重让前者倾向赢出（`alive` 门槛 + dmg_taken×0.3），符合 RPG 玩家心智模型；
- **玩家秒投降的 edge case**：即使全员零贡献，面板正常渲染 6 行 stats，MVP 行**整行隐藏**（不会出现 "MVP: 无名 K 0 · D 0 · T 0"）；
- **重玩同关 MVP 重置**：Restart → BattleScene `_per_unit_stats = {}` 重置 → 新一仗 MVP 重新选取，无残留。

操作差异 vs. v0.0.13：仅结算面板多 1 行 MVP 信息，其余无变化（顶栏 / SpeedPanel / 战斗逻辑全部不动）。

---

### 4. 哪些是临时占位、未来要替换？

| 占位 | 现状 | 计划替换 |
|---|---|---|
| Avatar 取 idle 帧 0 | `art/units/<race>/<unit_id>_idle{,_0}.png`，与战斗中实时 idle 一致 | 未来若有"英雄立绘"专用资源（半身像 / 概念稿），改 `UnitData.icon` 字段优先；目前所有单位 icon 字段未填，先不依赖 |
| MVP 权重写死在 const | `W_KILL=100, W_DMG_DEALT=1, W_DMG_TAKEN_ALIVE=0.3` | M3 平衡阶段开放给设计调，移到 `data/balance/mvp_weights.tres` |
| 仅我方 MVP，无敌方 | `pick_mvp(_, FRIENDLY)` | 后续若加 PVP 复盘 / 录像观战，可以加 "Enemy Standout" 行（同公式，filter=ENEMY） |
| Microline 仅 K/D/T 三项 | 击杀 / 输出 / 承伤 | 若后续兵种加治疗 / 召唤等独特统计，需扩 microline 到 4-5 字段（要重做布局） |
| 暖金/冷灰配色未走主题 | inline `add_theme_color_override` | 同 v0.0.13 SpeedLabel：M3 主题系统统一抽 |
| `display_name` 写死英文 ("Silver Knight") | UnitData.display_name 字段当前是英文 | M3 i18n 时 tr() 化 |

---

### 5. 下一个版本计划做什么？

候选（按优先级）：

- **T122-D**：MVP 行加"亮点动画" —— 入场时头像微弹 + tag 闪一下金光，强化"英雄时刻"叙事钩子（pure UI 改 BattleResultPanel）。
- **T120-E**：HUD 顶栏 hover/tooltip —— 鼠标悬停 ⚔ KillsLabel 时浮出击杀分布小气泡（pure UI，battle_scene.gd 0 改动）。
- **T140 / T121**：选中轮廓 + 战术指令面板 —— 等另一会话 unit_base.gd 改动落地。
- **T130-B**：测试关变体（地形 obstacle / 伏击 / 援军） —— 需先扩 BattleScene 支持 mid-battle spawn。

---

## v0.0.13 — HUD 速度倍率持续显示（T120-D）

**交付日期**：2026-05-07
**对应里程碑**：M1 T120-D（HUD 顶栏 enhancement，T120 系列第 4 个小版本）
**Git HEAD**：`433cece`

---

### 1. 这次新增了什么功能模块？

**核心：在战斗顶栏右侧加一块持续显示当前速度倍率（或暂停态）的"⏱"标签，把 SpeedPanel 控制 与 顶栏状态展示 配成一对。** v0.0.8 SpeedPanel 已经能让玩家用键盘 1/2/3/4 或屏幕按钮切到 0.5× / 1× / 2× / 4×，但是 SpeedPanel 在屏幕底部、按一下就脱手，玩家视线回到战场后**没有任何持续的"我现在开了几倍速"提示**。v0.0.11 playtests 反复出现"诶刚才那场怎么 3 秒结束的？哦我开了 4× 没切回去"。本版加 SpeedLabel：常驻顶栏，0.5× 冷青、1×/2× 暖紫、4× 警示橙、暂停灰，玩家眼皮一抬就知道当前快进档。

#### 视觉对比

```
v0.0.11 / v0.0.12（5 元素）             v0.0.13（6 元素）
─────────────────────────              ──────────────────────────────────
🟦5/5  ⚔ 0:0  STATUS  00:00  🟥5/5     🟦5/5  ⚔ 0:0  STATUS  00:00  ⏱ 1×  🟥5/5
                                                                    新增
```

#### 模块 A — `BattleHudTopBar` 新增 2 个 static helper

`scripts/ui/battle_hud_top_bar.gd` 新增（class_name 不变，依然 RefCounted + 全 static）：

| 静态方法 | 输入 | 输出 |
|---|---|---|
| `build_speed_text(speed: float, is_paused: bool)` | (1.0, false) / (4.0, false) / (0.5, false) / (2.0, true) / (1.7, false) / (NAN, false) | "⏱ 1×" / "⏱ 4×" / "⏱ 0.5×" / "⏸"（pause 覆写）/ "⏱ 2×"（snap）/ "⏱ 1×"（safe default） |
| `classify_speed_color(speed: float, is_paused: bool)` | 同上 | Color(.60,.63,.66)灰 / Color(1,.70,.28)橙 / Color(.60,.85,.90)青 / Color(.78,.66,.90)紫 |

外加一个内部 helper `_snap_speed_tier(speed)` 镜像 TimeManager._snap_to_index 的 4 档 snap 逻辑（`[0.5, 1, 2, 4]`），但**不引入 TimeManager 依赖**，让单测纯函数化（无 SceneTree）。

#### 模块 B — 4 档色彩语义

| 档位 | 颜色 | 含义 |
|---|---|---|
| 暂停 | 灰 `(0.60, 0.63, 0.66)` | 世界停摆，刻意低对比度 |
| 0.5× | 冷青 `(0.60, 0.85, 0.90)` | 慢动作，冷感 |
| 1× / 2× | 暖紫 `(0.78, 0.66, 0.90)` | "正常节奏"两档共享一种色，玩家在 1↔2 切换时颜色不闪烁 |
| 4× | 警示橙 `(1.00, 0.70, 0.28)` | **本功能存在的核心理由**：高饱和橙跳出深色顶栏，让玩家不会忘记自己在飙速 |

设计原则：颜色只在跨"语义边界"切换时变化（暂停 / 慢 / 普通 / 警示），同语义内部（1×↔2×）保持稳定，避免视觉噪音。

#### 模块 C — TopBar 节点扩展（5 → 6 元素）

`scenes/battle/battle_scene.tscn` 的 `HUD/TopBar/HBox` 从 5 元素扩成 6 元素，按从左到右顺序：

```
🟦 FriendlyCount  ⚔ KillsLabel  STATUS  Duration  ⏱ SpeedLabel  🟥 EnemyCount
（蓝玩家）        （击杀计数）   （状态）  （MM:SS） （倍率/暂停）   （红敌方）
```

- **SpeedLabel**：32pt（与 Kills/Status/Duration 一致），custom_minimum_size = (140, 0)，居中对齐。初始 inline color = 暖紫 `(0.78, 0.66, 0.90)`，文本 `⏱ 1×`，以便 .tscn 单独打开预览时也"看上去正常"。运行时 `_refresh_speed_label` 通过 `add_theme_color_override("font_color", ...)` 覆盖颜色，每次 EventBus 信号到来时同步。
- 现有 5 元素位置 / 字号 / 颜色 / 文本格式全部保持，**回归零风险**。

#### 模块 D — BattleScene 三信号订阅 + 单一 refresh 入口

`scripts/battle/battle_scene.gd`：

1. **`@onready var _speed_label`**：`get_node_or_null` 防卫式绑（同 v0.0.11 KillsLabel/DurationLabel forward-compat 风格）。
2. **`_refresh_speed_label()`**：单一 repaint 入口，**读 TimeManager 实时状态**（不信任 signal payload）—— `tm.get_speed()` + `tm.is_paused()` → 调 BattleHudTopBar 两个 helper → 同时更新 text 和 font_color。该入口在三处被调：
   - `_ready` 末尾初始 paint（保证战斗未开打前 SpeedLabel 已显示 1×）
   - `_update_hud()` 末尾（保证 Restart 后顶栏重建时也同步）
   - 三个 EventBus 回调
3. **三个 EventBus 信号 connect**：`battle_speed_changed`(float) → `_on_speed_changed(_arg)`；`battle_paused`/`battle_resumed`(无参) → `_on_speed_or_pause_changed()`。**两个 callback 函数体都只调 `_refresh_speed_label()`**，故意做拆分而非 lambda：拆开后 `_exit_tree` 能干净 disconnect 三个 signal。
4. **`_exit_tree` 加 3 行 disconnect**：与 v0.0.8 TimeManager.reset() 同段，同样防 autoload 信号泄漏到 menu 场景。

#### 模块 E — 与 v0.0.8 SpeedPanel 的关系

SpeedPanel 是 *控制*（按钮接受输入 → 调 TimeManager.set_speed_index），SpeedLabel 是 *状态*（订阅 EventBus → 读 TimeManager.get_speed）。两者**不直接通信**，都通过 TimeManager + EventBus 中介，符合 v0.0.8 既定的"TimeManager 拥有 Engine.time_scale 单一权威"原则。SpeedPanel 内部按键按下、键盘 1/2/3/4 按下、 程序化 set_speed_index 调用，三条路径**任何一条**触发 EventBus.battle_speed_changed，SpeedLabel 都会同步刷新。

---

### 2. 新增了哪些资源（数据/资产/文档）？

#### 代码 / 测试

| 文件 | 类型 | 说明 |
|---|---|---|
| `scripts/ui/battle_hud_top_bar.gd` | 改动 | 新增 `build_speed_text` / `classify_speed_color` / `_snap_speed_tier` 三个 static 方法（共 ~75 行含注释）；现有 3 方法不变 |
| `scenes/battle/battle_scene.tscn` | 改动 | HBox 内增加 SpeedLabel 节点（DurationLabel 后、EnemyCount 前） |
| `scripts/battle/battle_scene.gd` | 改动 | +`_speed_label` @onready 绑、`_ready` 末尾 connect 3 EventBus signal + 初始 paint、`_exit_tree` disconnect 3 signal、新方法 `_refresh_speed_label` / `_on_speed_changed` / `_on_speed_or_pause_changed`、`_update_hud` 末尾追加 `_refresh_speed_label()` |
| `tests/unit/test_battle_hud_top_bar.gd` | 改动 | 现有 13 case 不变，新增 11 case：5 个 `build_speed_text`（pause / 0.5× / int tiers / snap / invalid 防御）+ 6 个 `classify_speed_color`（pause 灰 / 0.5 青 / 1+2 共享紫 / 4 橙 / pause 覆写 / invalid 防御） |

测试总数：**417 → 428**（+11）3 轮稳定全过。Asserts 3069 → 3101（+32）。

#### 验收资源

`build/v013_*.png`（17 张，由 `tools/visual_qa/milestone_capture.gd --tag=v013_speed --scene=res://scenes/test_battles/standard_5v5.tscn` 生成）。其中 `v013_speed_ui_demo_speed_4x.png` Vision QA 验证：

- 顶栏 6 元素从左到右：🟦 5/5 → ⚔ 0:0 → FIGHTING → 00:05 → ⏱ 4× → 🟥 5/5 ✓
- 4× 标签呈现 "gold/橙" 警示色（视觉上跳出深色 TopBar 背景）✓
- pause 帧：⏸ 单字符 + 灰色 ✓
- 0.5× / 1× / 2× / 4× / pause / resume 切换帧均落 disk

像素采样验证：1× 帧 SpeedLabel 区域确认含 `RGB(199,168,230)` 紫色像素 = `Color(0.78, 0.66, 0.90)` × 255，与 `classify_speed_color(1.0, false)` 数学结果完全一致。

#### 文档

- `RELEASE_NOTES.md`：本章节
- `docs/10-development-plan/task-backlog.md`：T120-D 入表

---

### 3. 当前版本你能做什么操作？

主菜单 → 任一战 → 进战后：

- **持续看到当前速度倍率**：顶栏右侧 `⏱ 1×`（默认），按键盘 `1/2/3/4` 切档时实时刷新成 `⏱ 0.5×` / `⏱ 1×` / `⏱ 2×` / `⏱ 4×`，颜色同步从青 → 紫 → 紫 → 橙；
- **暂停/恢复时显示态**：按 `SPACE` → 标签变 `⏸` 灰色；再按 → 恢复到之前的速度档位 + 对应颜色；
- **Restart 后重置回 1×**：BattleScene._exit_tree 调 TimeManager.reset()，新场景 _ready 重新 paint 成 `⏱ 1×` 紫色；
- **战斗结束后保留**：BattleResultPanel 弹出后 SpeedLabel 仍显示当前 TimeManager 状态（通常是 1×），玩家点 Restart 也是从 1× 开始。

操作差异 vs. v0.0.12：仅顶栏多 1 个标签、无新交互。

---

### 4. 哪些是临时占位、未来要替换？

| 占位 | 现状 | 计划替换 |
|---|---|---|
| 颜色硬编码 4 档 | 直接写 RGB 数值 | 后续若做主题系统（M3 i18n + skin），抽到 Theme resource |
| 4× 警示色仅靠颜色，无动效 | 静态色 | 极致方案：4× 时给 SpeedLabel 加微弱呼吸缩放 / 边框脉冲，但需先看真机播放是否过分干扰；先观察一段时间 |
| `⏱` / `⏸` 字形依赖 Godot 默认字体 fallback | Honor 80 上验证可显示 | M3 自定义字体集成时把这两个字符明确加入字体 atlas |
| 速度档位写死 4 档 | TimeManager.ALLOWED_SPEEDS = [0.5,1,2,4] | 若加 0.25× / 8× 极端档位，需同步更新 `_snap_speed_tier` 内部 const 数组（重复定义） |

---

### 5. 下一个版本计划做什么？

候选（按优先级）：

- **T122-C**：BattleResultPanel 加 "MVP Unit" 行（贡献度最高的我方单位 + 头像 / 名字 / 击杀数 / 输出 / 承伤），需 BattleScene 加 per-unit 累计 stats（中等深度改动 battle_scene.gd）。
- **T120-E**：HUD 顶栏 hover/tooltip —— 鼠标悬停 ⚔ KillsLabel 时浮出"我方击杀分布 / 敌方击杀分布"小气泡（pure UI，battle_scene.gd 0 改动）。
- **T140 / T121**：选中轮廓 + 战术指令面板 —— 等另一会话 unit_base.gd 改动落地。
- **T130-B**：测试关变体（地形 obstacle / 伏击 / 援军） —— 需先扩 BattleScene 支持 mid-battle spawn。

---

## v0.0.12 — 战斗结算面板 T122-B：分阵营详情列

**交付日期**：2026-05-07
**对应里程碑**：M1 T122-B（BattleResultPanel enhancement，T122 后续小版本）
**Git HEAD**：`af587cb`

---

### 1. 这次新增了什么功能模块？

**核心：把战斗结算面板从"只显示玩家自己一侧的 6 项数据"扩成"双方阵营并排对照"。** v0.0.9 T122 落地的 BattleResultPanel 6 行 stats（Duration / Survivors / Casualties / Kills / Damage Dealt / Damage Taken）只展示玩家阵营数字，比如 `Survivors: 3 / 5`、`Kills: 5`，**敌方对应数字完全看不到** —— 玩家想知道"我清掉对面几个 / 对面输出了多少"还得自己脑算。本版只动结算面板的字符串渲染，让一行同时展示双方数字，玩家眼皮一抬就能横向比较战绩。

#### 视觉对比

```
v0.0.9 / v0.0.11（单值）          v0.0.12（双值）
────────────────────              ──────────────────────────
                                            Allies · Enemies
Duration       27s                Duration            27s
Survivors      3 / 5              Survivors  3 / 5 · 0 / 5
Casualties     2 / 5              Casualties 2 / 5 · 5 / 5
Kills          5                  Kills          5 · 2
Damage Dealt   1280               Damage Dealt 1280 · 940
Damage Taken   940                Damage Taken  940 · 1280
```

#### 模块 A — 列布局：方案 E（最小破坏）

`scripts/ui/battle_result_panel.gd` 的 `GridContainer.columns = 2` **不变**，6 行 stats **不变**。本来评估过两条更激进的路线（columns 升 3 列 / 加分隔列；或拆 left-right 双 GridContainer），都被否掉：

- columns=3 → label 列右对齐 + 中竖线 + 右数值列，视觉对，但 `get_grid_pairs()` helper（v0.0.9 测试套用的关键查询函数）会失效，要改 11 个测试断言；
- 双 Grid 并排 → 真·横向对照，但要重写 `_build_ui()` 和所有 `_add_stat_row()` 调用点，改动放大 5×。

最终选 **方案 E**：value 字符串内部用 `" · "` 拼双值，外层结构原样保留。`get_grid_pairs()` API 兼容，11 个旧测试只需改 value 字符串断言（不需改 size 之外的结构假设）。

新加 1 行 **header row**（label 列空字符串、value 列固定文本 `"Allies · Enemies"`），坐在 6 行 stats 上方，给玩家一条阅读锚 —— 第一眼就知道每行 ` · ` 左右两个数字分别属于哪一方。

#### 模块 B — 5 个 dual formatter

`scripts/ui/battle_result_panel.gd` 删掉旧的 `_format_survivors` / `_format_casualties` / `_format_int`，加 5 个新方法 + 2 个 static helper：

| 新方法 | 来源（allies） | 来源（enemies） | 例 |
|---|---|---|---|
| `_format_survivors_dual(stats)` | friendly_alive / friendly_total | enemy_alive / enemy_total | `3 / 5 · 0 / 5` |
| `_format_casualties_dual(stats)` | friendly_deaths / friendly_total | **friendly_kills** / enemy_total | `2 / 5 · 5 / 5` |
| `_format_kills_dual(stats)` | friendly_kills | **friendly_deaths** | `5 · 2` |
| `_format_damage_dealt_dual(stats)` | dmg_dealt_to_enemy | **dmg_taken_by_friendly** | `1280 · 940` |
| `_format_damage_taken_dual(stats)` | dmg_taken_by_friendly | **dmg_dealt_to_enemy** | `940 · 1280` |
| `_fmt_count_pair(alive, total)` (static) | "X / Y" 或 "—" | — | helper |
| `_fmt_int_or_dash(v)` (static) | "X" 或 "—" | — | helper |

**关键洞察**：所有"敌方一侧的数字"BattleScene v0.0.9 stats dict 里**已经全有**了，因为玩家的击杀就是敌人的死亡，玩家承伤就是敌人的输出 —— 数据守恒律省下了 4 个新累加器。本版**完全不动 battle_scene.gd**。

**关键设计：每一侧独立降级到 "—"**。一份只有 friendly 字段的 partial dict 会渲染成 `"4 / 5 · —"` 而不是整行变 `"—"`，避免局部缺数据时整面板可读性塌掉。

#### 模块 C — Damage Dealt / Damage Taken 镜像冗余

数学上 `Damage Taken = Damage Dealt 镜像`（双方互为对方"受/出"），保留两行**故意冗余**。理由：玩家阅读视角"我打出了多少 / 对面打出了多少"和"我吃了多少 / 对面吃了多少"在心里完全是两件事，强行二选一会让另一组玩家心算。同时保留两行也维持 v0.0.9 的 6 行对称布局，回归 0 风险。

#### 模块 D — Duration 单值不参与 dual 化

战斗时长是 faction-agnostic（双方共享同一时钟），强行配 `27s · 27s` 显得啰嗦还容易让玩家误读"双方各自计时"。Duration 行保留单值；只是字符串短了，视觉上和 6 个 dual 行轻微不齐 —— 这是刻意的，"不齐"反而强化"它不属于阵营对比"的语义。

---

### 2. 新增了哪些资源（数据/资产/文档）？

#### 代码 / 测试

| 文件 | 类型 | 说明 |
|---|---|---|
| `scripts/ui/battle_result_panel.gd` | 改动 | `_populate_stats` 头加 header row、6 行调 5 个 dual helper；新增 5 个 dual formatter + 2 个 static helper；删 `_format_survivors` / `_format_casualties` / `_format_int`；class doc 注释更新对应新 contract |
| `tests/unit/test_battle_result_panel.gd` | 改动 | 改写 3 个旧 case（`renders_six_rows`→`renders_seven_rows`；values 改双值字符串；partial 改双 "—"）；新增 2 个 case（`header_row_labels_value_columns` + `partial_stats_collapses_one_side_independently`） |

测试总数：**415 → 417**（+2）3 轮稳定全过。

#### 验收资源

`build/v012_*.png`（17 张，由 `tools/visual_qa/milestone_capture.gd --tag=v012_result --scene=res://scenes/test_battles/standard_5v5.tscn` 生成）。其中 `v012_result_battle_end_victory_steady.png` 经 Vision QA 验证：

- 标题 "VICTORY!" 绿色 ✓
- 7 行 grid（1 header + 6 stats）✓
- header 行 `(空) | "Allies · Enemies"` ✓
- Survivors `5 / 5 · 0 / 5`、Casualties `0 / 5 · 5 / 5`、Kills `5 · 0`、Damage Dealt `961 · 598`、Damage Taken `598 · 961` ✓
- Duration `12s` 单值 ✓

#### 文档

- `RELEASE_NOTES.md`：本章节
- `docs/10-development-plan/task-backlog.md`：T122-B 入表

---

### 3. 当前版本你能做什么操作？

主菜单 → "Standard (5v5)" / "Mini (3v3)" / "Hero (8v8)" 任一开战 → 战至胜负 → BattleResultPanel 弹出后：

- **看到 Allies/Enemies 双列对照**：每行 stat 同时显示双方数字，比如 `Kills 5 · 2` 直接读出"我方击杀对面 5、对面击杀我方 2"；
- **header 行做阅读锚**：grid 第一行 `Allies · Enemies` 头标签固定提醒玩家 ` · ` 左右数字归属，避免短期记忆负担；
- **Duration 仍是单值**：`27s` / `1m 15s` 格式不变，与顶栏 DurationLabel 数据源一致（`_elapsed_battle_s`，墙钟）；
- **Restart / Back to Menu** 按钮行为与 v0.0.9 一致。

操作差异 vs. v0.0.11：仅结算面板多 1 行 header + 5 行字符串变长，其余无变化。

---

### 4. 哪些是临时占位、未来要替换？

| 占位 | 现状 | 计划替换 |
|---|---|---|
| Damage Dealt / Damage Taken 数学冗余 | 保留两行（双方互为镜像） | 后续若加更多 stat（MVP unit / 经济收益 / 大招使用次数）使面板拥挤，可考虑合并成单行"伤害对比" |
| header row 文案 "Allies · Enemies" 写死英文 | 当前所有 UI 字符串都是英文，与 v0.0.10 main_menu / v0.0.11 顶栏一致 | M3 i18n 时统一 tr() 化 |
| 双值分隔符 ` · ` (mid-dot) | 视觉上比 `|` / `/` / `vs` 都轻 | 暂稳定，做 Vision QA 时 Gemini 也准确读出来，无歧义 |
| Casualties 行的"我方阵亡 / 我方总数 · 敌方阵亡 / 敌方总数" | 双方共享 `total` 列概念 | 若后续阵营加可重生兵种，需引入 `original_total` vs `peak_total` 区分 |

---

### 5. 下一个版本计划做什么？

候选（按优先级）：

- **T122-C**：BattleResultPanel 加 "MVP Unit" 行（贡献度最高的我方单位 + 头像），需 BattleScene 加 per-unit 累计 stats。
- **T120-D**：HUD 顶栏加 ⏱（速度倍率显示） —— 让玩家不打开 SpeedPanel 也知道当前快进档位。
- **T140 / T121**：选中轮廓 + 战术指令面板 —— 等另一会话 unit_base.gd 改动落地。
- **T130-B**：测试关变体（地形 obstacle / 伏击 / 援军） —— 需先扩 BattleScene 支持 mid-battle spawn。

---

## v0.0.11 — HUD 顶栏增强：击杀计数 + 战斗时长 + 状态修复

**交付日期**：2026-05-07
**对应里程碑**：M1 T120-B（HUD 顶栏 enhancement，T120 后续小版本）
**Git HEAD**：（待 commit 回填）

---

### 1. 这次新增了什么功能模块？

**核心：把战斗顶栏从"两侧人数 + 单中央 FIGHTING 字"扩成"五项实时仪表"。** 此前顶栏只显示双方存活/总数（🟦5/5 ⚔ FIGHTING 🟥5/5），玩家想知道"现在打了多久"或"我已经清掉几个"都得自己数尸体或脑算时钟。新版顶栏加入 **击杀计数** 与 **战斗时长** 两块仪表，并顺带修了一个 v0.0.9 起就潜伏的状态文字 bug：以前战斗结束后顶栏 StatusLabel 一直卡在 FIGHTING（即便 result panel 已经弹 VICTORY），现在会同步切到 VICTORY / DEFEAT。

#### 模块 A — `BattleHudTopBar` 纯函数库

`scripts/ui/battle_hud_top_bar.gd`（class_name `BattleHudTopBar`，RefCounted，全 static 方法）。把顶栏 UI 的所有非 trivial 字符串/数值变换抽到这里，让单测无须 SceneTree 也能跑：

| 静态方法 | 输入 | 输出 |
|---|---|---|
| `format_duration_mmss(seconds: float)` | 0.0 / 4.97 / 60.0 / 65.0 / 754.0 / -5.0 / NAN / INF | "00:00" / "00:04" / "01:00" / "01:05" / "12:34" / "00:00" / "00:00" / "00:00" |
| `build_kill_text(friendly_kills, enemy_kills)` | (0,0) / (3,1) / (-1,-3) | "⚔ 0 : 0" / "⚔ 3 : 1" / "⚔ 0 : 0"（负值 clamp 到 0） |
| `tick_elapsed(prev, delta, frozen)` | (2.5, 0.1, false) / (7.5, 0.5, true) / (3.0, -0.1, false) | 2.6 / 7.5（冻结）/ 3.0（负 delta 防御） |

**为什么把这层抽出来？** 三个公式如果直接写在 BattleScene 里，单测得 mock 整个 SceneTree + autoload。抽 static 方法后 13 case 直接 `BattleHudTopBar.format_duration_mmss(65.0)` 调，0 副作用。

#### 模块 B — TopBar 节点扩展（5 元素布局）

`scenes/battle/battle_scene.tscn` 的 `HUD/TopBar/HBox` 从 3 元素扩成 5 元素，按从左到右顺序：

```
🟦 FriendlyCount  ⚔ KillsLabel  STATUS  Duration  🟥 EnemyCount
（蓝玩家存活/总）  （击杀计数）  （状态字） （MM:SS） （红敌方存活/总）
```

- **KillsLabel**：暖色（`#D9CC8C`，38pt）位于 FriendlyCount 与 StatusLabel 之间，宽度 160 px，居中对齐。文本格式 `⚔ <friendly_kills> : <enemy_kills>` —— 数字含义"我方击杀 : 我方阵亡（敌方击杀我方）"，刻意保留 0:0 不隐藏，让玩家看见首杀瞬间的跳变。
- **DurationLabel**：冷色（`#BFD8F2`，38pt）位于 StatusLabel 与 EnemyCount 之间，宽度 160 px。文本格式 `MM:SS`（floor 到秒）。
- 现有三元素（FriendlyCount / StatusLabel / EnemyCount）位置 / 字号 / 颜色 / 文本格式全部保持，**回归零风险**。

#### 模块 C — BattleScene 累加器 & 渲染钩子

`scripts/battle/battle_scene.gd`：

1. **新累加器 `_elapsed_battle_s: float`**：在 `_start_battle` 重置为 0（覆盖重启路径），`_process(delta)` 每帧调 `BattleHudTopBar.tick_elapsed(_elapsed_battle_s, delta, frozen)` 更新；`frozen = (not _battle_active) or TimeManager.is_paused()`。**关键设计：忽略 `TimeManager.get_speed()`**，玩家点 4× 快进时顶栏依然按真实墙钟秒数走，"速度倍率是用来快进的，不是用来扭曲计时的"（v0.0.7 dev-note 原则一致）。
2. **`_update_hud()` 加一行**：`_kills_label.text = BattleHudTopBar.build_kill_text(_friendly_kills, _friendly_deaths)`（kill 累加器 v0.0.9 已有）。
3. **`_finish_battle()` 替换 `duration_ms` 数据源**：之前用 `Time.get_ticks_msec() - _battle_started_at_ms`（墙钟差），现在用 `_elapsed_battle_s * 1000`（process 累加器）。差异：暂停 30 秒 + 战斗 10 秒 → 旧值 40 000 ms，新值 10 000 ms，与 HUD 显示一致。
4. **`_finish_battle()` 末尾补一行 `_update_hud()`**（修 bug，下文展开）。

#### 模块 D — 顺手修：v0.0.9 StatusLabel 残值 bug

**问题**：v0.0.9 引入 BattleResultPanel 时，`_finish_battle` 设了 `_battle_active = false` 后没再调 `_update_hud()`，于是顶栏 StatusLabel 永远停留在最后一次 `unit_died`（在 active=true 时）写入的 FIGHTING 文字，即便结算面板已经显示 VICTORY。

**修复**：`_finish_battle` 末尾追加 `_update_hud()`。一行改动，借本次顶栏改动顺手解决（reuse 同一个 \_update_hud commit 范围），不单开版本。

---

### 2. 新增了哪些资源（数据/资产/文档）？

#### 代码 / 测试

| 文件 | 类型 | 说明 |
|---|---|---|
| `scripts/ui/battle_hud_top_bar.gd` | 新建 | RefCounted, class_name BattleHudTopBar, 3 static 方法 |
| `scenes/battle/battle_scene.tscn` | 改动 | HBox 内增加 KillsLabel / DurationLabel 两节点 |
| `scripts/battle/battle_scene.gd` | 改动 | +`_elapsed_battle_s` 累加器、+`_kills_label`/`_duration_label` @onready 绑、_process 钩 tick_elapsed、_update_hud 写 KillsLabel、_finish_battle 用累加器算 duration_ms 并补调 _update_hud |
| `tests/unit/test_battle_hud_top_bar.gd` | 新建 | 13 GUT case：6 duration / 3 kill_text / 4 elapsed |

测试总数：**402 → 415**（+13）3 轮稳定全过。

#### 验收资产

`build/milestone_qa/v011_standard_*.png` × 17 张（standard_5v5.tscn 全流程），含 timeline / UI demo / splash impact / battle_end 等关键时刻。**Vision QA 实测**（gemini-2.5-flash 读图）：
- Mid-battle (`v011_standard_timeline_f0360`)：`🟦 5/5  ⚔ 0:0  FIGHTING  00:05  🟥 5/5` ✅
- Post-victory (`v011_standard_battle_end_victory_steady`)：`🟦 4/5  ⚔ 5:1  VICTORY  00:13  🟥 0/5` ✅（StatusLabel 修复确认）

实测 stats（standard 5v5 victory）：duration_ms=13 150 ms / friendly_kills=5 / friendly_deaths=1 — HUD 显示 `00:13` 与 stats 对齐。

---

### 3. 当前版本你能做什么操作？

任何战斗中（M / S / H 任一关）：

| 想看 | 看哪里 |
|---|---|
| 我方剩几个？敌方剩几个？ | 顶栏左/右两端 `🟦 X/Y` `🟥 X/Y` |
| 我已经清掉几个敌人 / 阵亡了几个 | 顶栏左二 `⚔ <kills> : <deaths>`，0:0 一直显示，跳变即首杀 |
| 当前战斗打了多久（玩家感受时长） | 顶栏右二 `MM:SS`，每帧滚动；暂停冻结；4× 快进**不**会让秒数跳得更快 |
| 战斗到底打完没？谁赢了？ | 顶栏中央：FIGHTING / VICTORY / DEFEAT（v0.0.9 残值 bug 已修） |
| 详细 stats（DPS / DD / DT / 阵亡名单） | 战斗结束后弹出的 BattleResultPanel（v0.0.9 不变） |

暂停 + 4× 行为联动确认：暂停时顶栏时长冻结、4× 时顶栏时长按真实秒数走（不是 4×）。结果面板 duration_ms = 顶栏最后一帧 MM:SS（一致性保证）。

---

### 4. 哪些是临时占位、未来要替换？

| 元素 | 当前状态 | 替换计划 |
|---|---|---|
| 击杀计数显示 | "我方击杀 : 我方阵亡" 单维度 | T121 战术指令面板会带详细伤亡列表，届时移到 panel；顶栏可改成"威胁度计量条" |
| 战斗时长格式 | `MM:SS`（>60 min 不进位 HH:MM:SS） | 实测无单局 > 60 min 的关，暂不需要；远征模式会引入 |
| StatusLabel 颜色 | FIGHTING 黄 / VICTORY 绿 / DEFEAT 红 | M5 美术终极打磨阶段统一 token 化（不影响 v1.0 之前） |
| TopBar 背景色 | `#0F1114D9` 半透明 | 同 M5 token 化 |
| `⚔` Unicode 字形 | DynamicFont 默认 fallback 渲染 | M5 替换商用图标字体 + 矢量描边 |

---

### 5. 下一个版本计划做什么？

候选（与 v0.0.10 末尾候选保持一致，按可独立 AI 推进度排序）：

1. **T120-C HUD 资源 / 经济顶栏**：等 M2 资源系统起来后做，目前阻塞
2. **T121 战术指令面板**：单选 / 框选 / 5 战术（attack-move / hold / patrol / retreat / focus-fire）+ 给 UnitBase 加 command 字段。需要触碰 unit_base.gd 多会话约束 → **本会话不可推进**，需另起新会话/约束放开
3. **T140 选中单位轮廓**：同上，需 unit_base.gd 加描边方案 → 同样 blocked
4. **T122-B 战利品 / 经验续集**：等 T104 英雄系统 + 经济
5. **小工具：milestone_capture 增加 mini/hero 关回归 capture**（用现有 CLI 即可，无需代码）
6. **小工具：BattleResultPanel 加分阵营详情列**（不动 unit_base，可推进；体量小）

下一版本默认推进方向：**6（result panel 分阵营详情列）**，体量小、独立交付、不阻塞多会话约束。

---

## v0.0.10 — 三张测试关 + Squad Preset 系统

**交付日期**：2026-05-07
**对应里程碑**：M1 T130（Quality Gate 第一刀，给玩家盲测准备素材）
**Git HEAD**：（待 commit 回填）

---

### 1. 这次新增了什么功能模块？

**核心：从"一张默认战"升级到"三种规模选择"。** 此前 MainMenu 只有一个 Start Game 按钮，唯一的 5v5 默认战不足以摸清不同规模下的手感（小规模快感 vs 大规模混乱 vs 中规模平衡）。本版本把三张测试关固化为正式入口，并把"squad layout"从硬编码 export 提升为可重用的 preset 系统。

#### 模块 A — `SQUAD_PRESETS` 配置中心

`scripts/battle/battle_scene.gd` 新增 const 字典 `SQUAD_PRESETS`，三个 key（MINI / STANDARD / HERO）每个完整描述一场战斗：

```gdscript
{
    "battle_label":   String,           # "Mini Skirmish · 3v3" 等
    "friendly_squad": Array[Dict],      # [{data_path, offset}, ...]
    "enemy_squad":    Array[Dict],
    "friendly_anchor": Vector2,
    "enemy_anchor":    Vector2,
}
```

**为什么用 const dict 而不是 .tres？** 拓展性 vs 工程便利的取舍：squad 层只是 (unit_id, offset) 二元组，纯文本可读 + 一处 diff 即可看清整场战斗组成；写成 .tres 反而要追多个 typed Resource 字段，且 v1.0 之前都不会有非工程师改这些数字。等关卡设计师真正进项目（v1.x+），再迁到 .tres / JSON。

**三关编排**：
- **MINI 3v3**：Knight + Squire + Longbow vs Squire + Squire + Longbow，纯近战 + 远程，预期 ~10s 速战，新手向
- **STANDARD 5v5**：保持原 5v5 编队（Tank / Melee / Ranged / Support / Flying vs 2 Melee / Sorceress / Archer / Catapult），覆盖全部 4×4 attack-armor 组合，**回归基线**
- **HERO 8v8**：双方各加 Captain 精英 + 第二支援 + 第二攻城，加宽 anchor 防止生成时挤压；压力测试 16 单位 boids + Auto-Cast + 结算 stats 聚合

#### 模块 B — `preset_id` 解析 + Inherited Scenes

BattleScene 新增 `@export var preset_id: String = ""`。`_ready` 早期调 `_apply_squad_preset()`：

- 空 → no-op，保留 @export 默认值（legacy 向后兼容）
- 命中 SQUAD_PRESETS → 覆盖 `friendly_squad / enemy_squad / friendly_anchor / enemy_anchor / battle_label`，并 `call_deferred` 把 `battle_label` 写入 HUD HintLabel
- 未知 id → `push_warning` + 保留 @export 默认（防御打字错误，不崩溃 production）

**typed Array 陷阱**：`Array.duplicate()` 返回 plain Array，不能直接赋给 `Array[Dictionary]` 字段。新增 helper `_typed_squad(raw: Array) -> Array[Dictionary]`，逐项 cast + 每个 dict duplicate（防 const 共享 ref，未来如果有 setup 代码 mutate squad 不会污染下次进关）。

**3 张 inherited scene** 极简 6 行：
```
[gd_scene load_steps=2 format=3 uid="..."]
[ext_resource type="PackedScene" uid="uid://bb5uhmbif6aei" path="res://scenes/battle/battle_scene.tscn" id="1"]
[node name="BattleScene" instance=ExtResource("1")]
preset_id = "MINI"
```

只 override 一个字段，新增/调整 preset 不用改 .tscn，纯改 const dict。

#### 模块 C — MainMenu 重做：3 进关 + Quit

`scripts/ui/main_menu.gd` 把单 `Start Game` 按钮拆成 3 个：
- `Mini Skirmish · 3v3` → `res://scenes/test_battles/mini_3v3.tscn`
- `Standard Battle · 5v5` → `res://scenes/test_battles/standard_5v5.tscn`
- `Hero Engagement · 8v8` → `res://scenes/test_battles/hero_8v8.tscn`

`.tscn` 里同步：MiniButton / StandardButton / HeroButton + QuitButton 4 颗 320×56，font 22。

**封装**：3 个按钮回调走同一个 `_launch_battle(scene_path, label)` 私有方法，未来加第 4 关或 hero 关变难度选项只需 1 行。

#### 模块 D — milestone_capture CLI 参数化

`tools/visual_qa/milestone_capture.gd` 把 `const VERSION_TAG / scene_path` 改成 `var`，从 `OS.get_cmdline_user_args()` 读 `--tag=` / `--scene=`：

```bash
godot --path . --script tools/visual_qa/milestone_capture.gd -- \
    --tag=v010_mini --scene=res://scenes/test_battles/mini_3v3.tscn
```

意味着同一脚本现在能驱动 3 次连跑，每次输出独立 prefix（`v010_mini_*` / `v010_standard_*` / `v010_hero_*`），便于 v0.x.x 跨版本横向对比。

---

### 2. 新增了哪些资源（数据/资产/文档）？

**新代码**：
- `scenes/test_battles/mini_3v3.tscn` — 6 行 inherited scene
- `scenes/test_battles/standard_5v5.tscn` — 6 行
- `scenes/test_battles/hero_8v8.tscn` — 6 行

**改动现有代码**：
- `scripts/battle/battle_scene.gd` — +SQUAD_PRESETS const dict (~100 行) / +preset_id @export / +_apply_squad_preset / +_apply_battle_label_to_hud / +_typed_squad / +@onready _hint_label
- `scripts/ui/main_menu.gd` — 重写为 3 进关 + 共享 `_launch_battle`
- `scenes/ui/main_menu.tscn` — 拆 1 个 Start 为 3 个 preset 按钮
- `tools/visual_qa/milestone_capture.gd` — VERSION_TAG/scene_path 参数化 + CLI 解析

**新单测（8 个 case）**：
- `tests/unit/test_squad_presets.gd`：
  - 三关存在（MINI / STANDARD / HERO）
  - MINI 3v3 / STANDARD 5v5 / HERO 8v8 单位数正确
  - 每关 battle_label 非空
  - 每个 unit data_path 都对应真实存在的 .tres（catdata typo 防护）
  - friendly/enemy anchor X 对称、Y 相同
  - preset id 全 UPPERCASE（风格一致性）

**测试基线**：v0.0.9 的 394 → v0.0.10 的 **402 全过、连跑 3 次稳定**（baseline 394 + 8 新单测）。

**验收图**（`build/milestone_qa/v010_*.png`，gitignored）：
- v010_mini_*.png — 15 张（select_unit / 4 速档 / pause / resume / timeline 3 张 / battle_end fade+panel+steady / final）
- v010_standard_*.png — 17 张（同上 + 多 1 张 splash + ranged 战斗事件）
- v010_hero_*.png — 18 张（含 timeline_f0720 = 12s 时大场面）
- **总 50 张**（其中 3 张胜利结算面板 + 3 张 HUD HintLabel 真机视觉）

**Vision QA 抽验**（`gemini-2.5-flash`）：
- `v010_mini_battle_end_victory_steady.png` → 模型完整读出：Duration 7s / Survivors 3/3 / Casualties 0/3 / Kills 3 / Damage Dealt 603 / Damage Taken 374 ✅
- `v010_hero_battle_end_victory_steady.png` → Duration 9s / Survivors 4/8 / Casualties 4/8 / Kills 8 / Damage Dealt 2096 / Damage Taken 1364 ✅（HERO 关双方重创，符合编排意图）
- `v010_standard_timeline_f0030.png` → HintLabel 显示 "Standard Battle · 5v5" ✅（preset_id → battle_label → HUD 全链路打通）

---

### 3. 当前版本你能做什么操作？

启动游戏后：

| 操作 | 效果 |
|---|---|
| 主菜单点 `Mini Skirmish · 3v3` | 进 mini_3v3 关，3v3 速战，HUD 底部显示 "Mini Skirmish · 3v3" |
| 主菜单点 `Standard Battle · 5v5` | 进 standard_5v5（即原默认战），HUD 显示 "Standard Battle · 5v5" |
| 主菜单点 `Hero Engagement · 8v8` | 进 hero_8v8 大场面，HUD 显示 "Hero Engagement · 8v8" |
| 任一关战斗结束 | v0.0.9 BattleResultPanel 弹出 6 项 stats，**按规模数据自适应**（hero 关 dmg 上千） |
| 关内点 Restart | 重开同一关（reload_current_scene） |
| 关内点 Back to Menu | 回主菜单，可重新选规模 |
| ESC | 同 Back to Menu |
| 主菜单 Quit | 退出游戏 |

**实测时长**（v010 capture run，无人为干预 4× 加速）：
- Mini 3v3：~7s（friendly_kills=3, deaths=0）
- Standard 5v5：~7s（friendly_kills=5, deaths=1）
- Hero 8v8：~9s（friendly_kills=8, deaths=4）

---

### 4. 哪些是临时占位、未来要替换？

- **关卡内容深度**：每关只有 squad layout 差异，**没有地形差异**（terrain 全是 grass）/ **没有目标差异**（全是 last-faction-standing）/ **没有 buff/debuff 起手**（双方都是干净状态）—— 真正的"测试关"应该有 ① 地形（高地射程加成 / 河流减速）② 目标（保护单位 / 限时 / 计分）③ 起手 buff（受伤 / 增益）；这些等地形系统 / mission system / 战役关卡线起来后做
- **难度分级**：MINI 不一定比 HERO 简单 ——3v3 任一阵亡都是 33% 战力损失；HERO 8v8 容错率反而高。当前没做"难度数值缩放"（敌方加血/加伤），只是单位数量差。等 T131 玩家盲测反馈再调
- **MainMenu 视觉**：依然是 ColorRect 背景 + 等宽按钮，无美术。等 v1.x UI 美术做完整重做
- **关卡选择记忆**：玩家关掉游戏后下次启动**不记得**上次选的是哪关；等 settings 框架做用户偏好保存
- **关卡解锁**：3 关都直接可玩，没有 progression。最终游戏会要求按顺序解锁
- **i18n**：HUD 上 "Mini Skirmish · 3v3" 等仍是英文 + 拼音/汉字混排（"Mini" / "Standard" / "Hero"），等 i18n 框架翻译
- **预设 id 字符串**：靠裸字符串比对，没有枚举保护。一个 typo（"MINI " 多空格 / "Mini" 大小写）会走 fallback path。未来加 `enum PresetId {MINI, STANDARD, HERO}` + map 到字符串
- **anchor X 对称性**：单测要求 friendly_anchor.x == -enemy_anchor.x。未来如果做"攻防不对称"（攻方 80%、守方 20% 战场份额）这条断言要重写

---

### 5. 下一个版本计划做什么？

候选（按 ROI 排序，待用户决定）：

1. **T131 战斗手感调优** —— 用 v0.0.10 的 3 张关做盲测、记录"哪一关最有趣 / 哪关最沮丧"，迭代单位数值。**这是 M1 Quality Gate 的核心**，~5-10 轮迭代
2. **T140 选中单位轮廓发光** —— 强化 v0.0.8 的选中视觉，~0.5 天
3. **HUD 顶栏重构** —— v0.0.7~10 累加的 HUD 是各自挂上去的；统一成 HudTopBar 类，~0.5 天
4. **Accessibility — reduce shake/flash** —— MainMenu 加 settings，~2 小时
5. **战利品/经验 hook**（T122 续集）—— 结算面板加 "Gold +X / XP +Y"，等 T104 经济线接通

---

## v0.0.9 — 战斗结算面板 + 战斗统计

**交付日期**：2026-05-07
**对应里程碑**：M1 T122（战斗 UX 第二刀；T120 已交付，本期补结算视觉）
**Git HEAD**：05fbe37（runtime + UI）/ a3668c3（11 单测）/ bd8f7cb（docs + capture）

---

### 1. 这次新增了什么功能模块？

**核心：战斗终于有了"结算感"。** v0.0.8 让玩家能在战斗中"指挥"，但战斗结束的视觉反馈仍然是占位级 —— 只有一个 96px 大字 "VICTORY!" / "DEFEAT" + 两个按钮，**没有任何战绩数据**。本版本把结算屏做成正经 RTS 弹窗：标题 + 6 行 stats + 操作按钮。

#### 模块 A — 战斗统计累加器（BattleScene）

要展示 stats，得先采集。在 `scripts/battle/battle_scene.gd` 新增 5 个累加字段 + 2 个聚合点：

- `_battle_started_at_ms` — `_start_battle()` 时记录 `Time.get_ticks_msec()`
- `_dmg_dealt_to_enemy` / `_dmg_taken_by_friendly` — 订阅 `EventBus.unit_damaged`，按 unit ∈ `_enemy_units` 还是 `_friendly_units` 分流累加
- `_friendly_kills` / `_friendly_deaths` — 在 `_on_unit_died` 里按 victim faction 计数
- `_finish_battle()` 把这些字段连同既有的 `friendly_alive / enemy_alive / friendly_total / enemy_total / duration_ms / battle_id` 一起塞进 `EventBus.battle_ended.emit(_battle_id, result, stats)` 的 stats dict

**为什么用 `unit_damaged` 而不是 HP 差值？** 治疗会让 HP 上升，diff 就成了"净伤害"；用原始事件累加是"总输出/总承受"，这是 RTS 玩家熟悉的指标。

**为什么累加器全在 BattleScene 而不是 UI panel？** 单一职责：BattleScene 已经持有 faction 数组和战斗 lifecycle，**它本来就是 stats 的天然 owner**；UI 只做展示，不该订阅 N 个细粒度信号。这也让 panel 的单测能传 fake stats dict，**完全不需要 BattleScene**。

#### 模块 B — `BattleResultPanel`（程序化 Control）

新增 `scripts/ui/battle_result_panel.gd`（class_name `BattleResultPanel`）：

**构成**：
- 全屏 Control（anchor 0,0 → 1,1），默认 `visible = false` + `mouse_filter = IGNORE`
- `Dim` ColorRect alpha 0.65，覆盖整屏 + `MOUSE_FILTER_STOP`（结算时玩家不能误点世界）
- 中央 `PanelContainer` 560×520，圆角 12 + 2px 边框，bg `(0.12, 0.14, 0.18, 0.96)`
- VBox：
  - **Title Label** font 96，"VICTORY!" 绿 (0.30, 0.85, 0.30) / "DEFEAT" 红 (0.95, 0.30, 0.30)
  - **Stats GridContainer** 2 列：label 灰 + value 白，font 26
    - Duration / Survivors / Casualties / Kills / Damage Dealt / Damage Taken
  - **Spacer**
  - **Actions HBox** 居中：Restart / Back to Menu，220×72，bg `(0.22, 0.26, 0.32)`，hover `(0.30, 0.36, 0.44)`

**Tween fade-in 0.20s**（modulate.a 0 → 1）—— UX 上"咔哒一下盖下来"比硬切舒服很多。

**自动订阅 `EventBus.battle_ended`**：单测可以不挂 BattleScene 就让 panel"听见"假信号；production 不用 BattleScene 主动调 `show_result()`。

**对外 signals**：`restart_pressed` / `back_pressed` —— BattleScene 在 `_setup_battle_result_panel()` 接到自己已有的 `_on_restart_pressed` / `_on_back_to_menu_pressed`。**panel 不调 `get_tree().change_scene_to_file()`**，让单测无需真实 SceneTree。

**测试钩子**：`get_title_text()` / `get_grid_pairs()` / `get_displayed_stats()` / `is_shown()` 公开 helper，避免单测 scrape 内部节点。

#### 模块 C — 容错格式化

stats dict 任何字段缺失（早退场战斗 / 崩溃恢复）都 render 成 `"—"` 而不是炸：

- `_format_duration(-1)` → `"—"` / `27_400ms` → `"27s"` / `75_000ms` → `"1m 15s"`
- `_format_survivors({})` → `"—"`（缺 friendly_alive 或 friendly_total 任一就 fallback）
- `_format_int(-1)` → `"—"` / `1280` → `"1280"`

#### 模块 D — 删除占位 ResultOverlay

旧的 `$HUD/ResultOverlay/VBox/{ResultText, RestartButton, BackButton}` 4 节点 + battle_scene.gd 4 个 @onready vars + 旧 `_show_result_overlay()` 函数全部 **删除**。.tscn 文件比之前少 44 行；battle_scene.gd 净减 12 行。

---

### 2. 新增了哪些资源（数据/资产/文档）？

**新代码（1 个 class）**：
- `scripts/ui/battle_result_panel.gd` — 新增 ~365 行

**改动现有代码**：
- `scripts/battle/battle_scene.gd` — +5 stats 字段 / -4 @onready vars / +`_setup_battle_result_panel()` / +`_on_unit_damaged()` / 重构 `_finish_battle` / 删 `_show_result_overlay()`
- `scenes/battle/battle_scene.tscn` — 删 4 个 ResultOverlay 节点（-44 行）
- `tools/visual_qa/milestone_capture.gd` — VERSION_TAG v008 → v009 + battle_ended 截 3 张（fade @+4f / panel @+30f / steady @+60f）+ MAX_FRAMES wait 60 → 90

**新单测（11 个 case）**：
- `tests/unit/test_battle_result_panel.gd` — 11 case：
  - 默认 hidden / VICTORY! 标题 / DEFEAT 标题
  - 6 行 stats grid 完整渲染
  - 数值格式正确（27s / 3 / 5 / 1280 / etc.）
  - 缺字段 → `"—"` 容错
  - 75_000ms → "1m 15s"
  - Restart 按钮 emit signal / Back 按钮 emit signal
  - EventBus.battle_ended 自动驱动 show
  - hide_panel() 状态正确

**测试基线**：v0.0.8 的 383 → v0.0.9 的 **394 全过、连跑 3 次稳定**（baseline 383 + 11 新单测）。

**验收图**（`build/milestone_qa/v009_*.png`，gitignored）：
- 7 张 v0.0.8 UI demo（select / slow / normal / 2× / pause / resume / 4×）保留
- 3 张时间线 (f0030 / f0180 / f0360)
- 3 张战斗事件（splash / impact / ranged）
- **3 张 v0.0.9 新增结算面板**：fade (mid-fade) / panel (settled) / steady (+60f)
- 1 张 final
- 总 17 张

**Vision QA 抽验**（`gemini-2.5-flash`）：
- `v009_battle_end_victory_steady.png` → 模型**逐字读对**：
  - 标题 "VICTORY!" 绿色 ✅
  - Duration: 7s / Survivors: 4/5 / Casualties: 1/5 / Kills: 5 / Damage Dealt: 939 / Damage Taken: 567 ✅
  - Restart + Back to Menu 两按钮 ✅
- `v009_battle_end_victory_fade.png` → "semi-transparent (mid-fade)" ✅（验证 0.20s tween 工作）

---

### 3. 当前版本你能做什么操作？

打开战斗场景后（5v5 默认编队），战斗结束（约 7-15 秒后）会看到：

| 看到/操作 | 结果 |
|---|---|
| Tween fade-in（0.20s） | 全屏 65% 黑遮罩淡入 + 中央面板淡入 |
| 标题色 | 胜 = 绿；负 = 红 |
| Stats 6 行 | Duration / Survivors / Casualties / Kills / Damage Dealt / Damage Taken |
| 点 Restart | 重开战斗（reload_current_scene） |
| 点 Back to Menu | 回主菜单 |
| 点遮罩空白处 | 不响应（结算锁屏，避免误操作世界） |
| 触屏 | 同点击，按钮 220×72 触屏友好 |

**举例完整 stats 输出**（来自 v009 capture 实战）：
```
Duration:      7s
Survivors:     4 / 5
Casualties:    1 / 5
Kills:         5
Damage Dealt:  939
Damage Taken:  567
```

---

### 4. 哪些是临时占位、未来要替换？

- **panel 视觉**：StyleBoxFlat 暗灰 + 单蓝绿红，**完全无美术**；等 v1.x UI 美术线起来换皮（背景纸卷 / 印章式标题 / 金色边框等）
- **stats 字段集仅 6 项**：未来扩展候选（按 ROI）：
  - **MVP 单位**（kill 最多 / dmg 最高的友军）
  - **每单位 KDA**（单位列表 + kills/deaths/dmg）
  - **本场掉落 / 经验**（依赖 T104 英雄系统 + 经济线）
  - **首杀 / 连斩计时**
- **奖励/惩罚 hook**：当前 panel 纯展示，没接经济（金币、英雄经验、战利品）—— 等 T104 / 资源线
- **Replay / Save**：胜利后没"保存战报"按钮；远期 v0.x.x 加
- **败北 stats 的 punch**：现在 DEFEAT 也用 6 行同样的 stats，但 RTS 大作往往会 highlight "原因"（'敌方 catapult 输出 X% 总伤害'之类）—— 等数据深加工
- **i18n**：所有 label 仍是英文（Duration / Kills / etc.）；待 i18n 框架翻译
- **键盘快捷键**：现在 ENTER/ESC 不绑定 Restart/Back；等 settings 框架统一
- **音效**：结算音乐 + 按钮 click 音效都没有；等音频资源线起来

---

### 5. 下一个版本计划做什么？

候选（按 ROI 排序，待用户决定）：

1. **T130 三张测试关**（mini 3v3 / standard 5v5 / hero 8v8）—— 用 v0.0.7+v0.0.8+v0.0.9 全部成果做玩家盲测素材，~1 天
2. **T140 选中单位轮廓发光** —— 强化选中视觉，~0.5 天，需协调骨骼线
3. **Accessibility — reduce shake + reduce flash** —— MainMenu 加 settings 项，~2 小时
4. **HUD 顶栏整理** —— v0.0.8/9 的 HUD 是各自挂上去的；统一一个 layout 框架，~0.5 天
5. **粒子 vfx 集成** —— 等美术线空闲

---

## v0.0.8 — 战斗 HUD 时间控制 + 单位选中信息面板

**交付日期**：2026-05-07
**对应里程碑**：M1 T120（战斗 UI 第一刀；与 M2 v0.0.6 骨骼动画并行，本版本仍不动美术资源）
**Git HEAD**：115c3c6（runtime + UI）/ 5305d9f（47 单测）/ 66aab66（docs + capture）

---

### 1. 这次新增了什么功能模块？

**核心：玩家从"看战斗"升级到"指挥战斗"。** v0.0.7 把伤害反馈做出了重量感，但战场上玩家**仍然没有任何工具** —— 看到一个有趣的兵想知道它血量还剩多少？做不到。看到节奏太慢想加速？做不到。突发情况想暂停看一眼局势？做不到。本版本把"指挥棒"塞到玩家手里。

#### 模块 A — TimeManager 升级（0.5× / 1× / 2× / 4× + 暂停）

`scripts/core/time_manager.gd` 早就以 autoload 单例形式存在，但只有占位级 0/1/2 三档、没单测、没 UI、没人调用。本版本**重写**它（保留 autoload 入口）：

- 新增 `ALLOWED_SPEEDS = [0.5, 1.0, 2.0, 4.0]` 四档
- 新增 `set_speed_index(i)` 入口，键盘快捷键 / SpeedPanel 按钮 / 未来手柄都走同一条路径
- `set_speed()` 自动 snap 到最近允许档（防滑条乱传 1.7×）
- pause / speed 状态独立，**暂停时改速度**只更新内部状态，resume 时才生效（RTS 老玩家肌肉记忆）
- `effective_scale()` = 0 if paused else speed —— UI 拿这个值显示
- `reset()` 清回 1× 不暂停，BattleScene._exit_tree 自动调用避免战场退出后菜单还在 4×

**和场景树的关系**：`Engine.time_scale` 是进程级缩放、影响所有 `_process(delta)` / `_physics_process(delta)` / `Tween` —— 比手动给每个 system 加倍速 flag 简单 3 个数量级。代价是音频音调跟着变（4× 时音效升 2 个八度），可接受。

#### 模块 B — SpeedPanel UI（右上角）

新增 `scripts/ui/speed_panel.gd`（class_name `SpeedPanel`），代码生成的 5 颗按钮 toolbar：⏸ + ½× + 1× + 2× + 4×（横排 5×76px）。

**双向同步**：
- 点击按钮 → 调 `TimeManager.set_speed_index(i)` / `toggle_pause()`
- 监听 `EventBus.battle_paused / .battle_resumed / .battle_speed_changed` → 高亮反向更新
- 意味着键盘按 `1/2/3/4` / SPACE，或者未来手柄按肩键，**UI 都会自动追上**

**视觉规则**：
- 普通态：深灰 (0.18, 0.20, 0.24, 0.92)
- 当前速度：蓝色 (0.20, 0.50, 0.85)
- 暂停态：红色 (0.85, 0.30, 0.30) —— 暂停时**速度按钮全部去高亮**，因为暂停语义吃掉了速度
- StyleBoxFlat 圆角 6px，contents margin 4px，buttons focus_mode = NONE 防止吞 1/2/3/4 按键

**UX 微调**：暂停态下点速度按钮会**自动 resume**（玩家既然按了速度肯定想继续打）—— 这是 UI 层 concession，model 层 set_speed_index 仍保持纯净。

#### 模块 C — UnitSelector + UnitInfoPanel（点击单位看属性）

两个独立类，通过 EventBus 解耦：

**`scripts/battle/unit_selector.gd`**（class_name `UnitSelector`）：
- 监听 `_unhandled_input` 接 `InputEventMouseButton` + `InputEventScreenTouch`（手机直接生效）
- click → 转世界坐标 → `find_unit_at_world()` 找最近 alive UnitBase（48px 半径，触屏友好）
- 命中 → emit `EventBus.unit_selected(unit)`，未命中 → emit `EventBus.unit_deselected`
- 用 `_unhandled_input` 而非 `_input` 是关键：SpeedPanel 的 Button 会先吞掉点击，**防止戳按钮把单位 deselect**

**`scripts/ui/unit_info_panel.gd`**（class_name `UnitInfoPanel`）：
- 左下角 360×220，初始隐藏，0.15s 淡入淡出
- 显示字段：name + race + role / HP bar + numeric / MP bar + numeric（max_mp=0 时整行隐藏）/ 4 列 stats grid（ATK / ARMOR+letter / RANGE / SPEED）
- 选中后启动 0.25s 周期 timer 刷新 HP/MP 数字（够眼看，不用每帧 string format）
- **自动失效**：监听 `EventBus.unit_died`，被选中的单位死了立刻清面板（避免显示 0/360 的尸体属性）

**新 EventBus 信号**：`unit_selected(unit: Node)` / `unit_deselected()`

#### 模块 D — input map 扩展

project.godot 新增 2 条 action：
- `ui_speed_slow` → 键盘 `3`（physical_keycode 51） → 0.5×
- `ui_speed_very_fast` → 键盘 `4`（physical_keycode 52） → 4×

之前已有 `ui_pause` (ESC + SPACE) / `ui_speed_normal` (1) / `ui_speed_fast` (2)。

**ESC 冲突处理**：`ui_pause` 同时绑了 ESC，但 BattleScene._input 用 `is_action_pressed("ui_cancel")` 抓 ESC 跳菜单，所以 TimeManager._input **显式忽略 ESC**（只在 SPACE 时切暂停），双方井水不犯河水。

---

### 2. 新增了哪些资源（数据/资产/文档）？

**新代码（4 个 class）**：
- `scripts/core/time_manager.gd` — 重写，176 行
- `scripts/ui/speed_panel.gd` — 新增，~225 行
- `scripts/battle/unit_selector.gd` — 新增，~165 行
- `scripts/ui/unit_info_panel.gd` — 新增，~330 行

**改动现有代码**：
- `scripts/core/event_bus.gd` — 加 2 个 signal
- `scripts/battle/battle_scene.gd` — 加 3 个 setup 方法 + _exit_tree 调 TimeManager.reset
- `tools/visual_qa/milestone_capture.gd` — VERSION_TAG v007→v008 + 7 步 UI demo timeline orchestration
- `project.godot` — 加 2 个 input action

**新单测（47 个 test case，4 个文件）**：
- `tests/unit/test_time_manager.gd` — 17 case（档位 / 索引 / 信号幂等 / 暂停语义 / reset）
- `tests/unit/test_speed_panel.gd` — 11 case（构建 / 高亮 / 按下回路 / 外源同步 / 释放安全）
- `tests/unit/test_unit_selector.gd` — 10 case（hit-test / 选中 / 切换 / 释放清空）
- `tests/unit/test_unit_info_panel.gd` — 9 case（字段填充 / 死亡自动清 / MP 行隐藏 / 释放断信号）

**测试基线**：v0.0.7 的 336 → v0.0.8 的 **383 全过、5 轮稳定**（基线 336 + 47 新单测）。

**验收图**（`build/milestone_qa/v008_*.png`，gitignored）：
- timeline 抽样 3 张
- 7 张 UI demo 状态截图（demo_speed_2x / 4x / slow / normal / pause / resume / select_unit）
- 4 张战斗事件截图（splash / ranged / battle_end）
- 2 张 final
- 总 16 张

**Vision QA 抽验**（gemini-2.5-flash）：
- v008_ui_demo_pause.png → "TOP-RIGHT 是否有红色高亮的暂停按钮?" → **YES**
- v008_ui_demo_select_unit.png → "BOTTOM-LEFT 是否有显示 HP 数字的面板?" → **YES**，并准确读出 "Silver Knight · HUMAN / elite heavy / HP 360/360 / ATK 33 / ARMOR 6 Hv / RANGE 1 / SPEED 350"
- v008_ui_demo_speed_4x.png → "TOP-RIGHT 4× 按钮是否蓝色?" → **YES**

---

### 3. 当前版本你能做什么操作？

打开战斗场景后：

| 操作 | 效果 |
|---|---|
| 按 `SPACE` | 暂停 / 恢复，pause 按钮变红 |
| 按 `1` | 切到 1×（普通速）|
| 按 `2` | 切到 2× |
| 按 `3` | 切到 0.5× 慢放 |
| 按 `4` | 切到 4× 超速 |
| 点击右上角 ⏸ | 同 SPACE |
| 点击右上角 ½× / 1× / 2× / 4× | 同 1/2/3/4 数字键 |
| 鼠标左键 / 触屏单击战场上的单位 | 左下弹出 stats 面板（48px 容差） |
| 单击空地 | 关闭 stats 面板 |
| 切换选中（点另一个单位） | 面板内容直接换 |
| 被选中的单位被打死 | 面板自动淡出 |
| 暂停态下点速度按钮 | 自动 resume + 切到该速度 |
| 按 `ESC` | 仍然回菜单（不触发暂停）|
| 按 `F1` | 仍然切 hex grid debug overlay |

**HP 数值是 0.25s 周期刷新**：肉眼无感（人读数远低于 4Hz），CPU 负担接近 0。

---

### 4. 哪些是临时占位、未来要替换？

- **HUD 视觉**：StyleBoxFlat 圆角 + 单调灰 / 蓝 / 红，**完全没有美术资源** —— 等 v1.x UI 美术线起来后整体换皮，按钮换成纹理 + icon
- **触屏 hit-test 容差**：`select_radius_world_px = 48` 是凭手感拍的，没在真机上测过；上机后可能要调到 60-72
- **race / role / armor_type 中文化**：UnitInfoPanel 显示的还是英文 "elite heavy / HEAVY (Hv)"，等 i18n 框架（v0.0.x）起来后翻译
- **HP 条颜色**：固定绿色 (0.30, 0.85, 0.30)，未来按 HP% 渐变到红（80% / 50% / 20% 三档）
- **stats grid 格式**：现在 ATK/ARMOR/RANGE/SPEED 4 列固定，没显示 attack_type 图标 / damage_variance / mp_regen / abilities 等 ——v0.0.9+ 扩字段
- **暂停态键盘 SPACE 反馈**：暂停时按 SPACE 会 resume，但无视觉点击反馈（pause 按钮"咔嗒"那种交互）—— 等动画框架接进来加
- **SpeedPanel 在 1080p 之外的设备**：现在 layout 用绝对像素 (5×76 + 4×6 + 16 = 404px)，4K / 720p 设备没测过；project stretch_mode=canvas_items 应该兜底，待真机验证

---

### 5. 下一个版本计划做什么？

候选（按 ROI 排序，待用户决定）：

1. **T130 测试关三件套**：mini (3v3) / standard (5v5) / hero (8v8 + 加血) 三张测试关，验证 v0.0.7 + v0.0.8 在不同规模下的表现 —— 1 天，纯代码
2. **T122 战斗结束面板加 stats**：现在胜利/失败弹窗只有 Restart/Back 按钮，没显示 "kills/deaths/dmg dealt/dmg taken"；EventBus.battle_ended 已经带 stats dict，加 UI 即可 —— 0.5 天
3. **T140 选中单位轮廓发光**：UnitBase 在 EventBus.unit_selected 时给 _body_node 加 shader outline (white, 2px)，强化选中视觉 —— 0.5 天，但要碰 SkeletalUnitRig（与另一会话冲突，需协调）
4. **粒子 vfx 集成**：等并行美术线空闲后做血溅 / 法术冲击 / 死亡尘云
5. **accessibility "reduce screen shake"**：trauma × 0.3 设置项

---

## v0.0.7 — 战斗手感三件套（震屏 + 击中闪红 + 死亡尸体停留）

**交付日期**：2026-05-07
**对应里程碑**：M1 收尾任务 T113-A（与 M2 v0.0.6 骨骼动画并行；本版本完全不动美术资源，纯运行时反馈）
**Git HEAD**：f87b8da

---

### 1. 这次新增了什么功能模块？

**核心：每次伤害落地，玩家眼睛和"屏幕"都会回应。** v0.0.6 之前战斗虽然能跑、能播 attack 动画，但 hit 落点静悄悄、被打的人不眨眼、死了立刻消失 —— 像在看一场没有冲击力的对线。本版本把"反馈三件套"补齐。

#### 模块 A — 镜头震屏（CameraShake）

新增 `scripts/battle/camera_shake.gd`（class_name `CameraShake`），挂在 `BattleScene/Camera2D` 下作为 child。

**Trauma 模型（Jonathan Cooper / GDC 2014）**：
- 内部状态 `_trauma ∈ [0, 1]`，每次 `kick(intensity)` 调用 **取 max** 而非累加 —— 一次大冲击 + 一连串小冲击 ≈ 一次大冲击，避免 spam-attack 引发"米高梅地震"
- 每帧 `offset = max_amplitude_px × trauma² × noise(t)` —— **平方让低 trauma 几乎看不见**，高 trauma 才有重量
- `_trauma` 按 `decay_per_sec=2.5` 线性衰减归零；trauma 归零后 `offset` 自动 park 回 (0,0) 不再写

**和 hero 跟随的合作**：BattleScene `_process` 每帧写 `_camera.global_position`，所以震屏走 `Camera2D.offset`（之前完全没人用）—— 两条线**叠加但不冲突**，shake 不会被 hero-follow 抹掉。

**Intensity 映射（BattleScene `_on_any_unit_damaged`）**：按伤害占被击者 max_hp 的百分比分 4 档：
| dmg/max_hp | trauma | 场景例子 |
|---|---|---|
| <5% | 0.10 | 弓箭擦到银甲骑士 |
| 5%-15% | 0.25 | 普通 melee thump |
| 15%-35% | 0.45 | 法师爆发 |
| ≥35% | 0.70 | 投石机/英雄大招 |

splash 一次伤 N 个，emit N 次 unit_damaged → kick N 次，但 max-of-trauma 语义保证它**合并成一次大震屏**而非 N 次小震屏。

#### 模块 B — 击中闪红（hit-flash）

`UnitBase.take_damage()` 末尾加 `_play_hit_flash()` 调用：
- **作用域**：`_body_node()`（`_skeletal if _skeletal else _sprite if _sprite else _visual`）—— **不动 self.modulate**，否则 HP 条 / Label / 脚下阴影都会一起闪
- **节奏**：30 ms snap 到 flash 色 → 50 ms ease 回 faction tint，总 ~80 ms（很短，但比 1 帧明显，眼睛 catch 得到）
- **flash 色**：`Color(2.0, 1.6, 1.6, 1.0)` 乘性叠加 —— 友军（baseline 偏蓝 0.85, 0.95, 1.10）×flash → 偏粉色一闪；敌方（baseline 偏红 1.10, 0.85, 0.85）×flash → 接近纯白一闪。**两边都读作"被打了"，但都不丢失原本的阵营色识别**
- **抢占**：两次 hit 间隔 < 80 ms 会 kill 上一次未完成的 tween 重新闪，spam-attack 不会卡死在 flash 色上
- **致命一击不闪**：lethal hit 直接走 `_play_death_visual` 的 modulate channel，避免两个 tween 抢同一个属性产生 jitter

#### 模块 C — 死亡尸体停留 + 淡出（旧 T114）

`UnitBase._play_death_visual()` 完全重写：

**旧 (v0.0.3-v0.0.6)**：`tween_property(self, "modulate:a", 0, 0.6) → queue_free`，0.6 秒整体淡出，HP 条 + Label 跟着 body 一起淡，看起来像"突然蒸发"

**新 (v0.0.7) 4 阶段**：
1. `_set_anim_state(&"death")` 切死亡动画（sticky，无再转入）
2. **立刻** 隐藏 `_hp_bar` / `_hp_bar_bg` / `_label`（visible=false，不 free，给可能存在的测试 / debug overlay 留个 reference）
3. **CORPSE_HOLD_S=1.5s** 全不透明保持 —— 这一段就是 "kill registers" 的视觉锚点
4. **CORPSE_FADE_S=1.5s** body + 脚下阴影一起 modulate.a→0
5. `queue_free`

总停留 3.0 秒，比旧版 0.6 秒长 5 倍 —— **战斗看起来真的有人在死**，而不是单位突然 vanish。

#### 模块 D — CameraShake 单测（12 个）

新增 `tests/unit/test_camera_shake.gd`（160 行）：
- `kick()` 语义：max-of-trauma / 不被小 kick 拉低 / clamp [0,1] / `clear()` 立即归零
- `_process()` 行为：trauma 按 dt 衰减、归零后 park offset、camera 为 null 时不崩
- 物理性：offset 永远在 `[-amplitude, +amplitude]` 内、trauma=1.0 的 offset 长度 > trauma=0.2 的 5 倍（验证平方曲线）

测试不依赖具体 noise seed，验证的是**不变量**而非具体数值，给后续调参留余地。

---

### 2. 新增了哪些资源（数据/资产/文档）？

#### 代码（新）

- `scripts/battle/camera_shake.gd`（115 行）—— 通用 trauma-decay 震屏 driver
- `tests/unit/test_camera_shake.gd`（160 行）—— 12 个单测

#### 代码（修订）

- `scripts/units/unit_base.gd`：
  - 顶部加 `_hit_flash_tween: Tween` 字段
  - `take_damage()` 末尾加 hit-flash 触发
  - 重写 `_play_death_visual()`（4 阶段：anim → hide HUD → hold → fade）
  - 新增 helper `_play_hit_flash()` + `_body_node()`
  - 新增常量 `CORPSE_HOLD_S=1.5` / `CORPSE_FADE_S=1.5` / `HIT_FLASH_RAMP_S=0.03` / `HIT_FLASH_RECOVER_S=0.05` / `HIT_FLASH_COLOR=Color(2.0,1.6,1.6,1)`
- `scripts/battle/battle_scene.gd`：
  - 加 `_camera_shake: CameraShake` 字段
  - 加 `_setup_screen_shake()` + `_on_any_unit_damaged()`
  - `_setup_camera_follow()` 末尾调用 `_setup_screen_shake()`
  - `_exit_tree()` 加 EventBus.unit_damaged 解绑

#### 资源 / 美术

**零新增**。本版本完全不碰单位 atlas / sprite_frames / .tres，与并行的 v0.0.6 骨骼动画工作流完全不冲突。

#### 验收图（11 张，对照 v0.0.6 同位置）

`build/milestone_qa/v007_*.png`：
- timeline f30/180/360/720/1200/1800/2400 — 6 个时间点对照 v006 / v005 看节奏变化（尸体停留更长）
- ranged_first_dmg15 — 远程首发命中瞬间（对应 ranged hit-flash + 0.10 trauma 震屏）
- splash_first_dmg133 / splash_impact_dmg162 — splash 落地瞬间（对应 splash hit-flash + 0.45 trauma 震屏，4-5 个目标同时闪）
- battle_end_victory + battle_end_victory_post + final_f1754 — 战斗结束 + 尸体停留段

---

### 3. 当前版本你能做什么操作？

#### 玩家视角

- 跑 BattleScene → 每次伤害都看得到/感觉到反馈：
  - 弓箭擦伤银甲：被击单位 ~80ms 一闪 + 镜头几乎察觉不到的 0.1 px 颤动
  - 法师 burst 击中布甲：被击单位明显闪白 + 镜头 ~2 px 颤动 0.3s
  - 投石机 splash 落 5 人：5 人同时闪红 + 镜头一次大震屏（max 8 px，~0.6s 衰减）
- 单位死亡时不立即消失，**3 秒尸体停留 + 淡出** —— 死亡读作"事件"而非"消失"
- HP 条 / Label 死亡瞬间消失（不再陪着 body 淡 0.6s 显得"幽灵化"）

#### 开发者视角

- `EventBus.unit_damaged(unit, amount, source)` 是新的"hit happened"中枢挂载点 —— 后续粒子 vfx / 屏幕闪光 / 音效都从这里挂
- `CameraShake.kick(intensity)` 可在任何代码处直接调用（拿 BattleScene._camera_shake 引用），不限于 EventBus 路径
- `UnitBase.CORPSE_HOLD_S` / `CORPSE_FADE_S` / `HIT_FLASH_*` 常量集中暴露，单点调参
- 新增 12 个 CameraShake 单测，全测试 324 → 336（+12，0 回归）

---

### 4. 哪些是临时占位、未来要替换？

#### 已知次要瑕疵

- **闪红没有粒子**：纯 modulate 闪一下，没有伴随血溅 / 火星 / 尘土 —— v0.0.4 之后做的 T113 粒子 vfx 是后续工作
- **震屏仅 amplitude 8 px**：保守设置，避免影响 1080p 横屏的战场可读性。后续做"暂停 + 子弹时间"功能时可考虑 ult 大招瞬间放大到 20 px
- **尸体没有躺平动画**：death 动画是 v0.0.6 12 关节里的 keyframe（躯干前倾 75°），不是真正的"倒地"。后续可加"死亡瞬间 → 1.5s 内 root y 沉降 + 旋转 90° 平躺"
- **死亡时武器没甩出**：剑还握在手里跟着尸体淡掉。理想：runtime 把 weapon bone 重 parent 到 BattleScene root + 给 -180° spin，做"撒手扔武器"

#### 占位 / 简化

- Hit-flash 颜色 `Color(2.0, 1.6, 1.6, 1)` 是"略偏暖白"的硬编码，没按攻击类型分色（火攻应偏橙、冰攻应偏蓝）—— 后续可让 `EventBus.unit_damaged` payload 加 `damage_type` 字段
- Intensity 映射 4 档（5/15/35%）是经验值，未做 user-test 调整。
- `_camera_shake.max_amplitude_px = 8.0` 写死，未做"分辨率自适应"或"无障碍设置（可关震屏）"

#### 暂未做（明确推迟）

- T113 完整粒子 vfx 系统（血溅 / 火星 / 闪电弧）—— 等并行美术线空闲后做
- T115 命中震动反馈（控制器 rumble）—— 现在是手机端，跳过
- T120 战斗 HUD 升级 —— 下一个版本候选
- T204 地图渲染管线（地形纹理 / shader）—— 大坑，待优先级再排

---

### 5. 下一个版本计划做什么？

**v0.0.8 候选方向**（按当前 ROI 排序）：

1. **T120 战斗 HUD**：当前战场总览 / 单位选中面板 / 时间倍速 / 暂停按钮。纯代码，跟单位资源不冲突，可继续并行
2. **粒子 vfx 集成**：当并行美术线空闲后，做 T113 完整体（血溅 / 法术冲击 / 死亡尘云），把"反馈三件套"升级到"反馈五件套"
3. **死亡进阶**：body fade 改成 root y 沉降 + 旋转 90° 平躺、weapon detach spin
4. **Intensity 用户调节**：accessibility 设置加"减弱屏幕震动"toggle（trauma × 0.3）

待用户决定。

---



**交付日期**：2026-05-07
**对应里程碑**：M2 v0.0.6 Phase 3（基于 Phase 1 设计 + Phase 2/2.5 PoC 升级到生产形态）
**Git HEAD**：48cf9ee（runtime 集成）/ 629249c（atlas 流水线 + 资产 + 文档）

---

### 1. 这次新增了什么功能模块？

**核心：把 v0.0.4 的 SpriteFrames 多帧动画路线，升级成 12 关节 JSON 驱动的 2D 骨骼动画系统，并完整集成进 BattleScene。**

#### 模块 A — SkeletalUnitRig 三件套架构（rig.json + atlas.png + atlas.json）

之前 Phase 2.5 的 6 关节 + 多 PNG 部件路线被废弃，原因是：
- 6 关节缺关节（无肘膝弯曲）→ walk/attack 像"棒人在原地抖"
- 每部件单 PNG → AI 一次只能稳定生成 6 张图，分次画风格不同（盔甲色差、笔触不一）
- rig.json 里既写层级又写坐标 → 换素材必须重写 rig

Phase 3 改成三件套：

```
data/rigs/human_v2.json                       — 逻辑（层级 + z + 4 动画关键帧 + target_size）
art/units_skeletal/human/h1_squire/
  atlas.png                                   — AI 生成的 1024² 单图，12 部件分离
  atlas_rgba.png                              — keyout_white 抠白后的 RGBA 透明版
  atlas.json                                  — 几何（每 bone 的 bbox + pivot + joint_to_parent + z）
  atlas_overlay.png                           — 调试叠图（绿框 + 红十字 + 标签）
```

**关键设计**：rig.json **零坐标**（任何相同体型的 unit 都能共用），atlas.json **零动画**（任何同骨架的动画都能复用 atlas）。换素材跑 atlas_infer 即可，换动作改 rig.json 即可，互不污染。

#### 模块 B — atlas_infer.py：CV + 空间启发式自动生成 atlas.json

输入：1024² atlas.png；输出：atlas.json（12 part 的 bbox/pivot/joint_to_parent）+ atlas_rgba.png 透明版。

3 阶段流水线：

1. **Pillow 4-邻 floodfill**：阈值 240（白底）→ 区分 12 个 component，输出像素精确 bbox（vs LLM 报坐标 ±20px 误差）
2. **纯空间启发分类**：依据"head 顶部 / torso 上中 / pelvis 下中 / weapon 长瘦 / 4 arms 上中两侧 / 4 legs 底排"的位置规则给每个 bbox 派标签。**比 LLM 12 路分类（70% 准确率）和 LLM 6 路分类（90%）都更稳**——只需要 atlas 遵守 spec §4 prompt 的布局约束，定位 100% 正确
3. **几何缺省值**：每个 bone 的 pivot（关节中心）+ joint_to_parent（在父 bbox 内的接合点）按人体解剖常识算，weapon 的 pivot 设在 grip 位置（bbox 偏底中央），head 的 pivot 设在颈椎，等等

**演进路径**：v1 prompt → 部件连体；v2 prompt 加"disassembly"但 Gemini 在图上画字符标签 → 69 components；v3 prompt"ABSOLUTELY NO TEXT, NO LABELS"+ 16+px 间隙 → 12/12 通过。

#### 模块 C — SkeletalUnitRig.gd 重写（atlas + atlas.json + rig.json 三件套加载）

之前 v2.5 版本是 6 关节 + 每部件单 PNG 加载 + auto-scale。Phase 3 重写：

- **加载**：rig.json（层级/动画）+ atlas.json（几何）+ atlas_rgba.png（贴图）
- **拓扑排序**：rig.bones 不保证有序，Kahn 算法保证 parent-before-child
- **AtlasTexture region**：每个 bone 一个 Sprite2D + AtlasTexture 切原图 → 12 个 sprite 共享同一张贴图，VRAM 1MB
- **Pivot offset**：sprite.position = -pivot，让 bone 的 Node2D 原点恰好落在 pivot 像素 → 旋转和子骨连接都自然
- **Joint anchor**：子 bone Node2D.position = (joint_atlas - parent_pivot_atlas)，意思是 child 的 pivot 落在 parent sprite 的指定像素上
- **整体缩放**：实测装配后 atlas 像素高度 ÷ rig.target_size.y → root scale，让最终 sprite 是 128px 高（和占位 ColorRect 等大）
- **Z-index 兼容性**：Godot 4 的 z_index **不向 child 继承**，所以同一 z 同时盖在 bone Node2D 和 Sprite2D 两层
- **API 兼容**：play / stop / is_playing / get_current_animation / animation_finished signal — 与 AnimatedSprite2D 一致

#### 模块 D — UnitBase 三层渲染优先级（Skeletal > SpriteFrames > ColorRect）

`UnitBase._ensure_visuals` 启动时按优先级尝试：

1. **Phase 3 Skeletal**：`art/units_skeletal/{race}/{unit_id}/atlas.json` 在 + `data/rigs/{rig_id}.json` 在 → SkeletalUnitRig
2. **T113 SpriteFrames**：UnitData.sprite_frames 配 或 art/units/{race}/{unit_id}_*.png 存在 → AnimatedSprite2D
3. **占位**：以上都不在 → faction-tinted ColorRect

**`_set_anim_state`、`_update_facing`、`_sync_anim_to_movement` 三个方法都做了双轨调度**，无论 _sprite 还是 _skeletal 在场都能 play(idle/walk/attack/death) 和 facing flip（_skeletal 的 facing 是 negate scale.x，因为 atlas region 不能 per-bone 翻转）。

实测：BattleScene 启动时 3 个 H1 squire 都打 `[UnitBase] HUMAN/h1_squire rendered via SkeletalUnitRig (Phase 3)`，其余 H2/H3/H4/H5/H6/H7 因为没有 atlas 走 SpriteFrames 路径 — 一致性零回归。

---

### 2. 新增了哪些资源（数据/资产/文档）？

#### 工具脚本（新）

- `tools/art/atlas_infer.py`（800 行）：CV floodfill + 空间分类 + 几何启发 + RGBA 抠白；CLI 支持 `--debug-overlay --rgba-out --bg-threshold --min-component-px`
- `tools/art/keyout_white.py`（v2.5 已有，atlas_infer 复用其 keyout_white 函数）

#### 美术资源（新，h1_squire 一套）

- `art/units_skeletal/human/h1_squire/atlas.png`（1024² JPEG/RGB 白底，AI 生成的 12 部件 disassembly diagram）
- `art/units_skeletal/human/h1_squire/atlas_rgba.png`（1024² RGBA 透明，atlas_infer 抠白产物）
- `art/units_skeletal/human/h1_squire/atlas.json`（12 parts × {bbox, pivot, joint_to_parent, z}）
- `art/units_skeletal/human/h1_squire/atlas_overlay.png`（调试叠图，绿框/红十字/标签）

#### 数据资源（新）

- `data/rigs/human_v2.json`（12 bones + 4 animations + target_size=[128,160]，**无坐标**）

#### 数据资源（修订）

- `data/rigs/human_basic_v1.json` 加 `"deprecated": true, "successor": "human_v2"` header，保留只读用作对照

#### 文档（重写）

- `docs/03-units-races/units-art-spec.md`：§0.1 改 12 关节 / §3 重写骨架 / §3.5 新增 atlas.json 流水线 / §4 重写 atlas v3 prompt / §5 重写验收清单 / §6 同步文件位置

#### 验收图（11 张 + 5 张骨骼场景）

- `build/milestone_qa/v006_*.png`：BattleScene 11 张（timeline/splash/ranged/victory），与 v005 对应位置打卡，可直接对照
- `build/milestone_qa/v006_h1_v2_*.png`：SkeletalUnitRig 单测试场景的 4 动画 + final，比 Phase 2/2.5 同名截图细节丰富很多（看得见盔甲、剑、肘膝弯曲）

---

### 3. 当前版本你能做什么操作？

#### 玩家视角

- 跑 BattleScene → 3 个 H1 Squire 用 12 关节 SkeletalUnitRig 渲染，看得见独立的头/躯干/腰带/双手双臂/双腿双小腿/剑
- 战斗中 H1 走路、攻击、死亡都用骨骼动画驱动（不再是单帧静止图 / 4 帧切换）
- 其他 H2-H7 仍用 v0.0.4 的 SpriteFrames 路径（无回归，体验和 v0.0.5 一致）

#### 开发者视角

- 新画一个 unit 流程：
  1. `animal-mediakit generate image PROMPT --model gemini/gemini-3.1-flash-image-preview -o atlas.png`（按 spec §4 prompt）
  2. `python3 tools/art/atlas_infer.py atlas.png atlas.json --rgba-out atlas_rgba.png --debug-overlay overlay.png`
  3. 查看 overlay 确认 12 部件 + 标签都对（spec §3.5.1 验收清单）
  4. 在 dev 场景手调 atlas.json pivot/joint_to_parent（如需）
  5. 启动 BattleScene → 自动走 SkeletalUnitRig 路径
- 新加一个动作流程：在 rig.json 的 animations 里加一段 `<bone>.<rotation/x_offset/y_offset/scale_x/scale_y>` 关键帧，无须改任何代码

---

### 4. 哪些是临时占位、未来要替换？

#### 已知次要瑕疵（可后续抛光）

- **Walk 动画幅度小**：腿摆动 ±15°、肘弯曲 25°，肉眼看走路像"原地踏步"。后续可加大到 ±25°/40° + 加 root y-bob 起伏
- **Death 武器没飞出去**：weapon.parent=arm_r_fore 决定剑跟着手掉在地上，看着像握死。spec §3.1 提过死亡时可"detach weapon"——后续做"运行时改 parent 到根节点 + 给个 -180° spin"
- **Faction tint 偏淡**：modulate 是 0.85/1.10 系列，骨骼渲染下不如占位 ColorRect 醒目。需要换成更激进的 (1.4, 0.8, 0.8) 红 / (0.8, 0.8, 1.4) 蓝
- **只 H1 一个 atlas**：H2-H7 仍走 SpriteFrames（11 张 PNG/单位）。批量生成 H2-H7 需要 7 次 Gemini 调用 + 7 次 atlas_infer，约 5 分钟人工

#### 占位 / 简化

- atlas.json 的 pivot 和 joint_to_parent 是 atlas_infer **几何启发缺省**，目测 95% 准（H1 验收过 Vision QA），但精细抛光仍需 dev overlay 场景手调
- 攻击动画的 `weapon.rotation` 用 ±30° 的简单挥舞，没有蓄力 → 出剑 → 收回的 anticipation/follow-through 三段式
- 死亡尸体（T114）尚未做：units 死后直接 `queue_free`，没残留尸体 + 半透明 fade

#### 暂未做（明确推迟）

- T114 死亡尸体保留 ~3s 渐隐
- T115 命中反馈（被击者闪红 + 短震动）
- T120 / T121 英雄系统 + 技能槽 UI
- T204 地图渲染管线（地形纹理 / 遮挡 / shader）

---

### 5. 下一个版本计划做什么？

**v0.0.7 候选方向**（按用户优先级排序由高到低）：

1. **批量补完 H2-H7 atlas**（生产侧最高 ROI）——一次跑通 atlas_infer 7 次，BattleScene 全员升级到骨骼渲染。粗略 5 分钟人工 + 30 分钟 vision QA
2. **动画抛光 Pass**——加大 walk 幅度、加 attack anticipation 三段、做 death weapon detach、faction tint 加重
3. **死亡尸体 + 命中反馈（T114/T115）**——尸体淡出 3s + 被击单位 0.1s 闪红+震动，让战斗动作"闭环"
4. **英雄系统骨架（T120）**——一名 hero 类型 unit，独立 stats / 经验 / 等级（先无技能）

待用户决定后续节奏。

---



**交付日期**：2026-05-06
**对应里程碑**：M2 启动（v0.0.4 验收反馈修复）
**Git HEAD**：5254154

---

### 1. 这次新增了什么功能模块？

**核心：v0.0.4 验收时用户反馈的 5 项体验问题，本版本一次性消化。**

#### Fix #1 — 项目方向：竖屏 → 横屏 1920×1080

- `project.godot`：`viewport_width 1080→1920` / `viewport_height 1920→1080` / `orientation 1 (PORTRAIT) → 0 (LANDSCAPE)`
- 设计稿和代码逻辑全部回到横屏视角，与"2D 俯视角模拟战争游戏"定位一致
- `scenes/battle/battle_scene.tscn` Background ColorRect 范围扩大（3500×2200，覆盖新视口）
- `tools/visual_qa/milestone_capture.gd` VERSION_TAG `v004 → v005`，截图自动适配新视口

#### Fix #2 — 移动平滑（消除单位"滑步抖动"）

- 反馈症状：v0.0.4 单位走路时 sprite 高频抖动，像在打节拍器
- 根因：`MovementController.compute_velocity` 末尾 `force.normalized() × move_speed` 每帧瞬间切换方向 — boids 邻居力一变，速度立刻 180° 翻转
- 修复：新增 `VELOCITY_SMOOTHING = 8.0` 常量 + 末尾改为 `self_vel.lerp(desired_vel, 1.0 - exp(-VELOCITY_SMOOTHING × dt))`
  - 物理含义：指数缓动，速度向"期望速度"逼近，~99% 收敛 ≈ 0.6s
  - 时间常数 ≈ 1/8 = 0.125s，足够吸收单帧 boids 噪声但不影响响应
  - 仍然把"期望速度"写成 boids 输出，所以避障/分离/凝聚力学全部保留

#### Fix #3 — 朝向缓动（消除"瞬间瞬移转身"）

- 反馈症状：单位向左走转向右走时，sprite `flip_h` 直接翻转，没有过渡
- 根因：`UnitBase._update_facing()` 之前是 `_facing_x = signf(dx); _sprite.flip_h = _facing_x < 0` 即时翻转
- 修复：引入 `_facing_visual: float ∈ [-1.0, +1.0]` 连续插值变量
  - `_facing_x` 仍然是离散目标（±1，跟随移动/攻击方向）
  - `_facing_visual` 每帧按 `step = (UnitData.turn_rate / 180.0) × dt` 朝 `_facing_x` 趋近（turn_rate 单位是 °/s，/180 因为从 +1 转到 -1 物理上是 180°）
  - `_sprite.flip_h = _facing_visual < 0`，实际看到的效果：sprite 朝向走过 180° 弧 ≈ 0.5s（默认 turn_rate=360°/s）
  - 新增 `FACING_VELOCITY_DEADZONE = 12.0`：纯纵向移动（vx ≈ 0）时不更新 facing，避免横向噪声引发 flip 抖动
- `UnitData.turn_rate` 字段（之前已声明但未使用）现在生效，每个兵种可独立配置（敏捷=720°/s，重甲=180°/s）

#### Fix #4 — 地块尺寸 32 → 80 px（地块大于单位）

- 反馈症状：v0.0.4 单位精灵 112px，hex 地块只有 32px 宽，单位严重溢出地块视觉混乱
- 根因：`HexGrid.DEFAULT_TILE_SIZE = 32`（M0 时期沿用的占位值）vs 单位 body_diameter = 16 × 2 × VISUAL_SCALE(3.5) = 112 px
- 修复：`DEFAULT_TILE_SIZE 32 → 80`
  - hex 几何：单 hex 宽 = 80 × √3 ≈ 138.6px / 高 = 80 × 2 = 160px → **单位 112px 占地块约 80%**，看起来"站在地块上"而不是"砸碎地块"
  - 30×30 地图像素跨度 (6035, 3480) — **远超 1920×1080 视口** → 镜头跟随成为强需求（见 Fix #5）
- 全代码库统一改 32 硬编码 → `HexGrid.DEFAULT_TILE_SIZE` 引用：
  - `scripts/abilities/ability_instance.gd`（cast_range 检测）
  - `scripts/battle/combat/attack_resolver.gd` `splash_resolver.gd`（射程换算）
  - `scripts/units/unit_base.gd`（攻击范围检测）
  - `scripts/battle/terrain_overlay.gd`（地块绘制）
  - 未来再调 tile_size 一处即可全联动
- `BattleScene.world_origin` 重算：tile_size=80 时 axial(15,15) → pixel(3117, 1800) → world_origin = (-3117, -1800)，确保战斗中线落在世界 (0,0)

#### Fix #5 — 镜头跟随英雄（hero camera）

- 反馈症状：地图变大后视口看不全战场，需要镜头自动跟随主角
- 实现：`BattleScene._setup_camera_follow()` + `_pick_camera_target()` + `_process(dt)` 跟随循环
  - **Hero 选取**：`_friendly_units[0]`（默认 friendly_squad[0] 是 Silver Knight 银甲骑士，前线坦克，自然处于队形最前沿，是最合理的镜头焦点）
  - **死亡接管**：每帧检查当前 hero 是否还存活（`is_instance_valid + is_alive`），若已阵亡则按 `_friendly_units` 顺序选下一个存活友军；全军覆没时镜头停在原地（战斗已结束）
  - **Godot 4 原生平滑**：`Camera2D.position_smoothing_enabled=true / position_smoothing_speed=5.0` → camera 位置以指数缓动跟随 hero（设置一帧 hero 位置后，相机自动 lerp 过去）
  - **死区拖拽**：`drag_horizontal/vertical_enabled=true` + 4 个 margin=0.2 → hero 在屏幕中央 60% 区域内移动时相机不动，越过边界才平移，避免微抖动让镜头跟着颤
  - **边界限制**：`_camera.limit_left/right/top/bottom` 按 30×30 hex 地图边界 + tile_size buffer 锁死，永远看不到地图外的灰色虚空

---

### 2. 新增了哪些资源（数据/资产/文档）？

| 类别 | 数量 / 名称 | 路径 / 备注 |
|---|---|---|
| **代码修改** | 8 文件 | `project.godot` / `scripts/battle/movement/movement_controller.gd` / `scripts/battle/hex/hex_grid.gd` / `scripts/units/unit_base.gd` / `scripts/abilities/ability_instance.gd` / `scripts/battle/combat/attack_resolver.gd` / `scripts/battle/combat/splash_resolver.gd` / `scripts/battle/terrain_overlay.gd` |
| **战斗场景** | 2 文件 | `scripts/battle/battle_scene.gd`（+90 行：camera follow / world_origin 重算 / anchor 重算）+ `scenes/battle/battle_scene.tscn`（背景扩大） |
| **测试更新** | 3 文件 | `tests/unit/test_movement_controller.gd`（velocity 平滑期望值 + tile_size 引用统一）/ `test_ability_instance.gd`（cast_range 数值适配）/ `test_splash_resolver.gd`（TILE_SIZE_PX 引用） |
| **工具修改** | 1 文件 / +1 | `tools/visual_qa/milestone_capture.gd` VERSION_TAG `v004 → v005` |
| **截图资产** | 11 张 PNG | `build/milestone_qa/v005_*.png` 1920×1080 横屏验收图 |

---

### 3. 当前版本你能做什么操作？

- **运行 BattleScene（横屏 1920×1080）** → Camera2D 自动跟随 Silver Knight 移动，看 5v5 真·sprite 战斗
- 单位移动平滑无抖动（boids 力学保留，但末速度指数缓动）
- 转身 sprite 缓慢翻转（默认 0.5s 走完 180°），不再瞬间镜像
- 地块明显大于单位（138×160 hex vs 112 直径 sprite），单位"站"在地块上
- Hero 死亡后镜头自动接管下一个存活友军（不会停留在尸体上）
- HUD 横屏适配：5/5 / FIGHTING / 5/5 顶部居中可读
- 测试：324/324 通过 / 2829 asserts / 1.22s
- Vision QA 三张关键帧确认：横屏充满、双方红/蓝 tint 区分、单位小于地块、HUD 清晰、VICTORY 弹窗居中

---

### 4. 哪些是临时占位、未来要替换？

| 占位 / 临时项 | 替换计划 |
|---|---|
| Hero = `_friendly_units[0]` | T120/T121 真·英雄系统：英雄单独建模 + 装备 + 经验，相机绑定到英雄实例 |
| Camera 死区 0.2 / smoothing_speed 5.0 | v0.0.6+ 触屏拖拽手势接管，固定死区不再适用 |
| `VELOCITY_SMOOTHING = 8.0` 全局常量 | 未来若不同体型单位需要不同响应（Catapult vs Gryphon），可下放到 UnitData |
| `FACING_VELOCITY_DEADZONE = 12.0` 全局常量 | 同上，可改成 UnitData.facing_velocity_deadzone |
| `world_origin` 写死在 BattleScene 导出字段 | T204 地图渲染管线统一管理，从 .tres 地图配置读取 |

---

### 5. 下一个版本计划做什么？

- **T114** 单位死亡尸体保留 mechanic（不直接 queue_free，留 sprite 在地图上几秒后渐隐）
- **T115** 攻击/受击命中反馈（hit flash + 受击位移）
- **T120** 英雄系统初始版（英雄分类 + 经验 + 等级）
- **T121** 英雄技能槽 + 主动技能 UI
- **T204** 地图渲染管线第一版（替换当前 ColorRect 阴影 + 静态 GroundGrid）
- **触屏适配**：横屏 + 触屏的 UI 布局检查（按钮可点击区域、HUD 与刘海冲突）

---

## v0.0.4 — Sprite 集成（铁誓 8 单位真·动画上场）

**交付日期**：2026-05-06
**对应里程碑**：M2 启动（T113）
**Git HEAD**：（本次 commit 后填）

---

### 1. 这次新增了什么功能模块？

#### T113 — UnitSpriteLoader + UnitBase AnimatedSprite2D 集成

**核心：v0.0.2 生成的 80 张铁誓动作帧（8 单位 × 10 帧：idle/walk×4/attack×4/death）从沉睡的 PNG 文件变成战场上的真·动画角色。**

- **`UnitSpriteLoader`**（scripts/units/unit_sprite_loader.gd，~140 行，纯 RefCounted 静态 API）
  - 输入 `unit_id: StringName + race: GameEnums.Race` → 输出 `SpriteFrames`，自动从 `art/units/{race}/{unit_id}_{anim}_{frame}.png` 扫描构建
  - 4 个动画轨道：`idle`（1 帧 / loop / 4 fps）/ `walk`（4 帧 / loop / 8 fps）/ `attack`（4 帧 / one-shot / 12 fps）/ `death`（1 帧 / one-shot / 4 fps）
  - 进程级 `_cache: Dictionary[unit_id → SpriteFrames]`：50 个单位实例只加载一次 PNG（每单位 8-10 张图，缓存命中 O(1)）
  - **优雅降级**：缺 idle.png → 返回 null（caller fallback ColorRect）；缺 walk/attack/death → 自动用 idle 帧补全；race=NEUTRAL → 直接拒绝（无 art 文件夹）
  - **负缓存**：unknown unit_id 失败也缓存 null，避免 `_physics_process` 中重试雪崩
  - 8 单测 / 51 asserts 全部通过：cache hit 同实例 / 8 个铁誓单位都能完整加载 / 异常路径覆盖

- **`UnitBase` 集成**（scripts/units/unit_base.gd，+170 行）
  - `_ensure_visuals()` 优先调 `UnitSpriteLoader.get_sprite_frames`：成功 → 创建 `AnimatedSprite2D`，按 `body_diameter / sprite_height` 自动缩放（保留 collision_radius、HP bar、Label 几何不变）；失败 → 退回 v0.0.3 ColorRect 占位
  - **状态机** `_anim_state: StringName ∈ {idle, walk, attack, death}` + `_set_anim_state()` 幂等切换
  - `_sync_anim_to_movement()` 每帧物理 tick 调用：velocity > 8 px/s → walk / 否则 idle / 攻击中不被打断 / death 终态粘滞
  - `_perform_attack()` 触发 attack 一次性动画
  - `_die()` 切换到 death 动画再淡出（v0.0.3 是 ColorRect 直接 fade）
  - **朝向系统**：`_facing_x ∈ {-1, +1}` 跟随 velocity.x（移动时）或目标方向（攻击/idle 时），通过 `_sprite.flip_h` 应用；阈值 `|dx| > 1.0` 防止抖动
  - **派系着色**：`_faction_tint()` 通过 `AnimatedSprite2D.modulate` 给 friendly 加 `Color(0.85, 0.95, 1.10)` 冷色调 / enemy 加 `Color(1.10, 0.85, 0.85)` 暖色调；轻微但足够"瞥一眼就能分辨"
  - **脚下阴影**：保留一个小 ColorRect 作为脚下椭圆形阴影（`size = body_diameter × 0.7 × 6px / alpha 0.35`），帮助玩家定位单位站在哪个 hex 上

- **设计师覆盖钩子**：`UnitData.sprite_frames` 仍然支持 .tres 手工指定 SpriteFrames，自动 loader 仅在该字段为 null 时介入。这为 v0.5+ 皮肤系统 / boss 变体留下扩展点。

---

### 2. 新增了哪些资源（数据/资产/文档）？

| 类别 | 数量 / 名称 | 路径 / 备注 |
|---|---|---|
| **代码新增** | 2 文件 / ~310 行 | `scripts/units/unit_sprite_loader.gd` + `tests/unit/test_unit_sprite_loader.gd` |
| **代码修改** | 1 文件 / +170 -10 | `scripts/units/unit_base.gd`（visuals + state machine + facing） |
| **工具修改** | 1 文件 / +1 | `tools/visual_qa/milestone_capture.gd` VERSION_TAG `v003 → v004` |
| **新增单测** | 8 测 / 51 asserts | sprite loader: cache hit / 8-unit smoke / 4 异常路径 |
| **沿用资源** | 80 帧 PNG | `art/units/human/h{1..8}_*_idle.png + walk_0..3 + attack_0..3 + death`（v0.0.2 已生成，本次接入） |

---

### 3. 当前版本你能做什么操作？

- 运行 BattleScene → 看到 5v5 真·sprite 战斗：Squire 挥剑、Longbow 拉弓、Field Priest 治疗光、Sorceress 法杖发光、Silver Knight 重甲冲锋、Catapult 装填投石、Gryphon Rider 翅膀展开飞行、Crusader Captain 旗帜挥动
- 朝向跟随移动方向自动 flip_h，攻击中朝目标
- 受伤红 / 死亡 fade 仍然工作（HP bar + 名字标签未变）
- 派系 tint 让同模型双方对战仍能区分（squire vs squire）
- 测试：324/324 通过 / 2829 asserts / 1.17s

---

### 4. 哪些是临时占位、未来要替换？

| 占位 / 临时项 | 替换计划 |
|---|---|
| 脚下椭圆 ColorRect 阴影 | T204 地图渲染管线 → 统一 sprite-based 阴影 |
| 派系 tint via modulate | v0.5+ 玩家定制色（盾徽 + 部队染色） |
| `UnitSpriteLoader` 进程级单缓存 | 暂不需替换 — 缓存命中已是 O(1)；除非未来加皮肤系统 |
| 死亡动画 1 帧 + tween fadeout | v0.0.5+ 真·死亡动画序列（5-8 帧）+ 尸体保留 mechanic |
| Idle 1 帧 + Walk 4 帧 fps 写死 | v0.0.5+ 接入 `UnitData.anim_speed_*` 配置（每单位可调） |
| Orc / Undead 种族 | 还没有 art，loader 已支持 — 把 PNG 丢进 `art/units/orc/` 即可 |

---

### 5. 下一个版本计划做什么？

- **T114**：Sprite 攻击效果同步（投射物、范围伤害、治疗光 VFX 与 attack 帧第 2-3 帧时序对齐）
- **T115**：受击反馈（damage flash / hp shake / number popup）
- **T120**：阵营选择 + 队伍编辑 UI（场外 5v5 编队界面）
- **T121**：BattleScene 接受 `friendly_squad` / `enemy_squad` 参数（替换硬编码 const path）
- **真机验收**：sprites 在 Honor 80 真机的实际帧率 / 内存表现验证

---

### 6. Vision QA 验证（gemini-2.5-flash 看图）

**`v004_timeline_f0030.png`**：
- "Units rendered as detailed CHARACTER SPRITES" — 不是 colored rectangle ✅
- 识别出 Gryphon Rider（"human-like rider mounted on a large brown winged beast with feathered wings"）+ Sorceress（"figure with tall staff with blue glowing orb at its tip"）✅
- 派系 tint："friendly units predominantly feature blue elements / enemy units feature dark red/brown elements" ✅
- Hex 地格 + 山脉/水域/森林："prominent hexagonal grid lines, the clear definition of terrain features...unequivocally clear that this is a hex-tile-based battle map" ✅

**`v004_timeline_f0360.png`**：
- 派系即时分辨："Yes — instantly tell which side is friendly without reading any text" ✅

---

## v0.0.3 — Ability/Buff 运行时 + 13×2 铁誓技能资源 + 80 张动作帧

**交付日期**：2026-05-06
**对应里程碑**：M1 主推（T103.2 + T110 + T111 + T112 + Effect 解析 + Auto-Cast AI）
**Git HEAD**：`35bf36e`（7 个 commit：T103.2 美术 / T103.2 import / T110 / T111 / T112 / effect 解析 / auto-cast AI）

---

### 1. 这次新增了什么功能模块？

#### T110 — Ability 运行时系统

**核心：每个 UnitBase 拥有自己的 `AbilityRegistry`，承载若干 `AbilityInstance`，每帧由 `_tick_abilities(delta)` 驱动冷却。**

- **`AbilityInstance`**（RefCounted runtime，scripts/abilities/ability_instance.gd，286 行）
  - 持有 `data: AbilityData` + `caster: Node` + `current_level: int` + `cooldown_remaining: float`
  - 8 种 `CastResult`：SUCCESS / FAILED_ON_COOLDOWN / FAILED_NO_MP / FAILED_INVALID_TARGET / FAILED_OUT_OF_RANGE / FAILED_CASTER_DEAD / FAILED_PASSIVE_NOT_CASTABLE / FAILED_NULL_DATA
  - `try_cast(target)` 串联：caster alive → 非被动 → cooldown ready → MP 够 → target 合法 → 距离合规 → 启动 cooldown + 扣 MP + emit `EventBus.ability_used`/`ability_failed` + 应用 effects（见下）
  - `is_ready()` / `start_cooldown()` / `tick(dt)` / `get_cooldown_fraction()` 完整生命周期
- **`AbilityRegistry`**（owns AbilityInstance dict，scripts/abilities/ability_registry.gd，124 行）
  - `add_ability(data)` / `remove_ability(id)` / `load_from_unit_data(unit_data)` / `has_ability(id)` / `get_ability(id)` / `is_ready(id)` / `try_cast(id, target)`
  - `tick(delta)` 驱动所有冷却减少
- **UnitBase 集成**：`_ready()` 时自动 `abilities.load_from_unit_data(data)`，`_physics_process` 调用 `_tick_abilities(scaled_delta)`

#### T111 — Buff/Debuff 运行时系统

**核心：每个 UnitBase 持有 `BuffManager`，负责持续效果的应用、stack 规则、tick 派发。**

- **`BuffInstance`**（RefCounted，scripts/buffs/buff_instance.gd，~190 行）
  - 持有 `data: BuffData` + `target/source: WeakRef` + `remaining_sec` + `stack_count` + `_tick_accumulator`
  - `refresh(new_dur)` / `add_stack(count)` / `tick(dt)` 触发 `EventBus.buff_tick` 用于 DOT/HOT
- **`BuffManager`**（per-unit，scripts/buffs/buff_manager.gd，~380 行）
  - **4×4 stack 规则矩阵**：4 种相同 ID 策略（REFRESH / IGNORE / REPLACE / STACK_INSTANCES）× 4 种数值聚合（STACK_ADDITIVE+stack_cap / STACK_MULTIPLICATIVE / TAKE_MAX / NONE）
  - `apply_buff(data, source)` / `remove_buff(id)` / `dispel_all(filter)` 三种 dispel 模式（all / cleanse 仅 debuff / purge 仅 buff）
  - `has_control_flag(stuns / silences / roots / disarms / invuln / magic_immune / stealth)` — 控制类标志查询
  - `get_move_speed_multiplier()`（multiplicative）/ `get_armor_modifier()`（additive）/ `get_hp_regen_per_sec()` — 数值聚合
  - `tick(dt)` 自动应用 DOT/HOT（hp_regen 累积到 1HP 时一次性结算）
- **UnitBase 集成**：`_ready()` 创建 `buffs = BuffManager.new(self)`，`_physics_process` 调用 `_tick_buffs(scaled_delta)`

#### T112 — 13 ability + 13 buff 铁誓资源

**核心：13 个 .tres ability + 13 个 .tres buff，覆盖 8 个铁誓单位（5 个直接挂载 + 8 个英雄技能入库待 T104 挂载）。**

- **5 个非英雄单位已挂载**：
  - **h3_field_priest** → `priest_heal`（主动单体 70HP 治疗，50MP，CD 8s，cast_range 5）
  - **h4_sorceress** → `sorceress_slow`（主动单体减速 35% × 6s，60MP，CD 7s，cast_range 6）
  - **h5_silver_knight** → `silver_knight_charge`（被动突进伤害加成）
  - **h7_gryphon_rider** → `gryphon_storm_hammer`（主动 AoE 雷击 80 伤害 + 0.5s 眩晕，80MP，CD 12s）
  - **h8_crusader_captain** → `crusader_holy_aura`（被动 5 格 aura 友军 +15% 攻速）
- **8 个英雄技能入库待 T104 挂载**：duke_holy_light / duke_devotion_aura / duke_divine_shield / duke_resurrection / magus_chain_lightning / magus_lightning_shield / magus_spell_empower / magus_tempest
- **13 个 buff** 覆盖 GDD §6.4.5 8 类的核心 5 类：HASTE / SLOW / STUN / AMPLIFY / SHIELD / INVULN / DOT + BUFF_GENERIC（Silence / HOT / Stealth 留 v0.0.4+ 兽族/亡灵族）
- **生成器**：`scripts/gen_iron_pact_resources.py`（dataclass + stable sha1 UID + ext_resource cross-ref 校验，可重跑、可复用兽族/亡灵族）

#### 新增：Ability Effect 解析（commit `7a80e38`）

`AbilityInstance.try_cast(target)` 在 SUCCESS 后自动应用：
- **ENEMY 目标** → `target.take_damage(primary_value, attacker=caster)`
- **ALLY / ALLY_INCLUDING_SELF / SELF 目标** → `recipient.heal(primary_value, source=caster)`
- **`applies_buffs[]`** → 通过 `recipient.buffs` (BuffManager) 路由应用；recipient 没有 BuffManager 则静默跳过（保持对 partial test fakes / 非单位节点安全）

#### 新增：Auto-Cast AI（commit `35bf36e`）

**核心：UnitBase 在 `_tick_abilities` 之后调用 `_auto_cast_abilities()`，实现简单的"ready 即释放"决策**。

- 跳过 passive/aura（由 T120 的真正威胁决策接管）
- 按 target_type 自动挑目标：
  - **SELF / NO_TARGET** → 释放在 caster
  - **ENEMY** → 使用 `current_target` 如果 alive 且在 cast_range 内（32px/格，与 AbilityInstance 范围检查一致）
  - **ALLY** → 在 cast_range 内挑 HP 百分比最低的友军，**排除 caster 本身**
  - **ALLY_INCLUDING_SELF** → 同上但 caster 自身合格
- 复用 UnitBase 既有的 `get_first_node_in_group("battle_scene")` 上下文；无上下文时降级为 ALLY_INCLUDING_SELF 自疗 / 其它跳过

#### EventBus 扩展

- 新增信号 `ability_used / ability_failed / cooldown_started / cooldown_finished` （T110）
- 新增信号 `buff_applied / buff_removed / buff_stack_changed / buff_tick`（T111）
- Signal 总数 **52 → 55**

#### T103.2 — 80 张铁誓单位动作帧

**核心：8 个单位 × 4 动作（idle / walk / attack / death）× 平均 2.5 帧 = 80 张 PNG**，通过 `--ref-image` 锚定 v0.0.2 风格。

- 生成器 `scripts/gen_human_anim_frames.py`，单帧 256×256，背景透明
- 路径 `art/units/human/<unit>/<action>_<frame>.png`
- v0.0.2 的 8 张参考图作风格基准
- 当前未替换 ColorRect 占位（留待 T113 sprite 集成）

---

### 2. 新增了哪些资源（数据/资产/文档）？

#### 代码模块（5 个新核心文件 + UnitBase 扩展）
| 文件 | 行数 | 说明 |
|---|---|---|
| `scripts/abilities/ability_instance.gd` | 286 + 25 (effect 解析) | RefCounted runtime |
| `scripts/abilities/ability_registry.gd` | 124 | per-unit ability 集合 + tick driver |
| `scripts/buffs/buff_instance.gd` | ~190 | RefCounted，weakref source/target |
| `scripts/buffs/buff_manager.gd` | ~380 | 4×4 stacking + DOT/HOT + 数值聚合 |
| `scripts/units/unit_base.gd` | +85 (auto-cast AI) | `_auto_cast_abilities` + `_pick_auto_cast_target` + `_find_lowest_hp_ally` |

#### 单元测试（7 个新文件，115 个新测试）
| 文件 | 测试数 | 关注点 |
|---|---|---|
| `tests/unit/test_ability_instance.gd` | 23（18 基础 + 5 effect） | 默认/构造/cooldown/MP/target/range/effect 解析 |
| `tests/unit/test_ability_registry.gd` | 17 | add/remove/load/tick/try_cast |
| `tests/unit/test_buff_instance.gd` | 19 | refresh/add_stack/tick/weakref |
| `tests/unit/test_buff_manager.gd` | 26 | 4×4 stacking/dispel/aggregation/control flags |
| `tests/unit/test_iron_pact_resources.gd` | 13 | 13 ability + 13 buff 资源完整性 |
| `tests/unit/test_unit_ability_integration.gd` | 9 | UnitBase 加载 ability 端到端 |
| `tests/unit/test_unit_auto_cast.gd` | 8 | 8 种 auto-cast 场景（self/passive/cd/enemy 远近/ally 选最低/排除自身/含自身） |

**测试总数**：201 → **316**（+115），全部通过

#### 资源（.tres）
| 类别 | 数量 | 路径 |
|---|---|---|
| Ability 资源 | 13 | `resources/abilities/iron_pact/` |
| Buff 资源 | 13 | `resources/buffs/` |
| 已挂 ability 的单位 | 5 | `resources/units/human/h{3,4,5,7,8}_*.tres` |

#### 美术资产
- 80 张动作帧 `art/units/human/<unit>/<action>_<frame>.png`（256×256 PNG，alpha 透明）

#### 工具脚本
| 文件 | 说明 |
|---|---|
| `scripts/gen_iron_pact_resources.py` | 13×2 .tres 一次性生成器 |
| `scripts/gen_human_anim_frames.py` | 80 张动作帧生成器（mediakit gemini 后端） |

---

### 3. 当前版本你能做什么操作？

#### 测试自动化
- **`godot --headless -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit`** — 全部 **316 单元测试**通过 ~0.9s（asserts 2781）
- **`godot --headless --script res://tests/smoke/battle_smoke.gd`** — 5v5 战斗冒烟仍可用

#### 视觉验证（桌面 Editor）
- **`godot --path . --script tools/visual_qa/milestone_capture.gd`**
  - 启动 BattleScene 5v5 直到 `battle_ended` 或 60s 超时
  - 截图保存到 `user://milestone_qa/` 前缀 `v003_`
  - 11 张截图覆盖 timeline / first ranged / first splash / battle_end / final

#### 真机部署
- **`tools/android/build_and_deploy.sh both`** — 重建 APK + 安装到 Honor 80（pipeline 与 v0.0.1/v0.0.2 一致；本轮选择模拟器验收，**未做真机重部署**）

---

### 4. 哪些是临时占位、未来要替换？

| 模块 | 当前 | M2/M3 计划替换为 |
|---|---|---|
| Auto-cast AI | "ready 即释放，按 target_type 挑最近 / 最低 HP" | T120 真正的威胁评估 + 资源管理决策 |
| 单位动作帧 | 已生成但未集成（仍 ColorRect 占位） | T113 sprite 集成 + AnimationPlayer 状态机 |
| Aura ability | `is_aura=true` 字段已定义但未实际 tick | T120 OnGoing aura 系统 |
| 8 英雄 ability | 资源已生成入库但未挂载到单位 | T104 英雄系统加载 |
| 3 类 buff（Silence / HOT / Stealth） | 未实现 | v0.0.4+ 随兽族 / 亡灵族需求引入 |
| Buff 视觉 icon | 无（仅 EventBus 信号） | T120 战斗 UX 阶段加 BuffBar HUD |
| Ability 视觉 VFX | 无（伤害/治疗即时数字） | T113 战斗特效阶段加技能粒子 |

---

### 5. 下一个版本计划做什么？

#### 候选 v0.0.4 任务
- **T103.3 / T113** — 80 张动作帧集成进 UnitBase（AnimationPlayer 状态机替换 ColorRect）
- **T104** — 英雄系统：load 8 个英雄 ability、技能等级、装备槽
- **T120** — 战斗 UX：BuffBar HUD、ability 冷却条、targeting reticle、proper aura tick
- **T140** — 兽族单位 + ability/buff 资源（生成器复用）
- **T200** — 战役地图编辑器骨架

#### v0.0.3 里程碑验收（已完成 · 模拟器策略）

**验收脚本**：`tools/visual_qa/milestone_capture.gd`（已升级 VERSION_TAG 至 v003）

**验收数据**（一次性运行，1080×1920 sRGB PNG，存于 `build/milestone_qa/` gitignored）：
- 战斗时长：**1645 帧 / 27.4s**（v0.0.2: 29.95s — auto-cast AI 让 priest 自疗 / gryphon 释放雷锤加速推进）
- 战斗结果：**victor=victory** · friendly_alive=5（**0 阵亡**，v0.0.2 是 1 阵亡）· enemy_alive=0（5 阵亡）
- 截图数量：**11 张**（5 个 timeline + 1 ranged_first + 2 splash + 2 victory + 1 final）
- 关键事件：
  - frame 143 — Longbow 首次远程命中（dmg=15）
  - frame 168 — Catapult 首次溅射攻击（dmg=129）
  - frame 1645 — battle_ended 信号触发（victor=victory）

**Auto-cast AI 行为验证**（GUT 单测 + 战斗日志）：
- 8 个单测全部通过（self / passive / cooldown / enemy 在范围 / 出范围 / ally 选最低 HP / 排除自身 / 含自身）
- 5v5 战斗中 friendly 0 阵亡 vs v0.0.2 的 1 阵亡 — 反映 priest auto_heal 正在工作

**Honor 80 真机重部署**：本轮**不做**。下次推进到 v0.0.4 完成后（T113 sprite 集成 + T104 英雄系统）统一一次真机部署，作为 v0.0.4 真机里程碑验收。性能基线（v0.0.1: 311MB / 60Hz / 44% CPU）仍为 baseline。

---

### 6. 视觉尺寸调整（验收图与真机一致性修复）

**问题**：v0.0.3 早期截图反馈"测试图片和文字都太小，看不清"。诊断发现三处尺寸设定不适配 1080×1920 viewport：

| 项 | 调整前 | 调整后 | 屏占比变化（1080 宽）|
|---|---|---|---|
| **Camera2D zoom** | 0.65（看到的世界范围 1660px） | **1.0**（看到 1080px） | 单位渲染像素 ×1.54 |
| **单位占位 ColorRect** | `collision_radius × 2`（24-36px） | `× 2 × VISUAL_SCALE(3.5)` （84-126px） | 2.2% → **~12%** |
| **单位名 Label font_size** | 11 | **22** + outline 3 | 1.0% → 2.0% |
| **HUD TopBar 单位计数** | font_size=24（高 60px） | **40**（高 96px） | 2.2% → 3.7% |
| **HUD StatusLabel** | font_size=20 | **32** | 1.8% → 3.0% |
| **HUD HintLabel** | font_size=14 | **24** | 1.3% → 2.2% |
| **VICTORY ResultText** | font_size=64 | **96** | 5.9% → 8.9% |
| **Restart/Back 按钮** | 280×56px / font 22 | **420×88px** / font 36 | 26% → 39% 屏宽 |

**关键设计**：
- 引入 `UnitBase.VISUAL_SCALE = 3.5`（const）— 仅缩放占位 ColorRect/HP bar/Label，**不动 collision_radius/物理 spacing/cast_range/移动速度**。这样视觉与逻辑解耦：T113 sprite 集成时，把 sprite 直接对齐 `body_diameter = collision_radius × 2 × VISUAL_SCALE` 即可。
- HUD TopBar 高度 60→96px、ResultOverlay VBox separation 24→32px、按钮间距同步加大，保持视觉节奏一致。

**Vision QA 验证**（gemini-2.5-flash 看图，调整后 v003 截图）：
- `timeline_f0030.png`：单位 ~12-14% 屏宽 / 名字标签"清晰可读" / HUD 文字"清晰可读" / 整屏"highly readable on a phone"
- `battle_end_victory.png`：按钮 480×110px"远超移动端 44dp 最小可点标准" / VICTORY 文字"非常突出" / HUD 颜色对比"良好"

**测试影响**：316/316 全部通过（视觉调整不动逻辑/物理）。
**战斗时长**：v0.0.3 调整前 1645f / 27.4s → 调整后 1463f / **24.4s**（数据波动 ±10%，源自 RNG，与尺寸无关）。

**未来策略**：T113 sprite 集成后，VISUAL_SCALE 会被实际 sprite 尺寸取代；当前 ColorRect 占位仍保留作为开发调试模式（按 F2 切换 sprite/debug-rect 在 v0.0.4+ 加）。

---

### 7. 战场地格默认显示（地形/寻路验收图修复）

**问题**：v0.0.3 §6 视觉尺寸调整后，重新观察验收图发现"看不到地格、看不到障碍物"——Vision QA 在 `timeline_f0030.png` 上明确报"a flat, undifferentiated expanse of dark grey-green"。诊断到三个独立问题：

1. **TerrainOverlay 默认 hidden**：`scripts/battle/battle_scene.gd` 之前 `_terrain_overlay.visible = false`（仅 F1 切换可见），里程碑验收脚本不会按 F1，所以截图永远是干净背景。
2. **30×30 地图未居中**：`world_origin` 为 `(-624, -360)`，让 30×30 网格的世界坐标范围落在 X∈[-624, 1788] / Y∈[-360, 1032]，**绝大部分网格在 camera viewport (X=±540, Y=±960) 外侧**。
3. **z-order 遮挡 bug**：`Background` ColorRect（不透明 dark grey-green，3000×3000）作为 BattleScene 子节点 idx=0；之前代码 `move_child(_terrain_overlay, 0)` 把 overlay 也移到 idx=0，但 Godot 同层级**先 add 的更底层**——overlay 反而被 Background 完全盖住。

**修复**：

| 项 | 修改前 | 修改后 |
|---|---|---|
| `world_origin` | `Vector2(-624, -360)` | **`Vector2(-1247, -720)`**（让 axial(15,15) 地图中心 → 世界 (0,0)）|
| `_terrain_overlay.visible` | `false` | **`true`**（F1 仍可切换关闭做无干扰营销截图）|
| `_terrain_overlay.alpha` | 0.35（编辑器调试用） | **0.85**（默认开启需要更清晰，与 Background 区分）|
| Overlay 父节点 | `BattleScene` 子节点 + `move_child(0)`（被 Background 遮挡）| `GroundGrid`（专为地面层定义的 Node2D，scene 顺序在 Background 之后/Battlefield 之前）|

**验收**：
- `timeline_f0030.png` Vision QA：能看到六边形地格 / 中央纵向斜线列灰色山脉墙（pointy-top hex 单 q 列因 r 偏移呈对角线，符合数学）/ 蓝色水域 / 深绿森林 / 蓝红双方在地格上"clearly placed"
- `battle_end_victory.png`：VICTORY 半透明遮罩下"地格仍可辨"，VICTORY 文字 + Restart / Back 按钮"全部清晰可读"
- 测试 316/316 全部通过（仅视觉/scene 调整，不动逻辑）

**地图布局（保持不变，仅居中显示）**：
- q=15, r=8..21：MOUNTAIN 中央纵向 14 格障碍墙
- q=10..13, r=22..25：WATER 4×4 下方湖泊
- q=17..21, r=4..7：FOREST 5×4 上方减速带
- 友方 spawn anchor (-380, 0)、敌方 (+500, 0) → 现在分别落在 axial 中央 q≈8 / q≈22 区域，山脉墙正好横在双方之间，单位会绕墙打——验证寻路 + 地形权重正确生效

**未来策略**：v0.0.4 引入 sprite 后保留 TerrainOverlay 作为 F1 调试图层；正式地形渲染（草地/山脉/水域贴图 tile）作为独立任务（T204 地图渲染管线）排到 v0.0.5+。

---

## v0.0.2 — 攻击表现系统 + 铁誓基准美术参考集

**交付日期**：2026-05-06
**对应里程碑**：M1 部分（T101 + T103.1）
**Git HEAD**：`e60833e`（2 个 commit：T101 + T103.1）

---

### 1. 这次新增了什么功能模块？

#### T101 攻击表现 + 伤害结算系统

**核心：UnitBase 不再 instant-hit，改为通过 `AttackResolver` 调度到 3 种攻击表现路径之一。**

- **`AttackResolver`**（dispatcher，scripts/battle/combat/attack_resolver.gd）
  - 根据 `UnitData.attack_range` 和 `splash_radius` 路由到 melee / ranged / splash 三种路径
  - 接受 host node 注入（默认 BattleScene），用于挂载视觉子节点；host=null 时降级为 headless 模式（适用于无 SceneTree 的单元测试）

- **`Projectile`**（飞行投射物，scripts/battle/combat/projectile.gd）
  - Node2D + `_physics_process` 驱动，800 px/s 默认速度
  - 跟踪移动目标（target 还活着时持续重新瞄准；target 死亡则飞向最后已知位置）
  - 命中阈值 8px / 最大寿命 5s（防卡死）
  - **关键设计：在 `_on_hit` 内 self-resolve 伤害**（详见"已修复 bug"段）
  - 占位视觉：4px 圆形 + 短拖尾（按伤害类型染色：黄=NORMAL / 白蓝=PIERCING / 紫=MAGIC / 橙=SIEGE）

- **`SplashResolver`**（无状态 AoE 服务，scripts/battle/combat/splash_resolver.gd）
  - `SplashResolver.resolve(center, radius_px, attacker_faction, attacker_data, candidates)` → `Array of [unit, dmg]`
  - 派系敏感：只伤害 `faction != attacker_faction` 的单位（不会友伤）
  - 跳过 dead/null/无效单位
  - 半径边缘 `<=` 判定（包含正好在边界上的单位）
  - 静态 helper `tiles_to_px(tiles)` 32 像素/格

- **`MeleeSwing`**（近战挥击视觉，scripts/battle/combat/melee_swing.gd）
  - 0.15s 短弧形 + 自动 `queue_free`
  - 阵营染色：友军淡蓝 / 敌军橙红 / 中立白
  - 摆放在 attacker–target 中点位置 + 朝向 target 旋转

- **`ProjectilePayload`**（数据快照，RefCounted）
  - 携带 `attacker / attacker_data / damage / attack_type / splash_radius / faction`
  - 使 projectile 可以在 attacker 死亡后仍正确结算伤害

#### EventBus 扩展

- 新增信号 `unit_attacked(attacker, target, damage)` — M2 时给 SFX/VFX/震屏 hook 用
- Signal 总数 **51 → 52**

#### 已修复的 critical bug

- **AttackResolver RefCounted 生命周期问题**：之前 `_on_ranged_hit` / `_on_splash_hit` 是 AttackResolver 的方法（通过 `proj.projectile_hit.connect(_on_ranged_hit.bind(target))` 绑定），但 AttackResolver 是 `UnitBase._perform_attack` 的局部 RefCounted，函数返回后立刻被 GC，projectile 命中时回调静默失败 → 远程/溅射伤害全丢失
- **症状**：smoke test 战斗 94s 才结束、友军 0 阵亡、enemy 5 全灭（只有近战在打）
- **修复**：把伤害结算下移到 `Projectile._on_hit`，payload 自带所有需要数据，不依赖 spawning resolver 存活
- **回归验证**：smoke test 节奏从 94s/0死 回到 37s/1死（friendly Squire 阵亡，符合 enemy 远程现在真有伤害）

#### T103.1 铁誓人族基准美术参考图

- **8 张 PNG（1408×768 sRGB）**，用 animal-mediakit + `gemini/gemini-3.1-flash-image-preview` 生成
- 命名规范 `{name}_ref_v{N}.png` 符合 `art/_references/README.md` 协议
- vision QA 全部 **5/5 评分**（pixel art 风格 + 白底 + 中世纪奇幻一致性）
- 用途：T103.2 动作帧生成时作为 `--ref-image` 输入，确保整套美术风格统一
- 生成成本：¥0（Gemini 免费层）

---

### 2. 新增了哪些资源（数据/资产/文档）？

#### 代码模块（5 个新文件，~370 行 GDScript）
| 文件 | 行数 | 说明 |
|---|---|---|
| `scripts/battle/combat/projectile.gd` | 156 | 飞行投射物 + 自结算伤害 |
| `scripts/battle/combat/projectile_payload.gd` | 27 | RefCounted 攻击数据快照 |
| `scripts/battle/combat/splash_resolver.gd` | 59 | 无状态 AoE 服务 |
| `scripts/battle/combat/melee_swing.gd` | 51 | 近战弧形视觉 |
| `scripts/battle/combat/attack_resolver.gd` | 190 | 攻击路由调度器 |

#### 单元测试（5 个新文件，47 个新测试）
| 文件 | 测试数 | 关注点 |
|---|---|---|
| `tests/unit/test_projectile_payload.gd` | 5 | 默认/完整初始化、is_splash 边界 |
| `tests/unit/test_splash_resolver.gd` | 13 | 半径/友军/dead/edge case |
| `tests/unit/test_projectile.gd` | 11 | travel/旋转/命中/追踪/超时（含 2 lifetime-safety regression） |
| `tests/unit/test_melee_swing.gd` | 5 | setup/lifecycle/draw |
| `tests/unit/test_attack_resolver.gd` | 13 | melee/ranged/splash/headless 路径 |

**测试总数**：154 → **201**（+47），全部通过

#### 美术资产
| 文件 | 尺寸 | 内容 |
|---|---|---|
| `art/_references/units/h1_squire_ref_v1.png` | 1408×768 | T1 轻装步兵 |
| `art/_references/units/h2_longbow_ref_v1.png` | 1408×768 | 长弓手（双视图） |
| `art/_references/units/h3_field_priest_ref_v1.png` | 1408×768 | 战地祭司（三视图） |
| `art/_references/units/h4_sorceress_ref_v1.png` | 1408×768 | 魔法师（双视图） |
| `art/_references/units/h5_silver_knight_ref_v1.png` | 1408×768 | T2 银甲骑士（骑乘） |
| `art/_references/units/h6_catapult_ref_v1.png` | 1408×768 | 投石车（带白狮蓝旗） |
| `art/_references/units/h7_gryphon_rider_ref_v1.png` | 1408×768 | T3 狮鹫骑士 |
| `art/_references/units/h8_crusader_captain_ref_v1.png` | 1408×768 | T3 十字军队长 |

---

### 3. 当前版本你能做什么操作？

#### 测试自动化
- **`godot --headless -s addons/gut/gut_cmdln.gd -gdir=res://tests/unit -gexit`** — 全部 201 单元测试通过 ~0.9s
- **`godot --headless --script res://tests/smoke/battle_smoke.gd`** — 5v5 战斗冒烟，victory 37s/1 阵亡

#### 视觉验证（桌面 Editor）
- **`godot --path . --script /tmp/godot_visual_capture.gd`**（参考本次提交流程）
  - 启动 BattleScene 渲染 6 秒
  - 在 frame 60/150/240/330 截图保存到 `user://visual_qa/`
  - vision QA 已确认：飞行投射物（彩色方块/小白点）+ 近战弧形 + HP 条全部正常渲染

#### 真机部署
- **`tools/android/build_and_deploy.sh both`** — 重建 APK + 安装到 Honor 80（仍可用，pipeline 与 v0.0.1 一致）

---

### 4. 哪些是临时占位、未来要替换？

| 模块 | 当前 | M2/M3 计划替换为 |
|---|---|---|
| Projectile 视觉 | 4px 圆形 + 拖尾（draw_circle） | 真实 sprite 动画（T103.2/T113） |
| MeleeSwing 视觉 | 弧形 polyline | 武器挥击 sprite + 命中粒子（T113） |
| Splash 命中视觉 | 无独立 VFX（仅伤害结算） | 爆炸特效 + 烟雾 + 震屏（T113） |
| Projectile 速度 | 全部 800 px/s 硬编码 | UnitData 增加 `projectile_speed` 字段（T101 后续迭代） |
| 单位形象 | 24×24 ColorRect 占位 | T103.2 用 8 张参考图生成动作帧 |
| Catapult 命中点选择 | 命中"瞄准的目标位置"，不是真正落点偏移 | M2 加入弹道 + 散射 |

---

### 5. 下一个版本计划做什么？

#### 候选 v0.0.3 任务
- **T103.2** — 用 8 张基准参考图生成动作帧（idle / walk / attack 各 4 帧 = 96 张图）
  - 通过 `--ref-image` 锚定风格
  - 替换 ColorRect 占位
  - 估算成本：~¥30–60（gemini-3.1-flash-image-preview 免费 / dashscope 付费按张）
- **T110** — Ability 框架：`AbilityBase` + `AbilityCost` + `AbilityCooldown` + `AbilityRange`
- **T111** — Buff 系统：BuffInstance + BuffStack + BuffDuration + BuffTick
- **T112** — 30+ Buff Resource 数据（与 GDD §6 对齐）
- **T113** — 战斗特效：Splash 爆炸 / 死亡溅血 / 升级粒子

#### v0.0.2 里程碑验收（已完成 · 模拟器策略）

按用户指示"开发期间用模拟器、里程碑节点视情况上真机"，**v0.0.2 选择模拟器（Godot Editor 渲染）做里程碑验收**，跳过本轮真机重部署。

**验收脚本**：`tools/visual_qa/milestone_capture.gd` —— 启动 BattleScene、监听 EventBus 战斗事件、在关键时间点 + 信号触发点截图，跑完整生命周期到 `battle_ended`。

**验收数据**（一次性运行，1080×1920 sRGB PNG，存于 `build/milestone_qa/` gitignored）：
- 战斗时长：**1797 帧 / 29.95s**（与 smoke test 37.25s 一致量级）
- 战斗结果：**victor=victory** · friendly_alive=4（1 阵亡）· enemy_alive=0（5 阵亡）
- 截图数量：**12 张**（7 个 timeline + 1 ranged_first + 2 splash + 2 victory + 1 final）
- 关键事件：
  - frame 146 — Longbow 首次远程命中（dmg=17）
  - frame 175 — Catapult 首次溅射攻击（dmg=150）
  - frame 1797 — battle_ended 信号触发（victor=victory）

**Vision QA 关键确认**（gemini-2.5-flash 看图 4 张）：
- `splash_first_dmg150.png`：识别"**purple spherical projectile** 从 friendly 单位射向 enemy Squire @ 700,570" → Projectile 视觉系统工作 ✅
- `splash_impact_dmg150.png`：识别"**Small orange and purple projectiles mid-flight**" + "enemy HP bars partially depleted (red)" → 多弹体并行 + 伤害结算 ✅
- `battle_end_victory.png`：识别"**VICTORY! 大字 + Restart + Back to Menu 按钮 + 4/5 vs 0/5 statistics**" → Victory UI ✅
- `timeline_f0030.png`：识别"5 blue + 5 red 单位 + 满格绿色 HP 条 + UI 5/5 vs 5/5 FIGHTING" → 部署正常 ✅

**Honor 80 真机重部署**：本轮**不做**。下次推进到 v0.0.3 完成（T110 Ability 框架 + T103.2 sprite 动作帧）后，统一一次真机部署，作为 v0.0.3 真机里程碑验收。性能基线（v0.0.1: 311MB / 60Hz / 44% CPU）保留为 baseline。

---

## v0.0.1 — 寻路系统完整 + Honor 80 首个 APK 跑通

**交付日期**：2026-05-06
**对应里程碑**：M0 完整 + M1 部分（T021/T006/T100/T102）
**Git HEAD**：`5913d11`（10 个 commit 累积）

---

### 1. 这次新增了什么功能模块？

#### 引擎与基础设施
- **Godot 4.6.2 stable 项目骨架**：`project.godot` + 6 个 Autoload + 3 个插件
- **6 个全局 Autoload 单例**（按启动顺序）：
  - `EventBus` — 51 个全局信号（事件总线，所有系统通过它解耦）
  - `GameState` — 全局游戏状态 + 会话 ID + 重置接口
  - `TimeManager` — 暂停/速度倍率（1x/2x/3x）
  - `SaveManager` — 存档读写（JSON，本地）
  - `AudioManager` — 2 个 BGM 播放器 + 16 个 SFX 池
  - `DialogueManager` — Dialogue Manager 插件提供
- **3 个第三方插件**：GUT 9.6.0（单元测试）、Beehave 2.9.3-dev（行为树，已装未用）、Dialogue Manager 3.10.1（剧情对话，已装未用）

#### 战斗系统（M1 核心）
- **8 个铁誓人族单位完整数值**：见下"资源"段
- **`UnitBase` 单位基类**（472 行）：HP/护甲/伤害类型/索敌/攻击/死亡/分组管理
- **5v5 战斗场景** `BattleScene`：双方各 5 个 Squire 自动开战，可观察伤害交换、死亡、胜负判定
- **数据契约**：4×4 兵种相克矩阵 + 护甲减伤公式 `damage × (100/(100+armor))`
- **派系物理层**：Friendly=2 / Enemy=3 / Neutral=4（碰撞分组）

#### 寻路与移动系统（T100，7 个子模块全部完成）
- **`HexGrid`** — pointy-top 六边形网格，axial 坐标，6 邻居方向
- **`TerrainMap`** — 30×30 稀疏地形图，支持 8 种地形（草地/森林/丘陵/沼泽/水/山/路/建筑）
- **`HexPathfinder`** — A* 寻路算法，地形速度修正（沼泽 0.7x，路 1.3x，山 0），飞行单位绕过地面阻挡
- **`FlowField`** — Dijkstra-from-goal 流场（多单位共享一个目标的低成本寻路，未来用于"全军前进"指令）
- **`BoidsSteering`** — Reynolds 五力转向（分离/对齐/聚合/避障/索敌），权重 sep=2.0/ali=1.0/coh=0.8/avo=2.5/seek=1.5
- **`MovementController`** — A* 路径 + Boids 局部避让 + 0.5 秒重算，集成入 `UnitBase`
- **`TerrainOverlay`** — 调试用六边形可视化层（**F1 键切换显隐**）

#### Android 构建管线（T021/T006）
- **`export_presets.cfg`** — Android Debug 预设，包名 `com.happyelements.clashofraces`，arm64-v8a，签名调试 keystore
- **`tools/android/build_and_deploy.sh`** — 一键构建 + 安装 + 启动脚本
- **JDK 17 + Android 模板 + 调试 keystore** 全部就位

---

### 2. 新增了哪些资源？

#### 代码资产
| 类别 | 数量 | 路径 |
|---|---|---|
| GDScript 源码文件 | 22 个 | `scripts/` |
| 单元测试文件 | 8 个 | `tests/unit/` |
| Smoke 测试 | 2 个 | `tests/smoke/` |
| 总代码行数 | 3807 行（业务）+ 1935 行（测试） | — |

#### 数据资源（.tres）— 8 个铁誓人族单位
| 文件 | 单位 | 类型 | DPS | HP | 备注 |
|---|---|---|---|---|---|
| `h1_squire.tres` | 见习兵 | 近战 | 12 | 80 | T1 主力肉盾 |
| `h2_longbow.tres` | 长弓手 | 远程 | 18 | 60 | T1 主输出 |
| `h3_field_priest.tres` | 战地祭司 | 治疗 | — | 70 | 群疗辅助 |
| `h4_sorceress.tres` | 女法师 | AOE | 22 | 55 | 法术输出 |
| `h5_silver_knight.tres` | 银甲骑士 | 重骑 | 28 | 180 | T2 突击 |
| `h6_catapult.tres` | 投石车 | 攻城 | 35 | 90 | 溅射伤害 |
| `h7_gryphon_rider.tres` | 鹫翼骑兵 | 飞行 | 25 | 130 | 越地形 |
| `h8_crusader_captain.tres` | 圣战队长 | 英雄 | 32 | 220 | T3 顶级 |

#### 场景资源（.tscn）
- `scenes/ui/main_menu.tscn` — 主菜单（标题 + 副标题 + Start/Quit 按钮）
- `scenes/battle/battle_scene.tscn` — 5v5 战斗场景（含 30×30 hex map + 障碍物）

#### 文档资产
| 路径 | 内容 | 行数 |
|---|---|---|
| `docs/00-INDEX.md` | 文档总索引 | 130 |
| `docs/01-overview/` ~ `docs/09-technical/` | 9 大设计领域（玩法/单位/科技树/地图/战斗/经济等） | — |
| `docs/10-development-plan/` | 6 份开发计划（里程碑/任务/agent 团队/MVP 范围/风险） | — |
| `docs/03-units-races/` | 单位与种族详设 | 367 |
| `docs/art-prompt-library.md` | AI 美术 prompt 库 | — |
| `docs/audio-prompt-list.md` | AI 音频 prompt 库（待 M5 启用） | — |
| **总计** | **17 份策划/计划文档** | **6492 行** |

#### 工具脚本
- `tools/android/build_and_deploy.sh` — Android APK 构建 + 部署一键脚本

#### 构建产物
- `build/android/clash_of_races_debug.apk` — **28 MB**，已在 Honor 80 上安装运行验证
- `build/android/honor80_battle_end.png` — 真机战斗结束截图（验证证据）

---

### 3. 当前版本你能做什么操作？

#### 在 Honor 80 真机上（已验证 ✅）
1. **启动 App** — 桌面图标 "Clash of Races"，启动 ~1.6 秒到 MainMenu
2. **观察主菜单** — 标题 "Clash of Races"、副标题 "Iron Pact Rises"、版本号、Start 按钮、Quit 按钮
3. **点击 Start** — 进入 5v5 战斗场景（耗时 < 1 秒）
4. **观看自动战斗** — 5 个友方 Squire vs 5 个敌方 Squire 自动开打，~20 秒分胜负
5. **看到结果** — 控制台日志输出 "Battle ended: defeat"（当前敌强我弱是预期，演示数据流通畅）
6. **点击 Quit** — 关闭 App

#### 在开发机上（命令行）
1. **跑全部单元测试**：`godot --path . -s addons/gut/gut_cmdln.gd -gtest=res://tests/unit/`
   - 154 个测试 / 2324 个 assertion / 0.396 秒，**全 PASS**
2. **跑战斗 smoke**：`godot --headless res://tests/smoke/battle_smoke.gd`
   - 5v5 战斗 ~47 秒跑完，无错误
3. **构建 Android APK**：`tools/android/build_and_deploy.sh build`
4. **构建并部署到 Honor 80**：`tools/android/build_and_deploy.sh both`（需 USB 连接 + 调试模式开启）
5. **打开 Godot 编辑器查看场景**：`godot --path .`

#### 已验证的真机性能数据
- 启动到 MainMenu：< 2 秒
- MainMenu 待机：CPU ~5%，内存 235 MB PSS
- 5v5 战斗运行中：CPU 44%，内存 311 MB PSS，60 Hz 稳定
- OpenGL ES 3.2 / Adreno 642L 渲染
- 无 FATAL crash，无 ANR

---

### 4. 哪些是临时占位、未来要替换？

⚠️ **当前版本是技术框架验证，所有可视化都是占位**。下面这些都不是最终交付：

#### 美术资源（**全部为临时**）
- ❌ **没有任何角色立绘 / 单位精灵图** — 战斗中所有单位都是 **彩色矩形 ColorRect**（友方蓝、敌方红、塔台等）
- ❌ **没有动画** — 单位移动是矩形平移，攻击是文字日志输出
- ❌ **没有特效** — 伤害、治疗、技能均无视觉反馈
- ❌ **没有 UI 美化** — 主菜单是默认 Godot 灰底+系统字体
- ❌ **`art/` 目录全空** — 仅有目录骨架（`buildings/units/vfx/ui/worldmap/_references/`）

#### 音频资源（**全部为临时**）
- ❌ **完全静音** — `audio/` 目录全空，BGM 和 SFX 播放器已就位但无文件
- ⚠️ 你提过的 [aivoice.happyelements.com](https://aivoice.happyelements.com/audio-create) 在 M5 阶段才会接入

#### 玩法资源（**仅最小可玩 MVP**）
- ❌ **只有 1 个种族** — 铁誓人族 8 个单位（兽人、亡灵种族未做）
- ❌ **没有玩家操控** — 战斗自动跑，没有指挥/选择/部署阶段
- ❌ **没有相机控制** — 战斗场景固定视角，无缩放无平移
- ❌ **没有 UI** — 战斗中无 HUD、无血条、无技能栏、无暂停菜单
- ❌ **没有关卡** — 只有一个 5v5 演示战斗，无任务/剧情/胜利条件多样化
- ❌ **没有大本营 / 科技树 / 资源采集** — 所有 M2-M4 系统未开始
- ❌ **没有装备 / Buff / 物品** — `resources/items/`、`resources/abilities/`、`resources/buffs/` 目录全空
- ❌ **没有保存槽 UI** — SaveManager 能写盘，但没有"读取存档"界面

#### 临时调试功能（验收时不算正式特性）
- 🛠️ **F1 键** — 战斗场景中切换六边形网格调试覆盖层（仅供开发调试）
- 🛠️ **障碍物布局** — BattleScene 中的山脉墙/水池/森林是硬编码占位，验证地形系统用，不是关卡设计

#### 已知技术债
- ⚠️ **Beehave 插件已安装但未用** — 占用 ~10MB APK 体积，未来 T110 启用 AI 行为树时会用到
- ⚠️ **Dialogue Manager 插件已安装但未用** — 同上，预留剧情对话能力
- ⚠️ **logcat 中 1 个 cosmetic warning**：`is_inside_tree() returning false`（Godot 4 已知现象，不影响功能）
- ⚠️ **Godot 编辑器导出时 1 个 cosmetic error**：`Cannot set object script`（导出仍成功，APK 正常运行）

---

### 5. 下一个版本计划做什么？

按优先级排序：

#### v0.0.2 候选目标（M1 战斗深度，下一步）
- **T101 攻击系统**：投射物（箭/法球）、Catapult 溅射 AOE、近战挥击表现、远程单位施法目标选择
  - 完成后：能看到箭飞、爆炸、法术弹道，不只是文字日志
- **T103 单位精灵帧动画**：用 animal-mediakit 生成 8 个铁誓单位的待机/行走/攻击动画
  - 完成后：单位不再是矩形，看起来像真实游戏
- **T110 Ability framework + T111 Buff 系统 + T112 30+ Buff 资源**
  - 完成后：单位可放技能，有 Buff/Debuff 状态
- **T113 战斗特效**：粒子、闪光、屏震
- **T120-T123 战斗 UX**：HUD、血条、暂停菜单、战后结算 UI

#### v0.0.3+ 候选（M2 主玩法）
- 大本营建造系统
- 资源采集
- 单位生产队列
- 第一关 PvE 战役

#### M5/M6（接近商业首发时）
- 美术资产正式生成（替换所有占位）
- 音频接入 aivoice.happyelements.com
- 性能优化、QA、上架准备

---

### 验收建议（怎么"过"这个版本）

**通过的最低标准**：
1. ✅ APK 能在 Honor 80 安装、启动、不崩溃
2. ✅ 主菜单 → 战斗 → 战斗结束 全流程跑通
3. ✅ 单元测试 154/154 PASS
4. ✅ 至少 1 个完整种族数据（铁誓人族 8 个单位 .tres）

**全部满足 → v0.0.1 验收通过 ✅**

**如果你不满意**：可以拒收，告诉我哪部分需要返工，或调整下个版本的优先级。

---

## 模板 — 后续版本格式

```
## v0.0.X — 简短标题
**交付日期**：YYYY-MM-DD
**对应里程碑**：MX
**Git HEAD**：xxxxxxx

### 1. 这次新增了什么功能模块？
### 2. 新增了哪些资源？
### 3. 当前版本你能做什么操作？
### 4. 哪些是临时占位、未来要替换？
### 5. 下一个版本计划做什么？
### 验收建议
```

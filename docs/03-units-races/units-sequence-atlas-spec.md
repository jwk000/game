# 03 - 兵种序列帧图集规格 / Units Sequence-Atlas Spec

> **本文档目的**：v0.0.8 把战斗单位渲染从「自研伪骨骼动画」回退到「序列帧 + 图集」方案。
> 本文锁定**资源命名、图集布局、帧数、动作集、状态机、连贯性约束**等所有规范，
> 让 AI 生成、Python 后处理、Godot 运行时三方对齐到同一份契约上。
>
> **服务对象**：
> - `tools/art/gen_unit_sequence_atlas.py`（生成器）
> - `scripts/units/seq_atlas_unit_rig.gd`（运行时 + 状态机）
> - `scenes/dev/seq_preview.tscn`（预览工具）

---

## 0. 设计原则

### 0.1 为什么回退到序列帧

骨骼动画在 v0.0.6/0.0.7 上线后出现的问题：关节拼接错位、深度顺序抖动、
AI 生成的 atlas 切片错误难以稳定收敛。短期修不完，改用业界 RTS 标准
方案：**预渲染 2 方向序列帧 + 水平镜像 = 4-8 方向**，配合**显式状态机**
控制动作切换。

### 0.2 v0.0.8.1 强化要求（本次重写）

之前 v0.0.8 出现「动作不连贯、首尾跳变、走 attack 中突然变 idle」
等问题。本次锁死以下硬性约束：

1. **风格 / 颜色 / 比例 / 朝向必须帧帧一致**——同一单位的所有帧由同一
   prompt 模板 + 同一模型生成，色板和比例描述固化在 STYLE_PREAMBLE 中。
2. **循环动作（idle / walk）首尾帧必须严格相同**——生成器把帧 0 拷贝
   一份作为末帧（不让 AI 画末帧，避免漂移）。
3. **每帧动作幅度变化必须 ≤ 1/帧总数**——逐帧 prompt 描述精确到关节位
   置/角度，禁止「from idle to attack peak in one frame」式跳变。
4. **状态机控制切换时机**——动作只能在帧序列结束时切换；中断规则见 §5。
5. **武器/装备的左右手归属固定**——每个单位的「主武器」必须**始终**握在
   同一只手（约定：人形步兵主手 = 右手；副手 = 左手持盾或空闲）。
   这条约束在 prompt 里以 **WEAPON_HAND** 段强化，并由 `check_directions.py`
   在朝向检查后追加一道「武器侧位」校验：
   - SE（面右下、正脸）：剑应该在画面**左侧**（即角色的右手，从正面看
     角色右手在镜头左边）
   - NE（背右上、背影）：剑应该在画面**右侧**（同一只右手，从背面看在
     镜头右边）
   翻转时左右像素自动对调，因此 SW/NW 镜像侧也自动正确。
   每单位在 `WEAPON_HAND_TABLE`（生成器内）声明武器是哪只手，避免
   「单手剑」「双手剑」「弓+箭袋」「带盾」等不同握持错配。

---

## 1. 方向定义

只生成 2 个方向：

| 代号 | 含义              | 屏幕朝向            | 是否 AI 生成原生素材        |
|------|-------------------|---------------------|------------------------------|
| `se` | South-East（右下） | 角色面向屏幕右下方  | **是**（authored）           |
| `ne` | North-East（右上） | 角色面向屏幕右上方  | **是**（authored）           |
| `sw` | South-West（左下） | 角色面向屏幕左下方  | 否，运行时由 SE 水平翻转得到 |
| `nw` | North-West（左上） | 角色面向屏幕左上方  | 否，运行时由 NE 水平翻转得到 |

每单位 (idle 2 + walk 6 + attack 6 + die 4) × 2 = **36 帧** 进入图集；
其中 walk_*_5 是 walk_*_0 的拷贝，AI 实际只画 17 帧 × 2 方向 = **34 帧/单位**。

> hit 动作**不占图集帧**——见 §3.4。

---

## 2. 动作集 / Action Set

| action  | 帧数 | 循环 | 帧率 fps | 单次时长 | 说明                                           |
|---------|------|------|----------|----------|------------------------------------------------|
| `idle`  | 2    | yes  | 4        | 0.5s     | 微呼吸（帧 0 / 帧 1 ping-pong）                 |
| `walk`  | 6    | yes  | 10       | 0.6s     | 一个完整步态周期，帧 5 = 帧 0 拷贝              |
| `attack`| 6    | no   | 10       | 0.6s     | windup → impact (帧 3) → recovery，必须播完     |
| `hit`   | (3)  | no   | 6        | 0.5s     | **不占图集帧**——播放 idle 首帧 + 视觉白闪       |
| `die`   | 4    | no   | 6        | 0.667s   | 倒地序列；最后一帧定格直至 corpse-fade          |

### 2.1 hit 动作的特殊实现

hit 不让 AI 画专属帧。运行时 `SeqAtlasUnitRig.play("hit")` 等价于：

```
- 锁定显示 idle_{dir}_0
- 触发 UnitBase._play_hit_flash() 白闪（已存在）
- 0.5s 后自动 emit hit_finished，状态机回退到此前的 active state
  （walk → walk；idle → idle）
```

为什么这样？

1. AI 反复生成"被打到的姿势"质量不稳定（很多帧画成"在攻击别人"）
2. 玩家感知"被打"主要靠**白闪 + 数字 + 抖动**，姿势是次要的
3. 0 张额外帧 → 生成成本不增

代价：连续被打时不会有"反复后仰"动作。可接受。

### 2.2 attack 帧的语义切片

```
frame 0  windup start
frame 1  windup peak
frame 2  swing midway
frame 3  IMPACT     ← hit_frame；emit hit_frame 信号
frame 4  follow-through
frame 5  recovery
```

`_perform_attack()` 的伤害结算时机**保持现状**（攻击发起瞬间结算），
hit_frame 信号留给未来需要"延迟结算/弹道发射"的单位（如长弓手）。

### 2.3 die 帧的最后一帧定格

`die` 是 one-shot。播完最后一帧后 `frame=3, playing=false` 锁住，
`UnitBase` 的 corpse-fade tween 接管 alpha。

---

## 3. 帧间连贯性约束（生成时硬性要求）

### 3.1 风格 / 颜色 / 比例 / 朝向一致

prompt 中以下字段**逐帧不变**：

- **角色身份描述**（unit_description）：盔甲、衣物、武器配色 RGB
- **比例**：3 头身 (3-heads-tall chibi)
- **画风**：32-bit pixel art, 2px clean outline
- **朝向**：`facing front-right (4-5 o'clock)` 或 `facing back-right (1-2 o'clock)`，
  整套动作不变
- **背景**：纯白 RGB(255,255,255)
- **画布**：1024×1024，角色居中、占画面 60-70%

只有 **pose 描述** 在帧间变化。

### 3.2 循环动作首尾帧严格相同

walk / idle 由生成器机械保证：

- AI 画 walk_se_0 .. walk_se_4 共 5 帧
- 后处理阶段 walk_se_5 = walk_se_0.copy()
- 图集中 walk_se_5 与 walk_se_0 是同一张 PNG

### 3.3 每帧幅度变化上限

每帧 prompt **必须**包含「与前一帧的差异描述」：

```
walk_se_2 prompt:
  Continuing from walk_se_1 (the right leg fully forward),
  the character's weight has now committed to the front foot,
  the back leg has begun to lift...
```

避免 AI 把每帧当独立姿势来画。生成器内部的 `ACTION_POSES` 表会
负责给每个 `(action, frame_idx)` 产出渐进式 pose 描述。

### 3.4 hit 不需要 AI 画

如 §2.1。

---

## 4. 命名规范

### 4.1 目录与文件

```
art/units_seq/
└── {race}/
    └── {unit_id}/
        ├── atlas.png             ← 2048×2048 PNG32（带透明）
        ├── atlas.json            ← 帧索引描述
        └── _raw/                 ← AI 生成的原始白底 PNG
            └── {action}_{dir}_{frame}.png
                例：walk_se_3.png
```

### 4.2 帧索引命名（atlas.json 内的 key）

`{action}_{dir}_{frame}` —— 全小写、下划线分隔、frame 是 0-based。

```
idle_se_0     idle_se_1
walk_se_0  walk_se_1  walk_se_2  walk_se_3  walk_se_4  walk_se_5(=walk_se_0)
attack_se_0  attack_se_1  attack_se_2  attack_se_3  attack_se_4  attack_se_5
die_se_0   die_se_1   die_se_2   die_se_3

idle_ne_0    idle_ne_1
walk_ne_0 ..
attack_ne_0 ..
die_ne_0 ..
```

### 4.3 hit 不出现在 frames 字典中

atlas.json 的 `animations.hit` 块存在但 `frames` 字段为 null（或者
干脆把整个 hit 块标记为 `synthetic: true`）。运行时遇到这个标记
就走 §2.1 的合成播放路径。

---

## 5. 状态机 / State Machine

由 `SeqAtlasUnitRig` 内部实现。外部只有 `play(action_name)` 接口。

### 5.1 状态枚举

```
IDLE       ↔ WALK
   ↘         ↙
   ATTACK   HIT
       ↘    ↙
        DIE  (sink)
```

### 5.2 切换规则表

| 当前状态 | 请求 idle | 请求 walk | 请求 attack | 请求 hit | 请求 die |
|----------|-----------|-----------|-------------|----------|----------|
| IDLE     | (no-op)   | 立即      | 立即（帧0） | 立即     | 立即     |
| WALK     | 立即      | (no-op)   | 立即（帧0） | 立即     | 立即     |
| ATTACK   | 排队      | 排队      | 排队/重启   | **排队** | 立即（强制中断） |
| HIT      | 排队      | 排队      | 排队        | 重启     | 立即（强制中断） |
| DIE      | (拒绝)    | (拒绝)    | (拒绝)      | (拒绝)   | (no-op)  |

**「立即」**：当前帧序列直接清空，新动作从帧 0 开始播。

**「排队」**：保存请求；当前 one-shot 动作播完末帧后立刻消费队列。
如果排队期间收到新请求，新请求**覆盖**旧请求（最新意图为准）。

**关键不变量**：

1. die 一旦进入永不退出（`is_terminal = true`）
2. attack 和 hit 不能被同优先级动作打断；只能被 die 打断
3. idle/walk 之间互相打断不需要等末帧（视觉上是平滑的，因为它们的
   首尾姿态都接近 "neutral standing" 池）

### 5.3 排队队列长度

队列长度 = 1。不需要更长——RTS 节奏下「攻击中收到 3 个状态请求」
意味着上层逻辑出问题了。覆盖式队列简化推理。

### 5.4 hit 自动恢复

hit 播放结束后，状态机自动恢复到**进入 hit 之前**的状态：

```gdscript
play("walk")           # state = WALK, prev_state = (none)
play("hit")            # state = HIT, prev_state = WALK
# ... 0.5s later, hit_finished
play(prev_state)       # state = WALK
```

这样"边走边被打"不会让单位变成"被打完站住不动"。

### 5.5 公共信号

```gdscript
signal animation_finished(action_name: StringName)
signal state_entered(state: StringName)
signal state_exited(state: StringName)
signal hit_frame(action_name: StringName)   # attack 帧 3 时 emit
```

---

## 6. 图集 JSON Schema

`art/units_seq/{race}/{unit_id}/atlas.json`

```jsonc
{
  "version": 2,                 // bumped from v1
  "unit_id": "h1_squire",
  "race": "human",

  "atlas": {
    "image": "atlas.png",
    "size": [2048, 2048],
    "cell": [128, 128],
    "grid": [16, 16],
    "padding": 4
  },

  "anchor": {
    "foot_norm": [0.5, 0.86],
    "target_height": 128
  },

  "fps_default": 10,

  "animations": {
    "idle":   { "loop": true,  "fps": 4,  "synthetic": false,
                "frames": {
                  "se": ["idle_se_0", "idle_se_1"],
                  "ne": ["idle_ne_0", "idle_ne_1"],
                  "sw": ["idle_se_0", "idle_se_1"],   // mirror of se
                  "nw": ["idle_ne_0", "idle_ne_1"]    // mirror of ne
                }},
    "walk":   { "loop": true,  "fps": 10, "synthetic": false,
                "frames": {
                  "se": ["walk_se_0","walk_se_1","walk_se_2","walk_se_3",
                         "walk_se_4","walk_se_5"],   // walk_se_5 = walk_se_0
                  ...
                }},
    "attack": { "loop": false, "fps": 10, "synthetic": false,
                "hit_frame": 3,
                "frames": { ... }},
    "die":    { "loop": false, "fps": 6,  "synthetic": false,
                "frames": { ... }},
    "hit":    { "loop": false, "fps": 6,  "synthetic": true,
                "synthetic_kind": "idle_freeze_with_flash",
                "duration": 0.5 }
  },

  "frames": {
    "idle_se_0":    { "rect": [0,    0, 128, 128] },
    "idle_se_1":    { "rect": [128,  0, 128, 128] },
    "walk_se_0":    { "rect": [256,  0, 128, 128] },
    ...
  }
}
```

字段约束：

- `animations.{a}.synthetic`：若 true，`frames` 字段可省；运行时按
  `synthetic_kind` 处理
- `animations.hit.synthetic_kind = "idle_freeze_with_flash"`：固定值，
  运行时只识别这一种 synthetic kind（v0.0.8.1）
- `frames.{fid}.rect = [x, y, w, h]`，w/h 必须等于 `atlas.cell`

---

## 7. 生成管线 / Pipeline

### 7.1 阶段 A：AI 生成（每帧一次调用）

工具：`tools/art/gen_unit_sequence_atlas.py`

模型：`tencent/gpt-image-2 --quality medium`（v0.0.8.1 默认）

**Prompt 模板**：

```
{STYLE_PREAMBLE}
{BG_INSTRUCTION}

CHARACTER (must match every frame):
  {UNITS[unit_id]}

VIEW (must match every frame in this direction):
  {DIR_PROMPT[dir]}

POSE for this frame ({action} frame {idx}/{total}):
  {ACTION_POSES[action][idx]}

FRAME-TO-FRAME CONSISTENCY:
  - If frame_idx > 0: {DELTA_FROM_PREV[action][idx]}
  - The character's silhouette, height, color palette, helmet shape,
    and weapon design MUST be IDENTICAL to other frames.
  - Pose change from previous frame is SUBTLE — at most one limb
    angle shifts noticeably.

OUTPUT:
  Single isolated character on pure white background, no other figures,
  no scenery, no border, no text overlays.
```

### 7.2 阶段 B：循环动作末帧拷贝

walk / idle 末帧由 Python 拷贝实现，不调用 AI：

```python
walk_se_5 = walk_se_0.copy()
idle_se_1 # 由 AI 画过
```

idle 是 2 帧 ping-pong，2 帧都画，不靠拷贝。

### 7.3 阶段 C：后处理（imagemagick + Pillow）

- 白→透明 (`magick -fuzz 8% -transparent white`)
- trim
- 等比缩放到 cell 内（120×120 inner）
- 居中到 128×128 cell，foot 锚到 foot_norm.y

### 7.4 阶段 D：拼图集

按帧顺序粘贴到 atlas.png，写出 atlas.json（含 hit synthetic 块）。

### 7.5 阶段 E：QA（可选）

`tools/art/check_directions.py` 跑 vision QA 复核朝向。

---

## 8. 音效（不变）

见上一版同名章节。本次重构仅改动美术管线，sfx 字段、目录、stub 脚本
保持。

---

## 9. 验收标准

- [ ] 每帧的角色识别度（铠甲/腰布/剑型）与其他帧 ≥95% 一致
- [ ] walk_*_0 与 walk_*_5 像素级相同
- [ ] idle_*_0 与 idle_*_1 仅胸/手有微小变化
- [ ] attack 6 帧连续看像一次完整挥剑
- [ ] die 4 帧连续看像跌倒过程
- [ ] 预览工具中按 1234 切换动作时尾帧切换符合 §5.2 表
- [ ] 战斗中 attack 中收到 hit 请求会等到 attack 结束才白闪
- [ ] 单位 die 后任何 play() 调用都不响应

---

## 10. 成本估算

| 阶段 | 单位耗时 | 全 8 单位 |
|------|----------|-----------|
| AI 生成（gpt-image-2 medium，34 帧 × ~12s） | ~7 min | ~55 min |
| 末帧拷贝 | <1s | <10s |
| 后处理 | ~10s | ~80s |
| 打图集 | <1s | <10s |
| **合计** | ~7.5 min | **~60 min** |

---

## 附录 A：与 v0.0.8 的差异

| 项目 | v0.0.8 | v0.0.8.1（本版） |
|------|--------|-------------------|
| 动作集 | idle/walk/attack/death | idle/walk/attack/**hit**/die |
| 帧数（authored） | 17/dir | 17/dir（不变；hit 是 synthetic） |
| 状态机 | 无（外部直接 play） | 有显式 5 状态机、排队、hit 自动恢复 |
| 首尾一致 | 不强制 | walk/idle 末帧由生成器机械拷贝 |
| 帧间渐进 prompt | 无 | DELTA_FROM_PREV 字段 |
| 默认模型 | gemini-3.1-flash | tencent/gpt-image-2 medium |
| 朝向 QA | 可选 | 推荐流程内置 |

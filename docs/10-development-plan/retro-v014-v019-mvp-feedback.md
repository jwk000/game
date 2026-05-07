# 阶段回顾：v0.0.14–v0.0.19 MVP / 战时反馈 polish 链

**时间窗**：2026-05-07 单日（由 AI agent 在一次连续会话中交付）
**主题**：BattleResultPanel MVP 行 + 战时浮动伤害数字两条 polish 链
**版本范围**：6 个连续小版本（v0.0.14 → v0.0.19）
**测试增量**：428 → 489（+61，~14%）
**代码增量**：~1,800 行（含注释 + 测试），分布在 6 个 ship 文件 + 3 个新建文件
**本回顾撰写时**：v0.0.19 刚交付，处于"6 版连续 polish 后的决策点"

---

## 1. 为什么记录这段？

这是 **AI agent 单次会话内的 6 连交付**，每版完整走过"设计 → 实现 → 测试 → milestone capture → 文档 → 4-commit"全流程。从外部视角看是平稳推进，但从内部视角有几个不能省略的教训：

1. **同一领域连做 6 版有审美疲劳风险**。前 4 版（v0.0.14–v0.0.17）领域差异明显（结算面板 vs. 战时浮字）；后 2 版（v0.0.18 jitter / v0.0.19 sway）都在浮字内部 polish。决策"v0.0.20 是否继续 polish 还是切换领域"成为本阶段的转折点。
2. **跨会话 commit 攻击面**。本会话工作期间另一会话**并行**在改 unit_base / unit_data / .gitignore / art 目录。v0.0.19 test commit 不慎吸收了另一会话 staged 的 art 删除 + .gitignore 修改 —— 是 multi-agent 协作的真实事故。
3. **Vision QA 局限性**。低饱和度冷色（v0.0.16 银蓝色）被 gemini-2.5-flash 误判为"warm yellow"；像素采样必须作为 fallback。
4. **Tween 与 modulate 的乘性陷阱**。v0.0.16 第一次实现失败：以为银色 modulate 能把金色 font_color 变成银色 — 实际是浊黄色。修正：必须替换 font_color theme override，不能靠 modulate 染色。

---

## 2. 6 版交付清单

| 版本 | 任务编号 | 标题 | 测试 | 关键交付 | Commit head |
|---|---|---|---|---|---|
| v0.0.14 | T122-C | 结算面板 MVP Unit 行 | 451 (+23) | BattleMvpScorer + per-unit stats 累加器 + MVP badge UI | `71916f2` |
| v0.0.15 | T122-D | MVP 入场动画 | 458 (+7) | 三阶段 Tween（delay/pop-in/flash），TRANS_BACK overshoot | `e21bdde` |
| v0.0.16 | T122-F | 失败仗 MVP 配色变体 | 464 (+6) | victory/defeat 分支：金 vs 银 + 闪光 vs 缓淡入 | `d66bec7` |
| v0.0.17 | T120-F | 战时浮动伤害数字 | 477 (+13) | FloatingDamageLabel + 三档分级配色 + 双轨 Tween 自释放 | `75a29f8` |
| v0.0.18 | T120-G | 浮字水平错位 | 483 (+6) | spawn-time jitter ±15px / -10..0 + 可注入 RNG 接口 | `f03a006` |
| v0.0.19 | T120-H | 浮字飘升曲线 | 489 (+6) | _process 驱动 sin sway，振幅 3px / 周期 0.4s + 独立相位 | `d2fb1c1` |

每版按 4-commit 序列：`feat → test → docs → backfill`，hash backfill 习惯继承自 v0.0.7+。

---

## 3. 两条 polish 链的设计逻辑

### 3.1 BattleResultPanel MVP 链（v0.0.14 → v0.0.16）

**问题驱动**：v0.0.12 T122-B 把结算面板做到了"双方阵营战绩对照"，但所有数字都是阵营聚合 — 玩家看不到"是哪个 Silver Knight 拿了 3 kills"。

**v0.0.14 立基础**：
- 设计公式 `score = kills × 100 + dmg_dealt × 1.0 + (dmg_taken if alive else 0) × 0.3`
- 关键决策："死了的坦克不算"（`alive` 门槛防止前线肉盾每仗必拿 MVP）
- 折中：3 个权重写死在 const，M3 平衡时移到 `.tres`
- 落地：BattleMvpScorer (RefCounted + 4 static 方法) + BattleScene per-unit stats 累加器 + BattleResultPanel MVP badge 渲染

**v0.0.15 加仪式感**：
- 同步淡入 → 延迟入场（0.30s 静默 + 0.25s 弹入 + 0.30s 闪光）
- 关键决策：金色峰值闪到纯白（不是更亮的金）— 金 → 黄对比度太低，金 → 白才有"聚光灯"质感
- 测试纪律：不依赖 wallclock 推进，用 `skip_mvp_animation_to_end()` 测试 helper 跳到末态

**v0.0.16 区分胜负**：
- 胜利 = 暖金 + 弹性 + 金光闪烁
- 失败 = 银蓝 + 缓淡入 + 无闪光
- **重大教训**：第一次实现用 modulate 染色，capture 验证发现仍是金色 — modulate 是乘性 filter，无法把金色字 turn 成银色。修正：font_color theme override 替换。

### 3.2 浮动伤害数字链（v0.0.17 → v0.0.19）

**问题驱动**：玩家从 HP bar 读出 "条短了 30%" 但具体扣多少血看不到 — 战时单次伤害的瞬时反馈完全缺失。

**v0.0.17 立基础**：
- FloatingDamageLabel = Node2D + Label child + 三档分级（≤29 白 22pt / 30-79 橙 28pt / ≥80 红 36pt）
- 关键决策：parent = BattleScene root，**不挂 unit** — killing-blow 浮字会和 corpse fade 一起被释放
- 双轨 Tween：modulate.a + position.y 并行，0.6s 自释放
- 4px 黑色描边是必需 — 不带描边 white 浮字在白头巾单位上几乎不可见

**v0.0.18 jitter**：
- 同 unit 连击的浮字叠在一线 → 散开
- 水平 ±15px / 垂直 0..-10px (negative-only — 不抢 HP bar 注意力)
- **API 设计预留 M3**：可选 RNG 参数，让未来录像系统注入 deterministic seed

**v0.0.19 sway**：
- 飘升直线 → 弧线（±3px sin 摆动）
- 关键决策：振幅 3px 是 sub-jitter（jitter 15px），不会破坏 anchor；周期 0.4s 让寿命内有 1.5 cycles，玩家完整感受到来回摇摆
- 每浮字独立相位（`randf() * TAU`）避免 lockstep
- **测试设计陷阱**：phase 区分用 (0, π) 而非 (0, π/2) — 后者在某些 elapsed 时间会因 sin 对称产生相等幅值（`sin(π/4) == sin(3π/4)`）

---

## 4. 共性工作流模式

### 4.1 4-commit 模板（每版严格遵守）

```
1. feat(M1): vX.X.X TAAA — <短描述>
   <详尽 body：架构选择 / 关键设计 / 验证方式>

2. test(M1): vX.X.X TAAA — N GUT cases for <module>
   <列出每个 case 的目的>

3. docs(release-notes): vX.X.X TAAA chapter + task-backlog tick
   <5 question chapter + table tick>

4. docs(release-notes): backfill vX.X.X commit hash
```

理由：
- 拆开领域便于 git log 阅读
- docs commit 不引用自身 hash（解 chicken-and-egg）→ backfill commit 单独回填
- 每个 commit 有独立 message body，提高可追溯性

### 4.2 测试 lock 哲学

每版**至少有一个 const lock test** — 把"觉得对的数值"锁进单测，让任何后续改动都成为**有意识的调整**：

```gdscript
func test_xxx_constants_locked():
    assert_almost_eq(MVP_ANIM_DELAY_S, 0.30, 0.001, "...")
    ...
```

设计理由：UI polish 类常数（动画时长 / 颜色 / 阈值）是"调出来"的，不是"算出来"的。lock test 的失败信息**告诉将来的人为什么是这个值**：
- "0.30s delay 必须匹配 panel fade-in 窗口"
- "amplitude 3px 是 sub-jitter，让浮字弧线读得出但 anchor 不漂"

### 4.3 Vision QA + 像素采样组合

单纯 Vision QA（gemini-2.5-flash）在以下场景**不可靠**：
- 低饱和度冷色（v0.0.16 silver-blue 被读成"light gold"）
- 小字号文字颜色判断（v0.0.17 -19 white 被读成 orange）
- 0.6s 时序效果（单帧 capture 无法表达 sway 动画）

**fallback 流**：
1. 先 Vision QA 拿宏观描述（"是否有 MVP 行" / "几个浮字"）
2. 关键颜色用 PIL pixel sampling 验证 RGB
3. 时序效果靠**单测 const lock + 多帧 capture 序列对比**

### 4.4 跨会话 commit 防御

本会话从 v0.0.13 开始严格执行：
- `git status --short` 在每次 commit 前必看
- `git add <specific files>`，**绝不**用 `git add .`
- 多会话纪律列表：`scripts/units/unit_base.gd` / `scripts/units/unit_data.gd` / `art/units_skeletal/**` / `data/rigs/**` / `tools/art/**` / `scenes/dev/skeletal_preview.*` 等

**事故记录**：v0.0.19 test commit (`6a13b36`) 仍然吸收了另一会话 staged 的 art/_references 删除 + .gitignore 修改。原因：另一会话**已用 `git add` staged** 这些改动，我用 `git add tests/...` 不会 unstage 它们，commit 一并提交。**修复**：将来 commit 前用 `git diff --cached --stat` 检查 staged 区是否纯净。

---

## 5. 量化指标

### 5.1 测试覆盖增量

| 版本 | 总测试 | 增量 | 累计 | Asserts |
|---|---|---|---|---|
| v0.0.13（起点） | 428 | — | — | 3069 |
| v0.0.14 | 451 | +23 | +23 | 3133 |
| v0.0.15 | 458 | +7 | +30 | 3159 |
| v0.0.16 | 464 | +6 | +36 | 3177 |
| v0.0.17 | 477 | +13 | +49 | 3229 |
| v0.0.18 | 483 | +6 | +55 | 3257 |
| v0.0.19 | 489 | +6 | +61 | 3281 |

**测试增量分布**：
- 14%（开场）一次性投入，后续 5 版是 6-13 case 的渐进
- 每版 const lock test 1-2 个，主体逻辑 5-10 个
- 0 个测试退化（无 `assert_eq` 改成 `assert_true` 偷懒）

### 5.2 commit 节奏

- 6 版 × 4 commits = 24 commits
- 加上 v0.0.13 backfill chain：~25-30 commits in single session
- 仓库 `ahead of origin/main 86 commits`（开场 58 → 此刻 86，+28）

### 5.3 文件改动分布

| 文件 | 改动版本 | 累计 LoC | 备注 |
|---|---|---|---|
| `scripts/ui/battle_result_panel.gd` | v0.0.14, 15, 16 | 617→876 (+259) | MVP badge + 入场动画 + 胜负配色 |
| `scripts/ui/battle_mvp_scorer.gd` | v0.0.14（新建） | 153 | RefCounted + 4 static 方法 |
| `scripts/ui/floating_damage_label.gd` | v0.0.17（新建）, 18, 19 | 145→260 (+115) | 三档 + jitter + sway |
| `scripts/battle/battle_scene.gd` | v0.0.14, 17, 18 | +~200 | per-unit stats + spawn floating |
| `tests/unit/test_battle_result_panel.gd` | v0.0.14, 15, 16 | 342→614 (+272) | +19 case |
| `tests/unit/test_battle_mvp_scorer.gd` | v0.0.14（新建） | 219 | 17 case |
| `tests/unit/test_floating_damage_label.gd` | v0.0.17（新建）, 18, 19 | 153→378 (+225) | 25 case |
| `tools/visual_qa/milestone_capture.gd` | v0.0.16, 17 | +~30 | --force-defeat flag + midfight frames |
| `tools/visual_qa/capture_defeat_panel.gd` | v0.0.16（新建） | 95 | 独立 defeat 验收脚本 |

### 5.4 Vision QA 调用次数

- v0.0.14: 1 次（victory steady frame）→ ✓
- v0.0.15: 2 次（fade hidden + steady visible）→ ✓
- v0.0.16: 1 次 → 误判银色为金色 → 像素采样补救 ✓
- v0.0.17: 1 次 → 准确识别 5 浮字（颜色描述部分不准）
- v0.0.18: 视觉对比 v0.0.17 frame，无 QA 调用
- v0.0.19: 0 次（sin sway 单帧无意义，靠单测）

---

## 6. 学到的教训（对后续 polish 链有效）

### 6.1 modulate vs font_color theme override

| 想要做的事 | 错误做法 | 正确做法 |
|---|---|---|
| 把金色文字 tint 成更暗 | `modulate = Color(0.5, 0.5, 0.5)` | OK, modulate 乘性 → 暗金 |
| 把金色文字**变成**银色 | ❌ `modulate = Color(0.85, 0.88, 0.93)` 产生浊黄 | ✓ `add_theme_color_override("font_color", silver_color)` |
| 闪烁文字（gold → white → gold） | ✓ `modulate` tween 0.85 alpha → 1.0 alpha 配合纯白 modulate | （v0.0.15 走这条，因为 font_color 本身是金，纯白 modulate 让它显白） |

**判定标准**：如果"目标颜色"和"font_color override"差异是亮度（同色相），用 modulate；差异是色相（不同基色），必须替换 font_color。

### 6.2 静态 helper + 可选 RNG = 测试友好 + 未来录像友好

```gdscript
static func compute_xxx(rng: RandomNumberGenerator = null) -> Vector2:
    if rng != null:
        return Vector2(rng.randf_range(...), ...)
    return Vector2(randf_range(...), ...)
```

模式优点：
- 测试可以 seed 固定 RNG → 断言确定性
- 生产代码 pass null → 走全局 randf
- M3 录像系统可以注入 game-wide deterministic RNG → 回放一致

应用：v0.0.18 jitter / v0.0.19 sway phase（虽然 sway phase 当前是 _ready 时 randf，没走 helper — 是 v0.0.19 的小遗憾，下版可以补）。

### 6.3 const lock test 是文档

```gdscript
assert_almost_eq(MVP_ANIM_DELAY_S, 0.30, 0.001,
    "delay must match the panel fade-in window")
```

最后一个 assert message 不是给测试 runner 看的 — 是给将来想改这个值的人看的。**写测试时把"为什么是这个值"写进 message**，是文档的一部分。

### 6.4 Tween 子属性互不冲突

`Tween` 操作 `position:y` + `_process` 操作 `position.x` 不会冲突 — 它们是不同 sub-property。
但如果 `Tween` 操作 `modulate` 整体 + 另一个 tween 操作 `modulate:a` 会冲突（前者覆盖后者）。

应用：v0.0.19 sway 用 `_process` 改 X，不用第三条 Tween，绕开了 `position` 整体 tween 的可能冲突。

---

## 7. 决策点：v0.0.20 应该做什么？

到 v0.0.19 末尾，**审美疲劳风险**已经显现：

- v0.0.14-v0.0.16: BattleResultPanel polish（3 版同领域）
- v0.0.17-v0.0.19: 浮字 polish（3 版同领域）

继续 polish 的候选（T122-E score bar / T120-I crit shake）能交付，但**单位时间收益递减**。

跳出 polish 的候选：
- T130-B 测试关变体：mid-battle spawn 新玩法
- T133 音效 hook（被另一会话 audio/sfx/ 资源 blocked）
- 新工具：战斗回放数据保存

**决策建议**：v0.0.20 切换到 T130-B（mid-battle spawn 援军 / 伏击）。理由：
1. 进入新机制领域，避免审美疲劳
2. 不动 unit_base.gd（多会话约束安全）
3. 为后续 T132 平衡测试 / T142 关卡设计打基础
4. 玩家可见进步明显 — 从"5v5 静态阵容碰撞"升级到"5v5 + 中途援军"

但这需要明确产品意图（援军是 friendly 增援还是 enemy 偷袭？双方？数量？时机随机还是脚本？）— **不是 AI 单边能拍板的**。

---

## 8. 引用

- `RELEASE_NOTES.md` 中的 v0.0.14–v0.0.19 章节（每版 5 question 模板）
- `docs/10-development-plan/task-backlog.md` 中的 T120-F/G/H + T122-C/D/F 行
- v0.0.13 章节（前驱：T120-D HUD 速度倍率）
- v0.0.12 章节（前驱：T122-B 双阵营详情列）
- 验收图：`build/v014_mvp_*.png` / `v015_mvp_anim_*.png` / `v016_defeat_panel_*.png` / `v017_dmg_*.png` / `v018_jitter_*.png` / `v019_sway_*.png`

---

## 9. 用一张图串起来

```
v0.0.13 起点  ────────────────────────────────────────────────────
            │ HUD 顶栏 SpeedLabel (v0.0.13 T120-D)
            │ 总测试 428
            ▼
┌─────────────────────────────────────────────────────────────┐
│ MVP 链 (v0.0.14 → v0.0.16)：BattleResultPanel              │
│                                                             │
│   v0.0.14 T122-C ─── score 公式 + per-unit stats + badge UI │
│        ↓ "MVP 静态显示"                                     │
│   v0.0.15 T122-D ─── 三阶段入场动画（金色仪式感）          │
│        ↓ "胜利路径成熟"                                     │
│   v0.0.16 T122-F ─── 胜负二分支配色（银 vs 金）            │
│        ↓ "失败仗也有英雄"                                   │
│ 测试 428 → 464 (+36)                                        │
└─────────────────────────────────────────────────────────────┘
            │
            ▼
┌─────────────────────────────────────────────────────────────┐
│ 浮字链 (v0.0.17 → v0.0.19)：FloatingDamageLabel            │
│                                                             │
│   v0.0.17 T120-F ─── popcorn 浮字 + 三档分级配色           │
│        ↓ "每次伤害可读"                                     │
│   v0.0.18 T120-G ─── spawn jitter ±15px (散开同 unit 连击) │
│        ↓ "组群可读"                                         │
│   v0.0.19 T120-H ─── sin sway ±3px (飘升弧线感)            │
│        ↓ "运动质感"                                         │
│ 测试 464 → 489 (+25)                                        │
└─────────────────────────────────────────────────────────────┘
            │
            ▼
v0.0.19 终点 ────────────────────────────────────────────────────
            │ 总测试 489（+61 from v0.0.13 base）
            │ 仓库 ahead of origin 86 commits
            │ 6 版 × 4 commit = 24 commit
            │
            ▼
       [决策点]
```

---

**结尾**：6 版连续交付证明 AI agent 在明确范围内（"BattleResultPanel polish" / "浮字 polish"）能稳定推进，每版闭环。但**领域选择**必须由人决定 — 否则 polish 会持续到收益归零。本回顾以"v0.0.20 等待方向决策"作为这段 polish 链的终点，把控制权交回。

# 任务包拆解与依赖（Task Backlog）

> 本文档将 6 大里程碑（M0-M6）的工作量拆成可独立派给 AI Agent 的**任务包（Task Package）**。
>
> 每个任务包都有：
> - **任务编号 T###**（与 milestones.md 一致）
> - **负责 Agent 角色**（来自 agent-team.md）
> - **输入产物**（上游依赖）
> - **输出产物**（DoD）
> - **依赖关系**（哪些任务必须先完成）
> - **预估工时**（人时，不是日历天）
>
> **使用方式**：每周一开工时，从 backlog 拉 3-8 个任务，按依赖顺序派给 Agent。

---

## 进度追踪 / Progress Tracker

> Last updated: 2026-05-06

### M0 状态：8/9 完成（仅 T021 阻塞于 Android SDK）

| Task | 状态 | 说明 |
|---|---|---|
| T001 项目骨架 | ✅ | Godot 4.6 / 5 autoloads / 4 audio buses / 8 物理层 |
| T002 目录结构 | ✅ | 16 顶层目录 + 9 子 README |
| T003 Git 初始化 | ✅ | 本地 git + LFS（PNG/OGG 等大文件） |
| T004 CI/CD | ⏸️ 取消 | 用户决策"暂不创建远端" |
| T005 插件安装 | ✅ | GUT 9.6.0 / Beehave 2.9.3 / Dialogue Manager 3.10.1 |
| T010 EventBus | ✅ | 51 signals 全模块通信 |
| T011 GameState | ✅ | 资源/单位/科技/英雄/存档全接口占位 |
| T012 数据框架 | ✅ | 6 Resource 子类 + GameEnums + 4×4 伤害矩阵 |
| T013 UnitBase | ✅ | CharacterBody2D + HP bar + 自动战斗 + 派系着色 |
| T014 BattleScene | ✅ | 3v3 自动战斗 + HUD + 胜负判定 + 重启 |
| T020 端到端 Demo | ✅ | MainMenu → BattleScene → Result → Menu 闭环 |
| T021 真机测试 | 🚫 | 阻塞：等 Android SDK 安装 |

**测试覆盖**：16 GUT 单元测试通过（damage matrix / armor reduction / .tres 加载 / DPS / validation / 集成伤害计算）。

### M1 状态：T100/T101/T102/T103.1/T103.2 完成 + T021/T006 解锁

| Task | 状态 | 交付版本 | 说明 |
|---|---|---|---|
| T021 Android 真机部署 | ✅ | v0.0.1 | Honor 80 5v5 战斗 19.6s/defeat/10 deaths |
| T006 APK 构建链 | ✅ | v0.0.1 | tools/android/build_and_deploy.sh |
| T100 寻路系统 | ✅ | v0.0.1 | 7 子任务：HexGrid/A*/FlowField/Boids/MovementCtrl/Debug |
| T101 攻击表现 + 伤害结算 | ✅ | v0.0.2 | 5 模块：Projectile/Payload/SplashResolver/MeleeSwing/AttackResolver |
| T102 8 单位数据 | ✅ | v0.0.1 | resources/units/human/h{1..8}*.tres |
| T103.1 8 张基准参考图 | ✅ | v0.0.2 | art/_references/units/h{1..8}_*_ref_v1.png |
| T103.2 80 张动作帧 | ✅ | v0.0.3 | art/units/human/h{1..8}_*_{idle,walk_0..3,attack_0..3,death}.png |
| T104 英雄系统 | ⏸️ | - | 待 T110/T111 完成后解锁 |
| T110 Ability 运行时 | ✅ | v0.0.3 | AbilityInstance + AbilityRegistry + UnitBase 集成 + 35 单测 |
| T111 Buff 运行时 | ✅ | v0.0.3 | BuffInstance + BuffManager + 4×4 stack 规则 + 45 单测 |
| T112 Buff/Ability .tres 资源 | ✅ | v0.0.3 | 13 buff + 13 ability + 5 unit data 挂载 + 22 资源测试 |
| T113-A 战斗手感三件套（震屏 + 击中闪红 + 死亡尸体） | ✅ | v0.0.7 | CameraShake + UnitBase 击中闪红 + 4 阶段 corpse fade + 12 单测 |
| T113-B 粒子 vfx（血溅 / 法术冲击 / 死亡尘云） | ⏸️ | - | 待美术线完成后接入 |
| T120 战斗 HUD（单位选中信息面板） | ✅ | v0.0.8 | UnitSelector + UnitInfoPanel + 19 单测 |
| T120-B HUD 顶栏增强（kills + duration + status fix） | ✅ | v0.0.11 | BattleHudTopBar + KillsLabel + DurationLabel + 13 单测 + v0.0.9 StatusLabel bug fix |
| T120-D HUD 速度倍率持续显示 | ✅ | v0.0.13 | SpeedLabel + build_speed_text/classify_speed_color helper（4 档色彩 0.5×青/1+2紫/4橙/pause灰）+ 三 EventBus 信号订阅 + 11 新单测 |
| T121 战术指令面板 | ⏸️ | - | 依赖 T120 |
| T122 战斗结算界面 | ✅ | v0.0.9 | BattleResultPanel + 6 stats + EventBus 自动驱动 + 11 单测 |
| T122-B 结算面板分阵营详情列 | ✅ | v0.0.12 | header row "Allies · Enemies" + 5 dual formatter（双值 ` · ` 分隔，敌方数据复用 v0.0.9 stats dict）+ 单边独立降级 "—" + 2 新单测 |
| T122-C 结算面板 MVP Unit 行 | ✅ | v0.0.14 | BattleMvpScorer (RefCounted+static, 公式 kills×100+dmg_dealt×1.0+dmg_taken_alive×0.3) + BattleScene per-unit stats 累加器 + BattleResultPanel MVP badge（60×60 头像+暖金名字+冷灰 K/D/T microline）+ 17 scorer 新单测 + 6 panel 新单测 |
| T122-D MVP 入场动画 | ✅ | v0.0.15 | BattleResultPanel 三阶段 Tween：0.30s 延迟 + 0.25s scale+alpha 弹入 (TRANS_BACK) + 0.30s tag gold→white→gold 闪烁；pivot 居中 + tween 生命周期管理（重 show_result 干净 kill 旧 tween）+ skip_mvp_animation_to_end 测试 helper + 7 新单测 |
| T122-F 失败仗 MVP 配色变体 | ✅ | v0.0.16 | BattleResultPanel `_animate_mvp_entrance` 分支 victory/defeat：胜利保持 v0.0.15 完整 3 阶段；失败走 2 阶段（无闪光）+ 银蓝色 tag/name (font_color override 而非 modulate) + 0.40s 缓淡入 + TRANS_QUAD 无 overshoot；`_apply_outcome_palette` + `capture_defeat_panel.gd` 独立 capture + 6 新单测 |
| T120-F 战时浮动伤害数字 | ✅ | v0.0.17 | FloatingDamageLabel (Node2D+Label child) + 三档分级（≤29 白 22pt / 30-79 橙 28pt / ≥80 红 36pt）+ 描边 4px + 双轨 Tween 0.6s 淡出 + 上飘 50px 自释放 + BattleScene._on_any_unit_damaged hook + milestone_capture 新增 410/430/450 midfight frames + 13 新单测 |
| T120-G 浮字水平错位 | ✅ | v0.0.18 | FloatingDamageLabel.compute_spawn_jitter(rng?) 静态 helper：水平 ±15px + 垂直 0..-10px (negative-only)；可选 RNG 参数为未来录像系统留接口；BattleScene._spawn_floating_damage_label spawn 时 +jitter；6 新单测覆盖范围 / 确定性 / null fallback |
| T120-H 浮字飘升曲线 | ✅ | v0.0.19 | FloatingDamageLabel.compute_sway_offset(elapsed, phase) 静态 sin helper + `_process` 驱动 X 摆动；振幅 3px + 周期 0.4s（生命周期内 1.5 cycles）+ 每浮字独立随机 phase 避免 lockstep；6 新单测覆盖 sin 数学 + phase 区分 |
| T133 战斗 SFX 路由接线 | ✅ | v0.0.20 | BattleSfxRouter (RefCounted+static, 7 routing 方法 + 9 SFX path const + should_play 节流 helper) + BattleSfxConductor (Node, EventBus 6 信号订阅 + 50ms 节流 + `_exit_tree` 清理 + 测试 inspector) + BattleScene._setup_battle_sfx_conductor + verify_sfx_routing.gd 集成验证 + 31 新单测；audio/sfx 文件由另一会话 ship，本版 silent-fail 等文件 |
| T123 暂停 + 慢放系统 | ✅ | v0.0.8 | TimeManager (0/0.5/1/2/4×) + SpeedPanel + 28 单测 |
| T130 三张测试关 | ✅ | v0.0.10 | SQUAD_PRESETS + 3 inherited .tscn + MainMenu 重做 + 8 单测 |
| T131-T132 Quality Gate | ⏸️ | - | 调优 + 验收（依赖 T130 玩家盲测） |

**测试覆盖**：520 GUT 单元测试通过（v0.0.20）。

**已交付版本**：
- v0.0.1（commit `69556e7`）：M0 完整 + M1 部分（寻路 + 数据 + APK + 真机）
- v0.0.2（commit `3b58f89`）：T101 攻击表现 + T103.1 参考图 + 模拟器里程碑验收
- v0.0.3（commit `e344497`）：T103.2 + T110 + T111 + T112 + Effect 解析 + Auto-Cast AI + 模拟器里程碑（v003 截图 11 张 / 5v5 victory 27.4s / 0 友军阵亡）
- v0.0.7（commit `7072223`）：T113-A 战斗手感三件套（CameraShake + 击中闪红 + 4 阶段尸体停留）+ 12 单测
- v0.0.8（commit `66aab66`）：T120 单位选中信息面板 + T123 暂停慢放系统（4 档速度 + SpeedPanel）+ 47 新单测
- v0.0.9（commit `bd8f7cb`）：T122 战斗结算面板（BattleResultPanel + 6 项 stats + 11 新单测）
- v0.0.10（commit `7ec7fec`）：T130 三张测试关（SQUAD_PRESETS + 3 inherited .tscn + MainMenu 3 进关 + 8 新单测）
- v0.0.11（commit `211a803`）：T120-B HUD 顶栏 kills+duration（BattleHudTopBar + KillsLabel + DurationLabel + 13 新单测 + v0.0.9 StatusLabel 残值 bug fix）
- v0.0.12（commit `af587cb`）：T122-B 战斗结算面板分阵营详情列（header row + 5 dual formatter + 单边独立降级 "—" + 2 新单测）
- v0.0.13（commit `433cece`）：T120-D HUD 速度倍率持续显示（SpeedLabel + 4 档色彩语义 + 三 EventBus 信号订阅 + 11 新单测）
- v0.0.14（commit `06b94fe`）：T122-C 战斗结算面板 MVP Unit 行（BattleMvpScorer 计分公式 + BattleScene per-unit stats 累加器 + BattleResultPanel MVP badge 头像名字 K/D/T microline + 17 scorer 新单测 + 6 panel 新单测）
- v0.0.15（commit `40f7533`）：T122-D MVP 入场动画（BattleResultPanel 三阶段 Tween：0.30s 延迟 + 0.25s 弹入 + 0.30s 闪烁，pivot 居中 + tween 生命周期管理 + skip_mvp_animation_to_end 测试 helper + 7 新单测）
- v0.0.16（commit `130dd62`）：T122-F 失败仗 MVP 配色变体（BattleResultPanel outcome-aware 分支：胜利保持 v0.0.15；失败走 2 阶段无闪光 + 银蓝色 font_color override + 0.40s 缓淡入 + TRANS_QUAD + capture_defeat_panel.gd 独立验收脚本 + 6 新单测）
- v0.0.17（commit `9d92d07`）：T120-F 战时浮动伤害数字（FloatingDamageLabel Node2D + 三档分级配色 + 描边 + 双轨 Tween 自释放 + BattleScene hook + milestone_capture midfight frames + 13 新单测）
- v0.0.18（commit `7c0d634`）：T120-G 浮字水平错位（compute_spawn_jitter 静态 helper + 可选 RNG 参数为未来录像系统留接口 + 水平 ±15px / 垂直 0..-10px negative-only + 6 新单测）
- v0.0.19（commit `883b848`）：T120-H 浮字飘升曲线（compute_sway_offset 静态 sin helper + `_process` 驱动 X 摆动 + 振幅 3px / 周期 0.4s / 每浮字独立随机 phase + 6 新单测）
- v0.0.20（commit 待 backfill）：T133 战斗 SFX 路由接线（BattleSfxRouter 纯路由 + BattleSfxConductor EventBus 订阅 + 50ms 节流 + AudioManager silent-fail 等 audio/sfx 文件 + verify_sfx_routing.gd 集成验证 + 31 新单测）

### 已知外部 blocker（持续观察，未阻塞当前推进）

| Blocker | 影响范围 | 状态 | 检查方式 |
|---|---|---|---|
| `animal-gateway /v1/images/edits` 不可用 | T103.2 之类需要 image-to-image 的美术迭代（v0.0.2 参考图作为 `--ref-image` 锚定动作帧） | gemini/gemini-3.1-flash-image-preview → **HTTP 500**（持续） · openai/gpt-image-2 → 400 · openai/gpt-image-1.5 → 404 | `animal-mediakit generate edit <img> --prompt ... --model gemini/gemini-3.1-flash-image-preview` |

> 该 blocker 不阻塞当前 milestone：T103.2 已用纯文生图（generate image）产出 80 张动作帧；T113 sprite 集成不依赖 edit。如 v0.0.4 后期 sprite 一致性需要 edit pipeline，再统一处理。

---

## 1. 任务包格式（统一模板）

```
T###  [里程碑] 任务名
  Owner:    Agent 角色
  Inputs:   依赖产物
  Outputs:  交付物（可验证）
  Depends:  T###, T### (前置任务)
  Effort:   X-Y 工时
  Skills:   [需要加载的 Skill]
  Category: [task() 调度类别]
```

---

## 2. M0 任务包（W1-W2，立项与原型骨架）

### M0.1 工程脚手架

```
T001  创建 Godot 4.4 项目，配置 Android 导出
  Owner:    Build Engineer
  Inputs:   策划文档 09-technical/README.md
  Outputs:  project.godot + export_presets.cfg + 一个能 F5 运行的空场景
  Depends:  无
  Effort:   2-4 小时
  Skills:   []
  Category: quick

T002  项目目录结构搭建
  Owner:    Lead Architect
  Inputs:   策划文档 09-technical 目录规范
  Outputs:  完整 scenes/scripts/resources/art/audio/data 目录树 + 每个目录有 README.md
  Depends:  T001
  Effort:   2-3 小时
  Skills:   []
  Category: quick

T003  Git + Git LFS + GitHub 仓库
  Owner:    Build Engineer
  Inputs:   T002
  Outputs:  .gitignore + .gitattributes + 远端仓库 push 成功
  Depends:  T002
  Effort:   1-2 小时
  Skills:   [git-master]
  Category: quick

T004  GitHub Actions 自动构建 Android Debug APK
  Owner:    Build Engineer
  Inputs:   T003
  Outputs:  .github/workflows/android-debug.yml
            每次 push main 自动产 APK Artifact
  Depends:  T003
  Effort:   4-6 小时
  Skills:   []
  Category: deep
  Note:     Godot Android 导出需要配置 Android SDK + JDK，CI 容器构建踩坑多

T005  安装核心插件（hex tilemap, ability system, gameplay attributes）
  Owner:    Lead Architect
  Inputs:   T002 + 09-technical 插件清单
  Outputs:  addons/ 目录含全部插件 + 插件加载无报错
  Depends:  T002
  Effort:   2-4 小时
  Skills:   []
  Category: unspecified-low
```

### M0.2 核心架构

```
T010  全局事件总线（EventBus）
  Owner:    Lead Architect
  Inputs:   T005
  Outputs:  scripts/core/event_bus.gd（Autoload 单例）
            支持 emit_signal / connect / disconnect
            含单元测试
  Depends:  T005
  Effort:   3-4 小时
  Skills:   []
  Category: unspecified-low

T011  全局状态（GameState）
  Owner:    Lead Architect
  Inputs:   T010
  Outputs:  scripts/core/game_state.gd（Autoload）
            含资源/单位/科技/存档接口（占位）
  Depends:  T010
  Effort:   3-4 小时
  Skills:   []
  Category: unspecified-low

T012  Resource 数据驱动框架
  Owner:    Lead Architect
  Inputs:   策划文档 02/03/06 中所有数据表
  Outputs:  resources/data/ 下定义：
            UnitData / AbilityData / BuffData / BuildingData / TechData / ItemData
            每个都是 Resource 子类
  Depends:  T011
  Effort:   6-8 小时
  Skills:   []
  Category: deep

T013  单位（Unit）基类
  Owner:    Gameplay Engineer
  Inputs:   T012
  Outputs:  scripts/units/unit_base.gd
            含 HP / Move / Attack / Die 占位接口
            支持加载 UnitData 实例化
  Depends:  T012
  Effort:   6-10 小时
  Skills:   []
  Category: deep

T014  战斗场景骨架（BattleScene）
  Owner:    Gameplay Engineer
  Inputs:   T013
  Outputs:  scenes/battle/battle_scene.tscn
            可手动放 2 个单位互攻至死亡
  Depends:  T013
  Effort:   4-6 小时
  Skills:   []
  Category: unspecified-low
```

### M0.3 闭环验证

```
T020  端到端 Demo（MainMenu → Battle → Result）
  Owner:    Gameplay Engineer
  Inputs:   T014
  Outputs:  3 个场景串联可玩通关
  Depends:  T014
  Effort:   6-10 小时
  Skills:   []
  Category: unspecified-low

T021  Android 真机测试
  Owner:    Build + Performance
  Inputs:   T004 + T020
  Outputs:  APK 在你的手机上无崩溃运行 + Performance Report v0.1
  Depends:  T020
  Effort:   2-3 小时
  Skills:   []
  Category: quick
```

**M0 总工时估算**：50-70 小时 / 2 周

---

## 3. M1 任务包（W3-W6，战斗 Vertical Slice）

### M1.1 单位完整化

```
T100  单位移动系统（A* 寻路 + 朝向 + 速度）
  Owner:    Gameplay Engineer
  Inputs:   M0 完成 + 09-technical 寻路方案
  Outputs:  scripts/units/movement.gd
            支持 hex grid + 障碍规避
  Depends:  T013
  Effort:   12-16 小时
  Skills:   []
  Category: deep

T101  单位攻击系统（普攻 + 远程弹道 + 护甲计算）
  Owner:    Gameplay Engineer
  Inputs:   T100 + 04-combat/README.md 数值公式
  Outputs:  scripts/units/combat.gd
            支持近战/远程/法师 3 类攻击
  Depends:  T100
  Effort:   10-14 小时
  Skills:   []
  Category: deep

T102  实现 8 个人族兵种 Resource 数据
  Owner:    Gameplay Designer
  Inputs:   02-units/README.md
  Outputs:  resources/units/human/*.tres × 8
  Depends:  T012
  Effort:   4-6 小时
  Skills:   []
  Category: quick

T103  实现 8 个人族兵种动画 (拆分为 T103.1 基准参考图 + T103.2 动作帧)
  Owner:    AI Pixel Artist (animal-mediakit)
  Inputs:   02-art-style 风格规范 + docs/art-prompt-library.md
  Outputs:
    T103.1: art/_references/units/h{1..8}_*_ref_v1.png × 8       (基准参考图)
    T103.2: art/units/human/h{1..8}_*_{idle,walk_0..3,attack_0..3,death}.png × 80
            (8 单位 × 10 帧：idle×1 + walk×4 + attack×4 + death×1)
            + scripts/gen_human_anim_frames.py (可复用批量生成器)
            + art/units/human/_logs/t103_2_summary.json (visual-QA 评分)
  Depends:  T102 (单位数据)
  Effort:   T103.1 实测 ~2 小时 wall-time + T103.2 实测 ~40min wall-time
  Cost:     ¥0 (gemini-3.1-flash-image-preview free tier)
  Skills:   [animal-mediakit]
  Category: visual-engineering
  Status:   T103.1 完成 (v0.0.2) · T103.2 完成 (v0.0.3)
  Notes:    backlog 原计划 "32 套占位 sprite"；实际产出 80 帧 (含 walk/attack 4-frame
            cycle)，超出原计划 2.5×。原计划 "itch.io 临时占位" 未使用，全部 AI 自研生成。

T104  英雄系统（圣骑士 4 技能 + 大法师 4 技能）
  Owner:    Gameplay Engineer
  Inputs:   T101 + 02-units/heroes 部分
  Outputs:  scripts/units/hero.gd + 8 个技能脚本
  Depends:  T101
  Effort:   16-24 小时
  Skills:   []
  Category: deep
```

### M1.2 技能 + Buff 系统

```
T110  Ability System 运行时（自研，无插件依赖）✅ COMPLETED v0.0.3
  Owner:    Lead Architect
  Inputs:   docs/06-combat-skills/README.md §6.3 + scripts/abilities/ability_data.gd (M0 已存在)
  Outputs:  ✅ scripts/abilities/ability_instance.gd  (286 行, RefCounted, 8 CastResult 枚举,
                try_cast/tick/is_ready/get_cooldown_fraction API, MP 扣除 + 冷却 + 目标/距离校验,
                headless-safe signal emission)
            ✅ scripts/abilities/ability_registry.gd (124 行, RefCounted, per-unit 集合,
                add/remove/has/get/load_from_unit_data/tick/try_cast 路由)
            ✅ UnitBase 集成 (abilities: AbilityRegistry 字段 + _ready 加载 + _tick_abilities 驱动)
            ✅ EventBus signals: ability_cast(unit, ability_id, target),
                                  ability_failed(unit, ability_id, reason)
            ✅ 单元测试 35 个 (test_ability_instance.gd 18 + test_ability_registry.gd 17),
                覆盖所有 CastResult 分支 / 冷却生命周期 / 目标校验 / 注册增删/批量加载/tick 传播
  Depends:  T101 (战斗系统)
  Effort:   12-18 小时（实际 ~6 小时）
  Skills:   []
  Category: ultrabrain
  Notes:    原计划引用 'gameplay-attributes-system' 插件，实际未使用 (该插件未安装且
            自研更简单)。AbilityData (Resource) 在 M0 阶段已实现 (139 行)。
            T112 将创建 13 个 ability_*.tres 挂到 unit_data。

T111  Buff/Debuff 系统 ✅ COMPLETED v0.0.3
  Owner:    Lead Architect
  Inputs:   T110 + docs/06-combat-skills/README.md §6.4
  Outputs:  ✅ scripts/buffs/buff_instance.gd (~190 行, RefCounted, weakref source/target,
                refresh / add_stack / set_stacks / tick (duration + periodic firing) /
                effective_primary/secondary recompute per diff_source_rule)
            ✅ scripts/buffs/buff_manager.gd (~380 行, RefCounted, 完整 4 same × 4 diff
                stack 规则解析 (REFRESH/IGNORE/REPLACE × ADDITIVE/MULTIPLICATIVE/TAKE_MAX/
                STACK_INSTANCES), DOT/HOT 自动应用, hp_regen_per_sec 累积器,
                dispel_all (filter: all/cleanse/purge), control flag query (stuns/silences
                /roots/disarms/invuln/magic_immune/stealth), 聚合 stat multipliers
                (move/attack speed mul, damage dealt/taken mul, armor flat sum, hp regen sum))
            ✅ UnitBase 集成 (buffs: BuffManager 字段 + _ready 创建 + _tick_buffs 驱动,
                替换 M0 占位 _active_buffs: Array)
            ✅ scripts/buffs/buff_data.gd 修复 _to_string() BuffCategory.keys()[99] 越界 bug
            ✅ EventBus signals: buff_applied(target, buff_id, duration) /
                buff_removed(target, buff_id) / buff_stack_changed(target, buff_id, stacks) /
                buff_tick(target, buff_id, tick_index) — 全部 emit 与既有 signature 对齐
            ✅ 单元测试 45 个 (test_buff_instance.gd 19 + test_buff_manager.gd 26),
                覆盖所有 stack 规则组合 + DOT/HOT 周期效果 + 过期清理 + 驱散过滤 +
                控制 flag query + 聚合 multiplier
  Depends:  T110
  Effort:   10-14 小时（实际 ~5 小时）
  Skills:   []
  Category: ultrabrain
  Notes:    BuffData (Resource) 在 M0 阶段已实现 (120 行)，含 same_source_rule /
            diff_source_rule / 11 类 control flag / dispel 标志。
            T112 将创建 13 个 buff_*.tres 由 ability 引用 applies_buffs[]。

T112  实现 Buff/Ability Resource (.tres) ✅ COMPLETED v0.0.3
  Owner:    Gameplay Designer
  Inputs:   T110 + T111 + docs/06-combat-skills/README.md §6.4.5 (锁定的 13+13 清单)
  Outputs:  ✅ resources/buffs/*.tres × 13 (覆盖 GDD §6.4.1 11 类中的 8 类)
              [buff_charge_speed, buff_charge_first_strike, debuff_slow_arcane,
               debuff_stun_storm_hammer, aura_holy_protection, aura_devotion,
               buff_divine_shield, buff_lightning_shield, passive_spell_empower,
               debuff_tempest_storm, buff_dispel_immunity_marker,
               buff_potion_cleanse_marker, buff_death_immunity]
            ✅ resources/abilities/iron_pact/*.tres × 13 (5 兵种 + 8 英雄)
              [priest_heal, sorceress_slow, silver_knight_charge, gryphon_storm_hammer,
               crusader_holy_aura, duke_holy_light, duke_devotion_aura,
               duke_divine_shield, duke_resurrection, magus_chain_lightning,
               magus_lightning_shield, magus_spell_empower, magus_tempest]
            ✅ scripts/gen_iron_pact_resources.py — 可复用生成器（生成 .tres 文本，
              带 stable UID hash + ext_resource cross-ref；生成耗时 < 1 s）
            ✅ 5 个 unit_data .tres 挂载 ability：
              h3_field_priest → priest_heal
              h4_sorceress → sorceress_slow
              h5_silver_knight → silver_knight_charge
              h7_gryphon_rider → gryphon_storm_hammer
              h8_crusader_captain → crusader_holy_aura
              h1_squire / h2_longbow / h6_catapult 按 GDD 设计无主动技能（abilities = []）
            ✅ 8 个英雄 ability (.tres) 入资源库但暂不挂载（待 T104 英雄系统）
            ✅ 22 资源验证测试 (test_iron_pact_resources.gd 13 + test_unit_ability_integration.gd 9)，
              覆盖加载 / 字段 / cross-ref（ability ↔ buff）/ UnitBase auto-load
  Depends:  T110, T111
  Effort:   6-10 小时（实际 ~3 小时）
  Skills:   []
  Category: unspecified-low
  Notes:    数量从 backlog "30+" 与原修订 "20-25" 进一步收紧到 13+13（与 GDD §6.4.5
            清单一比一对齐）。种族扩展（兽族/亡灵族）将在 v0.0.4+ 追加新增 .tres，
            届时分类会从当前 8 类扩展到全部 11 类。

T113  战斗特效系统（粒子 / 镜头震屏 / 击中感）
  Owner:    VFX Artist
  Inputs:   T101 + 02-art-style
  Outputs:  art/vfx/ 含 ~20 个核心战斗特效
  Depends:  T101
  Effort:   16-24 小时
  Skills:   [animal-mediakit]
  Category: visual-engineering
```

### M1.3 战斗 UX

```
T120  战斗 HUD（单位选中 + 信息面板）✅ v0.0.8
  Owner:    UI Designer
  Inputs:   02-art-style + 04-combat
  Outputs:  scripts/battle/unit_selector.gd（class_name UnitSelector，48px 触屏容差）
            scripts/ui/unit_info_panel.gd（class_name UnitInfoPanel，左下 360×220）
            scripts/core/event_bus.gd 新增 unit_selected/unit_deselected 信号
            tests/unit/test_unit_selector.gd（10 case）
            tests/unit/test_unit_info_panel.gd（9 case）
  Depends:  T101
  Effort:   12-16 小时（实际 ~10 小时）
  Skills:   [frontend-ui-ux]
  Category: visual-engineering
  Notes:    HP/Buff 图标 / 资源显示移到 T120-B（待加）；本期先做点击 → 单位 stats 卡 MVP

T121  战术指令面板（5 战术 + 暂停 + 单选/多选）
  Owner:    UI Designer + Gameplay Engineer
  Inputs:   04-combat 战术指令章节
  Outputs:  scenes/ui/tactical_panel.tscn + 输入处理逻辑
  Depends:  T120
  Effort:   16-20 小时
  Skills:   [frontend-ui-ux]
  Category: visual-engineering

T122  战斗结算界面（胜负 + stats）✅ v0.0.9
  Owner:    UI Designer
  Inputs:   04-combat 结算逻辑
  Outputs:  scripts/ui/battle_result_panel.gd（class_name BattleResultPanel，560×520 程序化 Control）
            scripts/battle/battle_scene.gd 加 5 个 stats 累加器 + _on_unit_damaged + 扩展 _finish_battle dict
            scenes/battle/battle_scene.tscn 删除占位 ResultOverlay 4 节点
            tests/unit/test_battle_result_panel.gd（11 case）
  Depends:  T120
  Effort:   8-10 小时（实际 ~5 小时）
  Skills:   [frontend-ui-ux]
  Category: visual-engineering
  Notes:    战利品 / 经验留待 T104 英雄系统 + 经济线接通后扩展；当前仅 6 项核心 stats
            (Duration / Survivors / Casualties / Kills / Damage Dealt / Damage Taken)

T123  暂停 + 慢放系统 ✅ v0.0.8
  Owner:    Gameplay Engineer
  Inputs:   T101
  Outputs:  scripts/core/time_manager.gd（autoload，4 档 0.5/1/2/4× + 暂停独立）
            scripts/ui/speed_panel.gd（class_name SpeedPanel，右上 ⏸/½×/1×/2×/4×）
            project.godot 加 ui_speed_slow(键3) + ui_speed_very_fast(键4) input action
            tests/unit/test_time_manager.gd（17 case）
            tests/unit/test_speed_panel.gd（11 case）
  Depends:  T101
  Effort:   4-6 小时（实际 ~5 小时）
  Skills:   []
  Category: unspecified-low
  Notes:    扩出 4× 档（原计划 2× 上限）；TimeManager 拥有 Engine.time_scale 单一权威
```

### M1.4 战斗手感调优 + 测试关

```
T130  3 张战斗测试关（小规模/中规模/英雄关）✅ v0.0.10
  Owner:    Gameplay Designer
  Inputs:   全部 M1 系统
  Outputs:  scripts/battle/battle_scene.gd 加 SQUAD_PRESETS const dict + preset_id @export
            scenes/test_battles/{mini_3v3,standard_5v5,hero_8v8}.tscn（3 个 inherited scene）
            scripts/ui/main_menu.gd + scenes/ui/main_menu.tscn 改成 3 进关入口
            tools/visual_qa/milestone_capture.gd 加 --tag/--scene CLI 参数
            tests/unit/test_squad_presets.gd（8 case）
  Depends:  T101 - T123
  Effort:   8-12 小时（实际 ~4 小时）
  Skills:   []
  Category: unspecified-low
  Notes:    地形/目标/起手 buff 等真正"测试关 design diff"留待地形/mission 系统起来后；
            当前 3 关仅 squad layout 差异，足以支撑 T131 玩家盲测节奏对比

T131  战斗手感调优（10+ 轮迭代）
  Owner:    Gameplay Designer + 你（监理）
  Inputs:   T130 + 玩家盲测反馈
  Outputs:  数值调整文档 + 调优 commit log
  Depends:  T130
  Effort:   20-30 小时（贯穿 W6）
  Skills:   []
  Category: artistry

T132  M1 Quality Gate 验收
  Owner:    QA Engineer + 你（监理）
  Inputs:   T130 + T131
  Outputs:  M1-QualityGate-Report.md
            含：手感评分 / 性能数据 / 稳定性测试 / 内存数据
  Depends:  T131
  Effort:   6-8 小时
  Skills:   [review-work]
  Category: deep

T133  战斗 SFX 路由接线 ✅ v0.0.20
  Owner:    Audio + Gameplay Engineer
  Inputs:   AudioManager (v0.0.0) + EventBus 战斗信号 (v0.0.0)
  Outputs:  scripts/audio/battle_sfx_router.gd (RefCounted + static
              routing helpers + 9 SFX path const + 节流策略)
            scripts/audio/battle_sfx_conductor.gd (Node + EventBus
              订阅 + 50ms 节流 + AudioManager.play_sfx 派发)
            scripts/battle/battle_scene.gd: _setup_battle_sfx_conductor
            tools/visual_qa/verify_sfx_routing.gd (集成验证脚本)
            tests/unit/test_battle_sfx_router.gd (21 case)
            tests/unit/test_battle_sfx_conductor.gd (10 case)
  Depends:  EventBus + AudioManager (autoload)
  Effort:   3-4 小时（实际 ~3 小时）
  Skills:   []
  Category: unspecified-low
  Notes:    audio/sfx/*.wav 文件由另一会话独立生产；本版 ship 时
            silent-fail (AudioManager line 120-122)，文件 ship 后自动有声。
            T133-B (按阵营拆 unit_died 声音) / T133-C (BGM 战斗状态切换)
            为后续 polish 候选。
```

**M1 总工时估算**：180-260 小时 / 4 周

---

## 4. M2 任务包（W7-W10，大本营核心循环）

### M2.1 大本营场景

```
T200  大本营主场景（视觉布局 + 摄像机）
  Owner:    Pixel Artist + Gameplay Engineer
  Inputs:   03-base/README.md + 02-art-style
  Outputs:  scenes/base/main_base.tscn
  Depends:  M1 完成
  Effort:   16-20 小时
  Skills:   [animal-mediakit, frontend-ui-ux]
  Category: visual-engineering

T201  建筑系统（占地 / 建造队列 / 升级 / 拆除）
  Owner:    Gameplay Engineer
  Inputs:   03-base/README.md
  Outputs:  scripts/buildings/building_base.gd
            支持 4 阶段：占位/建造中/正常/损坏
  Depends:  T200
  Effort:   16-24 小时
  Skills:   []
  Category: deep

T202  实现 15 个核心建筑 Resource + 美术
  Owner:    Gameplay Designer + Pixel Artist
  Inputs:   T201 + 03-base 建筑表
  Outputs:  resources/buildings/*.tres × 15 + art/buildings/ × 45 帧
  Depends:  T201
  Effort:   30-50 小时（含外包美术）
  Skills:   [animal-mediakit]
  Category: visual-engineering

T203  资源系统（金/木/食物/魔法水晶/特殊资源）
  Owner:    Gameplay Engineer
  Inputs:   03-base 经济章节
  Outputs:  scripts/economy/resource_manager.gd
            支持产出 / 消耗 / 上限 / UI 显示
  Depends:  T201
  Effort:   8-12 小时
  Skills:   []
  Category: unspecified-low

T204  建造 UI（建筑列表 / 升级面板 / 拖放摆放）
  Owner:    UI Designer
  Inputs:   T201
  Outputs:  scenes/ui/build_panel.tscn
  Depends:  T201
  Effort:   16-20 小时
  Skills:   [frontend-ui-ux]
  Category: visual-engineering
```

### M2.2 科技与生产

```
T210  科技树系统（解锁 / 研究队列 / 前置依赖）
  Owner:    Gameplay Engineer
  Inputs:   03-base/tech-tree
  Outputs:  scripts/tech/tech_manager.gd + 数据驱动
  Depends:  T203
  Effort:   12-16 小时
  Skills:   []
  Category: deep

T211  实现 25 个科技 Resource
  Owner:    Gameplay Designer
  Inputs:   T210 + 03-base 科技表
  Outputs:  resources/tech/*.tres × 25
  Depends:  T210
  Effort:   8-12 小时
  Skills:   []
  Category: quick

T212  科技树 UI（树状视图 / 进度条 / 提示）
  Owner:    UI Designer
  Inputs:   T210
  Outputs:  scenes/ui/tech_tree.tscn
  Depends:  T210
  Effort:   16-20 小时
  Skills:   [frontend-ui-ux]
  Category: visual-engineering

T213  生产系统（兵营/工厂/法师塔生产兵种）
  Owner:    Gameplay Engineer
  Inputs:   T201 + T203
  Outputs:  scripts/production/production_queue.gd
  Depends:  T201, T203
  Effort:   10-14 小时
  Skills:   []
  Category: deep

T214  商店 UI（资源/装备/特殊道具）
  Owner:    UI Designer + Gameplay Designer
  Inputs:   03-base 商店章节
  Outputs:  scenes/ui/shop.tscn + 20 个 Item Resource
  Depends:  T203
  Effort:   12-16 小时
  Skills:   [frontend-ui-ux]
  Category: visual-engineering
```

### M2.3 经济循环验证

```
T220  M2 Quality Gate（建造/科技/生产/商店全链路验证）
  Owner:    QA + 你
  Inputs:   T200-T214
  Outputs:  M2-QualityGate-Report.md
            建造 → 升级 → 生产 → 战斗 → 升级 → 解锁科技 → 解锁新兵种 闭环可玩
  Depends:  T214
  Effort:   8-12 小时
  Skills:   [review-work]
  Category: deep
```

**M2 总工时估算**：180-260 小时 / 4 周

---

## 5. M3 任务包（W11-W14，大地图 + 多线作战）

### M3.1 大地图系统

```
T300  Hex Grid 大地图（30×30）+ 程序生成
  Owner:    Gameplay Engineer + Tech Lead
  Inputs:   05-worldmap/README.md + 09-technical
  Outputs:  scripts/worldmap/world_map.gd
            支持 seed 程序生成、地形类型、坐标转换
  Depends:  M2 完成
  Effort:   24-32 小时
  Skills:   []
  Category: ultrabrain

T301  战争迷雾系统（黑/灰/亮 三态 + 视野计算）
  Owner:    Gameplay Engineer
  Inputs:   T300 + 05-worldmap 迷雾章节
  Outputs:  scripts/worldmap/fog_of_war.gd
            shader 实现性能可接受
  Depends:  T300
  Effort:   16-24 小时
  Skills:   []
  Category: ultrabrain

T302  资源点系统（5 大类 × 3 等级 = 15 种）
  Owner:    Gameplay Designer + Engineer
  Inputs:   T300 + 05-worldmap 资源点
  Outputs:  resources/resource_nodes/*.tres × 15 + 探索/采集脚本
  Depends:  T300
  Effort:   16-20 小时
  Skills:   []
  Category: deep

T303  大地图 UI（缩放/拖动/小地图/标记）
  Owner:    UI Designer
  Inputs:   T300
  Outputs:  scenes/ui/world_map_ui.tscn
  Depends:  T300
  Effort:   16-20 小时
  Skills:   [frontend-ui-ux]
  Category: visual-engineering
```

### M3.2 多线作战

```
T310  队伍系统（最多 3 队同时在外）
  Owner:    Gameplay Engineer
  Inputs:   07-multitasking/README.md
  Outputs:  scripts/army/army_manager.gd
  Depends:  T300
  Effort:   12-16 小时
  Skills:   []
  Category: deep

T311  异步定时回合制（队伍移动倒计时 / 战斗预约 / 自动战斗）
  Owner:    Gameplay Engineer
  Inputs:   T310 + 07-multitasking 异步章节
  Outputs:  scripts/timing/turn_scheduler.gd
            支持系统时间脱机推进
  Depends:  T310
  Effort:   20-28 小时
  Skills:   []
  Category: ultrabrain

T312  自动战斗模拟器（不进战斗场景算结果）
  Owner:    Gameplay Engineer
  Inputs:   T311 + T101 战斗逻辑
  Outputs:  scripts/battle/auto_battle_simulator.gd
            纯数值模拟，输出胜负/伤亡/战利品
  Depends:  T101, T311
  Effort:   16-24 小时
  Skills:   []
  Category: ultrabrain

T313  通知系统（事件汇总 / 战斗结算 / 资源到手）
  Owner:    UI Designer + Gameplay Engineer
  Inputs:   T311
  Outputs:  scripts/notifications/ + scenes/ui/notification_panel.tscn
  Depends:  T311
  Effort:   12-16 小时
  Skills:   [frontend-ui-ux]
  Category: visual-engineering

T314  M3 Quality Gate（多线作战 1 小时挂机健康度测试）
  Owner:    QA + 你
  Inputs:   T310-T313
  Outputs:  M3-QualityGate-Report.md
  Depends:  T313
  Effort:   8-12 小时
  Skills:   [review-work]
  Category: deep
```

**M3 总工时估算**：160-220 小时 / 4 周

---

## 6. M4 任务包（W15-W18，内容 + 平衡）

```
T400  15 关主线战役制作（叙事 + 关卡设计 + 难度曲线）
  Owner:    Narrative Designer + Gameplay Designer
  Inputs:   策划文档 08-progression（如有）
  Outputs:  scenes/campaigns/mission_01-15.tscn
  Depends:  M3 完成
  Effort:   60-90 小时
  Skills:   []
  Category: artistry

T401  远征模式（程序生成无限关卡）
  Owner:    Gameplay Designer + Engineer
  Inputs:   T300 程序生成 + T312 自动战斗
  Outputs:  scenes/expedition/expedition.tscn
  Depends:  T300, T312
  Effort:   24-32 小时
  Skills:   []
  Category: deep

T402  数值平衡（兵种克制 / 经济曲线 / 难度曲线）
  Owner:    Gameplay Designer + 你
  Inputs:   全部前置
  Outputs:  数值平衡报告 + 多轮调优 commit
  Depends:  T400
  Effort:   30-50 小时
  Skills:   [review-work]
  Category: artistry

T403  装备系统（30 件装备 + 任务/商店投放）
  Owner:    Gameplay Designer
  Inputs:   06-skills-buffs 装备章节
  Outputs:  resources/items/*.tres × 30
  Depends:  M3 完成
  Effort:   16-24 小时
  Skills:   []
  Category: unspecified-low

T404  M4 Quality Gate（5 小时盲测不腻测试）
  Owner:    QA + 5 名外部盲测玩家 + 你
  Inputs:   全部内容
  Outputs:  盲测报告 + 数值修正
  Depends:  T403
  Effort:   20-30 小时
  Skills:   [review-work]
  Category: deep
```

**M4 总工时估算**：150-230 小时 / 4 周

---

## 7. M5 任务包（W19-W22，商业化 + 打磨）

```
T500  IAP 商店系统（3 礼包 + 加速道具）
  Owner:    Build Engineer
  Inputs:   Google Play Billing v6+
  Outputs:  scripts/iap/iap_manager.gd + 测试用沙盒账号
  Depends:  M4 完成
  Effort:   20-30 小时
  Skills:   []
  Category: deep

T501  激励视频广告（AdMob / Unity Ads）
  Owner:    Build Engineer
  Inputs:   AdMob SDK
  Outputs:  scripts/ads/ad_manager.gd
  Depends:  T500
  Effort:   12-16 小时
  Skills:   []
  Category: deep

T502  Firebase Analytics + Crashlytics 接入
  Owner:    Build Engineer
  Inputs:   Firebase SDK
  Outputs:  关键事件埋点 + 崩溃上报
  Depends:  M4 完成
  Effort:   12-16 小时
  Skills:   []
  Category: deep

T503  本地化（中/英）
  Owner:    Narrative Designer + 翻译
  Inputs:   全部文本
  Outputs:  i18n/ 目录 + Godot translation 资源
  Depends:  M4 完成
  Effort:   30-50 小时（含翻译）
  Skills:   []
  Category: writing

T504  美术终极打磨（动画/特效/UI 细节）
  Owner:    Pixel Artist + VFX Artist
  Inputs:   全部资产
  Outputs:  替换占位资产 + 统一风格审查
  Depends:  M4 完成
  Effort:   60-100 小时
  Skills:   [animal-mediakit]
  Category: visual-engineering

T505  音频终极打磨（3 BGM + 30-50 SFX）
  Owner:    Audio Designer
  Inputs:   全部场景
  Outputs:  audio/ 目录完整资源
  Depends:  M4 完成
  Effort:   30-50 小时
  Skills:   []
  Category: writing

T506  性能优化（中端 Android 30FPS+ / 内存 ≤ 1.5GB）
  Owner:    Performance Engineer
  Inputs:   M4 完整版
  Outputs:  性能优化报告 + commit log
  Depends:  M4 完成
  Effort:   30-50 小时
  Skills:   []
  Category: ultrabrain

T507  M5 Quality Gate（达上架标准）
  Owner:    QA + 你
  Inputs:   T500-T506
  Outputs:  M5-QualityGate-Report.md + 上架清单 Checklist
  Depends:  T506
  Effort:   12-16 小时
  Skills:   [review-work]
  Category: deep
```

**M5 总工时估算**：210-330 小时 / 4 周

---

## 8. M6 任务包（W23-W30，内测 + 上架）

```
T600  Google Play Console 创建 + 应用信息
  Owner:    你（必须人类账号）+ Build Engineer
  Inputs:   隐私政策 / 应用图标 / 截图 / 描述
  Outputs:  Google Play 应用页面就绪
  Depends:  M5 完成
  Effort:   8-12 小时
  Skills:   []
  Category: writing

T601  CBT 封测（50-100 玩家，Internal Testing）
  Owner:    QA + 你
  Inputs:   T600 + APK
  Outputs:  CBT 反馈报告 + Bug 修复 commit
  Depends:  T600
  Effort:   80-120 小时（贯穿 2-3 周）
  Skills:   [review-work]
  Category: deep

T602  OBT 公测（100-500 玩家，Open Testing）
  Owner:    QA + 你 + 客服
  Inputs:   T601 修复后版本
  Outputs:  OBT 数据报告 + 数值微调
  Depends:  T601
  Effort:   80-120 小时（贯穿 2-3 周）
  Skills:   [review-work]
  Category: deep

T603  软上线（港澳台 + 东南亚）
  Owner:    Build + 你
  Inputs:   T602 修复后版本
  Outputs:  Google Play 区域上架 + 30 天数据
  Depends:  T602
  Effort:   20-40 小时（监控期）
  Skills:   []
  Category: deep

T604  全球上线
  Owner:    你
  Inputs:   T603 数据达标
  Outputs:  Google Play 全球可下载
  Depends:  T603 数据 OK
  Effort:   4-8 小时
  Skills:   []
  Category: quick
```

**M6 总工时估算**：200-300 小时 / 4-6 周

---

## 9. 任务依赖图（关键路径）

```
M0: T001 → T002 → T003 → T004
              ↓
              T005 → T010 → T011 → T012 → T013 → T014 → T020 → T021
                                                                    │
M1: ──────────────────────────────────────────────────────────────┘
    T100 → T101 → {T102 + T103} → T104
                ↓
                T110 → T111 → T112
                ↓
                T120 → T121 → T122 → T123
                                       ↓
                                       T130 → T131 → T132 (Quality Gate)
                                                       │
M2: ──────────────────────────────────────────────────┘
    T200 → T201 → {T202 + T203 + T204}
                       ↓
                       T210 → T211 → T212
                              ↓
                              T213 → T214 → T220 (Quality Gate)
                                              │
M3: ──────────────────────────────────────────┘
    T300 → T301 → T302 → T303
              ↓
              T310 → T311 → T312 → T313 → T314 (Quality Gate)
                                              │
M4: ──────────────────────────────────────────┘
    T400 + T401 + T403 → T402 → T404 (Quality Gate)
                                  │
M5: ──────────────────────────────┘
    {T500 + T501 + T502 + T503 + T504 + T505 + T506} → T507
                                                          │
M6: ──────────────────────────────────────────────────────┘
    T600 → T601 → T602 → T603 → T604
```

**关键路径关键节点**（任何一个延期 → 整体延期）：
- T012（Resource 数据驱动）：影响所有数据型任务
- T101（攻击系统）：影响 M1 全部 + T312 自动战斗
- T201（建筑系统）：影响 M2 全部
- T300（大地图）：影响 M3 + M4 全部
- T311（异步定时）：影响多线作战核心
- T402（数值平衡）：影响 M5 商业化基础

---

## 10. 总工时统计

| 里程碑 | 工时区间 | 周数 | 周均工时 |
|---|---|---|---|
| M0 | 50-70 | 2 | 25-35 |
| M1 | 180-260 | 4 | 45-65 |
| M2 | 180-260 | 4 | 45-65 |
| M3 | 160-220 | 4 | 40-55 |
| M4 | 150-230 | 4 | 38-58 |
| M5 | 210-330 | 4 | 53-83 |
| M6 | 200-300 | 4-6 | 50-75 |
| **合计** | **1130-1670** | **26-30** | **平均 ~50** |

> **注意**：以上工时是 **AI Agent + 你的总投入**。
>
> - 你的人类工时占 **20-30%**（决策 / 验收 / 创意 / 调优 / 监理）= 230-500 小时
> - AI Agent 工时占 **70-80%**（实现 / 测试 / 美术生成 / 数据填充）
> - **预算估算**：1-3 万 RMB / 月 × 6-7.5 月 = **8-22 万 RMB**（含美术外包 + AI 调用 + 工具订阅）

---

## 11. 周报模板

```markdown
## Week N 周报（YYYY-MM-DD ~ YYYY-MM-DD）

### 完成任务
- T###  [Owner] - [DoD 验收结论]
- ...

### 进行中
- T###  [Owner] - [当前状态] - [阻塞原因]

### 阻塞 / 延期
- 任务 / 原因 / 决策（继续 / 砍 / 换方案）

### 健康检查（每周必做）
- [ ] 完整通关一次（耗时：__ 分钟）
- [ ] Top 3 问题：
- [ ] 性能数据：FPS __ / 内存 __ MB / APK 大小 __ MB
- [ ] 数值健康：经济曲线 / 难度曲线截图

### 下周计划
- T###, T###, T###（按依赖顺序排）
```

---

> **任务包不是固定的，是流动的**。每周根据实际进度调整任务粒度、合并 / 拆分任务。
> 唯一不能动的是：**Quality Gate 必须过**。

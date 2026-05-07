# v0.0.20 优先音效需求清单（手动生成 9 个 wav）

> **状态**：**P0 / 阻塞当前游戏听觉体验**。
>
> v0.0.20 T133（commit `80e561e`）已经把 BattleSfxRouter / BattleSfxConductor / BattleScene → AudioManager 全链路接好。AudioManager.play_sfx 在战斗中真的被调到了（一场 standard_5v5 victory 触发 36 次 play_sfx 跨 5 个 path），**但因为这 9 个 wav 文件不存在**，AudioManager 走 silent-fail 分支（`audio_manager.gd` line 120-122），游戏依然静音。
>
> **本文档目的**：列出这 9 个文件的精确需求，让你（监理）一次性手动生成并放入 `audio/sfx/`。文件 ship 后游戏自动有声，**无需任何代码改动**。
>
> **本文档关系**：与 `docs/audio-prompt-list.md`（M5 全量 ~50 个音频清单）平行存在。M5 全量清单是"上架前完整体验"的目标；本文档是"v0.0.20 接线已 ready，等这 9 个就能听见"的 hot-path 子集。生成完毕后，建议把对应条目状态从 `⏳` 改成 `✅` 同步回 audio-prompt-list.md。

---

## 0. 速查表

| # | 文件名 | 时长 | 触发频率 | 用途 |
|---|---|---|---|---|
| 1 | `sfx_combat_hit_light.wav` | 0.15s | **极高**（每秒 2-6 次峰值） | 轻量伤害命中（≤29 dmg）|
| 2 | `sfx_combat_hit_medium.wav` | 0.20s | 高（每秒 1-3 次） | 中等伤害命中（30-79 dmg）|
| 3 | `sfx_combat_hit_heavy.wav` | 0.35s | 中（每场仗 5-15 次） | 重击命中（≥80 dmg，splash / 法术）|
| 4 | `sfx_combat_unit_death.wav` | 0.55s | 中（每场仗 3-10 次） | 任意单位阵亡 |
| 5 | `sfx_battle_victory.wav` | 1.5-2.0s | 极低（每场结束 1 次） | 玩家胜利时结算面板弹出 |
| 6 | `sfx_battle_defeat.wav` | 1.5-2.0s | 极低（每场结束 1 次） | 玩家失败时结算面板弹出 |
| 7 | `sfx_ui_pause.wav` | 0.15s | 低（玩家手动按 SPACE） | 战斗暂停（按 SPACE / 暂停按钮）|
| 8 | `sfx_ui_resume.wav` | 0.15s | 低（玩家手动恢复） | 战斗恢复 |
| 9 | `sfx_ui_speed_change.wav` | 0.10s | 低（玩家手动切档） | 速度档位切换（0.5×/1×/2×/4×）|

**全部规格**：
- 格式：**WAV PCM 44.1kHz 16-bit Mono**（与 `audio/README.md` 现有规范一致）
- 命名：**严格匹配上表**（BattleSfxRouter 的 const 已锁定，单测 `test_sfx_path_constants_locked` 会因文件名不匹配而失败 — 但代码里测试只对路径字符串做 assertion，不实际加载文件，所以测试不会因此红；真机加载才会用到这些精确文件名）
- 放置目录：`/Users/happyelements/game/audio/sfx/`
- 命中后导入：Godot 会自动 import，生成 `.wav.import`。无需手动配置。
- 默认 SFX bus 音量：-10 dB（已在 audio_manager.gd `_apply_volume_settings` 配好）

---

## 1. 设计原则（先看完再生成）

### 1.1 触发频率决定"耐听度"上限

`sfx_combat_hit_light.wav` 在 8v8 大乱斗中可能**每秒响 2-6 次**（v0.0.20 T133 已经做了 50ms 节流，但同一秒内不同单位的多次轻击仍会累加）。**设计这条 SFX 时优先考虑"听 50 次也不烦"**，宁可平淡也不要尖锐：

- ❌ 高频金属尖叫（听 3 次就烦）
- ❌ 长尾混响（与下一次声音叠在一起糊成噪声）
- ✅ 短促、衰减干净、低饱和度的钝击

反过来 `sfx_battle_victory.wav` 一场仗只响 1 次，可以**奢侈一点**：用合唱 + 完整短旋律线，让玩家"听过就知道赢了"。

### 1.2 音量平衡（自然分级）

| Tier | 触发频率 | 期望相对音量 |
|---|---|---|
| light hit | 极高 | -6 dB 相对 medium |
| medium hit | 高 | 基准 0 dB |
| heavy hit | 中 | +3 dB 相对 medium（震撼感）|
| unit death | 中 | +0 dB 相对 medium |
| victory / defeat | 极低 | +6 dB 相对 medium（仪式感）|
| UI 三件套 | 低 | -3 dB 相对 medium（只是确认输入）|

**不要在文件内部强行做大音量** —— AudioManager 会按 BUS_SFX 统一调（默认 -10 dB），你按"自然录音电平"做就行，整体平衡靠 mix 阶段（M5）调整。这些是相对建议，不是硬性约束。

### 1.3 三档命中是"颜色升级"不是"音色变化"

`sfx_combat_hit_light/medium/heavy.wav` 应该听起来**像同一个材料的三种力度**（轻拍 / 中击 / 重击），不要一个是金属、一个是木头、一个是石头。理由：玩家在战场看到"-15"白字 → "-50"橙字 → "-120"红字，已经从颜色学到了这是同一类事件的不同强度。如果声音也跟着换"乐器"，玩家会以为是三种不同武器各自命中。

可以通过：
- 同一个核心采样（铁与皮革撞击）
- 不同的音量 + 低音衬底厚度 + 余震尾巴长度
- 高频泛音随强度增加（重击有更多金属高频"叮"音）

来表达三档差异。

### 1.4 暂停 / 恢复 / 速度切换需要"自洽组"

UI 三件套应该是**清晰可辨的同一家族**：玩家按 SPACE 听到 X 声、再按 SPACE 听到 Y 声 —— X 和 Y 必须**对称但不一样**（用同样的"乐器"，不同的"音高 / 方向"），玩家潜意识就理解"这是一对开关音"。

建议手法：
- pause = 下行短钝音（"咚"）
- resume = 上行短亮音（"叮"）
- speed_change = 极短中性 click（"嗒"），明显不同于 pause/resume，避免玩家速度切档时产生"误以为按了暂停"的瞬间困惑

---

## 2. 9 个 SFX 详细需求

### SFX-1：`sfx_combat_hit_light.wav`

- **触发**：`EventBus.unit_damaged` amount ≤ 29（v0.0.20 BattleSfxRouter.HIT_TIER_LIGHT_MAX = 29，与 FloatingDamageLabel.TIER_NORMAL_MAX 同步）
- **典型场景**：Squire 普攻（~25 dmg） / Longbow 远程（~15 dmg）/ buff 余烬伤害
- **触发频率**：8v8 中 peak 每秒 2-6 次（已有 50ms 节流）
- **时长**：0.15 秒（**严格 ≤ 0.20s**，否则与下一击重叠成噪声）
- **风格**：轻、干、短促 — "皮甲被剑刃轻擦"或"小棍敲薄铁"
- **音色定位**：中频 250-800 Hz 主体，少量 1-2 kHz 高频"啪"，**极快衰减**（前 30ms 衰减到 -20 dB）
- **音量目标**：-6 dB 相对 medium hit（最克制的一档）
- **绝对禁忌**：长尾混响 / 高频金属尖叫 / 低音"咚"轰鸣
- **Prompt（中文）**：
  > 中世纪近战轻量命中音效，0.15 秒，单声道。0-30ms 一个干净的"嗒"声（铁剑刃轻擦皮甲，主频 400Hz 附近），30-150ms 极快衰减残响（保留少量 1kHz 金属泛音）。整体克制平淡，不要英雄感、不要重低音。这个音效在游戏中每秒会响 3-5 次，必须**听 50 次仍不烦**。参考 Mount & Blade 普通拼刀的轻击 sample，但更短更干。
- **Prompt（English）**：
  > Medieval melee light-hit SFX, 0.15s, mono. 0-30ms a clean "tap" (iron blade grazing leather armor, fundamental ~400Hz), 30-150ms very fast decay tail (small 1kHz metal overtone). Restrained, plain — NO heroic flair, NO heavy bass thump. This SFX fires 3-5 times per second in-game, must remain non-fatiguing after 50 plays. Reference: Mount & Blade routine sword-clash light hit, but shorter and drier.
- **参考关键词**：`mount-blade light hit` / `cloth slap percussion` / `dry leather impact`

---

### SFX-2：`sfx_combat_hit_medium.wav`

- **触发**：`EventBus.unit_damaged` amount 30..79（HIT_TIER_MEDIUM_MAX = 79）
- **典型场景**：Silver Knight 砍击（~50 dmg） / Sorceress 法术中等命中
- **触发频率**：8v8 中每秒 1-3 次
- **时长**：0.20 秒
- **风格**：实在的钝击 + 一点金属共振 — "铁剑斩中铁甲"
- **音色定位**：与 light 同一个"剑击金属"家族但更厚 — 200-500Hz 厚重 mid，加 800Hz-1.2kHz 金属共振
- **音量目标**：基准 0 dB（这是参照锚）
- **Prompt（中文）**：
  > 中世纪近战中等命中音效，0.20 秒，单声道。0-50ms 一个有重量的"砰"（铁剑斩中铁甲胸甲，主频 250Hz），50-200ms 衰减时保留 800Hz-1.2kHz 金属余震（"嗡"的尾音），整体感觉"踏实、击中要害"。比 sfx_combat_hit_light 厚一档但**仍然是同一种武器/材料家族**（不要换成木锤或石头）。参考 For Honor 中量护甲被击中的 mid-tier hit。
- **Prompt（English）**：
  > Medieval melee medium-hit SFX, 0.20s, mono. 0-50ms weighted "thud" (iron sword striking iron breastplate, fundamental ~250Hz), 50-200ms decay with 800Hz-1.2kHz metallic ring tail. Feels "solid, on-target". One tier thicker than sfx_combat_hit_light but **same weapon/material family** — do NOT swap to wooden mallet or stone. Reference: For Honor mid-tier armored hit.
- **参考关键词**：`for-honor armor hit` / `iron sword strike plate` / `medium combat impact`

---

### SFX-3：`sfx_combat_hit_heavy.wav`

- **触发**：`EventBus.unit_damaged` amount ≥ 80
- **典型场景**：Catapult splash hit（~150 dmg） / Sorceress 暴击 / 后期英雄技能
- **触发频率**：每场仗 5-15 次（极少在标准 5v5 出现，主要在 8v8 + Catapult 多发场景）
- **时长**：0.35 秒（最长的一档，因为重击需要"震撼回响"才能感觉重）
- **风格**：先暴一记重音，后跟低频"嗡"延音 — "重型攻城武器命中"
- **音色定位**：80-200Hz 低频压感（subwoofer 方向） + 500-800Hz 中频砸击 + 短暂 2-3kHz 金属碎裂高频
- **音量目标**：+3 dB 相对 medium（震撼感，但不要爆音）
- **Prompt（中文）**：
  > 中世纪重击命中音效，0.35 秒，单声道。0-80ms 一个浓重的"砰！"（80-200Hz 低频 + 500Hz 中频，仿佛重锤砸盾或抛石命中），80-200ms 中频残响（金属变形的"嗡"），200-350ms 低频尾音逐渐消散。包含一点点 2-3kHz 高频"碎裂感"暗示装甲被破。整体感觉"这下扛不住"。参考 Total War 抛石机命中 / Skyrim Dragonborn shout 落地的低频 thump。**不要**做成爆炸（避免与火球/法术混淆，这是物理重击）。
- **Prompt（English）**：
  > Medieval heavy-hit SFX, 0.35s, mono. 0-80ms a dense "BAM!" (80-200Hz bass + 500Hz mid, like a maul on shield or trebuchet impact), 80-200ms mid decay (metal-warping "ring"), 200-350ms bass tail fading. Tiny 2-3kHz "crack" suggesting armor breach. Feels "this one hurt". Reference: Total War trebuchet impact / Skyrim Dragonborn shout landing thump. **Avoid** explosion timbre (don't confuse with fireball spells, this is physical heavy impact).
- **参考关键词**：`trebuchet impact` / `heavy maul on shield` / `bass thump combat`

---

### SFX-4：`sfx_combat_unit_death.wav`

- **触发**：`EventBus.unit_died`（任意单位阵亡，**不分阵营**——T133-B 候选会拆友/敌方分开）
- **典型场景**：每场仗友军 + 敌军合计 3-10 次死亡
- **触发频率**：中
- **时长**：0.55 秒
- **风格**：人型痛苦闷哼 + 倒地金属声 — **简短而非戏剧化**
- **音色定位**：0-150ms 男性中音"啊"短哼（120-300Hz），150-400ms 铠甲倒地撞击（金属碰撞 + 一点点回响），400-550ms 余音衰减
- **音量目标**：与 medium hit 持平（玩家需要听清"有人死了"但不能盖住主战斗 SFX）
- **设计要点**：
  - **不要血腥音效**（喷溅 / 嘶吼）—— 商业首发面向广泛用户，过度血腥不合适
  - **不要哀嚎超过 200ms** —— 听 10 次就累
  - 留点金属"哐当"声，强化"骑士倒下"画面感
- **Prompt（中文）**：
  > 中世纪人形单位阵亡音效，0.55 秒，单声道。0-150ms 男性中音短促"啊！"（一声痛叫，约 200Hz 基频，**不要超过 0.15 秒**），150-400ms 铠甲倒地碰撞（金属碰撞 + 木盾跌落），400-550ms 短余响。整体克制，不要血腥嘶吼，不要 RPG 龙战死亡的浮夸。每场战斗会响 3-10 次，必须**重复听不烦**。参考 WC3 兵种死亡（"Aaargh!"）但更短更干。
- **Prompt（English）**：
  > Medieval humanoid unit-death SFX, 0.55s, mono. 0-150ms male tenor brief "Agh!" (one short pain cry, fundamental ~200Hz, **do NOT exceed 0.15s**), 150-400ms armor-fall impact (metal clatter + wooden shield drop), 400-550ms short tail. Restrained — NO gore screams, NO over-the-top RPG dragon-death drama. Fires 3-10 times per battle, must remain non-fatiguing. Reference: WC3 unit death ("Aaargh!") but shorter and drier.
- **参考关键词**：`wc3 unit death` / `armored fall impact` / `medieval soldier fall`

---

### SFX-5：`sfx_battle_victory.wav`

- **触发**：`EventBus.battle_ended` victor == "victory"，`BattleResultPanel.show_result("victory", ...)` 同时弹出
- **典型场景**：玩家清光敌方所有单位 → 结算面板"VICTORY!"绿色标题淡入
- **触发频率**：每场战斗最多 1 次
- **时长**：1.5-2.0 秒（与 BattleResultPanel 0.20s fade-in + 0.85s MVP 入场动画共振，建议 1.5s 让 MVP 行 pop-in 时音效正在峰值）
- **风格**：上扬铜管短动机 + 合唱"啊"短促人声 + 金钟一击
- **音色定位**：明亮、上扬、有胜利感但**不要太长** —— BattleResultPanel 之后玩家会读 stats / MVP，长 stinger 会与其他 UI 反馈冲突
- **音量目标**：+6 dB 相对 medium hit（仪式感）
- **关键技术参数**：建议在 0.30s 处达到峰值（与 BattleResultPanel 弹出 fade-in 完成同步），1.0s 后开始衰减
- **Prompt（中文）**：
  > 史诗胜利短 stinger，1.5 秒，单声道（如有立体声更好但单声道也可）。0-200ms 短促铜管上行三音（C-E-G，仿佛号角胜利宣告），200-600ms 加入合唱团短促"哈！"或"啊！"齐声（约 0.4 秒），600-1200ms 一记金钟敲响（清脆高频，余响明显），1200-1500ms 平滑衰减到静音。整体明亮、有英雄气，但**不要超过 2 秒**（玩家读结算面板时不能被音效干扰）。参考 WC3 胜利结算的短旋律 / Total War 胜利通知。
- **Prompt（English）**：
  > Epic victory short stinger, 1.5s, mono (stereo OK if available). 0-200ms brief upward brass triad (C-E-G, victorious horn fanfare), 200-600ms choir "Hah!" or "Ah!" unison (~0.4s), 600-1200ms one clear bell strike (bright high-freq, audible tail), 1200-1500ms smooth decay to silence. Bright, heroic, but **do NOT exceed 2s** (player reads result panel after, can't be drowned out). Reference: WC3 victory result tune / Total War victory notification.
- **参考关键词**：`brass fanfare victory` / `wc3 victory chime` / `medieval triumphant short`

---

### SFX-6：`sfx_battle_defeat.wav`

- **触发**：`EventBus.battle_ended` victor == "defeat"
- **典型场景**：玩家全军覆没 → 结算面板"DEFEAT"红色标题淡入 + v0.0.16 银色 MVP 行
- **触发频率**：每场战斗最多 1 次
- **时长**：1.5-2.0 秒（同 victory）
- **风格**：低音弦乐下行 + 钝低鼓 + 远处号角余音 — **悲壮而非绝望**
- **音色定位**：低频为主（80-300Hz 弦乐）+ 中频鼓（150-300Hz） + 远距离号角（500-800Hz 模拟距离感）
- **音量目标**：+6 dB 相对 medium hit
- **设计要点**：
  - **不要做成游戏 over** —— 这只是"一场战斗输了"，不是"游戏结束"
  - 与 v0.0.16 BattleResultPanel 失败仗 MVP 银色配色 + TRANS_QUAD 缓淡入 配套，**情绪是"沉重 + 默哀"，不是"惨烈"**
- **Prompt（中文）**：
  > 战斗失败短 stinger，1.5 秒，单声道。0-300ms 一记沉闷低鼓（150Hz 主频，仿佛战旗倒下），300-800ms 低音弦乐下行三音（E-D-C 或 G-F-Eb，约 -6dB），800-1300ms 加入远距离号角余音（500-800Hz 高架空通滤波模拟"战场远端"），1300-1500ms 平滑衰减。整体**沉重悲壮**，不要做成 game over 的绝望感（这只是单场失败）。要让玩家有"我会再战"而不是"我完了"的感受。参考 Total War 战败小通知 / Dark Souls 死亡的哀而不殇。
- **Prompt（English）**：
  > Battle defeat short stinger, 1.5s, mono. 0-300ms muted low drum (150Hz fundamental, like a banner falling), 300-800ms low strings descending triad (E-D-C or G-F-Eb, ~-6dB), 800-1300ms add distant horn tail (500-800Hz with high-pass simulating "far across battlefield"), 1300-1500ms smooth decay. **Heavy and somber** — NOT game-over despair (this is one lost battle). Player should feel "I'll fight again", not "I'm done". Reference: Total War defeat short notification / Dark Souls death — sad but not crushing.
- **参考关键词**：`total-war defeat short` / `descending strings sad` / `distant horn melancholy`

---

### SFX-7：`sfx_ui_pause.wav`

- **触发**：`EventBus.battle_paused`（玩家按 SPACE / 暂停按钮）
- **典型场景**：战斗中需要思考时玩家手动暂停
- **触发频率**：低（每场战斗 0-3 次）
- **时长**：0.15 秒
- **风格**：下行钝音 — "时间停下"的暗示
- **音色定位**：300-500Hz 短促"咚"，无尾音
- **音量目标**：-3 dB 相对 medium（只是确认输入，不抢注意力）
- **关键设计**：与 sfx_ui_resume 形成"开关组"。建议两个 SFX 用**同一个采样**，pause 是下行 pitch（往低走），resume 是上行 pitch（往高走）。
- **Prompt（中文）**：
  > 战斗暂停 UI 音效，0.15 秒，单声道。一个短促的"咚"（约 350Hz，下行 30Hz pitch slide 暗示"放下"），无尾音。整体克制，不要太响。**应当与 sfx_ui_resume 形成对称组**：用同一个采样源，pause 下行 pitch、resume 上行 pitch。参考 Civilization 暂停 / Frostpunk 时间停止的极简 UI 反馈。
- **Prompt（English）**：
  > Battle pause UI SFX, 0.15s, mono. One short "thud" (~350Hz with 30Hz downward pitch slide suggesting "set down"), no tail. Restrained, not loud. **Should pair symmetrically with sfx_ui_resume**: use the same sample source, pause descends in pitch, resume ascends. Reference: Civilization pause / Frostpunk time-stop minimal UI feedback.
- **参考关键词**：`civilization pause sound` / `time stop ui` / `dropping thud short`

---

### SFX-8：`sfx_ui_resume.wav`

- **触发**：`EventBus.battle_resumed`（玩家按 SPACE 恢复）
- **典型场景**：玩家暂停思考后继续战斗
- **触发频率**：低（与 pause 1:1 对应）
- **时长**：0.15 秒
- **风格**：上行明亮短音 — "时间恢复"的暗示
- **音色定位**：与 pause 同采样，上行 pitch slide
- **音量目标**：-3 dB 相对 medium（与 pause 等响度，**不要 resume 比 pause 响**，否则恢复时玩家会被吓一跳）
- **Prompt（中文）**：
  > 战斗恢复 UI 音效，0.15 秒，单声道。一个短促的"叮"（约 380Hz，上行 30Hz pitch slide 暗示"拿起"），无尾音。**与 sfx_ui_pause 完全对称**：用同一采样源，pause 下行、resume 上行。响度与 pause 完全一致（-3dB），不要更响。参考 Civilization 恢复 / Frostpunk 时间继续的极简 UI 反馈。
- **Prompt（English）**：
  > Battle resume UI SFX, 0.15s, mono. One short "ding" (~380Hz with 30Hz upward pitch slide suggesting "pick up"), no tail. **Perfectly symmetric with sfx_ui_pause**: same sample source, pause descends, resume ascends. Loudness identical to pause (-3dB), do NOT make it louder. Reference: Civilization resume / Frostpunk time-continue minimal UI feedback.
- **参考关键词**：`civilization unpause` / `time resume ui` / `lifting click short`

---

### SFX-9：`sfx_ui_speed_change.wav`

- **触发**：`EventBus.battle_speed_changed`（玩家按 1/2/3/4 键或 SpeedPanel 按钮）
- **典型场景**：玩家在 0.5×/1×/2×/4× 之间切档
- **触发频率**：低（每场战斗 0-5 次）
- **时长**：0.10 秒（**最短的一档** —— 只是确认 input registered）
- **风格**：极短中性 click — "嗒"
- **音色定位**：800-1200Hz 短促 click，无 pitch 倾向（避免与 pause/resume 的下行/上行混淆）
- **音量目标**：-3 dB（与 pause/resume 同等级）
- **关键设计**：**必须明显不同于 pause/resume**。如果 pause/resume 是"咚 / 叮"（钝音家族），speed_change 应该是"嗒"（清脆 click 家族）。否则玩家按速度键时会瞬间以为按了暂停产生困惑。
- **不需要为 4 个不同速度档位做 4 个不同声音** —— 玩家按键的视觉反馈（SpeedPanel 按钮高亮 + v0.0.13 SpeedLabel 颜色切换）已经告诉他切到了几倍速，SFX 只需要"我听到 click 了"的输入确认。
- **Prompt（中文）**：
  > 速度档位切换 UI click 音效，0.10 秒，单声道。一个清脆短促的"嗒"（约 900Hz，无 pitch slide，无尾音），类似机械键盘 cherry blue 的轻按。**必须明显不同于 sfx_ui_pause / sfx_ui_resume**（那两个是钝"咚/叮"，这个是脆"嗒"），避免玩家切速度时误以为暂停了。所有 4 档速度共享这一个声音（玩家按 0.5×/1×/2×/4× 都听到相同的 click）。参考 Stellaris 时间速度切换 click / 机械键盘按键。
- **Prompt（English）**：
  > Speed-change UI click SFX, 0.10s, mono. One crisp brief "click" (~900Hz, no pitch slide, no tail), like a mechanical keyboard Cherry Blue tap. **Must be clearly distinct from sfx_ui_pause / sfx_ui_resume** (those are blunt "thud/ding", this is crisp "click") to prevent player confusion when changing speed vs pausing. All 4 speed tiers share this single sound (0.5×/1×/2×/4× all play the same click). Reference: Stellaris time-speed change click / mechanical keyboard tap.
- **参考关键词**：`stellaris speed click` / `mechanical key tap` / `crisp ui click short`

---

## 3. 生成完成后操作步骤

### 3.1 文件放置

把 9 个 wav 文件按上面的精确文件名放到：

```
/Users/happyelements/game/audio/sfx/sfx_combat_hit_light.wav
/Users/happyelements/game/audio/sfx/sfx_combat_hit_medium.wav
/Users/happyelements/game/audio/sfx/sfx_combat_hit_heavy.wav
/Users/happyelements/game/audio/sfx/sfx_combat_unit_death.wav
/Users/happyelements/game/audio/sfx/sfx_battle_victory.wav
/Users/happyelements/game/audio/sfx/sfx_battle_defeat.wav
/Users/happyelements/game/audio/sfx/sfx_ui_pause.wav
/Users/happyelements/game/audio/sfx/sfx_ui_resume.wav
/Users/happyelements/game/audio/sfx/sfx_ui_speed_change.wav
```

### 3.2 触发 Godot import

放置完毕后让 Godot 生成 import metadata：

```bash
cd /Users/happyelements/game
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . --import
```

`audio/sfx/*.wav.import` 会被自动生成。

### 3.3 验证文件被识别

```bash
ls /Users/happyelements/game/audio/sfx/sfx_*.wav | wc -l
# 应输出 9
ls /Users/happyelements/game/audio/sfx/sfx_*.wav.import | wc -l
# 应输出 9
```

### 3.4 跑一场战斗试听

```bash
cd /Users/happyelements/game
/Applications/Godot.app/Contents/MacOS/Godot --path . res://scenes/test_battles/standard_5v5.tscn
```

期望听到：
- 单位接战 → light/medium hit 持续响（每秒 2-6 次轻击 + 1-3 次中击）
- Catapult 命中 → heavy hit 重低音"砰"
- 任意单位死 → unit_death 哼声 + 倒地
- 按 SPACE → pause "咚"，再按 → resume "叮"
- 按 2/3/4 切速度 → speed_change "嗒"
- 战斗结束 → 胜利或失败 stinger

### 3.5 跑集成验证脚本（可选）

```bash
/Applications/Godot.app/Contents/MacOS/Godot --headless --path . \
  --script tools/visual_qa/verify_sfx_routing.gd
```

会输出实际触发的 SFX 路径列表 + 节流后的 play_count。如果"Conductor saw events, total plays = 36"右下出现 5/9 个 X 标记，说明全链路工作（SFX 路径被路由 + 调用 AudioManager）。

### 3.6 同步状态回 audio-prompt-list.md

生成完毕后，建议把 `docs/audio-prompt-list.md` 第 3 节"战斗 SFX"中对应条目的状态从 `⏳` 改成 `✅`（这 9 个 v0.0.20 优先音频对应到 M5 全量清单的 SFX-COMBAT-001 / 011 / 013 / SFX-UI-001/002 / SFX-NOTIFY-001/002 / STINGER-001/002 等）。M5 阶段时知道这 9 个已经做完，跳过即可。

---

## 4. 单测会因为文件存在而改变行为吗？

**不会**。当前 31 个 SFX 单测（`tests/unit/test_battle_sfx_router.gd` + `tests/unit/test_battle_sfx_conductor.gd`）只断言**字符串路径**和**调用次数**，不实际加载 wav 文件。文件存在与否不影响测试通过。

唯一受影响的是**生产时**：AudioManager.play_sfx 在 `ResourceLoader.exists(path) == true` 时会真的播放（之前是 silent fail）。游戏第一次"会响"。

---

## 5. 如果某个 SFX 暂时跳过先做剩下的会怎样？

完全 OK。9 个 SFX 路径**互相独立**，单独缺哪个 AudioManager 单独 silent-fail，其他 SFX 正常播放。建议生成顺序（按"听到的总次数"和"玩家感知重要性"加权）：

1. `sfx_combat_hit_light.wav` —— 听得最多，必须先做
2. `sfx_combat_hit_medium.wav` —— 听得第二多
3. `sfx_combat_unit_death.wav` —— 没声音的话玩家不知道死了谁
4. `sfx_battle_victory.wav` —— 战斗结束没声音是最大的"游戏没声音"信号
5. `sfx_battle_defeat.wav` —— 同上
6. `sfx_combat_hit_heavy.wav` —— 重击的视觉已经有红色 36pt 大字 + camera shake，没声音也勉强 OK
7. `sfx_ui_pause.wav` / `sfx_ui_resume.wav` —— 必须配对生成
8. `sfx_ui_speed_change.wav` —— 优先级最低，没有也不影响核心战斗体验

---

## 6. 后续 polish 候选（不影响当前 9 个）

T133-B（已在 task-backlog T133 Notes 中提及）：把 unit_death 拆成友军 / 敌方两个声音。如果你做完 9 个还有时间，可以**额外**生成：

- `sfx_combat_unit_death_friendly.wav` —— 低沉、悲伤、男性"啊"短哼
- `sfx_combat_unit_death_enemy.wav` —— 短促、消解、烟雾散去 / 骨架碎裂感

但这两个**不要**放进 v0.0.20 当前批次，等 v0.0.21 T133-B 实装时再生成。否则放了 audio/sfx/ 但代码不引用，资源闲置。

---

> **重要**：本文档与 `docs/audio-prompt-list.md` 的关系是 **subset / hot-path**。M5 全量清单仍然是上架前完整体验的目标，本文档只解决"v0.0.20 接线已 ready 但听不到"的当下问题。9 个 wav 完成后，本文档失效，可以删除（或保留作为"v0.0.20 时段的音频 polish 历史记录"）。

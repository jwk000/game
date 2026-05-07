# 音频提示词收集清单（v1.0 上架前最终生成）

> **生成工具**：https://aivoice.happyelements.com/audio-create（你内部的 AI Voice 工具）
>
> **生成时机**：M5 商业化打磨阶段（W19-W22）一次性批量生成
>
> **维护规则**：开发过程中每遇到一个需要音频的场景，立即追加到本文档，包含：
> - 音频用途（什么场景触发）
> - 详细 Prompt（中英双语，便于不同模型）
> - 时长建议
> - 音量等级建议（对应 audio bus）
> - 期望参考风格（如有）
>
> **占位策略**：MVP 开发期间所有音频用静音占位，不影响功能验证。
>
> **🔥 v0.0.20 已提前接线**：v0.0.20 T133 (commit `80e561e`) 把 9 个战斗 SFX 从 EventBus 接到了 AudioManager.play_sfx，**接线 ready 等文件**。这 9 个的精确需求 + prompt 单独维护在 [`docs/audio-v020-priority-sfx.md`](audio-v020-priority-sfx.md)，**比本清单 M5 批次更早需要**。生成完毕后请把对应条目（SFX-COMBAT-001/011/013 + SFX-UI-001/002 + SFX-NOTIFY-001/002 等）状态改成 ✅ 同步过来。

---

## 1. 音频清单总览

| 类别 | 数量 | 优先级 | 备注 |
|---|---|---|---|
| BGM 背景音乐 | 3 首 | P0 | 主菜单 / 大本营 / 战斗 |
| 战斗 SFX | ~15 个 | P0 | 攻击 / 技能 / 死亡 / 暴击 |
| UI SFX | ~10 个 | P0 | 点击 / 翻页 / 错误 / 成功 |
| 大本营 SFX | ~8 个 | P1 | 建造 / 升级完成 / 资源采集 |
| 大地图 SFX | ~5 个 | P1 | 探索 / 资源点发现 / 行军 |
| 通知 SFX | ~5 个 | P1 | 战斗结算 / 任务完成 / 升级 |
| 胜负 Stinger | 4 个 | P0 | 胜利 / 失败 / 关键事件 |
| **合计** | **~50 个** | — | — |

---

## 2. BGM 背景音乐（3 首）

### BGM-001 主菜单 BGM
- **用途**：游戏主菜单 / Loading 界面循环播放
- **时长**：60-90 秒（无缝循环）
- **风格**：史诗、奇幻、稍带忧郁感的弦乐 + 圣咏
- **音量等级**：-12 dB（背景音）
- **Prompt（中文）**：
  > 史诗奇幻 RTS 游戏主菜单 BGM，60 秒循环。开场用低音弦乐铺底（约 -18dB），15 秒后加入小号悠扬旋律（暗示骑士与战争），30 秒高潮加入合唱团圣咏（人声 ah），45 秒回落到弦乐独奏，60 秒平滑回到开头无缝循环。整体风格类似魔兽争霸 III 人族主题、Total War: Warhammer。BPM 70-80，调性 D minor。
- **Prompt（英文）**：
  > Epic fantasy RTS main menu BGM, 60-second seamless loop. Opens with low strings (~-18dB), trumpet melody enters at 15s evoking knights and war, choir "ah" vocals join at 30s climax, returns to solo strings at 45s, smoothly loops back at 60s. Style similar to Warcraft III Human theme, Total War: Warhammer. BPM 70-80, D minor.
- **参考曲**：WC3 Human Theme / Total War Warhammer Empire Theme
- **状态**：⏳ 待生成

### BGM-002 大本营 BGM
- **用途**：大本营场景常驻播放（可循环）
- **时长**：90-120 秒
- **风格**：温暖、希望、村落感、轻松
- **音量等级**：-15 dB
- **Prompt（中文）**：
  > 中世纪奇幻王国大本营 BGM，90 秒循环。竖琴 + 木管为主，轻松愉悦氛围，仿佛村落清晨炊烟与匠人劳作。30 秒进入主旋律（小提琴），60 秒加入鼓点（轻快不激烈），90 秒回到竖琴独奏循环。整体类似 Anno 1800、Songs of Conquest 城建场景。BPM 90-100，调性 G major。
- **Prompt（英文）**：
  > Medieval fantasy kingdom base camp BGM, 90s loop. Harp + woodwinds main, warm hopeful village morning atmosphere. Main melody enters at 30s (violin), light percussion at 60s (gentle, not intense), returns to solo harp loop at 90s. Style: Anno 1800, Songs of Conquest building scene. BPM 90-100, G major.
- **状态**：⏳ 待生成

### BGM-003 战斗 BGM
- **用途**：战斗场景常驻播放
- **时长**：90-120 秒
- **风格**：紧张、激烈、英雄主义
- **音量等级**：-10 dB
- **Prompt（中文）**：
  > 史诗战斗 BGM，90 秒循环。开场低音鼓点 + 铜管短促音型（建立紧张感），20 秒主旋律（弦乐快速 16 分音），45 秒加入合唱团（战吼式短促人声），70 秒鼓点更密集进入高潮，90 秒平滑循环。整体类似 WC3 Human Battle Theme、Two Steps from Hell。BPM 130-150，调性 E minor。
- **Prompt（英文）**：
  > Epic battle BGM, 90s loop. Opens with low drums + brass staccato (tension), main melody at 20s (fast string 16ths), choir war chants at 45s, denser drums at 70s climax, smooth loop at 90s. Style: WC3 Human Battle Theme, Two Steps from Hell. BPM 130-150, E minor.
- **状态**：⏳ 待生成

---

## 3. 战斗 SFX（~15 个）

| ID | 用途 | 时长 | 风格 | 状态 |
|---|---|---|---|---|
| SFX-COMBAT-001 | 民兵剑近战命中（皮甲） | 0.3s | 沉闷砍击 + 铁器碰撞 | ⏳ |
| SFX-COMBAT-002 | 枪兵长枪刺中 | 0.4s | 锐利穿刺 + 木柄震动 | ⏳ |
| SFX-COMBAT-003 | 弓手箭矢飞行 | 0.5s | 嗖的破空声 | ⏳ |
| SFX-COMBAT-004 | 弓手箭矢命中 | 0.2s | 短促钝击 + 嵌入声 | ⏳ |
| SFX-COMBAT-005 | 骑士冲锋撞击 | 0.6s | 重型铁甲撞击 + 马蹄 | ⏳ |
| SFX-COMBAT-006 | 牧师治疗术释放 | 1.0s | 圣光升起 + 钟磬 | ⏳ |
| SFX-COMBAT-007 | 法师暴风雪 | 2.0s | 冰晶碎裂 + 风声呼啸 | ⏳ |
| SFX-COMBAT-008 | 法师水元素召唤 | 1.0s | 流水汇聚 + 低吼 | ⏳ |
| SFX-COMBAT-009 | 攻城车炮击 | 1.0s | 重型抛石 + 冲击波 | ⏳ |
| SFX-COMBAT-010 | 飞艇轰炸 | 0.8s | 机械嗡鸣 + 爆炸 | ⏳ |
| SFX-COMBAT-011 | 单位死亡（人形） | 0.5s | 痛苦闷哼 + 倒地 | ⏳ |
| SFX-COMBAT-012 | 单位死亡（亡灵） | 0.5s | 骨架碎裂 + 烟雾消散 | ⏳ |
| SFX-COMBAT-013 | 暴击（玩家方） | 0.3s | 清脆金属高音 + 短促轰隆 | ⏳ |
| SFX-COMBAT-014 | 受击（玩家方） | 0.2s | 钝击 + 屏幕震屏暗示 | ⏳ |
| SFX-COMBAT-015 | 圣骑士神圣冲锋 | 1.5s | 圣光爆发 + 鼓点 | ⏳ |

**示例 Prompt（SFX-COMBAT-001）**：
> 中世纪近战剑砍击皮甲音效，0.3 秒。前 0.05 秒铁剑出鞘的高频金属摩擦，0.05-0.15 秒重物砍击皮革的沉闷"啪"声，0.15-0.3 秒衰减残响（轻微金属余震）。风格类似 Mount & Blade、For Honor。低音突出（80-200Hz），不要过亮，整体偏暗沉真实感。

---

## 4. UI SFX（~10 个）

| ID | 用途 | 时长 | 风格 | 状态 |
|---|---|---|---|---|
| SFX-UI-001 | 按钮点击（普通） | 0.1s | 木质轻敲 / 羊皮纸翻页 | ⏳ |
| SFX-UI-002 | 按钮点击（重要 - 出征/确认）| 0.2s | 金属盾扣击 + 短铃 | ⏳ |
| SFX-UI-003 | 翻页 / 切换菜单 | 0.3s | 羊皮纸翻动 | ⏳ |
| SFX-UI-004 | 错误提示（资源不足/操作失败）| 0.4s | 低音"嗡"+ 警示金属碰撞 | ⏳ |
| SFX-UI-005 | 成功提示（购买/升级完成）| 0.6s | 上升 5 度音阶钟磬 | ⏳ |
| SFX-UI-006 | 资源获得（金币）| 0.3s | 多枚金币碰撞坠落 | ⏳ |
| SFX-UI-007 | 资源获得（木材）| 0.3s | 木板叠放 | ⏳ |
| SFX-UI-008 | 弹窗打开 | 0.2s | 卷轴展开 | ⏳ |
| SFX-UI-009 | 弹窗关闭 | 0.2s | 卷轴卷起 | ⏳ |
| SFX-UI-010 | 通知滑入 | 0.3s | 钟磬清脆一击 | ⏳ |

---

## 5. 大本营 SFX（~8 个）

| ID | 用途 | 时长 | 风格 | 状态 |
|---|---|---|---|---|
| SFX-BASE-001 | 建造开始（破土动工）| 1.0s | 锄头敲击 + 地面震动 | ⏳ |
| SFX-BASE-002 | 建造完成 | 1.5s | 钟磬高音 + 短促合唱 | ⏳ |
| SFX-BASE-003 | 升级完成 | 2.0s | 钟磬上升音阶 + 圣光 | ⏳ |
| SFX-BASE-004 | 兵种生产完成 | 0.8s | 短促号角 + 脚步集结 | ⏳ |
| SFX-BASE-005 | 科技研究完成 | 2.5s | 魔法书翻动 + 神秘音 | ⏳ |
| SFX-BASE-006 | 资源点采集（金矿）| 0.5s | 镐头敲击金属矿 | ⏳ |
| SFX-BASE-007 | 资源点采集（伐木）| 0.5s | 斧头砍木 | ⏳ |
| SFX-BASE-008 | 商店购买 | 0.4s | 金币交易 + 钟磬 | ⏳ |

---

## 6. 大地图 SFX（~5 个）

| ID | 用途 | 时长 | 风格 | 状态 |
|---|---|---|---|---|
| SFX-MAP-001 | 队伍行军（脚步循环）| 1.0s loop | 多人脚步 + 铠甲铁器声 | ⏳ |
| SFX-MAP-002 | 探索新区域（迷雾揭开）| 1.5s | 风声 + 神秘弦乐音符 | ⏳ |
| SFX-MAP-003 | 资源点发现 | 1.0s | 钟磬叮咚 + 短促合唱 | ⏳ |
| SFX-MAP-004 | 敌人遭遇 | 1.5s | 低音"咚"+ 铜管警示 | ⏳ |
| SFX-MAP-005 | 队伍到达目标 | 0.8s | 号角短鸣 | ⏳ |

---

## 7. 通知 SFX（~5 个）

| ID | 用途 | 时长 | 风格 | 状态 |
|---|---|---|---|---|
| SFX-NOTIFY-001 | 战斗胜利（轻量通知，多线作战）| 1.0s | 上升铜管 3 音 + 钟磬 | ⏳ |
| SFX-NOTIFY-002 | 战斗失败（轻量通知）| 1.0s | 下降铜管 3 音 + 鼓点 | ⏳ |
| SFX-NOTIFY-003 | 任务完成 | 1.5s | 圣咏 + 钟磬 | ⏳ |
| SFX-NOTIFY-004 | 英雄升级 | 1.5s | 圣光升起 + 短促合唱 | ⏳ |
| SFX-NOTIFY-005 | 英雄学到新技能 | 1.5s | 魔法书翻 + 闪光 | ⏳ |

---

## 8. 胜负 Stinger（4 个）

| ID | 用途 | 时长 | 风格 | 状态 |
|---|---|---|---|---|
| STINGER-001 | 战役关卡胜利（结算页）| 4-5s | 完整 4 小节铜管胜利主题 + 合唱 | ⏳ |
| STINGER-002 | 战役关卡失败（结算页）| 3-4s | 低音弦乐悲伤 + 鼓点 | ⏳ |
| STINGER-003 | 大本营被毁 / Game Over | 5-6s | 完整悲怆主题 | ⏳ |
| STINGER-004 | 解锁新种族 / 完成战役 | 6-8s | 史诗合唱团 + 完整管弦 | ⏳ |

---

## 9. 配音 / 语音（v1.0 不做，v1.x 后追加）

> MVP 不做角色配音。所有剧情用文字 + 立绘表现。
>
> 关键节点用"氛围音"代替：
> - 英雄登场：短促英语呐喊（如"For the Iron Pact!"）
> - 单位被选中：简短哼声（"Yes, my lord."）
>
> 这些 v1.x 阶段补充。

---

## 10. 生成工作流（M5 阶段执行）

### Step 1：你（监理）一次性导出本清单
```bash
# M5 W19 第一天
cat /Users/happyelements/game/docs/audio-prompt-list.md > /tmp/audio-batch.md
```

### Step 2：登录 https://aivoice.happyelements.com/audio-create

### Step 3：按类别批量生成
推荐顺序（重要的先做）：
1. 3 BGM（先做 1 首试听确认风格）
2. 战斗 SFX 15 个
3. UI SFX 10 个
4. 胜负 Stinger 4 个
5. 大本营 / 大地图 / 通知 SFX 18 个

### Step 4：命名规范
- BGM：`bgm_main_menu.ogg` / `bgm_base.ogg` / `bgm_battle.ogg`
- SFX：`sfx_<category>_<id>_<short_name>.wav`
- 例：`sfx_combat_001_militia_sword_hit.wav`

### Step 5：导入 Godot
- 放置到 `audio/bgm/` 或 `audio/sfx/`
- 在 Godot 中配置 import 设置（loop=true for BGM）
- 替换现有的 `_silent_placeholder.ogg`

### Step 6：音量调试
- 在 Godot AudioServer 配置 3 个 bus：`Master / BGM / SFX`
- 默认音量：BGM -15dB / SFX -10dB / Master 0dB

---

## 11. 占位音频策略（开发期间）

### 占位资源
- BGM：使用 [Kevin MacLeod Filmmusic.io](https://incompetech.com/) 免费 CC-BY 音乐占位
- SFX：使用 [freesound.org](https://freesound.org/) CC0 音效占位
- 极简方案：用静音 .ogg 占位（M0 阶段）

### 占位音频文件清单（开发期间需手工准备）
- `audio/bgm/_silent_60s.ogg` (静音 60 秒)
- `audio/bgm/_silent_90s.ogg` (静音 90 秒)
- `audio/sfx/_silent_short.wav` (静音 0.5 秒)

> 当 Godot 报"找不到音频"时，回退到静音文件即可，不影响功能开发。

---

## 12. 验收标准（M5 阶段）

- [ ] 50 个音频全部生成完成并放入 `audio/` 目录
- [ ] 每个音频在 Godot 中可正常加载播放
- [ ] BGM 在 Android 真机上无爆音、无卡顿
- [ ] BGM 循环点无明显接缝
- [ ] 战斗 SFX 同时播放 5+ 不爆音、不丢失
- [ ] 整体音量经 3 名玩家盲测确认舒适

---

> **重要原则**：开发期间**不要花时间纠结音频**。每遇到需要音频的场景就在本文档追加 prompt，最后阶段一次性批量生成。
>
> 这是 1 人 + AI 模式下最高效的音频策略。

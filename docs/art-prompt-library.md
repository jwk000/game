# AI 美术 Prompt 库 + 基准参考图协议

> **生成工具**：animal-mediakit（authn 后台 token 必须有效）
>
> **核心问题**：纯文生图模型在多张图之间难以保证角色/风格一致性。
>
> **解决方案**：**基准参考图协议**（Reference-First Workflow）
>
> 1. 每个角色/建筑先生成 1 张"基准参考图"（standard reference）
> 2. 后续所有相关图（不同动作、不同角度、不同帧）都以基准图为 `--ref-image` 参数派生
> 3. 风格规范全局统一（在每个 prompt 头部加同一段 style preamble）

---

## 1. 全局风格规范（每个 prompt 必须包含）

### 1.1 像素风格 Preamble（中文）

```
2D 像素艺术（pixel art）风格，32-bit retro game style，色板 32 色限制，
干净的像素轮廓，1-2 像素描边，无抗锯齿（no anti-aliasing），
俯视角 45° 等距（top-down isometric 45°），白色或透明背景。
风格参考：Stardew Valley、Songs of Conquest、Tiny Rogues。
```

### 1.2 像素风格 Preamble (English)

```
2D pixel art style, 32-bit retro game aesthetic, 32-color palette limit,
clean pixel outlines, 1-2px stroke, no anti-aliasing,
top-down isometric 45° view, white or transparent background.
Style reference: Stardew Valley, Songs of Conquest, Tiny Rogues.
```

### 1.3 三族风格关键词

| 种族 | 关键词（中） | 关键词（英） | 主色调 |
|---|---|---|---|
| 铁誓人族 | 钢铁、骑士、十字盾、王国蓝、银白 | steel, knight, cross-shield, royal blue, silver-white | #2C3E50 + #C0C0C0 + #4A90E2 |
| 狂啸兽族 | 兽皮、狼牙、深绿、暗红血纹、骨饰 | hide armor, fang, deep green, blood crimson, bone | #2D5016 + #8B0000 + #654321 |
| 腐影亡灵 | 紫黑、骸骨、瘟疫绿、紫雾、破布 | purple-black, skeleton, plague green, purple mist, tattered cloth | #4A148C + #1B5E20 + #424242 |

> v1.0 MVP 只做铁誓人族，兽族 / 亡灵族 v1.x 追加。

---

## 2. 基准参考图协议（Reference-First Workflow）

### 2.1 每个新角色 / 建筑的标准流程

```
┌─────────────────────────────────────┐
│ Step 1: 生成 1 张"基准参考图"          │
│ - 标准姿势：站立正面，中性表情          │
│ - 标准光照：左上 45° 单一光源          │
│ - 透明 PNG 背景                      │
│ - 保存到 art/_references/{type}/...   │
└──────────────┬──────────────────────┘
               │
               ▼
┌─────────────────────────────────────┐
│ Step 2: 生成 4 个动作（基于基准图）    │
│ - 站立呼吸帧 (idle)                   │
│ - 移动帧 (walk)                       │
│ - 攻击帧 (attack)                     │
│ - 死亡帧 (death)                      │
│ - 全部用 --ref-image 引用基准图        │
└──────────────┬──────────────────────┘
               │
               ▼
┌─────────────────────────────────────┐
│ Step 3: 验收（你监理审核）             │
│ - 4 个动作和基准图视觉一致？           │
│ - 风格统一？                          │
│ - 不一致 → 重新生成                   │
│ - 一致  → 保留并归档                  │
└─────────────────────────────────────┘
```

### 2.2 命令模板（截至 v0.0.3 已验证）

> **模型选择**：`gemini/gemini-3.1-flash-image-preview` （免费层、稳定可用）。
> 历史背景：项目最初计划用 `openai/gpt-image-2`，但 animal-gateway 上该模型无健康部署，
> 用户已授权切换到 gemini。T103.1（8 张参考图）+ T103.2（80 张动作帧）均用此模型。
>
> **Edit 端点已知问题**（截至 v0.0.3）：`animal-mediakit generate edit` 对所有 gemini
> 变体均返回 HTTP 500（gateway 上游 bug）。在 fix 之前，**所有"基于参考图派生"
> 的工作流必须改为 generate image + 风格描述法**：
>
> 1. 用 `animal-mediakit analyze` 让 vision 模型读基准图、提取角色描述（盔甲色、武器、坐骑等）
> 2. 把这段描述拼进 prompt，每张派生图都包含同一段描述（保证角色一致性）
> 3. 仍然必须强制白底 → imagemagick 后处理转 alpha + trim
>
> 这个 workaround 已经在 `scripts/gen_human_anim_frames.py` 中固化，可参考。

```bash
# Step 1: 生成基准参考图（gemini，纯文生图）
animal-mediakit generate image \
  "$STYLE_PREAMBLE_PIXEL_HUMAN, 民兵 (militia), 站立正面, 中性表情, 左上 45° 单一光源, 白色背景" \
  --model gemini/gemini-3.1-flash-image-preview \
  -o /Users/happyelements/game/art/_references/units/militia_ref_v1.png

# Step 2a: 让 vision 提取参考图的角色描述（用于后续派生）
animal-mediakit analyze \
  /Users/happyelements/game/art/_references/units/militia_ref_v1.png \
  --prompt "Describe this character in detail: armor color, weapon type, helmet, mount if any. 2-3 short sentences in English."

# Step 2b: 用提取出的描述生成派生帧（每张派生图都拼上同一段角色描述）
CHAR_DESC="A young squire in light leather armor with a steel helmet, holding a single-handed sword and small round shield..."
animal-mediakit generate image \
  "$STYLE_PREAMBLE_PIXEL_HUMAN, $CHAR_DESC, walking pose mid-stride right leg forward sword in motion, plain white background" \
  --model gemini/gemini-3.1-flash-image-preview \
  -o /Users/happyelements/game/art/units/human/militia_walk_0.png

# Step 3: 后处理（白底 → alpha + 裁剪到角色边界）
magick \
  /Users/happyelements/game/art/units/human/militia_walk_0.png \
  -fuzz 8% -transparent white -trim +repage \
  /Users/happyelements/game/art/units/human/militia_walk_0.png

# Step 4: 视觉 QA（gemini-2.5-flash 评分）
animal-mediakit analyze \
  /Users/happyelements/game/art/units/human/militia_walk_0.png \
  --prompt "Score 1-5: (a) does this match the reference character? (b) is the action pose correct? (c) is background clean? Return JSON {character_match, pose_match, background_clean, overall}."
```

#### 当 generate edit 修复后的回退方案

```bash
# 注意：截至 v0.0.3 此命令仍 500，记录在此供 gateway 修复后启用
animal-mediakit generate edit \
  /Users/happyelements/game/art/_references/units/militia_ref_v1.png \
  --prompt "Same character, walking pose, right leg forward, sword in motion, transparent background" \
  --model gemini/gemini-3.1-flash-image-preview \
  -o /Users/happyelements/game/art/units/human/militia_walk_0.png
```

### 2.3 文件命名规范

| 类型 | 命名 | 示例 |
|---|---|---|
| 基准参考图 | `{name}_ref_v{N}.png` | `militia_ref_v1.png` |
| 角色动作 | `{name}_{action}.png` | `militia_idle.png` / `militia_walk.png` / `militia_attack.png` / `militia_death.png` |
| 角色帧序列（如需多帧）| `{name}_{action}_{frame}.png` | `militia_walk_0.png` ~ `militia_walk_3.png` |
| 建筑阶段 | `{name}_stage{N}.png` | `barracks_stage1.png` (建造中) / `_stage2.png` (正常) / `_stage3.png` (升级后) |
| UI 图标 | `icon_{category}_{name}.png` | `icon_resource_gold.png` / `icon_skill_heal.png` |

---

## 3. 单位 Prompt 库（铁誓人族 8 兵种 + 2 英雄）

> 所有 prompt 都必须以 `STYLE_PREAMBLE_PIXEL_HUMAN` 开头。
>
> `STYLE_PREAMBLE_PIXEL_HUMAN` =
> ```
> 2D pixel art, 32-bit retro game, 32-color palette, 1-2px outline, no anti-aliasing,
> top-down isometric 45° view, transparent background, single 45° upper-left light source.
> Iron Pact Human Kingdom style: steel armor, royal blue cloth, silver-white highlights,
> medieval knight aesthetic, clean cute proportion (3-4 head heights), 32x32 sprite size.
> ```

### 3.1 民兵 (Militia)
```
[STYLE_PREAMBLE_PIXEL_HUMAN]
Iron Pact human militia, basic peasant soldier, leather cap, simple iron sword,
brown leather tunic, blue patched cloth, sturdy boots, slightly worried expression.
Front-facing standing pose, neutral expression. 32x32 sprite.
```

### 3.2 枪兵 (Spearman)
```
[STYLE_PREAMBLE_PIXEL_HUMAN]
Iron Pact human spearman, formation infantry, kettle helmet, long pike (1.5 body height),
chainmail vest over blue tabard, cross-shield on left arm.
Front-facing standing pose, disciplined expression. 32x32 sprite.
```

### 3.3 弓手 (Archer)
```
[STYLE_PREAMBLE_PIXEL_HUMAN]
Iron Pact human archer, ranged unit, hooded leather armor, longbow in hand,
quiver on back, brown leather boots, alert expression.
Front-facing standing pose, bow held at side. 32x32 sprite.
```

### 3.4 骑士 (Knight)
```
[STYLE_PREAMBLE_PIXEL_HUMAN]
Iron Pact human knight, heavy cavalry, full plate armor in silver-steel,
royal blue cape, large kite shield with cross emblem, longsword,
on horseback (warhorse with blue caparison). Slightly menacing posture.
Front-facing standing pose. 48x48 sprite (larger than infantry).
```

### 3.5 牧师 (Priest)
```
[STYLE_PREAMBLE_PIXEL_HUMAN]
Iron Pact human priest, support healer, white robes with gold trim,
silver chain with cross pendant, wooden staff with glowing crystal top,
serene expression, soft golden glow around hands.
Front-facing standing pose. 32x32 sprite.
```

### 3.6 法师 (Mage)
```
[STYLE_PREAMBLE_PIXEL_HUMAN]
Iron Pact human mage, ranged spellcaster, royal blue robes with silver runes,
pointed wizard hat, ornate staff with floating blue crystal,
arcane sparkles around hands, intelligent thoughtful expression.
Front-facing standing pose. 32x32 sprite.
```

### 3.7 攻城车 (Siege Engine)
```
[STYLE_PREAMBLE_PIXEL_HUMAN]
Iron Pact mechanical siege engine, wooden ballista on wheels,
iron-reinforced frame, steel bolts loaded, crank mechanism visible,
royal blue banner attached to frame.
Side view 3/4 angle. 64x48 sprite.
```

### 3.8 飞艇 (Airship)
```
[STYLE_PREAMBLE_PIXEL_HUMAN]
Iron Pact mechanical airship, small single-seat zeppelin,
wooden gondola with brass details, blue silk balloon with kingdom emblem,
small steam engine with smoke trails, propeller at rear.
Side view 3/4 angle. 64x48 sprite.
```

### 3.9 圣骑士 (Paladin) - 英雄
```
[STYLE_PREAMBLE_PIXEL_HUMAN]
Iron Pact human Paladin hero, holy warrior, gleaming gold-trimmed plate armor,
white tabard with large cross emblem, two-handed warhammer with golden glow,
white feathered helmet, holy aura around character (subtle yellow glow),
heroic confident pose. Distinct silhouette to read at small size.
Front-facing standing pose. 48x48 sprite (larger than common units).
```

### 3.10 大法师 (Archmage) - 英雄
```
[STYLE_PREAMBLE_PIXEL_HUMAN]
Iron Pact human Archmage hero, master spellcaster, deep royal blue robes
with silver star embroidery, long white beard, tall pointed wizard hat with stars,
ornate magical staff topped with rotating crystals (blue and white sparkles),
floating slightly above ground, arcane sigils orbiting around feet,
wise and powerful expression. Distinct silhouette.
Front-facing pose. 48x48 sprite.
```

---

## 4. 建筑 Prompt 库（15 建筑 × 3 阶 = 45 帧）

### 4.1 建筑 STYLE PREAMBLE

```
2D pixel art, 32-bit retro game, top-down isometric 45° view, 64x64 sprite (or 96x96 for large buildings),
Iron Pact Human Kingdom medieval architecture: stone foundation, wooden timber framing,
slate gray roofs, royal blue accents, silver-white trim, kingdom flags on top.
Clean pixel outlines, 32-color palette, dynamic shadows, single 45° upper-left light source.
```

### 4.2 大本营（主基地）3 阶

#### Stage 1 - 木质城堡（初级）
```
[STYLE_PREAMBLE_PIXEL_BUILDING]
Iron Pact main castle stage 1: small wooden palisade fort, 2 timber watchtowers,
single wooden gate with iron banding, blue Iron Pact flag flying on tallest tower,
small inner courtyard visible. Modest, frontier village vibe. 96x96 sprite.
```

#### Stage 2 - 石质堡垒（中级）
```
[STYLE_PREAMBLE_PIXEL_BUILDING]
Iron Pact main castle stage 2: stone-and-timber fortress, 4 stone watchtowers,
reinforced stone gate with portcullis, multiple Iron Pact banners,
larger inner courtyard with training ground visible. Established military outpost. 128x128 sprite.
```

#### Stage 3 - 王国之心（顶级）
```
[STYLE_PREAMBLE_PIXEL_BUILDING]
Iron Pact main castle stage 3: grand royal citadel, 6 tall stone towers with gold-trimmed roofs,
massive double iron gates with cross emblem, stained glass windows visible,
multiple banners, fountain in inner courtyard, paved stone roads.
Imperial capital majesty. 160x160 sprite.
```

### 4.3 兵营 (Barracks) 3 阶

#### Stage 1
```
[STYLE_PREAMBLE_PIXEL_BUILDING]
Iron Pact barracks stage 1: simple wooden longhouse, thatched roof,
training dummies visible outside, racks of basic weapons (swords, spears),
single Iron Pact banner. Modest outpost. 64x64 sprite.
```

#### Stage 2
```
[STYLE_PREAMBLE_PIXEL_BUILDING]
Iron Pact barracks stage 2: stone-walled barracks with timber roof,
weapon racks with armor stands, sparring ring visible, two banners.
Active military training facility. 80x80 sprite.
```

#### Stage 3
```
[STYLE_PREAMBLE_PIXEL_BUILDING]
Iron Pact barracks stage 3: grand military academy, multi-story stone building,
forge attached, full armor displays, knight standards on display,
elite training grounds. Premier knight training facility. 96x96 sprite.
```

### 4.4 其他建筑（按 03-base/README.md 列表）

> 待开发时按需追加完整 prompt。先列名称：

| 建筑 | 中文 | 大小 | 特征 |
|---|---|---|---|
| Lumber Mill | 伐木场 | 64x64 | 锯木堆 + 水车 |
| Mine | 金矿 | 64x64 | 矿洞入口 + 矿车轨道 |
| Farm | 农场 | 64x64 | 麦田 + 风车 |
| Granary | 粮仓 | 64x64 | 圆顶谷仓 + 麦袋堆 |
| Smithy | 铁匠铺 | 64x64 | 炉火 + 砧板 + 烟囱 |
| Stables | 马厩 | 80x80 | 木栅栏 + 马匹 |
| Church | 教堂 | 80x80 | 尖顶 + 十字架 + 彩窗 |
| Mage Tower | 法师塔 | 96x96 | 圆顶塔 + 浮空魔法球 |
| Workshop | 工坊 | 80x80 | 齿轮 + 蒸汽烟囱 |
| Airship Dock | 飞艇坞 | 96x96 | 高架平台 + 系泊塔 |
| Watchtower | 哨塔 | 48x48 | 木质塔 + 弓手 |
| Wall | 城墙 | 32x64 | 石砌齿垛 + 旗帜 |
| Market | 市场 | 64x64 | 摊位 + 商贾 + 货架 |

### 4.5 资源点（野外）

| 资源点 | Prompt 关键词 |
|---|---|
| 金矿 | open mine pit, gold flecks, wooden support beams |
| 伐木点 | small clearing, tree stumps, axe stuck in log |
| 农田 | wheat fields, scarecrow, peasant figures |
| 魔法水晶 | floating glowing blue crystals, mystical aura |
| 古遗迹 | ancient stone ruins, runes, vines |

---

## 5. 战斗特效 (VFX) Prompt 库

### 5.1 VFX STYLE PREAMBLE

```
2D pixel art VFX, 32-bit retro game, transparent background,
4-frame animation sequence (will be split into separate PNGs),
high contrast, vivid colors, clear silhouette readable at small size.
```

### 5.2 核心特效列表

| ID | 特效 | Prompt 关键词 | 帧数 |
|---|---|---|---|
| VFX-001 | 普通攻击命中 | small impact spark, white-yellow flash | 4 frames |
| VFX-002 | 暴击命中 | large red-orange explosion, screen flash hint | 6 frames |
| VFX-003 | 治疗术 | rising golden cross, holy sparkles | 8 frames |
| VFX-004 | 暴风雪 | swirling blue ice particles, snow burst | 12 frames loop |
| VFX-005 | 火球术 | red-orange fireball with trail, explosion on impact | 6 frames + 4 explosion |
| VFX-006 | 神圣冲锋 | golden light beam, holy explosion | 8 frames |
| VFX-007 | 召唤水元素 | water column rising, blue aura | 8 frames |
| VFX-008 | 单位死亡（人形）| short red mist + falling soul wisp | 6 frames |
| VFX-009 | 升级光环 | rising golden particles ring | 8 frames loop |
| VFX-010 | Buff 增益光环 | soft circular glow under unit | 4 frames loop |

---

## 6. UI 图标 Prompt 库

### 6.1 资源图标（5 个）

```
[STYLE_PREAMBLE_PIXEL_UI]
Pixel art game UI icon, 32x32, transparent background,
{资源名}: gold coin pile (gold), wooden logs (wood), wheat sheaves (food),
glowing blue crystal (mana), purple gem (special).
Clean pixel outline, suitable for HUD display.
```

### 6.2 技能图标（30+ 个）

按 06-combat-skills/README.md 列表生成。每个图标 64x64：

| 类别 | 风格关键词 |
|---|---|
| 物理技能 | 武器图形 + 红色调 |
| 法术技能 | 元素图形 + 蓝/紫色调 |
| 治疗技能 | 十字 / 圣光 + 金色 |
| 增益技能 | 上升箭头 + 绿色 |
| 减益技能 | 下降箭头 + 紫黑 |

### 6.3 装备图标（30 件）

```
[STYLE_PREAMBLE_PIXEL_UI]
Pixel art equipment icon, 64x64, transparent background, square frame border,
{装备类型}: sword/shield/helmet/armor/boots/ring/amulet,
rarity color: white(common) / green(uncommon) / blue(rare) / purple(epic),
clear silhouette suitable for inventory display.
```

---

## 7. 大地图地形 Tile Prompt 库

```
[STYLE_PREAMBLE_PIXEL_TILE]
Pixel art hex tile, 64x64, 32-color palette, seamless tileable,
top-down view, {地形}:
- grass: green meadow with subtle tufts
- forest: dense pine trees, dark green
- mountain: rocky gray peaks with snow caps
- water: blue lake with white wave highlights
- desert: yellow sand with scattered cacti
- ruins: gray stone ruins, dark moss
- fog: gray-purple mystical fog (for fog of war state)
- bright_grass: lit area for visible territory
```

---

## 8. 启动后立即生成的 Tier 1 资源（M0-M1 占位）

> 等 animal-mediakit token 重新登录后第一批生成。

### 优先级 P0（M0 立项必需）
- [ ] App icon 1 张（512x512）→ `art/_references/app_icon_v1.png`
- [ ] 主菜单背景图 1 张（1920x1080）→ `art/_references/main_menu_bg_v1.png`
- [ ] 民兵基准参考图 → `art/_references/units/militia_ref_v1.png`
- [ ] 大本营 stage 2 基准图 → `art/_references/buildings/main_castle_s2_v1.png`

### 优先级 P1（M1 战斗 Vertical Slice 必需）
- [ ] 8 兵种基准图 + 4 动作 = 40 张
- [ ] 2 英雄基准图 + 4 动作 = 10 张
- [ ] 10 个核心特效（VFX-001 ~ VFX-010）
- [ ] HUD 图标包（资源 5 + 技能 ~10）

### 优先级 P2（M2 大本营必需）
- [ ] 15 建筑 × 3 阶 = 45 张
- [ ] 商店道具图标 20 张

### 优先级 P3（M3 大地图必需）
- [ ] 8 种地形 hex tile
- [ ] 5 类资源点图标
- [ ] 大地图 UI 图标

---

## 9. 验收标准

每个生成的资产必须满足：

- [ ] **风格统一**：和已有资产视觉一致（你监理目测）
- [ ] **背景透明**：单位/建筑必须透明背景（PNG 32-bit）
- [ ] **像素清晰**：放大到 4x 仍然清晰（无抗锯齿模糊）
- [ ] **轮廓清晰**：在 32x32 缩略图下能识别
- [ ] **色板限制**：不超过 32 种颜色（用 GIMP/Aseprite 检查）
- [ ] **命名规范**：按 §2.3 命名规则
- [ ] **归档**：基准图 → `art/_references/`，工作图 → `art/{type}/`

如不达标 → **重新生成**（用更具体的 prompt + 调整 seed）。

---

## 10. 调试技巧（生成失败时）

### 问题：风格不统一
- 截至 v0.0.3 默认模型为 `gemini/gemini-3.1-flash-image-preview`（项目唯一可用图像生成模型）
- 在 prompt 末尾加 `Match the exact style and colors of the reference image strictly.`
- 用 vision (`animal-mediakit analyze`) 先把基准图描述提取出来，再拼进 prompt
- `generate edit` 端点截至 v0.0.3 仍 500，gateway 修复后再切回 reference-input 工作流

### 问题：背景不透明
- gemini 不支持 `--background transparent`（无视该参数，仍出 RGB JPEG/PNG）
- 唯一可靠方法：prompt 强制 "plain white background"，imagemagick 后处理：
  `magick INPUT -fuzz 8% -transparent white -trim +repage OUTPUT`
- 如果角色本身有白色（如银甲），fuzz 调小到 3%，并在生成时强调 "off-white #f0f0f0 background"

### 问题：尺寸不对
- 在 prompt 中明确写 `32x32 sprite size, no margins, no padding`
- 用 `--size` 参数（如 `--size 1024x1024`），后期用 `image resize` 缩放到目标尺寸

### 问题：像素感不足（太"平滑"）
- 加关键词 `chunky pixels, hard edges, no anti-aliasing, retro 32-bit`
- 后期用 GIMP "Pixelate" 滤镜强制像素化

### 问题：一致性不足（多张图角色不同）
- 必须用 `generate edit` + 基准图
- 同一 character 用相同 `--seed` 数字
- prompt 中明确 `same character as reference image, exact same outfit and proportions`

---

## 11. AI 美术工作流总结

```
开发开始
    │
    ▼
读取本文档 §3-§7（找到当前任务的 prompt）
    │
    ▼
生成基准参考图（如未生成）
    │
    ▼
监理（你）审核基准图 → 通过/否决
    │
    ▼
基于基准图生成派生资产（动作/帧/角度变体）
    │
    ▼
监理（你）批量审核 → 不达标的重新生成
    │
    ▼
归档到 art/{type}/ + 更新本文档进度
    │
    ▼
导入 Godot + 配置 import 设置
    │
    ▼
完成
```

> **铁律**：永远先生成基准图 → 再生成派生图。
> **禁忌**：不要每张图都从头 prompt，会导致风格漂移。

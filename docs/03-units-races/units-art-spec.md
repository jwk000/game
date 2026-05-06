# 03 - 兵种美术规格 / Units Art Spec

> **本文档目的**：把 `README.md` 里的兵种数值/技能定义，落到**可生成的美术规格**上。
>
> **与 README.md 的关系**：
> - `README.md` 答"这个兵种是谁、强不强、能打谁"
> - 本文档答"这个兵种长什么样、什么颜色、什么动作、用什么图层、英雄怎么和普通兵区分"
>
> **服务对象**：v0.0.6 SkeletalUnitRig（自研伪骨骼动画）的素材生成 prompt 编写者（AI 或人类）。

---

## 0. 关键设计原则

### 0.1 技术约束（决定美术下限）

| 约束 | 数值 | 来源 |
|---|---|---|
| 单位站立尺寸 | 128×160 px（普通兵）/ 192×240 px（英雄） | 现 hex 138×160px（tile_size=80），普通兵约 80% 占地、英雄"高出半头" |
| 图层数 | 6 层（普通兵）/ 8 层（英雄） | 见 §2 |
| 输出格式 | PNG with alpha，**真透明背景**（v0.0.4 reference 用了白底，不可复用） | SkeletalUnitRig 需要 alpha 通道 |
| 单图层风格 | 干净轮廓、2-3px 描边、卡通比例（3 头身），俯视 45° | 同 v0.0.4 但**部件分离** |
| 帧率 / 节奏 | idle 4fps（不变）/ walk 8fps（不变）/ **attack 6fps（v0.0.4 是 12fps，本版减半）** | 用户验收反馈"动作太快看不清" |

### 0.2 美术风格指纹

铁誓人族 = **王国蓝 #4A90E2 + 银白 #C0C0C0 + 钢铁灰 #2C3E50 + 暖光金 #F5C842（仅英雄/精英）**

普通兵 vs 英雄的视觉分级（关键）：

| 维度 | 普通兵 | 精英（H5/H7/H8）| 英雄（圣银公爵/雷霆法师）|
|---|---|---|---|
| 身高 | 128×160 | 144×180 | **192×240** |
| 描边 | 2px 黑灰 | 2px 黑灰 | **3px + 内描金** |
| 装饰层 | 无 | 披风 / 缰绳 | **披风 + 光环 + 武器闪光** |
| 色彩 | 王国蓝 + 银 | + 钢蓝渐变 | **+ 金色高光、宝石点缀** |
| 武器 | 单色金属 | 金属 + 蓝织带 | **金属 + 浮雕纹章 + 微光** |
| 动画 | 标准曲线 | 标准曲线 | **更长 windup + 更夸张的 idle bob** |
| 死亡动画 | 单帧倒地 | 多帧倒地 + 装备掉落 | **慢速倒地 + 灵光升腾**（保留观赏性） |

> **直觉测试**：把英雄缩小到 32×32 像素的 minimap 都应该一眼能从队伍里挑出来。

---

## 1. 8 个普通兵种 + 终极兵的美术形象

> 终极兵 H8 圣骑士长在数值上是"普通生产单位的最高级"，但视觉上享受"准英雄"待遇（披风 + 光环），低一档于真英雄。

### H1 见习骑士 Squire（主战近战）

- **角色定位**：被王国选拔的农家子弟，第一次穿上半身板甲就被推到前线
- **整体形象**：**3 头身**少年身材，**铁锅盔 + 半身板甲 + 圆木盾 + 单手剑**，**蓝色腰布**（铁誓辨识）
- **面部**：年轻、警觉、有点紧张
- **配色主调**：钢铁灰 #4A5568 + 王国蓝 #4A90E2 腰布 + 棕褐色 #8B6F47 皮带
- **武器**：单手直剑（左手持剑）+ 圆木盾（右手）
- **侧重动作**：
  - idle = 持盾防守姿，剑垂在身侧轻微呼吸
  - walk = 标准 marching swing（大臂带盾防御位，小臂持剑摆动）
  - attack = **横扫一剑**（盾不动，剑从右肩位斜下劈到左腰位），0.6s 完成（v0.0.4 是 0.33s）
  - death = 跪倒前扑（盾撞地、剑脱手）
- **图层组**（6 层）：torso（含头盔）/ arm_left（持盾臂）/ arm_right（持剑臂）/ leg_left / leg_right / weapon_sword

### H2 长弓手 Longbow Archer（主战远程）

- **角色定位**：王国边境林地猎户出身，箭术第一
- **整体形象**：**3 头身**精瘦男性，**布甲 + 兜帽（兜帽放下露发）+ 长弓 + 箭袋**
- **面部**：专注、冷静、左眼微眯（瞄准状）
- **配色主调**：草绿 #4A6B3A 兜帽 + 棕皮甲 #8B5A3C + 王国蓝 #4A90E2 内衬
- **武器**：长弓（双手持）+ 背后箭袋（5 支箭）
- **侧重动作**：
  - idle = 弓垂在右手，轻微踱步呼吸
  - walk = 持弓在腰侧，箭袋随步摇晃
  - attack = **拉弦 + 射出**（左手前伸持弓、右手拉弦到耳侧 → 释放回弹），0.6s
  - death = 仰倒，弓掉落
- **图层组**：torso（含兜帽）/ arm_left（持弓臂）/ arm_right（拉弦臂）/ leg_left / leg_right / weapon_bow

### H3 战地牧师 Field Priest（治疗辅助）

- **角色定位**：跟随军队的修女，慈悲但坚定
- **整体形象**：**3 头身**女性，**白袍 + 金边十字胸饰 + 木杖（杖顶水晶发金光）+ 头巾**
- **面部**：温和、闭眼祷告或睁眼凝望
- **配色主调**：象牙白 #F5F5DC + 金线 #E8B453 + 暖光金 #F5C842 杖顶水晶
- **武器**：木质权杖（杖顶嵌发光黄水晶，治疗时光更亮）
- **侧重动作**：
  - idle = 双手合十胸前，杖斜倚右臂
  - walk = 持杖右手撑地步（如登山杖），左手轻拎袍裾
  - attack = **施治**（杖举过头、左手伸向友军，杖顶水晶亮起金光），0.7s
  - death = 跪坐倒下（袍展开、十字胸饰掉落）
- **图层组**：torso（含头巾）/ arm_left（祈祷臂）/ arm_right（持杖臂）/ leg_left / leg_right / weapon_staff
- **特效层（仅施治时启用）**：halo_glow（杖顶光晕）

### H4 女巫 Sorceress（法术减速）

- **角色定位**：王国学院最年轻的法术系毕业生，蓝色长发标志（头发是层）
- **整体形象**：**3 头身**女性，**深蓝长袍 + 银色绳带 + 法杖（杖顶蓝水晶）+ 长发披散**
- **面部**：冷艳、嘴角微挑、左眼贴一颗银星纹身
- **配色主调**：午夜蓝 #1E3A5F + 银 #C0C0C0 绳带 + 月光蓝 #87CEEB 水晶 + 浅金 #FFE4B5 肤色
- **武器**：长杖（杖顶嵌六边形蓝水晶，法术时凝出冰雾）
- **侧重动作**：
  - idle = 杖斜立在右侧，左手抚胸或抱杖，长发偶尔被风吹起
  - walk = 持杖右手撑地，长袍随步轻摆
  - attack = **抛冰术**（杖横举、左手向前推 → 释放冰晶），0.6s
  - death = 缓慢瘫倒（杖落地碎、长发散开）
- **图层组**：torso（含头发）/ arm_left（手势臂）/ arm_right（持杖臂）/ leg_left / leg_right / weapon_staff
- **特效层（施法时）**：frost_orb（杖顶冰球）

### H5 银甲骑士 Silver Knight（精英冲锋 / 默认 hero camera 跟随）

- **角色定位**：王国精锐重装骑士，**视觉上是"准英雄"**——身高 144×180、披风、盔顶羽毛
- **整体形象**：**3.5 头身**（比普通兵高半头），**全身亮银板甲 + 蓝披风 + 长剑 + 鸢盾（绘有银色十字纹章）**
- **面部**：盔甲全包，仅露 T 字面甲缝，威严不可见表情
- **配色主调**：亮银 #E5E5E5 板甲 + 王国蓝 #4A90E2 披风 + 红宝石 #DC143C 盔徽点缀
- **武器**：双手长剑（更长、剑柄缠蓝丝）+ 鸢盾
- **侧重动作**：
  - idle = 剑插地、双手按剑柄、披风微飘
  - walk = 持剑垂右、披风随步轻飘（侧重"沉重感"，节奏慢于 H1）
  - attack = **重击**（剑高举过头、势能下劈、停顿 0.1s 表现重量），0.7s
  - death = 缓慢跪倒（披风落地、剑插地不倒，留下剑作为标志物）
- **图层组**（**精英 7 层**）：torso（含羽毛盔）/ arm_left（持盾臂）/ arm_right（持剑臂）/ leg_left / leg_right / weapon_sword / **cape**（独立飘动层）

### H6 投石车 Catapult（攻城炮）

- **角色定位**：双轮木质投石机，**非人形**，是 SkeletalUnitRig 的特殊子类
- **整体形象**：木架 + 投石臂 + 配重箱 + 双轮 + 投石器篮筐
- **配色主调**：深木 #8B5A3C + 黑铁 #4A4A4A 加固带 + 王国蓝 #4A90E2 旗帜
- **侧重动作**：
  - idle = 投石臂在装填位（拉至最低）
  - walk = 双轮转动 + 整体震动（移动很慢，270 速→200 速感觉沉重）
  - attack = **投石臂从最低猛甩到最高 → 弹回**，0.8s（最慢，体现攻城感）
  - death = 木架塌陷、投石臂折断
- **图层组**（**特殊 5 层**）：base_chassis / wheels / arm_throw / weight_box / banner
- **注**：本单位**不复用人形 rig.json**，需独立配置 `catapult_rig.json`

### H7 狮鹫骑士 Gryphon Rider（飞行精英）

- **角色定位**：人 + 兽，骑士骑在狮鹫背上，飞行单位
- **整体形象**：狮鹫（前狮后鹰、翅膀展开）+ 骑士（短披风、双手钉锤、看向左方）
- **配色主调**：金棕 #B8860B 狮身 + 白羽 #F8F8FF 翅膀 + 王国蓝 #4A90E2 骑士披风
- **侧重动作**：
  - idle = 狮鹫翅膀慢扇 + 骑士轻坐（4 层翅膀帧循环）
  - walk = **悬停飞行**（不接地、翅膀加速扇）
  - attack = **俯冲**（向下倾斜、钉锤侧抡）→ 拉回原位，0.7s
  - death = 翅膀折叠、坠地（骑士先掉、狮鹫后落）
- **图层组**（**飞行单位 7 层**）：mount_body（狮鹫身）/ wing_left / wing_right / rider_torso / rider_arm（持锤）/ rider_leg / weapon_hammer
- **注**：飞行单位脚下阴影需要"投射在地面"——SkeletalUnitRig 输出 shadow_offset_y=+30 让阴影远离 sprite

### H8 圣骑士长 Crusader Captain（终极生产兵 / 准英雄）

- **角色定位**：王国军中最高军衔，统帅普通兵种的"司令塔"，**视觉上享受准英雄待遇**
- **整体形象**：**3.5 头身**（同 H5），**金边白板甲 + 红披风 + 双手大剑 + 战旗插背**
- **面部**：盔甲半敞露下颌，胡子，凝重表情
- **配色主调**：象牙白 #FFFAF0 板甲 + 暖光金 #F5C842 边饰 + 红披风 #B22222 + 战旗蓝白十字
- **武器**：双手大剑（剑身长，刻王国十字）+ **背旗**（战旗独立飘动层）
- **侧重动作**：
  - idle = 剑插地、双手按柄、战旗在背后飘
  - walk = 双手扛剑于右肩、披风轻飘、战旗大幅飘动
  - attack = **斩击**（双手大剑从右肩斜劈到左腰、势能足、停顿后回归），0.8s
  - death = 跪倒（剑插地、战旗倒下、披风覆盖）
- **图层组**（**精英 8 层**）：torso（含露脸盔）/ arm_left（持柄手）/ arm_right（持柄手）/ leg_left / leg_right / weapon_greatsword / **cape**（红披风）/ **banner**（背旗）
- **特效层（光环开启时）**：aura_ring（脚下金圈，持续旋转）

---

## 2. 2 个英雄的美术形象（享受最高规格）

### 圣银公爵 / Silvermark Duke（坦克 + 治疗辅助 / R 复活术）

- **角色定位**：人族王国第一公爵，年长睿智的圣骑士，是"圣骑士长"再升一级
- **整体形象**：**4 头身**（192×240 px），**金白镀金板甲 + 紫绒披风（不是蓝）+ 圣光锤 + 头戴金冠盔（露白胡）**
- **面部**：年长 50+ 岁的英武长者，白胡须、严肃但不失慈悲
- **配色主调**：象牙白 #FFFAF0 + 暖光金 #FFD700（更亮于 H8）+ 紫披风 #6A0DAD（差异化关键，非蓝/红）+ 蓝宝石 #4169E1 锤头镶嵌
- **武器**：双手圣光锤（锤头雕刻太阳纹章 + 蓝宝石、攻击时整把锤发金光）
- **专属动画曲线**（与普通/精英不同）：
  - idle = 锤拄地（金锤撑左手）+ 右手胸前抚胸（更长 windup，3s 一个完整呼吸周期）
  - walk = **庄重慢步**（节奏比 H8 还慢）+ 披风大幅飘 + 头微抬
  - attack（普攻）= 双手扛锤过头 → 重砸地面（地面溅金光 → 攻击距离短但伤害高），1.0s
  - **Q 圣光术 cast** = 锤举过头、左手前伸 → 锤顶迸发金色光柱（画面变亮）
  - **R 复活术 cast** = 整人发光腾空 0.5s 高 → 落地 + 锤砸地 → 全屏金光
  - death = （**几乎不会触发**，但仍要做）锤插地不倒 + 跪姿合掌 + 灵光升腾 1.5s
- **图层组**（**英雄 9 层**）：torso（露脸金冠盔）/ head_separate（头独立、说话动 / 8x8 px 嘴部高度独立）/ arm_left（拄锤臂）/ arm_right（手势臂）/ leg_left / leg_right / weapon_holyhammer / cape（紫披风）/ aura_glow（持续金光环）
- **特效层**：light_pillar（施法时杖顶光柱）+ feet_glow（脚下金圈）

### 雷霆法师 / Stormcaller Magus（AOE 法术 / R 暴风雨）

- **角色定位**：王国学院主席，雷电系大法师，蓝白胡须的智者
- **整体形象**：**4 头身**（192×240 px），**深蓝大法袍 + 银色繁星纹绣 + 高尖法师帽 + 蓝白长胡 + 浮悬法杖（杖头 3 颗水晶环绕）**
- **面部**：长白胡、闭眼专注或睁眼放电时眼瞳发蓝
- **配色主调**：午夜蓝 #1E3A5F 法袍 + 月光银 #DCDCDC 星纹 + 雷电青 #87CEEB 杖头 + 紫色尖顶帽
- **武器**：浮悬法杖（杖与人之间有 5px 间隙、永远飘浮、3 颗水晶绕杖头转）
- **专属动画曲线**：
  - idle = 双手合于胸前 + 法杖在右侧空中浮（杖每 1s 略微上下浮动 5px、3 水晶轨迹清晰）
  - walk = **不走路、悬浮 3px 飘移**（脚不动、整体上下幅度 ±3px，给"飘"的感觉）
  - attack（普攻）= 杖头雷光闪 → 一道电弧射向目标（杖不动、电弧动），0.6s
  - **Q 雷霆链 cast** = 双手举过头、杖飞到正前方、雷电从杖头连续弹射 → 多目标被击中变色，1.2s
  - **R 暴风雨 cast** = 法师全身发光 → 双手向上 → 法杖飞向天空（消失出画面）→ 1s 后画面顶部不断雷电下击
  - death = 法袍内塌陷（"魂归塔尖"风格）+ 法杖坠地一秒后碎为光点
- **图层组**（**英雄 9 层**）：torso（含袍）/ head（含尖帽 + 长胡须，胡须独立动）/ arm_left（手势）/ arm_right（手势）/ leg_left / leg_right / weapon_floating_staff（永远 5px 偏移、独立浮动动画）/ orbiting_crystals（3 水晶轨迹层、绕杖头转）/ robe_lower_flow（袍下摆飘动）
- **特效层**：lightning_arc（攻击时电弧）+ feet_levitation（脚下气流粒子）

---

## 3. 6 部件人形 rig.json 模板（普通兵 / 精英 / 英雄共享同一骨骼层级）

```jsonc
{
  "rig_id": "human_basic_v1",
  "size": [128, 160],            // 普通兵；精英覆盖为 [144,180]、英雄 [192,240]
  "anchor": [64, 152],           // 脚底中心，单位站立的脚下点
  "bones": {
    "torso":     {"parent": null,    "anchor": [64,  72], "z": 0},
    "arm_left":  {"parent": "torso", "anchor": [50,  60], "pivot": [50,60], "z": +1},
    "arm_right": {"parent": "torso", "anchor": [78,  60], "pivot": [78,60], "z": -1},
    "leg_left":  {"parent": "torso", "anchor": [56, 110], "pivot": [56,110],"z": +1},
    "leg_right": {"parent": "torso", "anchor": [72, 110], "pivot": [72,110],"z": -1},
    "weapon":    {"parent": "arm_right", "anchor": [0,  20], "pivot": [0,0], "z": +2}
  },
  "animations": {
    "idle":   {"duration": 2.0, "loop": true,  "fps_hint": 4,
               "tracks": {"torso.y": [[0,0],[1.0,-2],[2.0,0]]}},
    "walk":   {"duration": 0.5, "loop": true,  "fps_hint": 8,
               "tracks": {
                 "leg_left.rotation":  [[0,-15],[0.25,15],[0.5,-15]],
                 "leg_right.rotation": [[0, 15],[0.25,-15],[0.5, 15]],
                 "arm_left.rotation":  [[0, 10],[0.25,-10],[0.5, 10]],
                 "arm_right.rotation": [[0,-10],[0.25, 10],[0.5,-10]]
               }},
    "attack": {"duration": 0.6, "loop": false, "fps_hint": 6,
               "tracks": {
                 "arm_right.rotation": [[0,0],[0.2,-100],[0.35,-30],[0.6,0]],
                 "weapon.rotation":    [[0,0],[0.2,-30], [0.35,30], [0.6,0]],
                 "torso.x":            [[0,0],[0.2,-3], [0.35,5],  [0.6,0]]
               }},
    "death":  {"duration": 1.0, "loop": false, "fps_hint": 4,
               "tracks": {
                 "torso.rotation":  [[0,0],[0.5,30],[1.0,75]],
                 "torso.y":         [[0,0],[0.5,8],[1.0,16]],
                 "weapon.rotation": [[0,0],[0.3,-90],[1.0,-180]]
               }}
  }
}
```

> **关键设计**：
> - `tracks` 用线性插值的 `[time, value]` 关键帧数组（runtime 用 lerp 即可，不需要 bezier）
> - `fps_hint` 仅供调试 UI 显示，实际渲染按 `duration` 连续插值（自然 30fps+ 流畅）
> - 英雄/精英可以**覆盖 attack/idle 的 duration**（更长更慢更隆重），骨骼结构不变 → 复用率最大化
> - 所有 rotation 单位是**度**（不是弧度），方便人手写

### 英雄专属动画 override（叠加在 human_basic_v1 上）

```jsonc
{
  "rig_id": "human_hero_silvermark_duke",
  "extends": "human_basic_v1",
  "size": [192, 240],            // 4 头身
  "animation_overrides": {
    "idle":   {"duration": 3.0, "tracks": {"torso.y": [[0,0],[1.5,-3],[3.0,0]]}},
    "attack": {"duration": 1.0, "tracks": {"arm_right.rotation": [[0,0],[0.4,-110],[0.6,-130],[0.7,-30],[1.0,0]]}}
  },
  "extra_layers": ["aura_glow", "feet_glow"]   // 普通 rig 不画的图层
}
```

---

## 4. AI 素材生成 Prompt 模板（v0.0.6 起标准化）

每个单位生成 **6-9 张 PNG**（一图层一张，**真透明背景**）。统一格式：

```
[BASE_STYLE_PREAMBLE]

This is a single body part image of an Iron Pact human <unit_role>:
- Render only: <part_name>
- Pose: <pose_for_part>
- Color: <main_colors>
- Size: <width>×<height> px
- Transparent background (RGBA, alpha = 0 outside the part silhouette)
- Clean 2-3px outline, top-down 45° lit from upper-left
- No shadow, no ground, no extra effects

Style: 2D semi-pixel cartoon, 3-headhigh chibi proportion (heroes 4-headhigh),
clean readable silhouette, palette restricted to 16 colors per part.
```

### 4.1 Torso 子图（h1_squire 示例）

```
[BASE_STYLE_PREAMBLE]
Render only the TORSO + HEAD (no arms, no legs, no weapon) of a young
Iron Pact human squire knight:
- Steel pot helmet, half-plate breastplate over chainmail
- Royal blue waist sash (#4A90E2)
- Worried/alert young face visible under helmet
- Color: steel grey #4A5568 + royal blue #4A90E2 + skin #F5DEB3
- 80×100 px, transparent background
```

### 4.2 Arm-right 子图

```
[BASE_STYLE_PREAMBLE]
Render only ONE RIGHT ARM (shoulder to gloved hand) of an Iron Pact
human squire, holding nothing (open gloved palm), arm extended slightly
forward as if ready to grip a sword. Steel-grey gauntlet, leather strap
at elbow.
- 30×60 px, transparent background, only the arm in frame
```

(每个 part 用同一模板填空，避免风格漂移)

---

## 5. 验收清单

每个单位生成完毕，必须通过以下 vision QA：

- [ ] 6-9 张 PNG **每张都是真透明背景**（alpha 通道有效，不是白底）
- [ ] 每张图层**只包含该部件**（torso 不带武器、arm_right 不带 torso）
- [ ] 6 张拼合后比例自然（不会出现"手臂特别大"或"腿特别短"）
- [ ] 配色与 §1 该单位描述一致（差 #4A90E2 vs #6A0DAD 必须严格区分）
- [ ] 普通兵 vs 精英 vs 英雄的尺寸差异肉眼可辨（128 vs 144 vs 192）
- [ ] 英雄独有图层（aura_glow / cape / banner）渲染成独立 PNG，不画在 torso 上

---

## 6. 与 v0.0.4 sprite_frames 的关系

| 用途 | v0.0.4 sprite_frames | v0.0.6 SkeletalUnitRig |
|---|---|---|
| 文件位置 | `art/units/human/h{1..8}_*_{idle,walk,attack,death}_*.png`（80 张） | `art/units_skeletal/human/h{1..8}_*/parts/*.png`（~50 张） |
| 数据驱动 | UnitData.sprite_frames=null → UnitSpriteLoader.get_sprite_frames | UnitData.rig_id="human_basic_v1" → SkeletalUnitRig |
| 保留策略 | **保留**作为历史 / 美术对比基线，不再使用 | 新版主用 |
| 切换方式 | UnitData 加 `render_mode: enum {SPRITE_FRAMES, SKELETAL}`，默认 SKELETAL；老 .tres 显式改为 SPRITE_FRAMES 仍可继续走老路径 | 默认路径 |

> v0.0.6 之后，新单位（兽族、亡灵）只生成 SkeletalUnitRig 素材，不再做 sprite_frames。

---

## 7. 后续扩展

- v0.0.7+：英雄技能特效层（圣光柱、雷电、暴风雨）单独抽到 `art/vfx_skeletal/`
- v0.0.8+：装备槽视觉化（剑/盾可换皮，weapon_sword 这一层可被 EquippedItem 覆盖）
- v0.1.0+：兽族 8 单位 + 2 英雄走同一份 art-spec 模板

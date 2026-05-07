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
| 关节数（普通兵） | **12 关节**（head / torso_upper / pelvis / 左右大臂 / 左右前臂 / 左右大腿 / 左右小腿 / weapon） | v0.0.6 Phase 3：6 关节 PoC 表现僵硬，扩到 12 关节支持肘膝弯曲 + 腰部分离运动 |
| 关节数（英雄） | 12 关节 + 2-3 装饰层（cape / aura / 武器特效），共 14-15 层 | 见 §2 各英雄描述 |
| 输出格式 | **单张 1024×1024 PNG atlas**（包含所有 12 关节于贴身留白布局），白底→runtime/工具链抠透明 | 一次生成全部部件，避免 N 次 prompt 风格漂移；切图依赖 `atlas.json` 的 `[bbox + pivot]` 描述 |
| 朝向规范 | **2.5D 45° 俯视，角色面朝右下方（屏幕右下，约 4-5 点钟方向）** | RTS/MOBA 标准。代码中按 facing 镜像处理"面朝左下"，不另出素材 |
| 单图层风格 | 干净轮廓、2-3px 描边、卡通比例（3 头身），白底无阴影 | 一致光照便于关节切割时颜色边界识别 |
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

## 3. 12 骨架人形 rig 结构（普通兵 / 精英 / 英雄共享同一骨骼层级）

> **历史**：v0.0.6 PoC 使用 6 关节（torso / 左右臂 / 左右腿 / weapon），但 vision QA 实测"过于僵硬，缺少肘膝弯曲，腰部不会摆动"。Phase 3 升到 12 关节标准人形骨架。原 6 骨 rig `data/rigs/human_basic_v1.json` 保留只读，新版用 `human_v2.json`。

### 3.1 骨架层级树

```
torso_upper (root, +y 朝下)
├── head                     (z=+2, 头部 + 头盔)
├── arm_l_upper              (z=+1, 左大臂；朝向右下时左侧 = 视角远端)
│   └── arm_l_fore           (z=+1, 左前臂 + 手；可挂 shield 等装备)
├── arm_r_upper              (z=+1, 右大臂；右侧 = 视角近端，握武器一侧)
│   └── arm_r_fore           (z=+2, 右前臂 + 手)
│       └── weapon           (z=+3, 武器；pivot 落在握柄，必须压在最前)
└── pelvis                   (z=0, 腰带 + 大腿连接处)
    ├── leg_l_upper          (z=+1, 左大腿)
    │   └── leg_l_lower      (z=+2, 左小腿 + 靴)
    └── leg_r_upper          (z=+1, 右大腿)
        └── leg_r_lower      (z=+2, 右小腿 + 靴)
```

> **z-index 规则（实际实现）**：z 数字越大越在前。weapon=+3 压在最前，前臂(+2) 压上臂(+1)，膝部(+2) 压髋部(+1)，head(+2) 压 torso(0)。
>
> **历史**：早期文档写过一种"右侧近端 z=-1 / 左侧远端 z=+1"的有符号方案，企图让 facing 镜像时 z 自动反转。但 Phase 3 实测发现：(a) Godot 4 的 z_index **不向 child 继承**，所以 SkeletalUnitRig 必须同时把 z 写到 bone Node2D 和 它的 Sprite2D 两层，分别取符号容易出错；(b) Godot 渲染顺序 z 大 = 在前，负 z 会跑到背景之后被 capture 脚本的 ColorRect 遮住（debug 时多次踩坑）。Phase 3 改成"全部非负、越大越前"的简化规则，facing 镜像统一靠 `_skeletal.scale.x *= -1` 整体翻转，骨架 z 数据不动。
>
> 文档在 §3.5 atlas.json 示例和实际生效的 `data/rigs/human_v2.json` 都已对齐到此简化规则。

### 3.2 关节锚点设计（rig 像素坐标系，单位站立 128×160）

| bone | parent | anchor (rig 坐标) | pivot 描述 | 备注 |
|---|---|---|---|---|
| torso_upper | (root) | [64, 75] | 胸腔几何中心 | y=75 把腰带置于 y≈100 |
| head | torso_upper | [64, 35] | 颈椎根（torso 与 head 接缝） | 旋转 head 时绕颈椎而非头顶 |
| arm_l_upper | torso_upper | [48, 65] | 左肩关节 | 朝向右下时左肩偏远 + 偏小 |
| arm_l_fore | arm_l_upper | [48, 90] | 左肘 | walk/attack 中肘部需要明显弯曲 |
| arm_r_upper | torso_upper | [80, 65] | 右肩关节 | 持武器侧，扫角范围最大 |
| arm_r_fore | arm_r_upper | [80, 90] | 右肘 | attack 时前臂可单独 90° 抽出 |
| pelvis | torso_upper | [64, 100] | 腰带中心 | walk 时 ±3° 摆动产生节奏 |
| leg_l_upper | pelvis | [56, 105] | 左髋 | |
| leg_l_lower | leg_l_upper | [56, 130] | 左膝 | walk 中曲膝表现脚步 |
| leg_r_upper | pelvis | [72, 105] | 右髋 | |
| leg_r_lower | leg_r_upper | [72, 130] | 右膝 | |
| weapon | arm_r_fore | [80, 110] | 握柄（sprite 底部） | 握柄锚定，刃部跟随挥舞 |

**rig 锚点（脚底中心）**：[64, 152] —— 单位被引擎放置在地块时这个点对齐到 hex 中心。

### 3.3 4 动画关键帧规范

通用约束：
- `duration` 单位秒；`tracks` 的 keyframe 是 `[time_seconds, value]` 数组
- rotation 单位度，linear lerp，区间外 clamp 到首/尾值
- 支持 tracks：`<bone>.rotation` / `.x_offset` / `.y_offset` / `.scale_x` / `.scale_y`
- 节奏：idle 2.0s loop / walk 0.5s loop / attack 0.6s（英雄 1.0s）/ death 1.0s

```jsonc
{
  "rig_id": "human_v2",
  "size": [128, 160],
  "anchor": [64, 152],
  "atlas": "art/units_skeletal/human/{unit_id}/atlas.png",
  "atlas_meta": "art/units_skeletal/human/{unit_id}/atlas.json",
  "bones": {
    /* §3.2 表 */
  },
  "animations": {
    "idle": {
      "duration": 2.0, "loop": true,
      "tracks": {
        "torso_upper.y_offset": [[0,0],[1.0,-2],[2.0,0]],   // 呼吸
        "head.rotation":        [[0,0],[1.0, 1],[2.0,0]]    // 微点头
      }
    },
    "walk": {
      "duration": 0.5, "loop": true,
      "tracks": {
        "pelvis.rotation":         [[0, 2],[0.25,-2],[0.5, 2]],  // 腰扭动
        "leg_l_upper.rotation":    [[0,-15],[0.25, 15],[0.5,-15]],
        "leg_l_lower.rotation":    [[0, 25],[0.25,  0],[0.5, 25]],  // 后摆时曲膝
        "leg_r_upper.rotation":    [[0, 15],[0.25,-15],[0.5, 15]],
        "leg_r_lower.rotation":    [[0,  0],[0.25, 25],[0.5,  0]],
        "arm_l_upper.rotation":    [[0, 10],[0.25,-10],[0.5, 10]],
        "arm_l_fore.rotation":     [[0,-15],[0.25, 15],[0.5,-15]],  // 反向，自然摆臂
        "arm_r_upper.rotation":    [[0,-10],[0.25, 10],[0.5,-10]],
        "arm_r_fore.rotation":     [[0, 15],[0.25,-15],[0.5, 15]],
        "torso_upper.y_offset":    [[0,0],[0.125,-1],[0.25,0],[0.375,-1],[0.5,0]]
      }
    },
    "attack": {
      "duration": 0.6, "loop": false,
      "tracks": {
        "torso_upper.rotation":  [[0,0],[0.2,-8],[0.35, 12],[0.6,0]],   // 上半身蓄力转体
        "arm_r_upper.rotation":  [[0,0],[0.2,-90],[0.35,-30],[0.6,0]],
        "arm_r_fore.rotation":   [[0,0],[0.2,-60],[0.35, 20],[0.6,0]],   // 前臂额外抽出 + 收回
        "weapon.rotation":       [[0,0],[0.2,-30],[0.35, 30],[0.6,0]],   // 武器顺势
        "torso_upper.x_offset":  [[0,0],[0.2,-3],[0.35, 5],[0.6,0]]
      }
    },
    "death": {
      "duration": 1.0, "loop": false,
      "tracks": {
        "torso_upper.rotation":  [[0,0],[0.5, 30],[1.0, 75]],
        "torso_upper.y_offset":  [[0,0],[0.5,  8],[1.0, 16]],
        "head.rotation":         [[0,0],[0.5, 15],[1.0, 30]],
        "arm_l_upper.rotation":  [[0,0],[1.0,-30]],
        "arm_r_upper.rotation":  [[0,0],[1.0, 30]],
        "weapon.rotation":       [[0,0],[0.3,-90],[1.0,-180]]            // 武器脱手旋转
      }
    }
  }
}
```

### 3.4 英雄专属动画 override（叠加在 human_v2 上）

```jsonc
{
  "rig_id": "human_hero_silvermark_duke",
  "extends": "human_v2",
  "size": [192, 240],
  "extra_layers": ["cape", "aura_glow"],
  "animation_overrides": {
    "idle":   {"duration": 3.0, "tracks": {"torso_upper.y_offset": [[0,0],[1.5,-3],[3.0,0]],
                                             "cape.rotation":         [[0,0],[1.5, 5],[3.0,0]]}},
    "attack": {"duration": 1.0, "tracks": {
        "arm_r_upper.rotation": [[0,0],[0.4,-110],[0.6,-130],[0.7,-30],[1.0,0]],
        "arm_r_fore.rotation":  [[0,0],[0.4, -70],[0.6, -50],[0.7, 20],[1.0,0]]
    }}
  }
}
```

### 3.4.1 v0.0.7 — 普通兵种 unit_overrides（每兵种一套 attack）

> **历史**：v0.0.6 Phase 3 ship 时所有兵种共享 rig.json 里的同一个 `attack` 动画（横扫一剑）。验收反馈"弓箭手不能拉弓、牧师不能施治、所有人都在劈砍"。Phase 3.5 引入 `unit_overrides` 字段，让每个 unit_id 在共用骨架的同时拥有自己的标志性动作。

格式（写在 `data/rigs/<rig_id>.json` 顶层）：

```jsonc
{
  "rig_id": "human_v2",
  "bones": { ... },
  "animations": { "idle": {...}, "walk": {...}, "attack": {...}, "death": {...} },
  "unit_overrides": {
    "h2_longbow":      { "attack": { "duration": 0.8, "tracks": { /* 拉弦 */ }}},
    "h3_field_priest": { "attack": { "duration": 0.9, "tracks": { /* 施治 */ }}},
    "h4_sorceress":    { "attack": { "duration": 0.7, "tracks": { /* 抛冰术 */ }}},
    "h5_silver_knight":{ "attack": { "duration": 0.8, "tracks": { /* 重击 */ }}},
    "h8_crusader_captain":{ "attack": { "duration": 1.0, "tracks": { /* 大剑斜劈 */ }}}
  }
}
```

合并规则：`SkeletalUnitRig.load_rig()` 用 `_animations = animations.duplicate()` 起步，再把 `unit_overrides[unit_id]` 里的每个 anim 整体替换进去（**整块替换**，不深合并 tracks——更易理解、更易调试）。其他兵种没列入 override 的，自动走 base `attack`。

### 3.4.2 z-stack 修订（v0.0.7）

> **历史**：v0.0.6 Phase 3 文档已申明"全部非负、越大越前"，但实际 `human_v2.json` 仍把 `arm_r_*` / `leg_r_*` 标成 z=-1，导致它们沉到背景 ColorRect 之后；验收时表现为"少一条腿、少一条手臂"。

最终生效的 z 表（Phase 3.5）：

| bone | z | 说明 |
|---|---|---|
| `leg_l_upper` | 1 | 远侧腿（角色左 = 屏幕右），最深 |
| `leg_l_lower` | 2 | 远侧小腿+靴 |
| `arm_l_upper` | 2 | 远侧臂 |
| `arm_l_fore` | 2 | 远侧前臂 |
| `pelvis` | 3 | 腰带在远腿之前 |
| `torso_upper` | 4 | 胸甲 |
| `leg_r_upper` | 5 | 近侧腿 |
| `leg_r_lower` | 5 | 近侧小腿+靴 |
| `arm_r_upper` | 6 | 近侧臂（持武器侧）|
| `arm_r_fore` | 6 | 近侧前臂 |
| `head` | 7 | 头永远在前（举臂时不被前臂盖住）|
| `weapon` | 8 | 武器最前 |

`tools/art/atlas_infer.py` 的 `BONE_Z` 表与 `data/rigs/human_v2.json` 同步使用此表；既有 atlas.json 通过简单的 sed-style 升级即可（之前生成的 6 份 atlas.json 已全量重写）。

---

## 3.5. atlas.json 几何描述格式

> 一张 atlas.png（1024×1024，贴身留白布局）通过一份 atlas.json 切成 12 个部件。runtime（SkeletalUnitRig）用 AtlasTexture region 直接复用同一 image resource，不需要导出 12 个文件。

```jsonc
{
  "atlas_id": "h1_squire_v2",
  "image": "art/units_skeletal/human/h1_squire/atlas.png",   // 1024×1024 PNG
  "image_size": [1024, 1024],
  "bg_color_keyout": [255, 255, 255],     // runtime 抠白底转 alpha
  "bg_threshold": 240,                     // 与 keyout_white.py 一致

  /* 12 部件几何信息。bbox = atlas 像素坐标内的 [x, y, w, h]
     pivot = bbox 内的相对像素 [px, py]（旋转中心，相对 bbox 左上角）
     joint_to_parent = 与父关节连接的相对像素，即子关节 anchor 相对父 sprite 的 pivot 偏移
     这三项让 runtime 可以重建 §3.2 的 anchor/pivot 关系，但素材作者只需关心 atlas 内坐标。 */
  "parts": {
    "torso_upper": {"bbox": [380, 200, 250, 280], "pivot": [125, 200], "z": 0},
    "head":        {"bbox": [430, 60,  150, 150], "pivot": [ 75, 130], "z": 2,
                    "joint_to_parent": [125, 35]},
    "arm_l_upper": {"bbox": [280, 220, 90, 160], "pivot": [ 60,  20], "z": 1,
                    "joint_to_parent": [ 35,  65]},
    "arm_l_fore":  {"bbox": [220, 380, 80, 180], "pivot": [ 50,  10], "z": 2,
                    "joint_to_parent": [ 60, 140]},
    "arm_r_upper": {"bbox": [640, 220, 90, 160], "pivot": [ 30,  20], "z": 1,
                    "joint_to_parent": [205, 65]},
    "arm_r_fore":  {"bbox": [700, 380, 80, 180], "pivot": [ 40,  10], "z": 2,
                    "joint_to_parent": [ 30, 140]},
    "pelvis":      {"bbox": [400, 460, 200, 80], "pivot": [100,  20], "z": 0,
                    "joint_to_parent": [125, 250]},
    "leg_l_upper": {"bbox": [330, 530, 80, 180], "pivot": [ 50,  20], "z": 1,
                    "joint_to_parent": [ 30,  60]},
    "leg_l_lower": {"bbox": [320, 720, 80, 200], "pivot": [ 50,  10], "z": 2,
                    "joint_to_parent": [ 50, 160]},
    "leg_r_upper": {"bbox": [580, 530, 80, 180], "pivot": [ 30,  20], "z": 1,
                    "joint_to_parent": [170, 60]},
    "leg_r_lower": {"bbox": [600, 720, 80, 200], "pivot": [ 30,  10], "z": 2,
                    "joint_to_parent": [ 50, 160]},
    "weapon":      {"bbox": [800, 350, 100, 350], "pivot": [ 50, 320], "z": 3,
                    "joint_to_parent": [ 40, 170]}
  }
}
```

### 3.5.1 工作流：从 atlas.png 到 atlas.json

1. **AI 生成 1 张 atlas.png** —— 见 §4 的 prompt（人形完整 T 姿势 + 武器悬于一侧 + 白底 + 严格无文字标签）
2. **`tools/art/atlas_infer.py` 自动切图** —— 三阶段流水线：
   1. **Pillow 4-邻 floodfill**（阈值 240，白底 → 区分 12 个 component），输出像素精确 bbox
   2. **纯空间分类**（不调 LLM）：依靠 atlas 遵守 §4 prompt 的布局约束，按 y/x 位置 + h:w 比给每个 bbox 派标签：head=最高 y / weapon=最大 h:w / torso=上半最大面积 / pelvis=中带最矮 / 4 arms 在 pelvis 上方按 (y, x) 排序分 upper/fore + L/R / 4 legs 在下方同理
   3. **几何启发缺省值**：每个 bone 的 pivot（关节中心）+ joint_to_parent（在父 bbox 内的接合点）按人体解剖常识算
3. **顺手抠白底** —— 工具同时产出 `atlas_rgba.png`（runtime 用），调用 `keyout_white.py` 复用 v0.0.6 Phase 2.5 的 chroma-key 逻辑（`crop=False feather=0` 保持 bbox 不变）
4. **人工校验 + 微调 pivot** —— `--debug-overlay overlay.png` 输出叠图（绿 bbox + 红十字 pivot + 标签），对照原图肉眼确认；如需精调直接编辑 atlas.json
5. **保存** —— `art/units_skeletal/{race}/{unit_id}/{atlas.png, atlas_rgba.png, atlas.json}`
6. **runtime 加载** —— SkeletalUnitRig 读 `data/rigs/<rig_id>.json` + `atlas.json` + `atlas_rgba.png` 三个文件，建出 12 个 AtlasTexture，按 rig.json bone 层级挂

**典型 CLI**：

```bash
python3 tools/art/atlas_infer.py \
    art/units_skeletal/human/h1_squire/atlas.png \
    art/units_skeletal/human/h1_squire/atlas.json \
    --rgba-out      art/units_skeletal/human/h1_squire/atlas_rgba.png \
    --debug-overlay art/units_skeletal/human/h1_squire/atlas_overlay.png
```

> **关键约定**：rig.json 描述**骨骼/动画**（与角色/兵种**无关**，所有人形共用），atlas.json 描述**美术几何切图**（每个角色一份）。两者通过**同名 bone key**（torso_upper / arm_l_upper / ...）关联。
>
> **z 单一权威**：runtime 从 rig.json 读 z 值（atlas.json 也写了 z 仅用于操作员阅读 + atlas_infer 调试），避免双源不一致。

---

## 4. AI 素材生成 Prompt 模板（v0.0.6 Phase 3 起：单图 atlas）

每个单位生成 **1 张 1024×1024 atlas.png**，包含全部 12 关节于贴身留白布局。

### 4.1 通用 Atlas Prompt 模板

```
A character sprite sheet for a 2D top-down RTS game, single image
1024×1024 pixels, pure white background (#FFFFFF, no gradient, no shadow,
no ground).

Render a single character in T-pose / spread pose:
- Camera: 2.5D top-down at 45 degrees, character body faces lower-right
  (4-5 o'clock direction), shoulders visible with depth
- Pose: standing T-pose with arms extended sideways and slightly forward,
  legs apart at shoulder width, feet rooted, head looking forward

ABSOLUTELY NO TEXT, NO LABELS, NO NUMBERS, NO ANNOTATIONS anywhere on the
image. Do not write part names ("head", "torso", "weapon", ...) on the
sprite or near it. The image must contain ONLY artwork pixels.

- The 12 body parts MUST be visually separable with NO part touching
  another (gap >= 16 pixels of pure white between any two parts):
    1. head (with helmet)
    2. upper torso + chest plate
    3. pelvis + waist sash (DRAW AS A SEPARATE STRIP between torso and legs)
    4-5. left+right upper arms (shoulder to elbow, EACH STRAIGHT OUT)
    6-7. left+right forearms (elbow to gloved hand) — DRAW BELOW their
         upper arms, WITH a visible gap at the elbow
    8-9. left+right thighs (hip to knee) — DRAW STRAIGHT DOWN with a
         visible gap at the knee
    10-11. left+right shins+boots (knee to foot)
    12. weapon (sword) — DRAW SEPARATELY to one side of the character,
        floating, NOT in the hand

Style: clean cartoon vector art, 2-3px black outlines, flat colors, soft
upper-left lighting, restricted 16-color palette, semi-pixel chibi
proportion (3 head-high body).

Character: {CHARACTER_DESCRIPTION_FOR_THIS_UNIT}

Critical: each body part must have at least 16 pixels of pure white
space around it so that an automatic 4-connected floodfill
bounding-box extractor (tools/art/atlas_infer.py) can isolate it.
NO color bleeding between adjacent parts. NO TEXT OR LABELS — the
extractor will treat letter glyphs as additional components and
break to ~70 components instead of 12.
```

### 4.2 H1 Squire 填空示例

```
{CHARACTER_DESCRIPTION_FOR_THIS_UNIT} = "young human squire knight of the
Iron Pact: steel pot helmet covering top half of head, alert young face
visible at chin level, half-plate breastplate over chainmail (steel
grey #4A5568), royal blue waist sash (#4A90E2), grey gauntlet gloves,
steel-grey greaves, brown leather boots. The weapon is a one-handed
straight knight's longsword with a leather-wrapped grip and a simple
crossguard."
```

### 4.3 已知风险 / 缓解

| 风险 | 缓解 |
|---|---|
| Gemini 不严格按"分离布局" → 部件重叠/连体 | 多次重生 + 选最佳；缓解仍然不够 → §4.4 网格 prompt fallback |
| 风格不一致（手臂卡通、头部写实） | atlas 单 prompt 一次生成 → 风格自然一致（vs 12 次独立生成） |
| 武器位置/握法不对 | prompt 明确"武器单独画在角色一侧，不在手中"，runtime 用 weapon bone 自己拼上去 |
| 颜色边界识别困难 | 部件间留白 16+ px、单光源、纯白底 → Pillow 4-conn floodfill 像素精确切图（不依赖 LLM） |
| AI 在图上画文字标签（"head" / "torso" / ...）→ 切成 ~70 个 component | prompt 顶部 ABSOLUTELY NO TEXT 约束 + atlas_infer `--min-component-px 200` 兜底过滤小碎块 |
| LLM 12-way 标签分类 ~70% 准确（arm/leg/L/R 易混） | 不用 LLM 分类，改纯空间启发（atlas 受 prompt 约束布局规则化，空间分类一次过 12/12） |

### 4.4 网格 prompt fallback（如果贴身布局不行）

如果连续 3 次贴身布局都出现部件粘连无法切割，回退到 4×3 网格：每个 cell 256×340，里面画一个部件，prompt 列明"row1: head | torso | pelvis | weapon, row2: ...". atlas.json 的 bbox 直接用网格坐标。

---

## 5. 验收清单（v0.0.6 Phase 3）

### 5.1 atlas.png 生成验收

- [ ] 1024×1024 PNG，纯白底（4 角像素 RGB ≥ 240）
- [ ] **图上无任何文字 / 数字 / 标签**（letter glyph 会被 floodfill 切成额外 component）
- [ ] 12 个关节肉眼可分（`atlas_infer.py --debug-overlay` 输出 12 个绿框，标签全部正确）
- [ ] 部件间至少 16 px 白色间隙（floodfill 4-conn 不会把相邻部件粘成 1 个 component）
- [ ] 朝向正确：角色面朝右下，肩膀有深度
- [ ] 配色与 §1 该单位描述一致
- [ ] 武器单独画在一侧（不在手里）

### 5.2 atlas.json 生成验收

- [ ] 12 个 bone key 全部出现且 bbox 落在 image_size 内
- [ ] dev 场景叠图调试中每个 bbox + pivot 与 atlas.png 视觉对位（误差 ≤ 4 px）
- [ ] joint_to_parent 反算：父 bone pivot + 子 joint_to_parent ≈ 子 bone 装配位置（手动 sanity check）

### 5.3 runtime 4 动画验收

- [ ] idle / walk / attack / death 各截 1 帧 → vision QA 通过 §3.3 表中"应当看见的动作特征"
- [ ] facing 镜像（左下朝向）截图 → 整个 rig 通过 `_skeletal.scale.x *= -1` 翻转（z 数据不动，仅几何镜像）
- [ ] 与上一版（v0.0.6 PoC，6 骨）对比 → 肘关节 / 膝关节 / 腰部摆动至少有一处肉眼可辨

---

## 6. 与 v0.0.4 sprite_frames 的关系

| 用途 | v0.0.4 sprite_frames | v0.0.6 SkeletalUnitRig |
|---|---|---|
| 文件位置 | `art/units/human/h{1..8}_*_{idle,walk,attack,death}_*.png`（80 张） | `art/units_skeletal/human/h{1..8}_*/{atlas.png, atlas_rgba.png, atlas.json}`（10 单位 × 3 = 30 文件）+ `data/rigs/human_v2.json`（共享 1 份） |
| 数据驱动 | UnitData.sprite_frames=null → UnitSpriteLoader.get_sprite_frames | UnitData.rig_id="human_v2" + atlas.json 存在 → UnitBase 走 SkeletalUnitRig 路径（`human_basic_v1` 已 deprecated 仅保留只读） |
| 保留策略 | **保留**作为历史 / 美术对比基线，不再使用 | 新版主用 |
| 切换方式 | UnitData 加 `render_mode: enum {SPRITE_FRAMES, SKELETAL}`，默认 SKELETAL；老 .tres 显式改为 SPRITE_FRAMES 仍可继续走老路径 | 默认路径 |

> v0.0.6 之后，新单位（兽族、亡灵）只生成 SkeletalUnitRig 素材，不再做 sprite_frames。

---

## 7. 后续扩展

- v0.0.7+：英雄技能特效层（圣光柱、雷电、暴风雨）单独抽到 `art/vfx_skeletal/`
- v0.0.8+：装备槽视觉化（剑/盾可换皮，weapon_sword 这一层可被 EquippedItem 覆盖）
- v0.1.0+：兽族 8 单位 + 2 英雄走同一份 art-spec 模板

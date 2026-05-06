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

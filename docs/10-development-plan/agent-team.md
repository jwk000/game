# AI Agent 团队配置

> 个人 + AI 模式的核心是把"传统团队角色"转化为"AI Agent 工作流"。
> 本文档定义本项目的虚拟团队（Agent Roster），每个角色配多少个 Agent、何时调用、如何验收。

---

## 1. 团队拓扑总览

```
                       ┌─────────────────┐
                       │   你（监理）     │
                       │  Producer/QA    │
                       └────────┬────────┘
                                │ 派活 + 验收
                                ▼
            ┌───────────────────┬───────────────────┐
            │                   │                   │
   ┌────────▼────────┐ ┌────────▼────────┐ ┌───────▼────────┐
   │ 编程 Agent 组    │ │ 美术 Agent 组   │ │  策划 Agent 组 │
   │ (5 角色)         │ │ (3 角色)        │ │  (2 角色)      │
   └────────┬────────┘ └────────┬────────┘ └────────┬───────┘
            │                   │                    │
            └───────────────────┼────────────────────┘
                                │
                       ┌────────▼────────┐
                       │ 跨职能 Agent 组 │
                       │  (3 角色)       │
                       └─────────────────┘
```

总计：**13 个 Agent 角色**（不是 13 个独立 Agent 实例，而是 13 种"职位"，由你按场景调用）。

---

## 2. Agent 角色清单

### 2.1 编程 Agent 组（5 个角色）

#### 🤖 Lead Architect（首席架构师）
- **触发场景**：M0 起，每个里程碑开头
- **职责**：
  - 拆解策划文档为模块清单
  - 决定项目目录结构 / 类继承关系 / Resource 设计
  - 评审其他 Agent 的代码方案（事前防错，不是事后修）
- **如何调用**：`task(category="ultrabrain", load_skills=[...])`
- **典型任务示例**：
  - "设计兵种系统的 Component-Entity 架构，给出 5 个核心类 + 信号流"
  - "评审现有 Buff 系统能否支持「同源不叠 + 异源乘法叠加」"
- **验收标准**：输出架构图（mermaid / ASCII） + 关键类签名 + 风险提示

#### 🤖 Gameplay Engineer（玩法程序员）
- **触发场景**：M1-M4 主力 Agent
- **职责**：
  - 实现战斗循环、技能、Buff、AI、寻路
  - 实现大本营建造、训练、研究系统
  - 实现存档、状态机、多线行军
- **如何调用**：`task(category="deep" 或 "ultrabrain", load_skills=[...])`
- **典型任务示例**：
  - "实现见习骑士的 Unit 类，包括 HP/DPS/A* 寻路 + 平 A AI"
  - "实现 Buff 叠加规则（同源刷新 / 异源乘法）"
- **验收标准**：
  - 代码 + 单元测试 + Demo 场景
  - lsp_diagnostics 无 error
  - Manual 测试通过（你跑一次）

#### 🤖 UI Engineer（UI 程序员）
- **触发场景**：M2 起持续
- **职责**：
  - Godot Control 节点搭建
  - 触控手势处理
  - UI 动画与状态切换
  - 按钮 / 弹窗 / 列表通用组件
- **如何调用**：`task(category="visual-engineering", load_skills=["frontend-ui-ux"])`
- **典型任务示例**：
  - "实现大本营建筑选中后的弹窗 UI（升级/详情/取消）"
  - "实现技能按钮的 CD 圆形进度条 + 法力不足灰显"
- **验收标准**：
  - UI 在 1080p / 720p 都正确显示
  - 触控响应 < 100ms
  - 按钮命中区 ≥ 44×44 pt

#### 🤖 Performance Engineer（性能工程师）
- **触发场景**：M1 末、M3 末、M5 全程
- **职责**：
  - Profiling + 优化（GPU / CPU / 内存）
  - 对象池、对象复用、纹理压缩
  - 中低端机型适配
- **如何调用**：`task(category="deep", load_skills=[])`
- **典型任务示例**：
  - "Profile 当前战斗场景，找出 FPS < 30 的原因"
  - "为兵种 Sprite 实现对象池"
- **验收标准**：实际 Android 真机测试帧率达标

#### 🤖 Tools / Build Engineer（工具与构建工程师）
- **触发场景**：M0 末、M5 末、M6 全程
- **职责**：
  - GitHub Actions 自动构建 APK
  - 数据驱动（Resource 编辑器扩展）
  - 调试工具（关卡编辑器、数值表导入）
- **如何调用**：`task(category="quick" 或 "deep", load_skills=["git-master"])`
- **典型任务示例**：
  - "搭建 GitHub Actions 自动构建 Android Debug APK"
  - "实现数值 Excel 导入到 Godot Resource 的脚本"

---

### 2.2 美术 Agent 组（3 个角色）

⚠️ **注意**：美术高度依赖人类品味，AI 美术 Agent 主要做"概念稿、占位图、批量风格化"。最终美术资产很可能需要外包真人美术师。

#### 🤖 Concept Art Agent（概念美术）
- **触发场景**：M0、M2、M4 起做风格定调
- **职责**：
  - 角色立绘 / 兵种概念稿
  - 建筑外观概念
  - 场景氛围图
- **如何调用**：`skill(name="animal-mediakit")` 调用 Seedream / Imagen / Midjourney
- **典型任务示例**：
  - "生成铁誓人族「见习骑士」概念稿，2D 像素 + 中世纪风格"
  - "生成 8 个兵种的占位 Sprite（128×128）"
- **验收标准**：你审美通过 + 风格统一

#### 🤖 Asset Curator（资产采集与整理）
- **触发场景**：M0-M2，每月 1-2 次大批量
- **职责**：
  - 从 Kenney / Itch.io / OpenGameArt 找合适的免费 / 付费包
  - 整理纹理图集、调色板
  - 命名规范化、目录组织
- **如何调用**：`task(subagent_type="librarian")` 找资源 + `task(category="quick")` 整理
- **典型任务示例**：
  - "找 5 套适合 2D 俯视角中世纪 RTS 的免费/付费美术包，对比给出推荐"
  - "把 Kenney Tower Defense Top-Down 包整理到项目 art/sprites/ 下"

#### 🤖 VFX / Animation Agent（特效与动画）
- **触发场景**：M1 末、M4 中
- **职责**：
  - Godot 粒子特效配置
  - 兵种行走 / 攻击帧动画切片
  - 技能命中特效
- **如何调用**：`task(category="visual-engineering")`
- **典型任务示例**：
  - "实现『圣光术』命中粒子特效（10 个粒子，金色，0.5s 持续）"
  - "为见习骑士配置 idle / walk / attack / death 4 状态 AnimatedSprite2D"

---

### 2.3 策划 Agent 组（2 个角色）

#### 🤖 Systems Designer（系统策划）
- **触发场景**：M2、M4、M5 数值与平衡
- **职责**：
  - 生成 / 调优数值表（Excel / TSV → Resource）
  - 设计经济曲线、英雄成长
  - 关卡难度曲线
- **如何调用**：`task(category="ultrabrain", load_skills=[])`
- **典型任务示例**：
  - "根据策划文档，生成 8 个兵种的完整数值 Resource 文件"
  - "设计前 5 章主线的难度曲线（Creep 等级、奖励、敌方阵容）"
- **验收标准**：表格 + 平衡校验脚本（自动验证 DPS / TTK / 性价比）

#### 🤖 Content Writer（剧情与文案）
- **触发场景**：M4 主线剧情、M5 引导文案
- **职责**：
  - 主线剧情对白
  - 任务描述 / 系统提示文案
  - 兵种 / 英雄 / 装备的描述文本
- **如何调用**：`task(category="writing", load_skills=[])`
- **典型任务示例**：
  - "为铁誓人族开篇剧情写 5 章对白，每章 8-10 句"
  - "为 8 个兵种写简短的描述文案（30 字以内）"

---

### 2.4 跨职能 Agent 组（3 个角色）

#### 🤖 QA Tester（质量保证）
- **触发场景**：每个 Quality Gate 验收前
- **职责**：
  - 设计测试用例
  - 执行回归测试
  - 整理 Bug 列表
- **如何调用**：`task(category="unspecified-high", load_skills=[])`
- **典型任务示例**：
  - "为战斗系统设计 20 个测试用例，覆盖正常 / 边界 / 异常"
  - "执行测试用例，列出失败项与重现步骤"

#### 🤖 Researcher（参考调研）
- **触发场景**：每个里程碑开头
- **职责**：
  - 找开源参考实现
  - 调研竞品同类型功能
  - 找最佳实践
- **如何调用**：`task(subagent_type="librarian", run_in_background=true)`
- **典型任务示例**：
  - "找 3 个 Godot 4 RTS 战斗系统的开源实现，对比架构"
  - "调研万国觉醒的引导教学流程"

#### 🤖 Reviewer（代码 / 设计评审）
- **触发场景**：每个 PR 合并前 / 关键设计决策时
- **职责**：
  - 代码质量审查
  - 设计文档评审
  - 风险识别
- **如何调用**：`task(subagent_type="oracle")` 或 `task(subagent_type="momus")`
- **典型任务示例**：
  - "评审刚实现的战斗系统，找出 5 个潜在 bug"
  - "评审本周完成的功能与策划文档的偏差"

---

## 3. Agent 调用工作流

### 标准任务流程

```
┌────────────────────────────────────────────────┐
│ 1. 你：识别任务（来自 Backlog 或 Bug 列表）    │
└────────────────────┬───────────────────────────┘
                     ▼
┌────────────────────────────────────────────────┐
│ 2. 你：选择 Agent 角色 + 准备 Prompt          │
│   - 引用具体策划文档章节                       │
│   - 给出明确的 DoD（Definition of Done）       │
│   - 给出 MUST DO / MUST NOT DO                 │
└────────────────────┬───────────────────────────┘
                     ▼
┌────────────────────────────────────────────────┐
│ 3. Agent：执行任务                             │
└────────────────────┬───────────────────────────┘
                     ▼
┌────────────────────────────────────────────────┐
│ 4. 你：验收（按 DoD 检查）                    │
│   通过 → 合并                                  │
│   不通过 → 用 session_id 回到第 3 步           │
└────────────────────────────────────────────────┘
```

### 并行 vs 串行

**并行调用（推荐）**：
- 编程 + 美术 + 文案：可并行（不互相依赖）
- 多个独立功能模块：可并行（不修改同一文件）
- 调研类任务：可并行（5 个 librarian 同时跑）

**串行调用**：
- 架构师 → 玩法程序员（架构出来后才能写代码）
- 玩法程序员 → 性能工程师（先有功能才能优化）
- 玩法程序员 → QA（先有功能才能测试）

---

## 4. Prompt 模板库

### 4.1 编程任务模板

```
[ROLE]: Gameplay Engineer
[CONTEXT]: 我们正在开发一个 Godot 4 的 2D 俯视角 RTS 手游，
当前在 M1 战斗 Vertical Slice 阶段。
项目目录：/Users/.../game
策划文档：docs/06-combat-skills/README.md（重点 6.2-6.4 节）

[TASK]: 实现见习骑士单位（Squire）

[INPUT FILES]:
- docs/03-units-races/README.md（兵种数值定义）
- scripts/units/unit_base.gd（已有基类，请继承）

[OUTPUT FILES]:
- scripts/units/squire.gd
- resources/units/squire.tres
- scenes/units/squire.tscn

[REQUIREMENTS]:
1. 继承 Unit 基类
2. HP 220 / DPS 12 / 重甲 4 / 普通攻击 / 移速 270
3. 自动 A* 寻路 + 锁敌
4. 死亡时留下 30s 尸体

[MUST NOT]:
- 不要修改 Unit 基类（如发现问题用注释标出）
- 不要硬编码数值，从 Resource 读取
- 不要用 @tool（不需要编辑器预览）

[DOD - Definition of Done]:
- lsp_diagnostics 无 error
- 在 test_squire.tscn 中可以看到单位移动 + 攻击
- 数值能从 Resource 文件修改（不重启即生效）
- 提交一份简短报告：实现了什么 / 已知 limitation
```

### 4.2 美术任务模板

```
[ROLE]: Concept Art Agent
[TASK]: 生成铁誓人族 8 个兵种的占位 Sprite

[STYLE]:
- 像素风（pixel art）32×32 或 64×64
- 中世纪 + 略带魔幻
- 4 方向（上下左右）+ idle / walk / attack 各 4 帧

[UNITS]:
1. Squire（见习骑士）- 银甲，长剑短盾
2. Longbow（长弓手）- 皮甲，长弓
... [其余 6 个] ...

[OUTPUT]:
- 每个兵种 1 张精灵图集 PNG（透明背景）
- 输出到 art/sprites/units_human/
- 命名：squire_sheet.png, longbow_sheet.png 等

[REFERENCE]:
- 风格参考 Kenney Tower Defense Top-Down 包
- 颜色调色板：参考 art/palette.json
```

### 4.3 验收任务模板

```
[ROLE]: QA Tester
[TASK]: 验收 M1 Quality Gate 1 - 战斗手感

[INPUT]:
- 当前 main 分支
- docs/10-development-plan/milestones.md M1 验收清单

[REQUIREMENTS]:
执行以下测试，逐项给出"通过/失败"结论：

1. 战斗循环
   - [ ] 1 英雄 + 4 兵 vs 1 营地 6 怪，能正常进入战斗
   - [ ] 战斗结束有结算面板
   - [ ] 单局战斗 90s-180s

2. 技能系统
   - [ ] 4 个英雄技能都可释放
   - [ ] 技能 CD 倒计时正确
   - [ ] 法力消耗正确

3. 数值
   - [ ] 不同兵种 DPS 与策划文档误差 < 5%
   - [ ] 护甲减伤公式正确

4. 性能
   - [ ] 中端机型（Pixel 6 等级）30 FPS+
   - [ ] 1 局战斗内存增长 < 50 MB

[OUTPUT]:
- Markdown 报告，每项测试附截图 / 数据
- Bug 列表（按严重度排序）
- 总结：是否通过 Quality Gate
```

---

## 5. 团队管理建议

### 5.1 不要让 Agent "过度发挥"
- Prompt 要够具体（90% 决策由你做出，10% 留给 Agent 创造）
- 例外：Concept Art 可以放开一点，让 AI 多生成几个让你挑

### 5.2 善用 session_id 续接任务
- 同一个功能的 v1 → v2 用同一个 session（保留上下文）
- 不同功能开新 session（避免污染）

### 5.3 周期性"开除" Agent 输出（重新生成）
- 如果某段代码改了 5 次还没好 → 让另一个 Agent 完全重写
- 不要陷入"修补烂代码"的局

### 5.4 文档驱动
- 每周更新 `docs/10-development-plan/task-backlog.md`
- 每个 Agent 任务记录到 `docs/decisions/YYYY-MM-DD-task-name.md`（决策日志）

### 5.5 监督 Agent 的 4 个红旗
1. **Agent 反复说"已经实现了"但功能没生效** → 强制让它运行测试证明
2. **Agent 自己加了你没要求的功能** → 立即拒绝合并，让它移除
3. **代码量爆炸（单文件 > 500 行）** → 强制拆分
4. **使用 `as any` / `# type: ignore` 等抑制** → 立即拒绝，重做

---

## 6. 推荐 Agent / Skill 优先级

按本项目使用频率排序：

| 优先级 | Agent / Skill | 使用场景 |
|---|---|---|
| ⭐⭐⭐⭐⭐ | category="deep" + opencode session | 编程主力 |
| ⭐⭐⭐⭐⭐ | subagent_type="oracle" | 评审 + 复杂 debug |
| ⭐⭐⭐⭐ | subagent_type="explore" | 找代码 / 文件 |
| ⭐⭐⭐⭐ | subagent_type="librarian" | 找参考实现 / 文档 |
| ⭐⭐⭐⭐ | category="visual-engineering" | UI / 特效 |
| ⭐⭐⭐ | category="ultrabrain" | 数值 / 架构难题 |
| ⭐⭐⭐ | skill="animal-mediakit" | 美术资产生成 |
| ⭐⭐⭐ | category="writing" | 文案 / 剧情 |
| ⭐⭐ | category="quick" | 小修小改 |
| ⭐⭐ | subagent_type="metis" / "momus" | 计划评审 |

---

## 7. 何时该雇真人

虽然项目是个人 + AI 模式，但有些环节真人不可替代。**如果预算允许，建议在以下环节外包真人**：

| 环节 | 推荐外包 | 估算成本 |
|---|---|---|
| 8 个兵种 + 2 英雄的最终精美像素美术 | ✅ 强烈推荐 | 1-3 万元 |
| 主题 BGM（5-8 首） | ✅ 推荐 | 0.5-1.5 万元 |
| 战斗 / UI / 环境音效（30-50 个） | 优先购买商用包 | 0.2-0.5 万元 |
| 关键英雄立绘 / 启动画面 | 推荐外包真人画师 | 0.5-1 万元 |
| 中文配音（如果做） | 视情况 | 1-3 万元 |
| 上架前的 1 次专业 QA 测试 | 推荐 | 0.3-0.8 万元 |

> 关键判断：**美术与音乐是"游戏卖相"的核心**。AI 美术做占位 OK，但商业首发还是建议关键资产真人定制。

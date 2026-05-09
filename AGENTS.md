# AGENTS.md — Clash of Races 项目协作规则

> 本文件记录 AI Agent（Sisyphus 及其子代理）在本项目工作时必须遵守的规则。
> 优先级高于通用 prompt；与通用 prompt 冲突时以本文件为准。

---

## 沟通语言

- **始终使用中文对话**。所有面向用户的回复、状态更新、提问、报告，统一用中文。
- 代码、commit message、技术标识符（变量名/函数名/文件名）保持英文。
- 文档字符串/代码注释默认中文（除非沿用现有英文风格）。

---

## 工作流规则

### 计划评审流（plan review）

- 所有写入 `.sisyphus/plans/*.md` 的工作计划，必须走 **metis → prometheus → momus** 评审链。
- 用户拍板（明确同意）后，才能进入实施阶段（写代码 / 改文件）。
- 不允许跳过评审直接动手。

### 提交规则

- **绝不在用户未明确请求时执行 `git commit`**。
- 系统提示（如 TODO CONTINUATION）不构成提交授权。
- 用户说"commit / 提交 / ship it / 上车"等明确指令后才能提交。

### 任务追踪

- 多步任务（≥2 步）必须先用 todo 工具拆解，再开工。
- 每完成一步立刻标记 `completed`，不要批量收尾。
- 同一时间只允许一个 `in_progress` 任务。

### 委派纪律

- 视觉/UI 任务（CSS / 布局 / 动画 / 控件）→ `category="visual-engineering"` + `frontend-ui-ux` skill，绝不本地手写。
- 委派 prompt 必须包含 6 段：TASK / EXPECTED OUTCOME / REQUIRED TOOLS / MUST DO / MUST NOT DO / CONTEXT。
- 委派完成后**必须验证**：跑测试、查 diagnostics、对照 MUST DO/MUST NOT DO 逐条核对。
- 委派失败或需要追加修正：用 `session_id` 续接，不要新开会话。

### 验证标准

- 改了 `.gd` / `.tscn` 后，跑 GUT 全套（`-gconfig=.gutconfig.json`）。
- 基线："新建测试数 + 既有通过数 / 1 个预存 M1 fail"。
- 0 新警告、0 错误、headless boot 无 push_error。

---

## 技术约定（项目特定）

- Godot 4.6.2 stable；GDScript 严格类型注解。
- 10 个 Autoload 顺序：`EventBus / GameState / TimeManager / SaveManager / AudioManager / ResourceManager / BuildingManager / ProductionManager / TrainingManager / TechManager`。
- 数据驱动：游戏数值放 `.tres`，不硬编码。
- 不允许的语法：`as any` / `@ts-ignore` / 任何类型安全旁路。
- 占位资产标 `M5_REWORK`，正式美术 M5 重做。
- 存档迁移策略：M2 期间直接删 `user://saves`，不写迁移代码（v0.0.x 内部版本）。

---

## 已知地雷

- `multimodal-looker` 对图片有幻觉风险，图片验证改用 `animal-mediakit analyze`。
- macOS bash 无 `timeout` 命令；godot headless 任务用工具自带 `timeout` 参数（毫秒）。
- `Array[Dictionary]` 在 `.tres` 必须写 `Array[Dictionary]([{...}])` 包装语法。
- 新建 `.tres` 后跑 `godot --headless --import` 才会生成 `.uid`。

---

最后更新：M2 W9（T270 完成时）。

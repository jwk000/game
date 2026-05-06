# 美术基准参考图目录

> 本目录存放每个角色 / 建筑 / 特效的**基准参考图**（Standard Reference）。
>
> **核心规则**：所有派生资产（不同动作 / 不同帧 / 不同角度）都必须以本目录的基准图为 `--ref-image` 参数。
>
> **不可破坏的纪律**：永远不要直接在 `art/units/` 等工作目录生成资产，必须先在本目录建立基准图。

---

## 目录结构

```
_references/
├── units/         # 角色基准图（10 张：8 兵种 + 2 英雄）
├── buildings/     # 建筑基准图（15 个 × 3 阶 = 45 张，但 M0 只先做 stage 2）
├── vfx/           # 特效基准帧（10 个核心特效）
└── ui/            # UI 风格基准（按钮 / 弹窗 / 图标 framework）
```

---

## 命名规范

```
{name}_ref_v{N}.png
```

- `name` - 资产名（小写下划线）
- `ref` - 固定标识（reference）
- `v{N}` - 版本号（v1 是首版，监理拒绝后用 v2/v3 重新生成）

**示例**：
- `units/militia_ref_v1.png` - 民兵基准图首版
- `units/militia_ref_v2.png` - 监理拒绝 v1 后的修正版
- `buildings/main_castle_s2_ref_v1.png` - 大本营 stage 2 基准图

---

## 工作流（必须严格遵守）

### Step 1：监理（你）确认要生成的资产

参考 `docs/art-prompt-library.md` 中对应的 prompt。

### Step 2：用 animal-mediakit 生成基准图

```bash
animal-mediakit generate image \
  "[完整 prompt 来自 art-prompt-library.md]" \
  --model openai/gpt-image-2 \
  --quality medium \
  --background transparent \
  -o /Users/happyelements/game/art/_references/units/militia_ref_v1.png
```

### Step 3：监理审核（你目测）

- 风格一致？✅ / ❌
- 比例对？✅ / ❌
- 颜色对？✅ / ❌
- 像素感？✅ / ❌

如果 ❌ → 重新生成 v2 / v3，直到 ✅

### Step 4：基于基准图生成派生资产

```bash
animal-mediakit generate edit \
  /Users/happyelements/game/art/_references/units/militia_ref_v1.png \
  --prompt "Same character, walking pose, right leg forward, sword in motion, transparent background" \
  --model openai/gpt-image-2 \
  --quality medium \
  -o /Users/happyelements/game/art/units/human/militia_walk.png
```

### Step 5：归档

- 基准图：永远保留在 `_references/`
- 派生图：放入对应的工作目录（`art/units/human/` 等）
- 不达标版本（`_v1` 被废）：保留但标注 `_DEPRECATED`，便于追溯

---

## 当前进度（M0 启动前）

| 类别 | 已生成 | 待生成 |
|---|---|---|
| Units | 0 | 10 |
| Buildings | 0 | 15 (stage 2 first) |
| VFX | 0 | 10 |
| UI | 0 | 1 (style framework) |
| **总计** | **0** | **36** |

> 阻塞中：等 animal-mediakit auth login --refresh 完成

---

## 占位策略（参考图未就绪时）

开发可以先用：
1. itch.io 下载免费像素角色（如 [Tiny Sword Pack](https://pixelfrog-assets.itch.io/tiny-swords)）
2. OpenGameArt LPC 风格资源
3. Godot Asset Library 的免费 demo 资源

最终都会被 AI 生成 / 外包资源替换。

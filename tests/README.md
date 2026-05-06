# Tests 测试目录

> Godot 单元测试 + 集成测试。
>
> 框架：[GUT (Godot Unit Testing)](https://github.com/bitwes/Gut) - M0 阶段安装。

## 目录约定

| 目录 | 用途 |
|---|---|
| `unit/` | 单元测试（单个脚本 / 类）|
| `integration/` | 集成测试（多模块协同）|
| `data/` | 数据校验测试（Resource / JSON 完整性）|

## 命名规范

| 类型 | 规则 | 示例 |
|---|---|---|
| 测试文件 | `test_{target}.gd` | `test_event_bus.gd` / `test_unit_combat.gd` |
| 测试函数 | `test_{behavior}()` | `func test_attack_deals_damage():` |

## 运行方式

### 命令行（CI 用）
```bash
godot --headless --path /Users/happyelements/game \
  -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit
```

### Godot Editor
- 安装 GUT 插件 → Bottom Panel 出现 GUT Tab
- 点击"Run All"

## 测试覆盖优先级

| 优先级 | 模块 | 原因 |
|---|---|---|
| P0 | EventBus / GameState / SaveManager | 全局基础设施崩了全崩 |
| P0 | UnitData / BuildingData / TechData 加载 | 数据错全游戏崩 |
| P1 | 战斗伤害计算 / 经验计算 | 数值对不上玩家流失 |
| P1 | 资源结算 / 升级判定 | 经济错乱 |
| P2 | UI 状态切换 | UX 退化 |
| P3 | 美术资源加载 | 资产缺失 |

## 数据校验测试（必做）

`data/test_resources_validation.gd`：
- 所有 `.tres` 可加载无报错
- 引用的 sprite 文件存在
- 数值在合理范围
- 无循环依赖（科技树）

## CI 集成

GitHub Actions 在每次 push 自动跑测试，失败则阻止 merge。

详见 `.github/workflows/test.yml`（T004 任务交付）。

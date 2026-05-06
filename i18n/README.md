# i18n 多语言资源目录

> 多语言文本（CSV / Godot Translation 资源）。

## 目录约定

| 文件 | 用途 |
|---|---|
| `translations.csv` | 主翻译表（key, zh_CN, en_US）|
| `translations.zh_CN.translation` | 简体中文（Godot 自动从 CSV 生成）|
| `translations.en_US.translation` | 英文（同上）|

## CSV 格式

```csv
keys,zh_CN,en_US
ui_main_menu_play,"开始游戏","Play"
ui_main_menu_settings,"设置","Settings"
ui_main_menu_quit,"退出","Quit"
unit_militia_name,"民兵","Militia"
unit_militia_desc,"基础步兵单位","Basic infantry unit"
```

## 命名规范

key 格式：`{module}_{element}_{detail}`

- `ui_*` - UI 元素
- `unit_*` - 单位名称 / 描述
- `building_*` - 建筑
- `tech_*` - 科技
- `ability_*` - 技能
- `buff_*` - Buff
- `item_*` - 装备
- `mission_*` - 战役剧情
- `error_*` - 错误提示

## 在 Godot 中使用

```gdscript
# 使用翻译 key
$Label.text = tr("ui_main_menu_play")

# 切换语言
TranslationServer.set_locale("zh_CN")  # 或 "en_US"
```

## v1.0 范围

- ✅ 简体中文（zh_CN）- 母语
- ✅ 英文（en_US）- 国际化

## v1.x 追加

- 日语（ja_JP）
- 韩语（ko_KR）
- 西班牙语（es_ES）
- 葡萄牙语（pt_BR）

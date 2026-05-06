# Audio 音频资源目录

> 所有音频资产。
>
> **关键策略**：v1.0 MVP **音频延后到最终阶段一次性生成**（用 https://aivoice.happyelements.com/audio-create）。
>
> 开发期间使用静音占位文件。

## 目录约定

| 目录 | 用途 |
|---|---|
| `bgm/` | 背景音乐（OGG 循环格式，3 首）|
| `sfx/` | 音效（WAV 短音效，~50 个）|
| `voice/` | 配音（v1.0 不做，预留目录）|

## 命名规范

| 类型 | 规则 | 示例 |
|---|---|---|
| BGM | `bgm_{scene}.ogg` | `bgm_main_menu.ogg` / `bgm_base.ogg` / `bgm_battle.ogg` |
| SFX | `sfx_{category}_{id}_{name}.wav` | `sfx_combat_001_militia_sword_hit.wav` |
| Stinger | `stinger_{name}.wav` | `stinger_victory.wav` |
| 占位 | `_silent_{duration}.{ext}` | `_silent_60s.ogg` / `_silent_short.wav` |

## 音频规格

| 类型 | 格式 | 采样率 | 比特率 | 时长 | 备注 |
|---|---|---|---|---|---|
| BGM | OGG Vorbis | 44.1kHz | 128 kbps | 60-120s | 必须无缝循环 |
| SFX | WAV PCM | 44.1kHz | 16-bit | < 3s | 不压缩，确保即时响应 |
| Stinger | WAV PCM | 44.1kHz | 16-bit | 4-8s | 不压缩 |

## 生成流程（M5 阶段）

详见 `docs/audio-prompt-list.md` §10。

简版：
1. 导出 `audio-prompt-list.md` 中所有 prompt
2. 登录 https://aivoice.happyelements.com/audio-create
3. 按类别批量生成（BGM 3 → 战斗 SFX 15 → UI SFX 10 → ...）
4. 命名后导入本目录
5. 在 Godot 中配置 import 设置（loop=true for BGM）

## 占位音频（M0-M4 用）

开发期间用以下占位文件，不影响功能验证：
- `bgm/_silent_60s.ogg` - 60 秒静音
- `bgm/_silent_90s.ogg` - 90 秒静音
- `sfx/_silent_short.wav` - 0.5 秒静音

> 待 M0 完成后由 Build Engineer Agent 用 `ffmpeg` 生成静音文件。

## 音频总线（Godot AudioServer）

在 Godot 中配置 3 个 bus：

| Bus | 默认音量 | 用途 |
|---|---|---|
| `Master` | 0 dB | 总输出 |
| `BGM` | -15 dB | 背景音乐 |
| `SFX` | -10 dB | 音效 |
| `Voice` | -8 dB | 配音（v1.x 后启用） |

每个 AudioStreamPlayer 节点必须明确指定 bus，禁止全部走 Master。

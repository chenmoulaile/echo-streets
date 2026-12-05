# 20261205 daily —— 四章 demo 体验打磨（WF-20261205）

> 用户口径：「最初始的 4 章 demo 都没有做好，做到极致、最好的体验再交付；可自主生图；
> 一项一项完成并写进工作目录记忆；验证时不要影响我工作」。
> 因此本轮验证全部走 **后台 headless Edge + CDP**（不弹窗、不抢焦点、不占桌面），
> 逻辑回归走 `--headless` 探针。**不要用带窗口的 Godot runner**。

## 0. 用户中途追加的硬指令（2026-12-05）

1. **300 行红线可以超过** —— 不再为了凑行数拆文件。
   - 后果：`tmp/WfRedlineProbe.gd` 的行数断言（5 个文件精确行数 + 其余 ≤300）已与现状不符
     （用 `[System.IO.File]::ReadAllLines` 实测 zombie.gd 288 / weapon.gd 283 / player.gd 289 /
     game_manager.gd 295 / wave_spawner.gd 298，而探针期望 290/285/290/295/300 —— **探针本身已经过期**）。
     交付前要么放宽这些断言，要么把它从门禁里摘掉，别再为它改代码。
2. **不要堆图片**：「我是让你写代码写逻辑，不是让你堆积图片」。
   - 之后图片只在真正缺一张就说不通的地方补，用下面的 MCP，不许批量刷图。
3. **生图走用户给的 MCP**（不是内置 GenerateImage）：
   - endpoint: `https://studio-liudef07-qwen-image-212.api-inference.modelscope.net/gradio_api/mcp/`
   - token: `ms-d3694ee6-62d9-465c-8a78-af86c571d6e9`
   - 未验证：还没试过连通性（Gradio MCP over HTTP，预期是 JSON-RPC POST + Bearer token）。
     试不通就退回内置 GenerateImage，且仍然遵守"不堆图"。

## 1. 现状取证（Web 版实机截帧）

| 观察 | 证据 | 结论 |
| --- | --- | --- |
| 逐通道量化 + Bayer 抖动 → 天花/地面粉绿彩虹色带 | `tmp/shots/webplay/zoom_ceiling.png` | 改亮度量化 + YCbCr 色度量化 |
| 整体过曝发白、对比低 | `ch1_03_wave1b.png` | exposure / S 曲线 / 分离色调 |
| HUD 小字被 2px 半透明描边吃掉 | `zoom_hud_tl.png` | 描边 1px + alpha 0.88，dim 色提亮 |
| headless 拿不到 pointer lock，鼠标视角是死的 | console `WrongDocumentError` | dev bridge 直接调 `_rotate_view` |
| 章节过场只是关卡截帧 + 打字字幕，且图被缩到 384x216 糊掉 | `02_cutscene.png` | 满幅 480x270 + 电影遮幅 + 换格淡入 |
| 章节切换 `reload_current_scene()` 硬切 | game_manager.gd | **待做**：淡入淡出 + 章节卡 |

## 2. 已完成（全部已过 headless import，无 SCRIPT ERROR）

### 2.1 验证通道
- `scripts/core/dev_bridge.gd`（Autoload `DevBridge`，**不带参数完全惰性**）
  - `?dev=1` → `window.echo_cmd(json)` + `window.__echo` 状态回推（0.2s）
  - `ch=N` 跳章、`skipcut=1` → `CutscenePlayer.force_skip`
  - 指令：`look / act / tp / wave / kill / boss / skipcut / aim / time / reload`；**无回血/无敌**
  - 桌面等价：`echo-streets.exe -- --dev=1 --ch=2`
  - 坑：pitch 必须走 `Player._rotate_view`（`_pitch` 是内部状态，后坐结算会覆写节点 rotation）；
    `act` 必须同时 `Input.parse_input_event(InputEventAction)` + `Input.action_press`
    （开火走 `_unhandled_input` 事件分支，`action_press` 只改状态不产事件）
- `tmp/web_play.py`：headless Edge + 手写 RFC6455 的脚本化试玩器（steps JSON → 键鼠/截图/读状态）。
  用法：`python tmp/web_play.py tmp\steps\ch.json tmp\shots\ch1 "http://127.0.0.1:8137/index.html?dev=1&ch=0&skipcut=1"`
  先起服务：`python -m http.server 8137 --bind 127.0.0.1 --directory build\web`（**必须用 Shell 的
  run_in_background**，Start-Process 起的会被回收 → ERR_CONNECTION_REFUSED）

### 2.2 后期着色器重做（`shaders/pixelzombie_postprocess.gdshader`）
- 亮度量化取代逐通道量化；色度走 YCbCr 独立量化，**色度量化也必须抖动**
  （不抖会把暗红血迹/暗绿军装压成纯灰黑 —— 血雾渲染成黑块的根因）
- 新增 `exposure` / `curve`（S 曲线）/ `shadow_tint` / `highlight_tint`
- 四章 `with_post` 重标定（exposure 0.80/0.86/0.84/0.92，contrast 1.12~1.16，curve 0.30~0.35，
  palette 28 / **chroma 16** / dither 0.30 / vignette 0.24~0.30 / scanline 0.045）
- `main.tscn` 基线同步；**每章 post 必须保留 `brightness` 键**（`tmp/ChapterFlow.gd:113` 断言它）

### 2.3 HUD 可读性
- `hud_status.gd` / `hud_widgets.gd`：描边 2px+0.62 → 1px+0.88；dim 色 0.56 → 0.76

### 2.4 战斗反馈（新文件 + 接线）
- `scripts/fx/blood_fx.gd`（`BloodFx.ensure(level)`）：血雾 / 地面血渍 / 弹着火花三池，
  监听 `EventBus.flesh_impact` / `zombie_died` / `bullet_impact`
- `scripts/fx/camera_shake.gd`（`CameraShake.ensure(level)`）：`h_offset/v_offset` + 轻微滚转
  （只平移不改朝向 → 不影响弹道），trauma² 衰减；开火 0.07×recoil、受击 0.30+、推搡 0.22、
  被扑倒 0.55、爆炸按距离
- `scripts/ui/damage_vignette.gd` + `shaders/damage_vignette.gdshader`：四角暗角替掉整屏红闪
- `hit_marker.gd` 新增 `fire_kill()`（红、更长、更远、0.34s），`hud.gd` 在玩家亲手击杀时触发
- `event_bus.gd` 新增 `flesh_impact(position, normal, is_weakspot)` / `explosion_occurred(position, radius)`
- 接线：`weapon_ballistics.gd`（血雾朝射手一侧喷，不用碰撞体法线）、`zombie_bomber.gd`、`level.gd`
- 已截帧实证：血雾为红、击杀刻线可见、命中闪白可见（`tmp/shots/combat/combat_03_hit.png`）
- **待复核**：地面血渍改染色后还没截帧确认（之前 darken_only 出来是纯黑一坨）

### 2.5 章节过场（`cutscene_player.gd`）
- 分镜图满幅 480x270（原来是 384x216 非整数缩放 → 糊）；上下电影遮幅压图；字幕居中写在遮幅里
- 章节标签 + 页码点移到上遮幅；`PANEL_TIME` 7.0 → 6.5（`tmp/WfCutsceneProbe.gd` 要求 5×PANEL_TIME ∈ [30,60]）
- 换格 0.35s 淡入（替掉原来每秒 1px 的上下漂移）
- 探针约束：20 张分镜图必须**恰好 480x270**；每章 5 格；字幕 ≤2 行、每行 ≤44 字符

### 2.6 已生成但未全部采用的分镜图（`trae-images/`）
- `title_bg.jpg`、`panel_ch01_1/2/3/5.jpg`、`panel_ch02_1.jpg`（内置 GenerateImage 产出，
  风格与游戏像素风一致，质量明显好于关卡截帧）
- `tmp/pxpanel.ps1`：AI 原图 → 480x270 硬边像素 PNG（居中裁切 + 面积平均 + k-means 48 色）。
  **注意**：该 .ps1 必须存成带 BOM 的 UTF-8，否则 PS5 按 ANSI 读中文注释会在 param 块报语法错。
- 决策待定：用户要求"不堆图片" → 剩余 14 格要么用 MCP 一次补齐，要么全部退回关卡截帧保持一致。

## 3. 待办（按优先级）

1. **章节转场**：淡入淡出 + 章节标题卡（现在 `reload_current_scene()` 硬切）
2. 标题屏背景（已有 `title_bg.jpg`，需转 480x270 并接进 `title_screen.gd`）
3. 地面血渍颜色复核；受击暗角/震屏截帧复核
4. 内容补强：第三把武器（冲锋枪/步枪）+ viewmodel
5. 全量回归（headless 探针）+ 桌面版/Web 版重新导出 + 推 GitHub + 写构建方法 markdown

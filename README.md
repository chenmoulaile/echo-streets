# ECHO STREETS

像素风丧尸 FPS，Godot 4.7（`gl_compatibility` 渲染后端）。逻辑分辨率 480x270，`TEXTURE_FILTER_NEAREST`，全部贴图在构建期烘焙顶点色，运行时不点灯。

## 现状

四章 demo 已闭环，可从标题屏进入、逐章推进、通关存档：

| 章节 | 场景 | 尺寸 | 常规击杀 + BOSS |
| --- | --- | --- | --- |
| ch01 | ECHO LOBBY（白石大堂 + 方柱 + 幕墙） | 22 x 46 x 3.6 m | 63 + RIOT ECHO |
| ch02 | OFFICE FLOOR（木地板 + 工位 + 玻璃会议室） | 24 x 40 x 3.2 m | 58 + BREAKER |
| ch03 | MALL ATRIUM（冷蓝瓷砖 + 二层环廊 + 橱窗） | 26 x 36 x 5.2 m | 76 + CHOIR |
| ch04 | ROOFTOP DECK（水泥停机坪 + 落日天空 + 太阳能板） | 30 x 34 x 6 m | 84 + ECHO PRIME |

每章五段式节奏：整备（找补给 / 按 `E` 提前开门）→ 推进 → 事件（尸潮 / 特感组合 / 守点）→ 喘息 → 高潮（BOSS）。波次由 `scripts/level/chapter_beats.gd` 的节拍表驱动，`ChapterData.waves` 现建，不使用 `data/wave_N.tres`。

四种特感各有专属技能（`scripts/enemies/zombie_charger/bomber/screamer/dragger.gd`）：冲锋者直线冲撞击倒（前摇可打断）、自爆者近身引信自爆（弱点命中即原地引爆、不连锁）、尖啸者呼叫尸群（全局 6 秒限流）、拖曳者长舌钩拽拉近。打完第 4 章弹出结算屏（击杀数 / 用时 / 章节数，`R` 重开）。

换章有过场：淡出 → 黑场章节标题卡（`CHAPTER 0N` / 标题 / 副标题 / 目标，任意键跳过）→ 5 格章节过场 → 淡入关卡。实现在 `scripts/ui/chapter_transition.gd`（挂在 `SceneTree.root`，活过场景重建；headless 探针下自动跳过）。

## 操作

两套方案，设置面板（`O`）里可随时切换，切换即重绑 InputMap：

| 动作 | 求生之路方案（默认） | 经典方案 |
| --- | --- | --- |
| 开火 | 左键 | 左键 |
| 开镜 | 中键 | 右键 |
| 推挤丧尸 | 右键 | `V` |
| 换弹 / 交互 / 设置 / 暂停 | `R` / `E` / `O` / `ESC` | 同左 |
| 过场下一格 / 跳过全部 | `E` `Space` 左键 / `ESC` | 同左 |

移动 `WASD`，疾跑 `Shift`，蹲 `Ctrl` 或 `C`，跳 `Space`，换枪 `1` `2` `3` 或滚轮。

三把枪：手枪（开局自带）、霰弹枪（开局自带）、DMR 精确步枪（**第 2 章 OFFICE FLOOR 中轴走道拾取**，捡到后解锁第 3 槽）。解锁状态只在本局内存里记住：换章不丢，`R` 重开 demo 会清零。

## 目录

```
assets/     贴图、材质、精灵帧（丧尸 110 帧 + BOSS 55 帧、viewmodel 30 帧）
data/       WeaponData 资源（伤害、射速、散布、后坐）
docs/       美术生图提示词库、规格审计、交付说明
scenes/     9 个场景：title / main / player / wave_spawner / director / boss / 五种丧尸
scripts/    core（事件总线、输入、存档、设置）level（章节构建、光照烘焙）player weapons enemies ui
shaders/    丧尸受击闪白、像素后期、全景天空旋转
tmp/        素材管线脚本（Python / C# / GDScript）。图片与截帧不入库，只留脚本
```

## 运行

```powershell
godot --path . --headless --import          # 首次必须，刷新 global_script_class_cache
godot --path .
```

导出 Windows 桌面端：`export_presets.cfg` 已配好单文件内嵌 pck，产物在 `build/`（不入库）。

导出 Web 版（nothreads 变体，无需 COOP/COEP 响应头，所有现代浏览器可跑）：

```powershell
mkdir build\web                          # 目标目录必须先存在，否则导出报错
godot --path . --headless --export-release "Web" "D:/mygame/build/web/index.html"
# 本地试玩：Web 版必须经 HTTP 访问（file:// 无法加载 pck）
python -m http.server 8137 --bind 127.0.0.1 --directory build\web
# 浏览器打开 http://127.0.0.1:8137/
```

## 素材管线

`assets/` 下的成品全部由 `tmp/` 里的脚本生成，脚本入库、中间图不入库，所以整条链路可复现：

- 丧尸帧：`tmp/ZombieAnim.cs` → 5 状态 20 帧 x 4 变体 = 80 张 128x96
- 拖曳者：ModelScope Qwen-Image 生成立绘（`tmp/gen/dragger/`，洋红底）→ `tmp/DraggerFrames.cs`（洋红抠图 + 最大连通域除影 + KMeans 32 + 30 帧整数平移）→ 96x96 一图 + 30 帧
- viewmodel：`tmp/VmRebuild.py`（掩码换材质）→ `tmp/VmFrames3.py`（降采样 + 量化）→ 20 帧
- DMR viewmodel：ModelScope Qwen-Image MCP 生 1 张母图（`tmp/mcp_gen.py` 调 `generate` 工具，`transparent=true`）
  → `tmp/VmDmr.py`（洋红抠图 + 裁掉左下袖子 + 向下/向右延伸 + 绕手套质心旋转合成 10 帧 + 28 色量化）
  → `assets/sprites/viewmodel/vm_dmr_*.png`
- 天空：`tmp/BuildSky.gd` → 2048x1024 等距柱状

## 自动化验证（不弹窗、不占桌面）

```powershell
# 逻辑回归：headless 探针（每章节奏 / 换章 / 过场 / 词条 / BOSS / 存档 / 弹道 / DMR / 暗角 / 震屏）
& "D:\DevTools\Godot\Godot_v4.7.2-stable_win64_console.exe" --path . --headless res://tmp/probe_runner.tscn
& "D:\DevTools\Godot\Godot_v4.7.2-stable_win64_console.exe" --path . --headless res://tmp/dmr_runner.tscn
& "D:\DevTools\Godot\Godot_v4.7.2-stable_win64_console.exe" --path . --headless res://tmp/vignette_runner.tscn
& "D:\DevTools\Godot\Godot_v4.7.2-stable_win64_console.exe" --path . --headless res://tmp/shake_runner.tscn

# 实机截帧：后台 headless Edge + CDP（需要先起 Web 服务，见上）
python tmp/web_play.py tmp/steps/transition2.json tmp/shots/transition2 "http://127.0.0.1:8137/index.html?dev=1&ch=0&skipcut=1"
python tmp/web_play.py tmp/steps/dmr2.json tmp/shots/dmr2 "http://127.0.0.1:8137/index.html?dev=1&ch=1&skipcut=1"
python tmp/web_play.py tmp/steps/fx2.json tmp/shots/fx2 "http://127.0.0.1:8137/index.html?dev=1&ch=0&skipcut=1"
python tmp/web_play.py tmp/steps/vignette.json tmp/shots/vignette "http://127.0.0.1:8137/index.html?dev=1&ch=0&skipcut=1"
```

导出与取证步骤见 `docs/build_desktop_web.md`。

`scripts/core/dev_bridge.gd`（Autoload `DevBridge`）**不带参数完全惰性**；带 `?dev=1` 才打开
`window.echo_cmd(json)` 指令通道与 `window.__echo` 状态回推。参数：`ch=N` 跳章、`skipcut=1` 跳过场。
指令：`look / act / tp / wave / kill / boss / skipcut / advance / aim / time / reload`。
**没有回血/无敌接口**（与强化词条红线一致）。桌面等价：`echo-streets.exe -- --dev=1 --ch=2`。

`docs/art_generation_todo.md` 是待人工生图的提示词清单，美术基调为现实硬核，禁止科幻装饰件。

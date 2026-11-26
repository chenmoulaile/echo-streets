# PDF 缺口审计 —— 四章 demo（WF-20261126）

> 审计对象：`tmp/pdf_text.txt`（页码按其中的 `===== PAGE n =====`）对照 `D:\mygame` 当前工作树（checkpoint `9021306`）。
> 角色：PDF 审计员。只读游戏代码，未改任何游戏源码与资源；本文是唯一产出。
> 证据分级：**[实测]** = 本轮跑过命令并看到输出；**[读到]** = 本轮读过文件（带路径行号）；**[推算]** = 由读到的数值算出，未实机验证；**[未知]** = 没查或查不到。

## 0. 结论速览

1. 四章现在是「同一关换四张皮」：每章 5 波，只有数量/间隔/倍数递增，没有波次类型差异，没有 BOSS，没有过场，没有特感技能，没有词条。**[读到]**
2. **阻断级发现：章节靠正常游玩打不完。** 全项目没有任何弹药补给（`Weapon.add_reserve()` 零调用方）。ch01 五波按血量乘数约需 11,992 点伤害，全章弹药每一发都命中弱点也只有 7,128 点。BOSS 做出来也是空枪对峙。已并入 `pacing`（PDF 五段式原文的推进段就含「资源拾取」）。**[读到]+[推算]**
3. **PDF 硬红线「单文件 ≤ 300 行」实际有 4 个文件在破线**，不止任务书说的 `hud.gd`：`zombie.gd` 341、`hud.gd` 332、`weapon.gd` 320、`player.gd` 316。此前「已全部满足（最大 zombie.gd 298）」的结论来自错误的量法（见 §1.3）。新增 `redline` bundle 作为其余 bundle 的前置。**[实测]**
4. BOSS 参考图可用：`boss_echo.png1.png`（红面罩重甲）与 `boss_echo.png2.png`（蓝面罩持锤）都是 512×512 洋红底像素立绘，与本机已验证的 `tmp/PxConv.cs` 抠图路线匹配；但只有 2 张，四个 BOSS 里 ch02/ch03 只能做换色变体。**[读到]**
5. 过场没有任何分镜素材（根目录 `image (3)~(8).png`、`perk_bullet.png` 是道具图标）。方案改为用真实关卡截帧当分镜，不押 AI 生图。**[读到]**
6. `data/wave_1~5.tres` 没有任何脚本或场景引用，README 里「波次由 data/wave_N.tres 驱动」不成立；真实波次由 `Level._make_waves()`（`scripts/level/level.gd:119`）从 `ChapterData.waves` 现建。**[读到]**

本轮 6 个 bundle（执行顺序即数组顺序）：`redline` → `boss` → `boss_roster` → `cutscene` → `pacing` → `specials`。`redline` 排第一不是因为比 BOSS 重要，而是后面五个都要往贴顶文件里加代码。局内词条按规则降为 P1（见 §6）。

**需要运行所有者知情的副作用**：审计中执行 `py -3` 时，本机的 Python Install Manager（`C:\Users\chenk\AppData\Local\Microsoft\WindowsApps\py.exe`）自动下载并安装了 Python 3.15.2（`py list` 显示此前 launcher 下无任何托管版本）。非本意，我没有卸载，是否移除由所有者决定。详见 §7。

## 1. 取证记录

### 1.1 实际执行的命令与输出

| # | 命令 | 输出（原文） | 结论 |
| --- | --- | --- | --- |
| 1 | `& D:/DevTools/Godot/Godot_v4.7.2-stable_win64_console.exe --path D:/mygame --headless res://tmp/chapter_flow_runner.tscn` | `=== CHAPTERFLOW pass=79 fail=0 ===`，`exit=0` | 章节契约基线成立 |
| 2 | 同上，`res://tmp/probe_runner.tscn` | `=== RESULT pass=34 fail=0 ===`，`exit=0` | 端到端契约基线成立 |
| 3 | `--headless --path D:/mygame --script res://tmp/_wf_pause_probe.gd`（一次性探针，跑完已删） | `RESULT frames_while_paused=6 (expect 6)` / `RESULT pausable_unhandled_input_while_paused=0 (expect 0)` / `RESULT always_input_hits_total=3 (expect 3)` / `RESULT pausable_unhandled_after_swallow=0 (expect 0)`，`exit=0` | 过场方案依赖的四条引擎事实成立 |
| 4 | `([System.IO.File]::ReadAllLines($f.FullName)).Count` 遍历 `scripts/**/*.gd` | `50 files, 50 with GC undercount`；超 280：`zombie.gd 341 (GC 299)`、`hud.gd 332 (GC 310)`、`weapon.gd 320 (GC 271)`、`player.gd 316 (GC 278)`、`game_manager.gd 294 (GC 261)`、`wave_spawner.gd 291 (GC 274)`、`chapter_builder.gd 285`；另测 `level.gd 174 (GC 153)`、`chapter_01_lobby.gd 277`、`chapter_02_office.gd 278` | 行数真相 |
| 5 | `git grep -n -E "add_reserve|ammo_box|AmmoPickup|pickup|kill_heal_amount" -- scripts scenes data` | 只有 `player.gd:72`、`player.gd:110`、`weapon.gd:157`（定义处） | 无弹药补给 |
| 6 | `git grep -n -E "wave_[0-9]\.tres|wave_config" -- scripts scenes` | 仅 `wave_spawner.gd:21` 一条注释 | `data/wave_*.tres` 是遗留文件 |
| 7 | `py list` | `3.15[-64]  *  Python 3.15.2  PythonCore  3.15.2` | 见 §0 副作用 |

第 3 项探针的第一次运行因自身 bug 报 `SCRIPT ERROR: Invalid assignment of property or key 'swallow' ...` 并挂到超时；随后 `Get-Process -Name "Godot*"` 确认无残留进程，修正后重跑得到上表输出。

### 1.2 读过的文件（结论出处）

`docs/wf/constraints_20261126.md`、`tmp/pdf_text.txt`（全文 15 页）、`README.md`、`.ai-memory/project_memory.md`（全文）、`scripts/level/`（`chapter_data.gd`、`level.gd`、`chapters.gd`、`chapter_01_lobby.gd` 全文；`chapter_02/03/04` 的波次与 objective 行）、`scripts/director/` 三件全文、`scripts/enemies/`（`zombie.gd`、`zombie_base.gd`、`zombie_sprite.gd` 全文；`zombie_steering.gd` 函数签名）、`scripts/core/`（`game_manager.gd`、`event_bus.gd`、`object_pool.gd`、`game_layers.gd`、`input_setup.gd` 全文）、`scripts/player/`（`player.gd`、`player_vitals.gd`、`player_shove.gd` 全文）、`scripts/weapons/`（`weapon.gd`、`weapon_ballistics.gd`、`weapon_data.gd` 全文）、`scripts/ui/`（`hud.gd`、`hud_widgets.gd`、`tutorial_flow.gd` 全文）、`scripts/components/health_component.gd`、`scenes/`（`main.tscn`、`director.tscn`、`wave_spawner.tscn`、四个丧尸场景）、`data/weapon_pistol.tres`、`data/weapon_shotgun.tres`、`data/wave_5.tres`、`tmp/ChapterFlow.gd`、`tmp/Shot.gd`、`tmp/linecheck.py`、`tmp/PxConv.cs` 头部与入口、`tmp/run_pxconvert.ps1`、`tmp/ZombieFrames2.py` 头部、`.gitignore`、`project.godot`（autoload 与显示段）；图片：`boss_echo.png1.png`、`boss_echo.png2.png`、`zombie_dragger.png`、`image (3).png`、`image (4).png`、`image (5).png`、`perk_bullet.png`。

### 1.3 行数为什么一直量错

`Get-Content` 不带 `-Encoding` 在 PS5 上按 GBK 解码 UTF-8：注释行末的「。」是 `E3 80 82`，解码器把尾字节 `82` 与紧随的换行 `0A` 配成一个双字节字符，换行被吞，两行并一行。`scripts` 下 50 个 `.gd` 无一幸免，少计约 7%。`.ai-memory/project_memory.md:366` 的「已全部满足（最大 zombie.gd 298）」与任务书里的「hud.gd 310 行」都是这个口径。唯一认可口径：

```powershell
Get-ChildItem scripts -Recurse -Filter *.gd | ForEach-Object { "{0,4}  {1}" -f ([System.IO.File]::ReadAllLines($_.FullName)).Count, $_.FullName }
```

## 2. PDF 逐条对照

状态含义：已实现 / 部分 / 缺失 / 不在本轮。页码为 `tmp/pdf_text.txt` 的 PAGE 序号（PDF 印刷页码 = PAGE − 2）。

| # | PDF 要求（出处） | 现状（证据） | 差距 | 优先级 | 归属 |
| --- | --- | --- | --- | --- | --- |
| R1 | 五段式曲线：安全屋整备→推进段→事件段→喘息段→高潮段（p.4 二(一)） | 每章 5 波同质配置，`chapter_01_lobby.gd:273-277`、`chapter_02_office.gd:274-278`、`chapter_03_atrium.gd:169-173`、`chapter_04_rooftop.gd:177-181` | 无波次类型，无整备/喘息/守点 | P0 | pacing |
| R2 | 推进段「资源拾取」；安全屋「补给」（p.4） | 无任何补给：`weapon.gd:157 add_reserve()` 零调用方 | 章节数学上打不完（§0 第 2 条） | P0（阻断） | pacing |
| R3 | 事件段：尸潮爆发、守点防御或特感组合战（p.4） | 无类型区分 | 缺三种事件 | P0 | pacing |
| R4 | 导演系统：压力值输入生命/弹药/受击间隔/视野内敌人密度，输出刷怪间隔与特感权重（p.4、p.8） | 已实现：`director.gd:122 _compute_pressure()` 四路加权，`director.gd:160 _apply_output()` 写回 spawner | 「视野内密度」用全场存活数近似 | P2 | later `pooling_perf` |
| R5 | 每章一个章节 BOSS，首发四个（p.5 表 2、p.7 二(六)） | 缺失；无任何 BOSS 脚本/场景 | 4 个 BOSS | P0 | boss + boss_roster |
| R6 | 每个 BOSS 分常规、狂暴、机制反转三阶段（p.7） | 缺失 | 三阶段状态机 | P0 | boss |
| R7 | 每个 BOSS 必须有可学习的反击点，禁止纯血量堆叠（p.7） | 缺失 | 弱点窗口、撞柱惩罚、道具/走位解法 | P0 | boss + boss_roster |
| R8 | 每章开场 30 至 60 秒过场，分镜图加字幕即可（p.7） | 只有 HUD 3.2 秒章节横幅（`hud.gd:23`、`hud.gd:321`）；无分镜素材 | 整套过场 | P0 | cutscene |
| R9 | 过场可跳过（任务书要求；PDF 原文无「可跳过」字样） | 缺失 | 跳过输入 | P0 | cutscene |
| R10 | 冲锋者：直线冲锋击倒玩家（p.5 表 2） | `scenes/zombie_charger.tscn` 与另两个特感都挂 `zombie.gd`，仅 `:33-35` 三个数值不同 | 专属技能 | P0 | specials |
| R11 | 自爆者：近身自爆逼迫走位（p.5） | 同上 | 专属技能 | P0 | specials |
| R12 | 尖啸者：呼叫周围尸群聚集（p.5） | 同上 | 专属技能 | P0 | specials |
| R13 | 拖曳者：长舌拖拽脱队玩家（p.5，原文 OCR 为「拖曽者」） | 无场景；`assets/sprites/zombie_dragger.png` 为 64×64 占位；无动画帧 | 场景 + 素材 + 技能（降级为钩拽） | P0 | specials |
| R14 | 杂鱼丧尸：慢速接近、围堵包抄（p.5） | 已实现：`zombie.gd` 分离力 + 导航追击 | 无 | — | — |
| R15 | 人形敌、追猎者（p.5） | 缺失 | 本轮不做 | P2 | later |
| R16 | 局内强化：章节内叠加、整章失败才清零、单条 ≤10%、同类上限 3 条、禁无敌/满血/无限弹药（p.5 二(四)、p.6 表 3） | 仅有钩子：`weapon_data.gd:75-79` 三个乘数字段无人写入；`player.gd:72-73` 击杀回复为 0 | 整套词条 | P1 | later `perks` |
| R17 | 现实军械六类各一把 + 科研特制层（p.5 二(三)） | 手枪、霰弹两把（`data/`） | 缺四类与科研层 | P2 | later `weapon_roster` |
| R18 | 弹药经济：弹匣与备弹构成资源管理（p.5） | 备弹字段齐全但无补给、无掉落 | 本轮只做最小补给箱，其余不做 | P1 | pacing（最小）/ later `ammo_economy` |
| R19 | 局外养成：武器工坊 + 图鉴档案（p.6） | 缺失 | 本轮不做 | P1 | later `workshop_codex` |
| R20 | BA 拓展模块：开关、三人 NPC、专属武器（p.6 二(五)） | 缺失 | 本轮不做 | P1 | later `ba_module` |
| R21 | 过程叙事依赖环境文件与电台对话；章节间以文件、电台、人物线索串联（p.4、p.7） | 缺失 | 本轮只做过场字幕 | P2 | later `safehouse_meta` |
| R22 | 每章 4 至 5 个关卡，讲述可独立体验的完整小事件（p.4） | 每章 1 个关卡、5 波 | 关卡数量与叙事 | P2 | later `levels_per_chapter` |
| R23 | 四章主题：街区爆发、校区坚守、地下实验室、风暴终局（p.4） | 现为 ECHO LOBBY / OFFICE FLOOR / MALL ATRIUM / ROOFTOP DECK | 主题不一致，需用户决定 | P2 | later `chapter_theme` |
| R24 | 通关时长合计约 3 至 5 小时（p.4） | 无实测；四章常规击杀 92/102/114/132（README） | 远未达到 | P2 | later `levels_per_chapter` |
| R25 | 守点关：管理弹药与工事时间（p.4） | `chapter_04_rooftop.gd:29` objective 写着 "HOLD THE ROOFTOP"，但机制仍是清波 | 守点计时；工事不做 | P0/P2 | pacing / later |
| R26 | AI 队友 3 名，指令 + 倒地互救（p.3、p.8） | 缺失 | 本轮不做 | P1 | later `ai_squad` |
| R27 | 处决镜头：`Engine.time_scale` 0.25，0.4 至 0.6 秒（p.8） | 已实现：`game_manager.gd` 的 `SLOWMO_SCALE 0.25` 与 0.4–0.6 钳制 | 细化不在本轮 | P2 | later `execution_cam` |
| R28 | 对象池化；同屏 60 只稳定 60 帧（p.8） | 丧尸已池化（`object_pool.gd`）；子弹/特效未池化；60 只未在真实关卡复现（记忆第 9 节） | 部分 | P2 | later `pooling_perf` |
| R29 | 存档 JSON 到 `user://`，含章节进度、工坊货币、图鉴数据（p.8） | 已实现章节进度（`version=2`）；无工坊/图鉴字段 | 部分 | P1 | later `workshop_codex` |
| R30 | 单文件不超过 300 行（p.8 表 5） | **4 个文件破线**（§1.1 第 4 项） | 红线违规 | P0 | redline / cutscene（hud.gd） |
| R31 | `res://data/` 词条数据、`res://scenes/` 按章节分目录（p.8 表 5） | `data/` 只有武器与遗留波次；场景未分章目录 | 部分 | P2 | later `perks` |
| R32 | pixelfx 特效库接入（p.8–9） | 缺失 | 本轮不做 | P2 | later `pixelfx` |
| R33 | 音频管线（p.10） | 缺失（`assets/audio` 未建） | 本轮不做 | P1 | later `audio` |
| R34 | 画面底座：3D 场景 + 纸片人 + 480×270 + 像素 HUD（p.7） | README 与记忆记录为已实现；本轮只间接验证（`CHAPTERFLOW 79/0` 含 World 网格数与天空断言） | 未逐项复验 | — | — |
| R35 | 丧尸纸片人 48×64 或 64×64；枪械 HUD 约 160×120（p.9–10 表 7） | 现为 96×96 立绘 / 128×96 帧；viewmodel 手枪 146×150、霰弹 259×150（记忆第 6 节） | 与表 7 不一致，但已经多轮人工验收 | 不处理 | — |

## 3. Bundle 总览与依赖

| 序 | id | 标题 | 独占文件数（含素材与探针） | 动到的共享文件 | 前置 |
| --- | --- | --- | --- | --- | --- |
| 1 | `redline` | 行数红线清欠 | 13 | player.gd / game_manager.gd / wave_spawner.gd（搬家也在这三个文件里做） | 无 |
| 2 | `boss` | BOSS 框架 + ch01 BOSS | 25 | event_bus.gd / game_manager.gd / level.gd / wave_spawner.gd | redline |
| 3 | `boss_roster` | ch02–ch04 三个 BOSS | 39 | boss_roster.gd / boss_base.gd / boss_moves.gd | boss |
| 4 | `cutscene` | 章节开场过场 + hud.gd 减负 | 30 | event_bus.gd / level.gd / README.md | 无 |
| 5 | `pacing` | 五段式节奏 + 补给箱 | 11 | event_bus.gd / level.gd / wave_spawner.gd / chapter_data.gd / README.md | redline |
| 6 | `specials` | 四特感专属技能 | 47 | event_bus.gd / level.gd / player.gd | redline、boss |

合入顺序按上表。并行执行时只要保证 `redline` 最先、`boss` 在 `boss_roster` 与 `specials` 之前即可；`cutscene` 与 `pacing` 彼此独立。规则：一个文件要么只属于一个 bundle 的独占清单，要么对所有 bundle 都是「只做定点小改」的共享文件，二者不能重叠——所以被 `redline` 搬家、之后还要被别的 bundle 加几行的 `player.gd`、`game_manager.gd`、`wave_spawner.gd` 一律登记为共享文件。

## 4. 跨 bundle 契约（先定死，避免各写各的）

- **`WaveSpawner.spawn_external(scene: PackedScene, pos: Vector3, cfg: WaveConfig = null) -> Node`**：由 `boss` 写入 `scripts/director/wave_spawner.gd`，签名不得改。走 `_get_pool(scene).acquire()`，落位 `pos`，`cfg` 非空时 `_apply_difficulty`，`_alive += 1` 并发 `zombie_count_changed`；池耗尽返回 null。`boss`（召唤物）与 `specials`（尖啸者呼叫）共用。
- **BOSS 不是丧尸池成员**：`BossBase` 不进 `GameLayers.GROUP_ZOMBIE`、不发 `zombie_died`（否则会扣坏 WaveSpawner 的存活计数）；它直接实例化挂在 `World` 下，死亡走 `boss_died` → `BossEncounter` → `GameManager.request_chapter_clear()`。可被击中靠 `collision_layer = GameLayers.ZOMBIE` 与 `Weakspot` 入 `GROUP_WEAKSPOT`。
- **章节通关扣留**：`GameManager.chapter_clear_held: bool` + `request_chapter_clear()`。高潮段开始时置 true，BOSS 死亡或玩家死亡时置 false；`start_level()` 复位。
- **BOSS 触发点**：`EventBus.wave_started(wave_index, …)` 且 `wave_index == def.wave`（`-1` 表示本章最后一波）。这样 `pacing` 改波次类型不会影响 BOSS 触发。
- **新 UI 一律自装、不碰 hud.gd**：`BossBar.ensure(level)`、`SegmentBanner.ensure(level)`、`CutscenePlayer.ensure(level)` 都在 `scripts/level/level.gd` 里各加一行。`scripts/ui/hud.gd` 只归 `cutscene`。
- **玩家失控原语**：`Player.apply_stagger(dir: Vector3, speed: float, duration: float)`，由 `specials` 写入；后续 BOSS 若要做冲撞击退直接复用。
- **素材管线走 C#**（`System.Drawing`，`Add-Type -Path … -ReferencedAssemblies System.Drawing`，照 `tmp/run_pxconvert.ps1`），不依赖 Python 环境（本机 Python 状态见 §7）。
- **行数口径**：只认 `[System.IO.File]::ReadAllLines`。

## 5. Bundle 规格

### 5.1 `redline` —— 行数红线清欠

```text
【定位】不是玩法缺口，是后面 5 个 bundle 的前置：按可靠口径现在就有 4 个文件破 PDF「单文件不超过 300 行」红线，另有两个贴顶文件马上要被加代码。
【行数唯一认可口径】("{0} {1}" -f ([System.IO.File]::ReadAllLines((Resolve-Path <path>))).Count, <path>)。禁止用 (Get-Content <path>).Count：PS5 默认按 GBK 解码 UTF-8，把「中文句号+换行」吞成一个字符，scripts 下 50 个 .gd 全部少计约 7%（实测 hud.gd 310→332、zombie.gd 299→341）。
【任务：纯搬家，括号内为目标上限】
1. scripts/enemies/zombie.gd（341 → ≤290）：_acquire_target / _target_valid / _has_line_of_sight / _update_sprite_facing 迁到新文件 scripts/enemies/zombie_senses.gd（class_name ZombieSenses，全 static、显式传参，与 scripts/enemies/zombie_steering.gd 同一模式）；_sync_anim / _is_sprinting 迁到 scripts/enemies/zombie_anim.gd（class_name ZombieAnim，static func sync(sprite, state, windup_left, sprinting) 与 static func is_sprinting(velocity, threshold)）。原处只留一行转发。
2. scripts/weapons/weapon.gd（320 → ≤285）：换弹状态机（_is_reloading / _reload_left 与 start_reload / cancel_reload / _tick_reload / _finish_reload_step / reload_progress 的状态部分）迁到 scripts/weapons/weapon_reload.gd（class_name WeaponReload extends RefCounted）。Weapon 上这五个公开方法签名不变、一行转发。
3. scripts/player/player.gd（316 → ≤275）：_apply_gravity / _apply_movement / _target_speed 迁到 scripts/player/player_move.gd（class_name PlayerMove，全 static）；_connect_health / take_damage / heal / is_alive / _on_health_changed / _on_died 迁进现有 scripts/player/player_vitals.gd（它就是「生命值结算规则」层，现 46 行）。Player 全部公开方法签名不变（take_damage / heal / is_alive / reset_player / active_weapon 等）。
4. scripts/core/game_manager.gd（294 → ≤275）：save_game 的 payload 组装、load_game、has_save、_player_health 迁到 scripts/core/save_io.gd（新增 static func build_payload(...)）。GameManager 保留 save_game() / load_game() / has_save() 三个签名一行转发；payload 字段与 version: 2 不变。
5. scripts/director/wave_spawner.gd（291 → ≤250）：_ensure_waves 的占位波次生成与 _validate_waves 迁到 scripts/director/wave_fallback.gd（class_name WaveFallback，static func build(count, base, growth, initial) -> Array[WaveConfig] 与 static func validate_all(waves) -> void）；_pick_spawn_position 迁到 scripts/director/spawn_points.gd（class_name SpawnPoints，static func pick(root, player, min_dist, rng, fallback_origin) -> Vector3）。
登记方式：player.gd、game_manager.gd、wave_spawner.gd 在 bundle 清单里属于 shared（boss / pacing / specials 之后还要各往里加几行），但上面的搬家仍由本 bundle 完成。
6. .ai-memory/project_memory.md：第 366 行「已全部满足（最大 zombie.gd 298）」是错的，改成实测结论；第 10 节踩坑表加一行「Get-Content 量行数少计」。
【硬约束】不改任何公开签名、信号、数值、执行顺序与注释里的「为什么」；不 commit；Godot 一次只跑一个实例，跑完退出，不留常驻进程；探针挂 get_tree().root，自己打印结果行后 quit。
【验收：逐条执行并把结果行贴进交付】
a. 新增探针 res://tmp/wf_redline_runner.tscn（脚本 tmp/WfRedlineProbe.gd，结束打印一行 === WFredline pass=N fail=M === 后 quit；退出码 1 属正常）全绿，至少断言：五个文件行数达标且 scripts 下无 .gd > 300；ZombieSenses / ZombieAnim / WeaponReload / PlayerMove / WaveFallback / SpawnPoints 六个类可加载；实例化 res://scenes/main.tscn 后 2 秒内有丧尸处于 CHASE 且 anim=run；手枪连续开火打空后自动换弹、1.6 秒后弹匣回到 12；player.take_damage(30.0) 后血量 70、heal(10.0) 后 80；GameManager.save_game() 后 load_game()["version"] == 2 且含 chapter_index；把 spawner 的 waves 清空后仍得到 5 波占位配置并 push_warning。
b. 回归：--headless res://tmp/probe_runner.tscn（本轮实测基线 === RESULT pass=34 fail=0 ===）、--headless res://tmp/chapter_flow_runner.tscn（本轮实测基线 === CHAPTERFLOW pass=79 fail=0 ===）、--headless res://tmp/ballistics_runner.tscn、--headless res://tmp/anim_runner.tscn、--headless res://tmp/save_runner.tscn、--headless res://tmp/title_flow_runner.tscn、带窗口 res://tmp/advance_runner.tscn、带窗口 res://tmp/hud_shot_runner.tscn。后六项的通过线见 .ai-memory/project_memory.md 第 8 节（本轮审计未跑）；要求不低于各自基线。
```

### 5.2 `boss` —— BOSS 框架 + 第一章 BOSS

```text
【目标】做出可复用的章节 BOSS 框架（三阶段 + 可学习反击点 + 血条 + 触发与通关扣留），并用它交付 ch01 的 BOSS。
【素材】根目录 boss_echo.png1.png 是 512×512 洋红底像素立绘（红面罩重甲），在 .gitignore 里不入库，成品必须落到 assets/。走本机已验证的 C# 路线，不要用 Python：
- 新建 tmp/BossFrames.cs（纯 ASCII，System.Drawing；编译方式照 tmp/run_pxconvert.ps1 的 Add-Type -Path D:\mygame\tmp\BossFrames.cs -ReferencedAssemblies System.Drawing）。入口 public static string Run(string src, string outDir, string prefix, int size, int k)：洋红抠图（判定照 tmp/PxConv.cs）→ 内容方形包围盒、脚底贴底边 → 面积平均降采样到 128×128 → 全局 KMeans 32 色 → alpha 二值化 → 写 assets/sprites/zombie_frames/<prefix>_idle_0..3.png（整体上下位移 0/1/2/1 px）、_hurt_0..1.png（位移 0/2 px 并压暗 30%）、_death_0..4.png（下沉 0/4/10/18/28 px、逐帧压暗 15%、越界裁掉）。只用整数像素平移，不旋转不缩放（像素画旋转会断线）。
- 新建 tmp/run_bossframes.ps1 调用它：输入 boss_echo.png1.png，prefix 用 boss_01。
- 跑 --headless --import 生成 .import；PNG 与 .import 一起入库。
【场景】scenes/boss.tscn（照 scenes/zombie_fodder.tscn 的节点结构手写）：根 CharacterBody3D 挂 scripts/boss/boss_base.gd；CollisionShape3D（CapsuleShape3D radius 0.55 / height 2.3）@y 1.15；HealthComponent；Sprite3D @y 1.344、pixel_size 0.021、billboard 1、alpha_cut 1、texture_filter 0，挂 scripts/enemies/zombie_sprite.gd、frame_prefix "boss_01"，material_override 用 shaders/zombie_hit_flash.gdshader（albedo_texture 指 boss_01_idle_0.png，sprite_size=(128,128)）；Weakspot（Area3D，collision_layer 8，collision_mask 0，monitoring false）@y 2.10，SphereShape3D 半径 0.28。
【scripts/boss/boss_base.gd】class_name BossBase extends CharacterBody3D（≤290 行）
- 状态机 enum State { ENTER, CHASE, TELEGRAPH, ACTIVE, RECOVER, STAGGER, DEAD }。configure(def: Dictionary) 在入树前调用（max_health / 速度表 / 精灵前缀 / pixel_size）。
- _ready：add_to_group("Boss")；不要进 GameLayers.GROUP_ZOMBIE（否则会被推挤、分离力、探针计数、WaveSpawner 存活统计误认）；collision_layer = GameLayers.ZOMBIE，collision_mask = GameLayers.MASK_ZOMBIE_BODY；Weakspot 入 GROUP_WEAKSPOT（PackedScene 不序列化组，照 zombie.gd 的 _ensure_weakspot_group 做法）；连接 HealthComponent 的 damaged / died。
- 移动：水平朝玩家直线移动（不挂 NavigationAgent），move_and_slide()；转向速率 150°/秒，提供 facing_dot(point) -> float。
- 阶段：血量比 > 0.6 为 1，0.3–0.6 为 2，≤ 0.3 为 3。跨阈值时发 EventBus.boss_phase_changed(boss, phase)，速度与招式表切到该阶段，着色器 tint_color 用暗红、tint_amount 0.35（P2）/ 0.6（P3）。
- take_damage(amount, is_weakspot, source)：按 def 的规则算乘数后调 HealthComponent.apply_damage；每次实际扣血后发 EventBus.boss_health_changed(当前, 上限) 与 EventBus.zombie_hit(self, 实际伤害, is_weakspot)（HUD 命中刻度直接复用）。受击不硬直（霸体），只有招式表里的 STAGGER。
- 死亡：State.DEAD，播 death，发 boss_died(self, killer)；节点保留 3.0 秒再 queue_free（让协程里的 await 自然走完，不要在有 await 挂起时立即 free）。abort() 供玩家死亡时调用。
- 给探针与招式层的接口：phase()、debug_state() -> String、health_node()、debug_force_phase(p)、telegraph(秒)、recover(秒)、enter_stagger(秒)、shockwave(圆心, 半径, 伤害)、spawn_minions(数量)、lock_dir()。
【scripts/boss/boss_moves.gd】class_name BossMoves，全 static 协程，入参 boss。三个通用招式：
- slam（震地）：前摇 0.7 秒（原地，精灵下沉 2 px）→ 以施法点为圆心的冲击环，半径 R、伤害 D；水平距离 ≤ R 且视线未被 WORLD 层挡住的玩家受伤 → 恢复 1.6 秒。表现：TorusMesh 无光照材质的环在 0.25 秒内从 0.2R 扩到 R 后销毁。不生成任何 Light3D（全项目运行时不留灯）。
- charge（冲撞）：前摇 0.6 秒（锁定方向）→ 沿锁定方向 9.5 m/s 冲最多 1.2 秒；水平距玩家 ≤ 1.3 米判命中（伤害 D）；is_on_wall() 判撞墙/撞柱 → 进 STAGGER 3.0 秒（惩罚窗口）；超时未撞 → 恢复 1.2 秒。
- summon（召唤）：前摇 1.2 秒原地不动（期间弱点倍率 ×2.5）→ 调 WaveSpawner.spawn_external() 生成 N 只 zombie_fodder.tscn，位置取距玩家 ≥ 8 米的刷怪点，入组 "BossMinion" → 恢复 1.0 秒。
【scripts/boss/boss_roster.gd】class_name BossRoster，全 static：static func def_for(chapter_id: String) -> Dictionary；const EXTRA_DEFS: Array[GDScript] = []（后续 bundle 把各自脚本的路径登记进来，各脚本提供 static func defs() -> Array[Dictionary]，按 chapter 字典的 "chapter" 匹配）。本 bundle 只放 ch01 这一条：
  id "boss_01"，chapter "chapter_01"，title "RIOT ECHO"，sprite "boss_01"，pos Vector3(0, 0, -14)，wave -1（= 本章最后一波），
  max_health 1100.0，armor 0.85，weakspot_mult 2.0，punish_mult 3.0，
  speed [1.5, 2.0, 2.3]，idle_gap [1.0, 0.6, 0.3]，
  slam {radius [3.4, 3.4, 4.2], damage [28, 28, 34], cooldown [5.0, 4.0, 3.0]}，
  charge {enabled [false, true, true], cooldown [0.0, 6.0, 4.5], damage 24.0}，
  summon {count [3, 3, 4], cooldown [12.0, 10.0, 8.0]}，
  p3_rule "SEAL"，hints ["ARMORED - AIM FOR THE VISOR", "IT CHARGES NOW - SIDESTEP", "VISOR SEALED - PUNISH AFTER THE CHARGE"]。
- 结算规则：窗口 = TELEGRAPH / RECOVER / STAGGER。弱点倍率 = 窗口内 punish_mult；否则 P3 且 p3_rule=="SEAL" 时 0.15，否则 weakspot_mult。躯干倍率 = P3 且 SEAL 时 0.0，否则 1.0 - armor。
- 「机制反转」的含义：P1–P2 是「面罩随时可打、躲开震地」，P3 反转成「躯干与面罩都封死，只有它冲撞后的踉跄窗口能打」——反转的是伤害规则，不许靠加血区分阶段。
【scripts/boss/boss_encounter.gd】class_name BossEncounter extends Node：static func ensure(level: Node, spawner: WaveSpawner) -> Node（幂等，挂在关卡根下，节点名 "BossEncounter"）。
- 监听 EventBus.wave_started：波序号等于目标波（def.wave，-1 则 spawner.total_waves() - 1）且本章有 def 时，先置 GameManager.chapter_clear_held = true，1.2 秒后在 def.pos 生成 BOSS，发 EventBus.boss_spawned(boss, title, max_health)。
- 监听 boss_died：把 "BossMinion" 组里的活体逐个 take_damage(99999.0, false, player)（走正常死亡流程，计入击杀），置 chapter_clear_held = false，调 GameManager.request_chapter_clear()。
- 监听 game_state_changed == DEAD：boss.abort() 并解除扣留。提供 debug_spawn() 给探针。
【scripts/ui/boss_bar.gd】class_name BossBar extends CanvasLayer，layer 2，static func ensure(level)。平时隐藏；收到 boss_spawned 显示：上中 y=84 标题（字号 9，琥珀色）、y=98 血条 220×5（1 px 硬边、无圆角，画法照 HudWidgets 的 HealthBar）、右侧 3 个阶段刻度。boss_health_changed 时刷新；进入新阶段时把 def.hints[phase-1] 在血条下方显示 3.0 秒；连续 6 次非弱点命中时显示 "ARMORED - AIM FOR THE VISOR" 3.0 秒（每个 BOSS 一次）；boss_died 显示 "ECHO DOWN" 2.0 秒后隐藏。不画框、不加发光。不改 scripts/ui/hud.gd。
【接线：共享文件，只做定点小改】
- scripts/core/event_bus.gd 末尾新增：signal boss_spawned(boss: Node, title: String, max_health: float)、signal boss_health_changed(current: float, max_value: float)、signal boss_phase_changed(boss: Node, phase: int)、signal boss_died(boss: Node, killer: Node)。
- scripts/core/game_manager.gd：新增 var chapter_clear_held: bool = false；_on_all_waves_cleared() 首行加 if chapter_clear_held: return；新增 func request_chapter_clear() -> void：若 _wave_spawner != null 且 _wave_spawner.current_phase() != WaveSpawner.Phase.FINISHED 直接返回（BOSS 比护卫先死不能通关），否则调 _on_all_waves_cleared()；start_level() 里复位 chapter_clear_held = false。
- scripts/director/wave_spawner.gd：新增 spawn_external（签名见审计 §4，后续 bundle 复用，不得改）。
- scripts/level/level.gd：_ready() 里 _load_chapter(...) 之后加 BossEncounter.ensure(self, _spawner) 与 BossBar.ensure(self)，以及对应 preload。
【验收】
a. --headless res://tmp/wf_boss_runner.tscn（脚本 tmp/WfBossProbe.gd，挂 get_tree().root，打印 === WFboss pass=N fail=M === 后 quit）全绿，至少断言：def 结构合法（三阶段、hints 3 条、HP × 2.2 ≤ 章节弹药伤害预算——预算从 Player 实际武器槽读 data.damage × pellets × (弹匣 + 备弹)，不写死）；boss_01 的 11 张帧图存在且 128×128；生成后节点在 World 下、collision_layer 含 GameLayers.ZOMBIE、不在 GROUP_ZOMBIE、Weakspot 在 GROUP_WEAKSPOT；P1 躯干吃 22 伤害只扣 3.3、面罩扣 44；把血量压到 60% 与 30% 各收到一次 boss_phase_changed 且 tint_amount > 0；P3 非窗口面罩只扣 6.6、STAGGER 窗口内扣 132；charge 撞柱后 debug_state() == "STAGGER" 且持续 ≥ 2.9 秒；slam：圈内玩家扣 28、前摇内走出圈外扣 0、隔柱扣 0；summon 生成数等于 N 且都在 BossMinion 组；BOSS 死亡只发一次 boss_died、3.2 秒内节点被释放、Minion 全部死亡；ch01 下 chapter_clear_held 复位为 false；GameManager.set_chapter(3) 后击杀 BOSS → 状态 LEVEL_COMPLETE 且 Hud 状态文字为 "DEMO CLEARED   -   R TO RESTART"；全程场景树里没有任何 Light3D。
b. 回归（贴结果行）：chapter_flow_runner（基线 79/0）；带窗口 advance_runner（记忆基线 14/0；它靠 all_waves_cleared 换章，现在会被扣留——在 tmp/AdvanceProbe.gd 触发后调用 BossEncounter 的 debug_spawn() 再 boss.take_damage(999999.0, false, player)，断言数不变）；probe_runner（基线 34/0）；smoke_test；带窗口 soak_runner（--disable-vsync --max-fps 0）。需要时同样修 tmp/smoke_test.gd、tmp/Soak.gd、tmp/stress_test.gd 的换章触发方式。
c. 新增与改动文件全部 ≤ 300 行；四个共享文件的改动不超过上面列出的内容。
```

### 5.3 `boss_roster` —— 第二至第四章 BOSS

```text
【目标】用 boss bundle 的框架补齐 ch02 / ch03 / ch04 三个 BOSS，每个的三阶段各有一条不同的「机制反转」，第四章打完仍是 demo 结束。前置：boss 已合入。
【素材】根目录 boss_echo.png2.png（蓝面罩持锤，512×512 洋红底）可直接做 ch04；ch02、ch03 没有独立原图，用换色变体。
- 用 tmp/BossFrames.cs 的 Run 从 boss_echo.png2.png 生成前缀 boss_04 的 11 帧。
- 新建 tmp/BossRecolor.cs（纯 ASCII，System.Drawing）：public static string Run(string framesDir, string srcPrefix, string dstPrefix, int r, int g, int b)——读 srcPrefix 的 11 帧，对满足藏青掩码（亮度 < 100 且 b > r + 18）的像素做色相替换为指定色（保持明度排序，做法照记忆第 6 节的 GUN_LUT 思路），其余像素原样拷贝，输出 dstPrefix 的同构 11 帧。boss_02 = boss_01 帧换锈棕（110, 62, 34），boss_03 = boss_01 帧换病绿（62, 96, 52）。
- 新建 tmp/run_bossrecolor.ps1；跑 --headless --import。
【boss_base.gd 增加三个通用开关（共享文件，定点小改）】结算时读 def：
- face_rule："NONE"（默认）/ "FACE"：命中来自正面（facing_dot(玩家位置) > 0）时躯干按装甲算，来自背面全伤 / P3 反转为 "FACE_FLIP"：装甲换到背面。实现上在 take_damage 里按 source 的位置判正背面即可。
- linked_shield：P3 且 "BossMinion" 组里还有活体时，全部伤害 × 0.1。
- core_swap：P3 时把 Weakspot 节点 position.y 改成 def.core_y，原面罩位置按躯干结算。
【boss_moves.gd 增加一个招式（共享文件，定点小改）】sweep（挥锤）：前摇 0.7 秒 → 以自身朝向为中心 ±70°、半径 2.8 米的扇形命中，伤害 D → 恢复 1.4 秒。表现：TorusMesh 半环在 0.2 秒内扫过扇形。
【scripts/boss/boss_defs_b.gd】（class_name BossDefsB，static func defs() -> Array[Dictionary]）
- ch02 "BREAKER"：id boss_02，chapter chapter_02，sprite boss_02，pos Vector3(0, 0, -16)，max_health 1250.0，armor 0.9，face_rule "FACE"（P3 为 "FACE_FLIP"，速度 ×1.25，sweep 冷却 −30%）；招式 sweep（damage 34，cooldown [4.5, 4.0, 3.0]）+ charge（cooldown [7.0, 6.0, 5.0]，P1 起启用）。hints ["FRONT IS ARMORED - GET BEHIND IT", "IT TURNS FASTER NOW", "ARMOR MOVED TO ITS BACK - SHOOT FROM THE FRONT"]。可学习点：绕背打；P3 反转后改正面输出并退开挥锤。
- ch03 "CHOIR"：id boss_03，chapter chapter_03，sprite boss_03，pos Vector3(0, 0, -13)，max_health 1400.0，armor 0.85；招式 summon（count [4, 4, 5]，cooldown [8.0, 8.0, 7.0]）+ charge + slam；linked_shield true。hints ["IT CALLS THEM - INTERRUPT THE SUMMON", "KEEP MOVING", "LINKED - KILL THE ADDS FIRST"]。可学习点：前摇 1.2 秒打它打断召唤；P3 反转为「先清召唤物否则打不动」。
【scripts/boss/boss_defs_c.gd】（class_name BossDefsC，static func defs() -> Array[Dictionary]）
- ch04 "ECHO PRIME"：id boss_04，chapter chapter_04，sprite boss_04，pos Vector3(0, 0, -12)，max_health 1600.0，armor 0.85；三招全开且冷却最短（slam cooldown [4.0, 3.5, 2.8]，charge [6.0, 5.0, 4.0]，summon count [3, 4, 4] cooldown [10.0, 9.0, 8.0]）；core_swap true，core_y 1.30。hints ["AIM FOR THE VISOR", "NO MORE WARNINGS", "CORE EXPOSED - AIM LOWER"]。可学习点：P3 弱点从面罩下移到胸口，原来瞄的位置变成装甲——瞄点反转。死亡后走既有 LEVEL_COMPLETE 流程显示 "DEMO CLEARED"。
【接线】scripts/boss/boss_roster.gd 的 EXTRA_DEFS 登记上面两个脚本（共享文件，两行）。各 BOSS 的 pos 只是起点：必须用 intersect_ray（掩码 GameLayers.WORLD）确认到玩家出生点无遮挡，被挡就在同章另选一点并写进 def。
【验收】
a. --headless res://tmp/wf_boss_roster_runner.tscn（脚本 tmp/WfBossRosterProbe.gd，挂 get_tree().root，打印 === WFboss_roster pass=N fail=M === 后 quit）全绿，至少断言：四章 def 齐全且 id / title / sprite 互不相同；boss_02 / boss_03 / boss_04 共 33 张帧图存在且 128×128，boss_02 与 boss_01 至少 20% 像素不同（证明确实换色）；每章 HP × 2.2 ≤ 该章弹药伤害预算；ch02：正面 22 伤害扣 2.2、背面扣 22，进 P3 后反过来；ch03：有 Minion 时扣 2.2、清掉 Minion 后扣 22；ch04：P1 面罩扣 44，进 P3 后 Weakspot.position.y ≈ 1.30、原面罩位置按躯干结算、胸口在窗口内扣 132；四章 BOSS 各自死亡都只发一次 boss_died 并解除扣留；set_chapter(3) 下击杀 ch04 BOSS → LEVEL_COMPLETE 且 Hud 状态文字为 "DEMO CLEARED   -   R TO RESTART"；全程无 Light3D。
b. 回归（贴结果行）：wf_boss_runner、chapter_flow_runner（基线 79/0）、带窗口 advance_runner。
c. 所有文件 ≤ 300 行。
```

### 5.4 `cutscene` —— 章节开场过场 + hud.gd 减负

```text
【目标】每章开场 30–60 秒、可跳过、无音频的分镜过场；顺手把 scripts/ui/hud.gd 从 332 行降到 ≤ 270（PDF 红线 300；任务书说的 310 是错误口径的数字）。
【已实测、可直接依赖的引擎事实】get_tree().paused = true 时：SceneTree.process_frame 照常每帧发出；PROCESS_MODE_INHERIT 的节点收不到 _unhandled_input；PROCESS_MODE_ALWAYS 的节点照常收 _input；在 _input 里 set_input_as_handled() 能挡住 _unhandled_input。命令 --headless --script res://tmp/_wf_pause_probe.gd，输出 RESULT frames_while_paused=6 / pausable_unhandled_input_while_paused=0 / always_input_hits_total=3 / pausable_unhandled_after_swallow=0（一次性探针已删，数字见 docs/pdf_gap_audit.md §1.1）。
【分镜图来源】项目里没有任何分镜素材（根目录 image (3)~(8).png 与 perk_bullet.png 是道具图标）。不要依赖 AI 生图（记忆第 6 节：ModelScope 401、trae_draw_image 504）。用真实关卡截帧当分镜：
- 新增 tmp/CutsceneShots.gd 与 res://tmp/wf_cutscene_shot_runner.tscn（必须带窗口，headless 抓不到画面）：对每章 GameManager.set_chapter(i) 后实例化 res://scenes/main.tscn，调 WaveSpawner.stop()，隐藏 Hud / TutorialFlow / SettingsPanel，按 scripts/ui/cutscene_data.gd 里 poses_for(chapter) 给的 5 组 {pos, yaw_deg, pitch_deg} 摆玩家，等 3 帧，存 assets/cutscene/ch0N_k.png（N=1..4，k=1..5，共 20 张，480×270）。
- 跑 --headless --import；PNG 与 .import 一起入库。
【新文件】
1. scripts/ui/cutscene_data.gd（class_name CutsceneData，全 static）：static func panels_for(chapter_index: int) -> Array[Dictionary]，每项 {"shot": "res://assets/cutscene/ch01_1.png", "text": "..."}，每章 5 格；static func poses_for(chapter_index: int) -> Array[Dictionary]。字幕用英文大写短句（与现有 HUD、教程同一语言口径），每格不超过 2 行、每行不超过 44 字符；中文原意写在同文件注释里供人工审稿。文案只许引用现有地点（大堂 / 办公层 / 商场中庭 / 天台），不要写 PDF 里的校区、实验室。参考节拍（可改写，每章必须能单独看懂）：ch01 幕墙外的城市静了四十分钟 → 电台叫你上天台 → 大堂此刻是空的 → 检查弹药，正门从外面顶死 → 它们上来了，守住大堂；ch02 电梯停在办公层 → 工位间有动静 → 玻璃会议室里的是同事 → 别开那扇门 → 清出通往中庭的路；ch03 中庭广播还在放 → 扶梯卡在半程 → 二层环廊有影子 → 守住中庭等电梯恢复；ch04 天台风大 → 停机坪的灯还亮 → 最后一段路 → 那东西也上来了 → 打完它。
2. scripts/ui/cutscene_player.gd（class_name CutscenePlayer extends CanvasLayer）：static var enabled_for_run: bool = false（EventBus.run_started 置 true——只有从标题屏点 START 进来的真实一局才播；探针直接实例化 main.tscn 时不会播，现有探针不受影响）；static func ensure(level: Node) -> Node（幂等）；static func skip_all()；func is_active() -> bool；func panel_index() -> int。
【播放规则】监听 EventBus.chapter_started → 置 get_tree().paused = true、GameManager.ui_modal = true，发 EventBus.cutscene_started(index)。节点 process_mode = Node.PROCESS_MODE_ALWAYS，layer = 6（Hud=2、Title=3、Settings=4 之上）。输入全部在 _input 里处理并 set_input_as_handled()：interact（E）/ jump（Space）/ fire（左键）下一格；pause（ESC）跳过全部。每格：上下各 28 px 黑边，内居中 384×216 贴图（TextureRect，NEAREST，每秒 1 px 的整数像素上下漂移，不缩放不旋转），底部字幕带打字机 30 字/秒，右下 "E / SPACE  NEXT   ESC  SKIP"，底部居中 5 个进度点。每格自动停留 7.0 秒（字幕读完至少再停 2.5 秒），5 格合计 35 秒，落在 30–60 秒。贴图缺失时画深灰卡片加章节标题，不报错不卡死。结束：发 EventBus.cutscene_ended(index, skipped)，GameManager.ui_modal = false；若 GameManager.state() == PLAYING 则 get_tree().paused = false 且 Input.mouse_mode = CAPTURED。死亡后按 R 重开不会重发 chapter_started，所以不重播；换章重播一次。
【hud.gd 减负（本 bundle 独占 hud.gd，其它 bundle 不许碰）】新建 scripts/ui/hud_status.gd（class_name HudStatus extends Control），把 _build_status_text() 建的九个控件（细杆 / 章节号 / WAVE / KILLS / 威胁 / 状态文字 / 章节标题 / 副标题 / 教程提示）、COL_* 颜色常量、横幅与教程的淡入淡出（_process 那两段）、_refresh_threat() 整体搬进去，公开：show_chapter(index, total, title, objective)、set_wave(n)、set_kills(n)、set_threat(word, alive)、set_state_text(text)、show_tutorial(text)、title_label() -> Label、tick(delta)。scripts/ui/hud.gd 只留 layer、HudWidgets、EventBus 接线与转发；必须保留 var _chapter_title: Label，在 _build_ui() 里指向 _status.title_label()（tmp/ChapterFlow.gd 靠 hud.get(&_chapter_title) 断言横幅标题，不许破坏）。章节横幅行为不变：过场期间树是暂停的，横幅计时不会走，过场结束后照常显示 3.2 秒。
【接线：共享文件，定点小改】scripts/core/event_bus.gd 末尾加 signal cutscene_started(chapter_index: int) 与 signal cutscene_ended(chapter_index: int, skipped: bool)；scripts/level/level.gd 在 _load_chapter(...) 调用之前加 CutscenePlayer.ensure(self) 及对应 preload（必须在 chapter_started 发出前入树）；README.md 操作表补一行跳过键位。
【验收】
a. --headless res://tmp/wf_cutscene_runner.tscn（脚本 tmp/WfCutsceneProbe.gd，挂 get_tree().root，打印 === WFcutscene pass=N fail=M === 后 quit）全绿，至少断言：四章各 5 格、每格文案非空且不超过 2×44 字符、总时长 30–60 秒；20 张 assets/cutscene/ch0N_k.png 存在且 480×270；enabled_for_run 为 false 时实例化 main.tscn 不出现过场、树不暂停；置 true 后 chapter_started → get_tree().paused == true、GameManager.ui_modal == true、收到 cutscene_started(0)；此时用 Input.parse_input_event 送 E 键 → panel_index 加 1；送 ESC → 收到 cutscene_ended(0, true)、树取消暂停、ui_modal == false、鼠标 CAPTURED；不送输入等 8 秒（可把 Engine.time_scale 调到 10）→ panel_index 自动加 1；过场激活期间送左键，玩家弹药不变；emit run_started 后 enabled_for_run 变 true；hud.gd ≤ 270 行、hud_status.gd ≤ 220 行。
b. 回归（贴结果行）：chapter_flow_runner（基线 79/0，含 HUD 标题断言）；title_flow_runner（它按 START 进主场景，会被过场挡住——在 tmp/TitleFlowHarness.gd 点 START 后调 CutscenePlayer.skip_all()，断言数不变）；带窗口 hud_shot_runner（7 张截帧）；带窗口 advance_runner。
c. 场景树里无 AudioStreamPlayer、无 Light3D。
```

### 5.5 `pacing` —— 五段式节奏 + 资源拾取

```text
【目标】把四章同质的 5 波改成 PDF 五段式（整备 / 推进 / 事件 / 喘息 / 高潮），四章事件段类型互不相同；补上「资源拾取」。
【证据】四章 d.wave(...) 只有数值递增（chapter_01_lobby.gd:273-277、chapter_02_office.gd:274-278、chapter_03_atrium.gd:169-173、chapter_04_rooftop.gd:177-181）；Weapon.add_reserve()（weapon.gd:157）零调用方；手枪 22 伤害 / 12+60 发、霰弹 8×11 / 6+24 发（data/weapon_*.tres 与 weapon_data.gd 默认值）；ch01 五波按血量乘数约需 11,992 点伤害，全章弹药全部命中弱点也只有 7,128 点（静态推算，未实机验证）。data/wave_1~5.tres 没有任何引用，不要改它们；README 里「波次由 data/wave_N.tres 驱动」是错的。
【A. 数据层】
- scripts/director/wave_config.gd：新增 enum Kind { PREP, ADVANCE, HORDE, SQUAD, HOLD, BREATH, CLIMAX }、@export var kind: Kind = Kind.ADVANCE、@export var hold_time: float = 0.0；运行期 var _hold_left: float 与 func begin()（HOLD 时 _hold_left = hold_time）、func tick(delta) -> bool（返回「本帧刚归零」）、func allows_spawn() -> bool（PREP 恒 false；HOLD 归零后 false；其余 true）、func allows_clear() -> bool（HOLD 归零前 false）、func is_timed() -> bool（PREP 或 HOLD）、static func label(kind: int) -> String（"PREP" / "ADVANCE" / "HORDE" / "SQUAD" / "HOLD" / "BREATHE" / "BOSS"）、static func parse(name: String) -> Kind。validate()：PREP 允许 total_count == 0，其余仍须 > 0；HOLD 必须 hold_time > 0。
- scripts/level/chapter_data.gd（共享，定点小改）：wave(...) 末尾追加 kind: String = "advance" 与 hold: float = 0.0 并写进字典；新增 var supply_points: Array = [] 与 func add_supply(points: Array) -> ChapterData；validate() 增加 kind 可解析、supply_points 距玩家出生点 ≥ 3 米且 y 约为 0。
【B. 生成器：scripts/director/wave_spawner.gd（共享，定点小改，合入后 ≤ 300）】
- _begin_wave()：取到 cfg 后 cfg.begin()，发 EventBus.wave_segment_changed(_wave_index, int(cfg.kind), WaveConfig.label(int(cfg.kind)))；若 cfg.kind == PREP 则 _phase = Phase.REST、_timer = maxf(cfg.prepare_time, 0.0) 后 return（不开队列、不刷怪，倒计时结束自动进下一段）。
- _process()：对当前波 cfg 调 tick(delta)；返回 true 且 _phase == WAITING_CLEAR 时补调一次 _check_cleared()（守点倒计时归零而场上已清空时要能结算）；cfg.is_timed() 时每 0.1 秒发一次 EventBus.segment_countdown(剩余秒数)。
- _tick_spawn()：开头加 if not waves[_wave_index].allows_spawn(): _timer = 0.2; return。
- _check_cleared()：条件追加 or not waves[_wave_index].allows_clear()。
- 新增 func skip_prep()（仅当前段为 PREP 时 _timer = 0.0）与 func debug_goto_wave(index: int)（清队列、release_all、_alive = 0、_wave_index = index - 1、_phase = REST、_timer = 0.0；只给探针用）。
【C. 关卡接线：scripts/level/level.gd（共享，定点小改）】_make_waves() 补 cfg.kind = WaveConfig.parse(String(w.get("kind", "advance"))) 与 cfg.hold_time = float(w.get("hold", 0.0))；_load_chapter() 末尾（几何建完后）加 SupplyLayer.build(_data, _world) 与 SegmentBanner.ensure(self)。
【D. 节拍表：新文件 scripts/level/chapter_beats.gd】class_name ChapterBeats，static func apply(chapter_id: String, d: ChapterData) -> void，内含波次与补给点两张表。四个章节脚本的 _waves(d) 调用替换成一行 ChapterBeats.apply(d.id, d)（chapter_01_lobby.gd 现 277 行、chapter_02_office.gd 现 278 行，不许把节拍表写回章节文件）；chapter_03_atrium.gd:29 的 objective 改成 "HOLD THE ATRIUM"。参数顺序 d.wave(total, max_alive, interval, special_ratio, speed, health, prepare, rest, kind, hold)：
- S1 整备 PREP：d.wave(0, 0, 1.0, 0.0, 1.0, 1.0, 20.0, 0.0, "prep")（ch04 用 25 秒）。不刷怪；按 E 提前开门。
- S2 推进 ADVANCE：ch01 (18, 8, 1.6, 0.04, 1.00, 1.00, 2.5, 5.0)；ch02 (20, 8, 1.5, 0.08, 1.02, 1.05, 2.5, 5.0)；ch03 (22, 10, 1.4, 0.10, 1.04, 1.08, 2.5, 5.0)；ch04 (24, 10, 1.3, 0.12, 1.06, 1.10, 2.5, 5.0)。
- S3 事件：ch01 尸潮 (34, 22, 0.55, 0.14, 1.08, 1.12, 3.0, 4.0, "horde")；ch02 特感组合战 (24, 12, 1.1, 0.50, 1.10, 1.16, 3.0, 4.0, "squad")；ch03 守点 (40, 16, 1.1, 0.20, 1.10, 1.20, 3.0, 4.0, "hold", 45.0)；ch04 守点 (44, 20, 1.0, 0.26, 1.12, 1.20, 3.0, 4.0, "hold", 60.0)。
- S4 喘息 BREATH：ch01 (5, 3, 3.0, 0.0, 0.90, 0.90, 2.5, 10.0, "breath")；ch02 (6, 3, 2.8, 0.0, 0.90, 0.90, 2.5, 10.0, "breath")；ch03 同 ch02；ch04 (8, 4, 2.5, 0.0, 0.90, 0.90, 2.5, 10.0, "breath")。
- S5 高潮 CLIMAX（BOSS 护卫；BOSS 本体由 BossEncounter 在本段开始时生成）：ch01 (6, 6, 1.5, 0.0, 1.0, 1.0, 3.0, 0.0, "climax")；ch02 (8, 8, 1.4, 0.0, 1.0, 1.0, 3.0, 0.0, "climax")；ch03 同 ch02；ch04 (8, 8, 1.2, 0.0, 1.0, 1.0, 3.0, 0.0, "climax")。
【E. 资源拾取：新文件 scripts/level/ammo_crate.gd、scripts/level/supply_layer.gd】
- AmmoCrate（class_name AmmoCrate extends Area3D，入组 "AmmoCrate"）：碰撞层 INTERACT、掩码 PLAYER；视觉是 0.55×0.32×0.36 的 BoxMesh，无光照材质、albedo 贴 assets/sprites/ammo_box.png、NEAREST；body_entered 命中玩家后一次性生效并隐藏、关闭监测：遍历 Player/CameraRig/Camera3D/WeaponMount 下的 Weapon 节点调 add_reserve()——data.shotgun_viewmodel 为 true 的 +6 发，其余 +24 发（受 max_reserve_ammo 钳制）；随后对当前手持武器补发一次 EventBus.ammo_changed(mag, reserve)（add_reserve 会广播非手持武器的弹药，不补发会把 HUD 弹药数字换成另一把枪）；发 EventBus.supply_picked_up(kind, amount)。
- SupplyLayer（class_name SupplyLayer，static func build(data: ChapterData, world: Node3D) -> int）按 data.supply_points 生成箱子。
- 数量由预算不等式反推，起始值 ch01–ch03 每章 8 个、ch04 10 个；位置写在 ChapterBeats 的补给点表里，必须站在地面上、不在任何碰撞体内部、不与刷怪点重合（ch01 两侧柱间 x 约 ±8.5；ch02 主走道；ch03 中庭地面与环廊；ch04 停机坪边缘）。
【F. 段落横幅：新文件 scripts/ui/segment_banner.gd】class_name SegmentBanner extends CanvasLayer，layer 2，static func ensure(level)。收到 wave_segment_changed 时在画面上中 y=44 显示段名（字号 12，琥珀色，3.0 秒后淡出）；PREP / HOLD 期间横幅下方常驻倒计时（如 0:18）与一行 9 号字提示——PREP："FIND SUPPLIES   -   E TO OPEN"，HOLD："HOLD POSITION"；supply_picked_up 时右下短暂显示 "+24" 或 "+6"。样式照 Hud：1 px 硬边、无框、无发光。不改 scripts/ui/hud.gd（左上角 WAVE 1–5 保留，横幅负责宣布段名）。
【G. 共享文件】scripts/core/event_bus.gd 末尾加 signal wave_segment_changed(wave_index: int, kind: int, label: String)、signal segment_countdown(seconds_left: float)、signal supply_picked_up(kind: int, amount: int)；README.md 四章表的击杀目标改成新的常规击杀数（ch01 63 / ch02 58 / ch03 76 / ch04 84，另加各章 BOSS），并删掉「波次由 data/wave_N.tres 驱动」的说法。
【验收】
a. --headless res://tmp/wf_pacing_runner.tscn（脚本 tmp/WfPacingProbe.gd，挂 get_tree().root，打印 === WFpacing pass=N fail=M === 后 quit）全绿，至少断言：四章 waves 的 kind 序列都是 [PREP, ADVANCE, 事件, BREATH, CLIMAX]；事件段类型 ch01=HORDE、ch02=SQUAD、ch03=HOLD、ch04=HOLD；Level._make_waves(data) 产出的 WaveConfig 数量与 kind 一致；PREP 段 3 秒内没有任何活着的丧尸并收到 ≤ 20 的倒计时，调 skip_prep() 后 1 秒内收到 wave_started(1, …)；ch03 用 debug_goto_wave(2) 跳到守点段并逐帧秒杀刷出的丧尸：hold_time − 0.5 秒之前没有 wave_cleared(2)，之后 2 秒内收到（可把 Engine.time_scale 调到 5）；实例化 ch01 后 "AmmoCrate" 组节点数等于 supply_points.size()，开一枪后把玩家传送到第一个箱子，10 个物理帧后箱子失效、手枪备弹 60→84、HUD 最后一次 ammo_changed 仍是手枪的数值；每章箱子不在任何 StaticBody3D 的 AABB 内；弹药预算不等式（每章）：Σ(每把武器 弹匣+备弹+箱子补给) × damage × pellets ≥ 1.2 × (Σ各波 total × 100 × health 乘数 + 本章 BOSS 血量)，BOSS 血量从 BossRoster 取，未合入时按 0；所有改动文件 ≤ 300 行。
b. 回归（贴结果行）：chapter_flow_runner（基线 79/0）、probe_runner（基线 34/0）、带窗口 advance_runner、带窗口 soak_runner（--disable-vsync --max-fps 0）、smoke_test。
```

### 5.6 `specials` —— 四种特感专属技能

```text
【目标】冲锋者冲撞、自爆者自爆、尖啸者呼叫、拖曳者钩拽（拖曳者按「成本高的可降级」处理）。前置：redline 与 boss 已合入（需要 player.gd 的行数余量与 WaveSpawner.spawn_external()）。
【证据】三个特感场景挂的都是同一个 scripts/enemies/zombie.gd（scenes/zombie_charger.tscn / zombie_bomber.tscn / zombie_screamer.tscn 的根 script），只有 :33-35 的 attack_damage / max_health / move_speed 不同；拖曳者连场景都没有，assets/sprites/zombie_dragger.png 是 64×64 占位图，帧目录里没有 zombie_dragger_* 帧；根目录 zombie_dragger.png（512×512 洋红底爬行者立绘）是可用原图，但在 .gitignore 里，成品必须落到 assets/。
【A. 公共底座：scripts/enemies/zombie_skill.gd】class_name ZombieSkill extends RefCounted：enum Skill { CHARGE, EXPLODE, SCREAM, HOOK }；冷却字段与 func tick_cooldown(delta)、func ready() -> bool、func start_cooldown(seconds)；static func find_spawner(tree) -> WaveSpawner（取 GROUP_WAVE_SPAWNER）；static func announce(kind, user)（发 EventBus.special_skill_started）。每个特感脚本持有一个技能对象，在 _reset_spawn_state() 里 super() 之后复位。
【B. 四个特感脚本（都 extends Zombie，不改 zombie.gd）】统一写法：覆盖 _tick_chase(delta)——技能接管时先 return，否则 super(delta)；覆盖 _enter_state(next)——进入 STAGGER 或 DEAD 时调技能的 interrupt()（任何伤害都会让丧尸硬直 0.25 秒，这就是天然的打断窗口）；覆盖 _sync_anim()——技能有自己的表现时先处理再 return，否则 super()；覆盖 _reset_spawn_state() 先 super()。另建 scripts/enemies/explosion_fx.gd（class_name ExplosionFx，static func play(parent, position, radius)：一个 billboard Sprite3D 用 assets/fx/muzzle_flash.png 放大 6 倍显示 0.22 秒，加一个 TorusMesh 环在 0.25 秒内扩到 radius；无光照、无 Light3D）。
1. scripts/enemies/zombie_charger.gd：追击中与玩家水平距离在 [5, 16] 米、有视线、冷却结束 → 前摇 0.5 秒（减速到 0、播 grab、着色器 tint_amount 脉冲到 0.4）→ 锁定方向，以 9.5 m/s 直线冲最多 1.1 秒（每帧把 velocity 的水平分量设为方向 × 9.5，忽略分离力）→ 水平距玩家 ≤ 1.2 米判命中：player.take_damage(16.0, false, self) 后调 player.apply_stagger(冲撞方向, 4.0, 0.7)；is_on_wall() 判撞墙 → 硬直 1.2 秒；超时未命中 → 硬直 1.2 秒。冲撞结束即进 6 秒冷却。可学习点：前摇 0.5 秒里打它任意部位都会打断（走基类硬直）。
2. scripts/enemies/zombie_bomber.gd：与玩家距离 ≤ 2.6 米 → 引信 0.9 秒（站定，着色器 flash_amount 以 8 Hz 在 0.25 与 0.8 之间跳）→ 自爆：半径 3.6 米，对玩家伤害 50→12 按距离线性衰减，对丧尸用同一公式结算（take_damage，来源传点燃者）；自身死亡走正常 zombie_died。反击点：弱点（胸口，见 C）被命中 = 立即在原地引爆，击杀归属射手——远距离点胸口可让它在尸群里炸。引信期间被任何伤害打死也照样炸；不在引信期又不是弱点致死 → 普通倒地不炸。不连锁引爆其他自爆者。
3. scripts/enemies/zombie_screamer.gd：有视线、距离 [5, 22] 米、冷却结束（14 秒，首次看到玩家 1.5 秒后可用）→ 前摇 1.2 秒（站定、播 attack）→ spawner.spawn_external(zombie_fodder.tscn, pos) 生成 6 只，pos 取距尖啸者 ≤ 20 米且距玩家 ≥ 8 米的刷怪点 → 恢复 0.8 秒。全局限流：任意 6 秒内全场景只许成功呼叫一次（static 变量记上次成功时间戳）。可学习点：前摇 1.2 秒内打它一下就打断，且打断后进 8 秒冷却。
4. scripts/enemies/zombie_dragger.gd（降级版「长舌拖拽」）：有视线、距离 [6, 14] 米、冷却 9 秒 → 前摇 0.45 秒 → 从口部朝玩家胸口投射线（GameLayers.MASK_HITSCAN，排除自身）：命中玩家 → 玩家被朝拖曳者方向拉 3.6 米并失控 0.6 秒（player.apply_stagger(朝拖曳者的水平方向, 6.0, 0.6)），0.45 秒内显示一条 0.05 米见方、无光照暗红色的舌（BoxMesh，look_at_from_position 对准玩家）；射线被墙挡住 → 未命中，冷却缩到 4 秒。数值：max_health 90、move_speed 3.2、attack_damage 10。玩家中途开枪不能挣脱（降级说明：不做持续束缚）。
【C. 场景改动】scenes/zombie_charger.tscn / zombie_bomber.tscn / zombie_screamer.tscn 的根 script 换成对应新脚本（数值不动）；zombie_bomber 的 Weakspot 从 y 1.68 移到胸口 y 1.15、球半径 0.24。新建 scenes/zombie_dragger.tscn（照 scenes/zombie_fodder.tscn 的结构手写）：script 用 zombie_dragger.gd，数值见上；CollisionShape3D 胶囊 radius 0.4 / height 0.9 @y 0.45；Sprite3D @y 0.45、pixel_size 0.01875，挂 scripts/enemies/zombie_sprite.gd、frame_prefix "zombie_dragger"、texture 指 zombie_dragger_idle_0.png；Weakspot @y 0.70、半径 0.20。
【D. 拖曳者素材（C#，不依赖 Python）】新建 tmp/DraggerFrames.cs（纯 ASCII，System.Drawing，编译方式照 tmp/run_pxconvert.ps1）：洋红抠图（判定照 tmp/PxConv.cs）→ 方形包围盒、脚底贴底边 → 面积平均降采样到 96×96 → KMeans 32 色 → alpha 二值化 → 写 assets/sprites/zombie_dragger.png（覆盖 64×64 占位图，文件名不变所以 .import 仍有效）；再按 scripts/enemies/zombie_sprite.gd 的 ANIMS 帧数用整数像素平移合成 30 帧（idle 4 / walk 6 / run 6 / attack 3 / grab 4 / hurt 2 / death 5，全部 96×96 画布：上下浮沉 1–2 px、attack 前扑 3 px、death 下沉并逐帧压暗）到 assets/sprites/zombie_frames/zombie_dragger_<state>_<i>.png。新建 tmp/run_draggerframes.ps1 调用。跑 --headless --import。降级路径：若合成的走、跑帧目视不合格，只保留 idle 4 帧、删掉其余帧（zombie_sprite.gd 容忍缺失帧，会自动退回静态图），并在交付里说明。
【E. 玩家击退与失控：scripts/player/player_stagger.gd + player.gd 定点小改（合入后 ≤ 295）】PlayerStagger（extends RefCounted，与 player_shove.gd 同一模式）：apply(body, dir, speed, duration)（把 body.velocity 的水平分量设为 dir × speed，发 EventBus.player_staggered(duration)）、tick(delta)、active() -> bool、reset()。player.gd：声明并持有一个实例；_physics_process 首行 tick；_unhandled_input 在 _is_dead 判断后加 if _stagger.active(): return（失控期间不能开火、换弹、切枪，鼠标视角保留）；_apply_movement 开头 if _stagger.active(): return（失控期间不减速，保持被撞开的初速度）；reset_player() 里 reset()；新增公开方法 func apply_stagger(dir: Vector3, speed: float, duration: float) -> void。
【F. 关卡接线：scripts/level/level.gd（共享，定点小改）】SPECIAL_WEIGHTS 改成 [0.40, 0.27, 0.23, 0.10]，SPECIAL_SCENES 末尾加 "zombie_dragger"（level.gd:25-26）。
【G. 共享文件】scripts/core/event_bus.gd 末尾加 signal special_skill_started(kind: int, user: Node)、signal player_staggered(duration: float)、signal zombie_exploded(user: Node, position: Vector3, radius: float)。
【验收】
a. --headless res://tmp/wf_specials_runner.tscn（脚本 tmp/WfSpecialsProbe.gd，挂 get_tree().root，打印 === WFspecials pass=N fail=M === 后 quit）全绿，至少断言：Level._make_waves(data)[0].special_scenes.size() == 4 且权重求和 1.0；冲锋者：玩家放 10 米处，3 秒内进入冲撞且水平速度 > 7 m/s，命中后玩家血量 −16、收到 player_staggered(约 0.7) 且 0.7 秒内玩家水平位移 ≥ 2 米；前摇期打 25 伤害 → 进入 STAGGER 且 2 秒内不再冲撞；自爆者：玩家放 2 米处，1.5 秒内自爆，玩家掉血 ≥ 40，2 米外的一只杂鱼掉血 ≥ 60；在 8 米外打弱点 → 0.3 秒内自爆且 GameManager.kill_count() 加 1；尖啸者：前摇结束活着的丧尸数 +6，前摇期打一下 → 不召唤且进入 8 秒冷却；6 秒内第二只尖啸者不呼叫；拖曳者：9 米处有视线 → 0.8 秒内玩家被拉近 ≥ 2.5 米并失控；中间放墙 → 不命中；拖曳者 7 个状态共 30 帧图存在且 96×96（或降级后 idle 4 帧存在）；技能对象在回池再出池后复位（同一实例第二次冲撞、自爆仍成立）；全程无 Light3D；zombie_frames 下无零字节文件。
b. 回归（贴结果行）：anim_runner（丧尸七态逐帧）；probe_runner（基线 34/0）；chapter_flow_runner（基线 79/0；它断言第 1 波特感数为 3，改成 4 并保留其余 78 项——tmp/ChapterFlow.gd 归本 bundle 改）；带窗口 advance_runner；smoke_test。
```

## 6. later 清单（本轮不做）

| id | 标题 | 优先级 | 为什么不在本轮做 / 已有什么 |
| --- | --- | --- | --- |
| `perks` | 局内肉鸽词条（PDF 二(四)、表 3） | P1 | 本轮 P0 第 5 项；前四项加上红线清欠已占满 6 个 bundle。可复用钩子：`weapon_data.gd:75-79` 三个乘数字段、`player_vitals.gd` 的每秒 20 点回复预算、根目录 7 张道具图标（`image (6)(7)(8).png` 本轮未查看）。约束照抄 PDF：单条 ≤10% 量级、同类同时生效 ≤3 条、章节内叠加、整章失败才清零、禁无敌/瞬间满血/无限弹药 |
| `ai_squad` | 3 名 AI 队友（指令 + 倒地互救） | P1 | 任务书明确排除；`scenes/` 无 NavigationRegion3D |
| `humanoid` | 人形敌（掩体交火、投掷物） | P2 | 任务书明确排除 |
| `stalker` | 追猎者关卡 | P2 | 任务书明确排除；PDF 限全游戏同时存在不超过一个 |
| `workshop_codex` | 武器工坊 + 图鉴档案（含存档字段） | P1 | 任务书明确排除的局外养成 |
| `ba_module` | BA 开关、三人 NPC、专属武器 | P1 | 任务书明确排除；BA 主武器移植由另一条工作流在做（工作树里已有 `tmp/VmBoom.py` 等未提交改动） |
| `pixelfx` | pixelfx 特效库接入 | P2 | 任务书明确排除；命中血雾等着色器已写未接线 |
| `audio` | 音频管线（BGM / 音效） | P1 | 任务书明确排除；`assets/audio` 未建 |
| `execution_cam` | 处决镜头细化 | P2 | 任务书明确排除；基础慢动作已实现 |
| `ammo_economy` | 完整弹药经济（掉落、备弹上限重标定） | P1 | 任务书明确排除；本轮只在 `pacing` 里做让章节能打完的最小补给箱 |
| `chapter_theme` | 四章主题对齐 PDF（街区爆发 / 校区坚守 / 地下实验室 / 风暴终局） | P2 | 现有四章是多轮人工验收过的场景，改主题等于重建；需要用户先决定要不要改。过场文案已要求只引用现有地点 |
| `levels_per_chapter` | 每章 4–5 个关卡与 3–5 小时时长 | P2 | 现为每章 1 关 5 段；拆关需要新的关卡加载与进度保留（换章现在只保留 `chapter_index`） |
| `safehouse_meta` | 安全屋商店、图鉴、剧情文件、电台对话、守点工事 | P2 | 依赖工坊/图鉴/音频；本轮只做整备倒计时与补给箱 |
| `weapon_roster` | 现实军械六类与科研特制层 | P2 | 不在任务书的 P0 与排除清单里；现为手枪、霰弹两把 |
| `boss_art` | ch02 / ch03 BOSS 独立立绘 | P2 | 根目录只有两张 BOSS 原图，本轮用换色变体 |
| `cutscene_art` | 用 AI 分镜图替换引擎截帧 | P2 | PDF 原文是「AI 生成分镜图」；本机生图通道不稳（记忆第 6 节），本轮先用真实关卡截帧保证可交付 |
| `pooling_perf` | 子弹/特效池化、真实关卡 60 只压力、导演「视野内密度」 | P2 | 记忆第 9 节已知限制；不影响本轮玩法缺口 |

## 7. 未核实、未做与副作用

- **未跑的探针**：`smoke_test`、`save_runner`、`title_flow_runner`、`ballistics_runner`、`anim_runner`、`advance_runner`、`soak_runner`、`hud_shot_runner`、`chapter_runner`、`shot_runner`。只跑了 `chapter_flow_runner`（79/0）与 `probe_runner`（34/0）。
- **静态推算，未实机验证**：章节弹药不足的结论（§0 第 2 条）由 weapon data、波次表与丧尸默认血量算出，没有用真人或机器人完整打完一章验证。各 bundle 里的 BOSS 血量、招式数值、节拍表数值都是起始值，手感必须由人试玩校准（PDF p.13：「手感判断永远由人完成」）。
- **未查看**：`image (6).png`、`image (7).png`、`image (8).png`；`tmp/AdvanceProbe.gd`、`tmp/smoke_test.gd`、`tmp/Soak.gd` 的换章触发方式（bundle 规格里要求实施者自行核对）；`chapter_02/03/04` 的完整几何（BOSS 生成点是否无遮挡交给实施者用射线确认）。
- **PDF 主题与现状不一致**（R23）未处理，列为 later。
- **工作树在被并行修改**：取证期间 `git status` 显示 `assets/sprites/viewmodel/vm_shotgun_*` 多张图被改动或删除、`tmp/VmBoom.py` 等未跟踪文件出现、根目录多了 `Python/` 目录——都不是本审计产生的，来自并行的 BA 主武器工作流。本审计没有改动任何游戏源码与资源，唯一产出是本文件。基线探针是在该并行改动进行中跑的。
- **副作用（需所有者知情）**：执行 `py -3` 时，`C:\Users\chenk\AppData\Local\Microsoft\WindowsApps\py.exe`（Python Install Manager）自动下载并安装了 Python 3.15.2（`py list` 显示此前 launcher 下没有任何托管版本）。这台机器原本另有 `D:\AutoClaw\AutoClaw2\resources\vendor\python\python.exe` 与 `D:\MSYS2\mingw64\bin\python.exe`，Pillow / numpy 是否可用没有核实成功。我没有卸载任何东西；因此所有素材管线规格都指定走 C#（`System.Drawing`）路线。审计期间创建的临时文件 `tmp/_wf_pause_probe.gd`、`tmp/_wf_linecount.py` 及其输出已删除，`Get-Process` 确认无残留 Godot 进程。
- **与记忆不一致、建议更正的事实**：`.ai-memory/project_memory.md:366` 的行数结论；README「波次由 data/wave_N.tres 与 WaveSpawner / Director 驱动」；记忆第 9 节「拖曳者仍是旧版 449B 占位图…未进 special_scenes」仍然成立，但补充：根目录已有一张新的 `zombie_dragger.png` 原图可用。

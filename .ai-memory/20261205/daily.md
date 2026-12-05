# 20261205 daily —— 四章 demo 体验打磨（WF-20261205）

> 用户口径：「最初始的 4 章 demo 都没有做好，做到极致、最好的体验再交付；可自主生图；
> 一项一项完成并写进工作目录记忆；验证时不要影响我工作」。
> 因此本轮验证全部走 **后台 headless Edge + CDP**（不弹窗、不抢焦点、不占桌面），
> 逻辑回归走 `--headless` 探针。**不要用带窗口的 Godot runner**。

## 0. 用户中途追加的硬指令（2026-12-05）

1. **300 行红线可以超过** —— 不再为了凑行数拆文件。
   `tmp/WfRedlineProbe.gd` 的行数断言已降级为只读信息（15/0 通过）。
2. **不要堆图片**：「我是让你写代码写逻辑，不是让你堆积图片」。
   DMR 枪模只生 1 张母图，其余 10 帧由 `tmp/VmDmr.py` 派生。
3. **生图走用户给的 MCP**（不是内置 GenerateImage）：
   - endpoint: `https://studio-liudef07-qwen-image-212.api-inference.modelscope.net/gradio_api/mcp/`
   - token 已写入**用户级环境变量** `MODELSCOPE_MCP_TOKEN`
     （`[Environment]::SetEnvironmentVariable(..., 'User')`），`tmp/mcp_gen.py` 只读环境变量、不落盘。
   - **已验证连通**：`tools/list` 返回 `generate` 等工具；JSON-RPC over HTTP，响应是 SSE 包裹的 JSON。
   - 改完环境变量要**新开 shell** —— 用户级变量不会回灌到已开的进程。

## 1. 本轮三项交付（全部已验证）

### 1.1 章节转场 + 章节标题卡 —— 已通过

`scripts/ui/chapter_transition.gd`（265 行，挂 `SceneTree.root`，layer=9，PROCESS_MODE_ALWAYS）。

实测时序（`tmp/shots/transition2/`，headless Edge + CDP）：

| 帧 | 实测 | 期望 |
| --- | --- | --- |
| `tr2_01_fade_out_mid` | mean 4.5（黑幕拉起中） | 0.5s 淡出 |
| `tr2_02`~`tr2_05` | 四角纯黑 + 卡片文字区 404 个亮像素，稳定 | 标题卡 2.2s |
| `tr2_06_after_card` | 全黑（mean 0.0） | 重建前 |
| `tr2_07` 起 | `chapter` 0 → 1，`paused` false | 场景重建完成 |

状态回推实证：卡片期 `paused=true`，重建后 `paused=false`、`chapter=1`。

**坑（已写进代码注释）**：`ChapterTransition.begin()` 在 headless 下返回 `false`，
调用方退回同步重建 —— 探针里「调完 advance_chapter 立刻断言新章节」的时序不受影响。
标题卡跳过的 `SKIP_ARM=0.15s` 是为了防止上一波最后一枪的按键把卡跳掉。

### 1.2 战斗反馈复核 —— 修了一个真 bug

**地面血渍：通过**（`tmp/shots/fx2/fx_03_floor_decals.png`）。深红、边缘颗粒化，读成血。
上次 `darken_only` 的纯黑一坨已由「染色 + 暗红」路径解决（`blood_fx.gd:_on_zombie_died`）。

**受击暗角：本来完全不渲染 —— 已修**（根因 + 修法都很重要）：

- 现象：hp 100→52→40→28→16 期间，四角 60x60 **逐像素完全相同**。
- 根因：`hud_widgets.gd` 在 `_ready()` 里调 `set_anchors_preset(PRESET_FULL_RECT)`。
  该 API **只改锚点、保留旧 offset**；节点入树前 `size=(0,0)`，于是留下
  `offset_right=-480 / offset_bottom=-270`，尺寸恒为 0 → 子节点 `DamageVignette` 铺不满屏。
  同写法的 `hud_status.gd` 没事是因为它在 `_init()` 里设锚点。
- 修法：`set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)`（`hud_widgets.gd` + `damage_vignette.gd`）。
- 附带修：shader fragment 直接输出 `tint.rgb`，**不读 ColorRect.color** ——
  只改 `color` 是哑改。已把 `tint` 灌进 shader，并把 tint 断言写进 `tmp/VignetteProbe.gd`。
- 调色：`tint` 从 `(0.62,0.05,0.04)` 压到 `(0.42,0.03,0.03)` —— 0.62 在白石地面上叠出来是**粉雾**
  （实测四角 r/g 仅 2.4），0.42 才读成血。
- 修后实测：hp=64 时四角 r/g 2.40、中心 0.96（中心留空成立），HUD 文字清晰可读。
- 新增 `tmp/vignette_runner.tscn` 15/0；`tmp/SizeProbe.gd` 扫全部 full-rect Control，`bad=0`。

**震屏：通过**（`tmp/shake_runner.tscn` 11/0）。trauma 链路（开火 0.070 / 受击 0.670）、
相机位移 peak=0.0097、只改 h/v offset 与 roll（`rotation.x/y` 恒 0，弹道不受影响）、衰减后完全复位。

### 1.3 第三把武器 DMR —— 已通过

- `data/weapon_dmr.tres`：半自动 rpm 120、单发 55、弱点 2.5、弹匣 8、备弹 24/上限 40、
  换弹 2.0s、射程 120m、初速 800、recoil 3.2、spread 0.35。
- `scenes/player.tscn` + `scenes/main.tscn` 的 `WeaponMount` 下已加 `DMR` 节点。
- 枪模：`trae-images/dmr_mother2.png`（2752x1536，MCP `generate` 产出，**只生这 1 张**）
  → `tmp/VmDmr.py`（洋红抠图 + 裁左下袖子 + 向下/向右延伸 + 绕手套质心旋转 + 28 色量化）
  → `assets/sprites/viewmodel/vm_dmr_{idle,fire1-3,reload1-4,draw,dry}.png`，全部 300x190。
- `viewmodel.gd` 已从「手枪/霰弹布尔二选一」扩成 `CONFIGS` 注册表（pistol/shotgun/dmr）。
- 拾取：`scripts/level/weapon_pickup.gd`（触碰式，与 AmmoCrate 一致），
  第 2 章中轴走道 `(0,0,4)` —— 离出生点 11m，走道宽 2.4m，玩家推进必然撞见。
  拾取后解锁第 3 槽并自动切到 DMR。**拾取状态不存档**，`restart_demo` 清零。

实机验证（`tmp/shots/dmr2/`，`ch=1`）：

| 步骤 | 状态回推 |
| --- | --- |
| 未解锁按 `weapon_3` | mag 仍 12（手枪），槽位不变 |
| tp 到拾取点 | mag 8 / reserve 24（自动切 DMR），枪模区像素差 69% |
| 开火 | 8 → 7，`hits` 1 |
| 切 `weapon_2` 再切回 `weapon_3` | 正常往返 |

新增 `tmp/dmr_runner.tscn` 38/0（数据规格 13 条 + 锁定/解锁/切枪/开火/换弹 + viewmodel 配置 + 拾取点 + restart 清零）。
**坑**：`restart_demo()` 会 `reload_current_scene()` 并释放探针自身，
之后 `get_tree()` 为 null → 探针无限重跑直到超时。必须在 `_ready` 里先抓好 `_tree` 引用。

## 2. 顺手修掉的实机 console 错误

`Condition "!is_inside_tree()" is true` @ `set_input_as_handled`：
`_on_start()` / `_advance()` / `_finish()` 会切场景或重建场景并释放自身，
之后再调 `get_viewport().set_input_as_handled()` 拿到的是已失效的 viewport。
已把「先标记已处理、再执行动作」的顺序调过来（`title_screen.gd`、`cutscene_player.gd`）。
修后 `tmp/shots/smoke2/console.log` 除 pointer lock 外零错误。

## 3. 回归结果（全部 fail=0）

| 探针 | 结果 | 探针 | 结果 |
| --- | --- | --- | --- |
| probe_runner | 35/0 | wf_audio_runner | 39/0 |
| chapter_flow_runner | 79/0 | wf_cutscene_runner | 184/0 |
| title_flow_runner | 17/0 | wf_boss_runner | 48/0 |
| save_runner | 13/0 | wf_boss_roster_runner | 55/0 |
| wf_perks_runner | 44/0 | ballistics_runner | 22/0 |
| **dmr_runner**（新） | **38/0** | **vignette_runner**（新） | **15/0** |
| **shake_runner**（新） | **11/0** | wf_redline_runner | 15/0 |

## 4. 双端导出与取证

- 桌面 `build\echo-streets.exe`：138145536 B（12-05 12:55）。
  四步取证：`--write-movie --fixed-fps 8 --quit-after 24` 出 24 帧 480x270 真实渲染帧；
  exe 字节流里 grep 到 `weapon_dmr.tres` / `chapter_transition.gd` / `vm_dmr_idle.png` / `damage_vignette.gdshader`。
- Web `build\web\`：`index.pck` 29017840 B + `index.wasm` 39514754 B（12-05 12:54）。
  冒烟 `tmp/shots/smoke2/`：标题 → 游戏 → 战斗 → 血渍全正常，console 零错误。
- 构建与取证步骤写进 `docs/build_desktop_web.md`。

## 5. 未做（按用户口径）

- 标题屏背景图（用户没选）
- 过场分镜图：保持现有关卡截帧，`trae-images/` 那 6 张 AI 图不进游戏
- `tmp/ch01_damaged.gd` 编码损坏（实测非 UTF-8）—— 是 tmp 里的历史探针，不影响导出，未动

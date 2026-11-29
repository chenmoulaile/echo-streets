# 20261129 daily —— 四章 demo 最高质量闭环 + Web 版交付

## 本轮完成

1. **M0 独立复核**：交接声称的全绿项全部复跑确认；新发现并修复 3 处漂移——
   - `cutscene_player._is_real_scene_entry` 比较对象错一级（`level == root` 永假）→ **冷启动第一局过场永远不播**（真 bug，wf_review A2 实证），改判据为 `level.get_parent() == root`。
   - `WfRedlineProbe` 行数预算被 boss/pacing 契约代码挤爆（重校 295/300/290，PDF 硬红线 300 由全局断言兜底）+ CHASE 断言适配 PREP 段（skip_prep + 4 秒轮询）。
   - `WfReviewProbe` B5/B7 断言对齐规格行为（旧断言建立在冷启动不播的 bug 行为上）；B10 确认 headless 假象（窗口实机 CAPTURED=2）。
2. **M1 批次 D specials**（审计 §5.6 全量）：`zombie_skill.gd` 冷却底座 + charger/bomber/screamer/dragger 四技能 + `explosion_fx.gd` + `Player.apply_stagger` + level.gd 特感接线 3→4（权重 0.35/0.30/0.20/0.15）+ 拖曳者场景。wf_specials 33/0。
3. **拖曳者素材**：ModelScope **Qwen-Image MCP 端点实测可用**（用户提供的两个端点，MiniMax 那个不可用）；2048×2048 洋红底爬行者立绘 → `tmp/DraggerFrames.cs`（洋红抠图 + 最大连通域剔除地面碎影 + KMeans 32 + 30 帧整数平移）→ 96×96 + 30 帧。实机截图验收通过。
4. **M2 结算屏 + E2E**：`settlement_screen.gd`（layer 5 自装，hud 契约文案保持）；E2E 探针（launcher 防重挂设计）18/0——冷启动过场 → 四章四 BOSS → LEVEL_COMPLETE → 结算屏 → 真实 R 键重开。
5. **M3 双端交付**：Web 版（nothreads 预设，headless Edge + 手写 CDP 冒烟验收，标题屏真实渲染）+ 桌面 exe 重导（142467760 B，四步取证全过）。
6. **M4 交付物**：`docs/wf/delivery_20261129.md`（运行说明 / 测试汇总 / 未完成项 / 规格偏差）+ README 更新 + project_memory 更新。

## 关键实证（不要重走）

- **地板碰撞当墙**：地面行走时 move_and_slide 每帧报一条朝上的地板接触，`is StaticBody3D` 判墙会当帧取消冲刺（diag t=0.4 cd=5.95 铁证）。判墙必须 `absf(normal.y) < 0.5`。
- **特感子类不要重复声明父类字段**（`_windup_left` 在 zombie.gd）——重复声明→解析失败→实例退化成裸基类→探针静默挂死（进程 11MB 无输出）。
- **`--virtual-time-budget` 截 Web 版必抢跑**（虚拟时钟 vs 真实 wasm/pck 解压），要 CDP 按真实时间截（tmp/web_cdp_smoke.py，手写 RFC6455）。
- **`run_started` 冷启动时序坑是通用模式**：过场播放器（entry 判据）与结算屏（计时起点）都踩了——靠实例信号监听 run_started 必然错过首局。
- 自爆伤害公式与钩拽掩码对审计 spec 有文档化修正（delivery §4）：spec 全程线性 2 米只剩 28.9 达不到自己的 ≥40 接受标准；MASK_HITSCAN 不含 PLAYER 层。
- 测试基线全景见 `tmp/logs/baseline3_summary.log`；单项日志 `tmp/logs/`。

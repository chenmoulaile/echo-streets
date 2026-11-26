# WF-20261126 约束清单

> 工作流运行期间的有效约束。子代理看不到用户原话，逐条以此为唯一依据。

## 用户原话（逐字）

1. 「这个项目已经开发了一半，然后你根据其他agent的工作记录然后继续开发」
2. 「根据这个pdf完善demo也就是四个章节的部分」
3. 「现在的枪械还是太在中间了，修改一些」
4. 「你可以参考 D:\BOOMDoA 1.10 这里面的主武器的构图」
5. 「并且现在的主武器不要这个」—— 后半句被截断；追问后的选择是「不要 BOOM 几何改的霰弹枪」
6. 「Boom这个目录的主武器可以搬进来但是需要修改一些地方才能使用，并且需要加强一下因为这个是特殊的武器也就是BA的武器」

## 推导项

- [inferred] 手枪 viewmodel（用户自己生成的 `D:\mygame\vm_pistol_idle.png` 那套）保留，只调落位。
- [inferred] 现有霰弹枪成品（`assets/sprites/viewmodel/vm_shotgun_*.png`，参考帧换色成裸手 + 深蓝灰枪身）作废，被 BOOM 原版主武器取代。
- [inferred] BOOM 主武器原版配色与人物（藏青手套 + 白袖口 + 侧挂红壳的霰弹枪）保留，不再换色。
- [inferred] 它作为 2 号槽武器，定位是「BA 特殊武器」，数值明显强于普通霰弹枪，但不做成无限弹药或一枪清屏。
- [inferred] BA 开关（PDF 第四节（五）的拓展模块开关）不在本轮范围，只在报告里列为后续项。
- [inferred] 「四个章节的部分」指四章 demo 的章节体验本身：章节 BOSS、开场过场、五段式节奏、特感技能、局内词条。AI 队友、人形敌、武器工坊、图鉴、pixelfx、音频不在本轮实施，只列清单。

## 项目硬规则（来自 `.ai-memory/project_memory.md` 与 PDF）

- 单个 `.gd` 文件不超过 300 行（PDF 硬红线）。
- 逻辑分辨率 480x270，`TEXTURE_FILTER_NEAREST`，Compatibility 渲染。
- 改动 PNG / 新增 `class_name` 后必须重跑 `--headless --import`。
- 不用 PowerShell 正则改写含非 ASCII 的源文件；用 write / edit 工具。
- 不使用 `git reset --hard`、`git checkout --`、`git clean` 等破坏性命令；不 amend。
- Godot 探针退出码恒为 1 属正常，判定看输出里的 `RESULT` / `pass= fail=` 行。
- 每次交付必须重新导出 `build\echo-streets.exe` 并取证（字节数、时间戳、启动、帧）。

## 本轮起点

- checkpoint 提交：`9021306`
- PDF 正文：`tmp/pdf_text.txt`
- 现状记录：`.ai-memory/project_memory.md`、`.ai-memory/20261124/daily.md`

# 桌面 / Web 构建方法

> 产物目录 `build/` 不入库。每次交付功能改动都要重导双端 —— 旧 exe 会带着上一轮 bug 交到用户手上。

## 0. 环境

| 项 | 值 |
| --- | --- |
| 引擎 | Godot 4.7.2.stable.official.ed1daf0bf |
| 可执行 | `D:\DevTools\Godot\Godot_v4.7.2-stable_win64_console.exe` |
| 项目根 | `D:\mygame` |
| 导出预设 | `export_presets.cfg`：`Windows Desktop` / `Web`（nothreads，无需 COOP/COEP 响应头） |

## 1. 导出前必做

```powershell
$GODOT = "D:\DevTools\Godot\Godot_v4.7.2-stable_win64_console.exe"
& $GODOT --path D:\mygame --headless --import
```

首次或新增 `class_name` 脚本后必须跑，否则 `global_script_class_cache` 不刷新，
导出物里会缺类。判定：输出里不能有 `SCRIPT ERROR`。

## 2. 导出桌面端

```powershell
& $GODOT --path D:\mygame --headless --export-release "Windows Desktop" "D:/mygame/build/echo-streets.exe"
```

单文件内嵌 pck，产物 `build\echo-streets.exe`（约 132 MB）。

## 3. 导出 Web 端

```powershell
& $GODOT --path D:\mygame --headless --export-release "Web" "D:/mygame/build/web/index.html"
```

目标目录 `build\web\` **必须先存在**，否则导出报错。产物：`index.html` / `index.js` /
`index.wasm`（约 37.7 MB）/ `index.pck`（约 27.7 MB）。

本地试玩必须经 HTTP（`file://` 无法加载 pck）：

```powershell
python -m http.server 8137 --bind 127.0.0.1 --directory build\web
# 浏览器打开 http://127.0.0.1:8137/
```

> 用 Shell 的 `run_in_background` 起服务；`Start-Process` 起的会被回收 → `ERR_CONNECTION_REFUSED`。

## 4. 导出后四步取证

桌面端：

```powershell
# ① 字节数 + mtime（证明不是旧产物）
Get-Item D:\mygame\build\echo-streets.exe | Select-Object Length, LastWriteTime

# ② 启动不早退 + ③ 内嵌 pck 含本轮新资源（grep 关键资源名）
Select-String -Path D:\mygame\build\echo-streets.exe -Pattern "weapon_dmr.tres" -Encoding ascii

# ④ 抓真实渲染帧（PrintWindow 抓 OpenGL 全黑，CopyFromScreen 会被 GUI 遮挡）
D:\mygame\build\echo-streets.exe --write-movie "D:/mygame/tmp/movie/f.png" --fixed-fps 8 --quit-after 24
# 帧号从 f00000000 起；--quit-after 24 → f00000000..f00000023
```

Web 端：后台 headless Edge + CDP 截帧（不弹窗、不抢焦点）：

```powershell
python tmp/web_play.py tmp/steps/smoke.json tmp/shots/smoke "http://127.0.0.1:8137/index.html?dev=1&ch=0&skipcut=1"
```

判定：脚本退出码 0、`tmp/shots/smoke/console.log` 里除 pointer lock 外无 `ERROR` / `exception`。

## 5. headless 逻辑回归（导出前后都跑）

```powershell
$RUNNERS = @(
  "probe_runner", "chapter_flow_runner", "title_flow_runner", "save_runner",
  "wf_perks_runner", "wf_audio_runner", "wf_cutscene_runner",
  "wf_boss_runner", "wf_boss_roster_runner", "ballistics_runner",
  "dmr_runner", "vignette_runner", "shake_runner", "wf_redline_runner"
)
foreach ($r in $RUNNERS) {
  & $GODOT --path D:\mygame --headless "res://tmp/$r.tscn" 2>&1 |
    Select-String "pass=|fail=|SCRIPT ERROR"
}
```

判定只看 `=== xxx pass=N fail=M ===` 行，`fail=0` 为过。
进程退出时打印的 `RID allocations ... leaked` / `ObjectDB instances were leaked` 是探针约定噪音，不是失败。

## 6. 生图（ModelScope MCP）

token 走用户级环境变量 `MODELSCOPE_MCP_TOKEN`，不落盘：

```powershell
[Environment]::SetEnvironmentVariable('MODELSCOPE_MCP_TOKEN', '<token>', 'User')
```

改完后要**新开一个 shell** —— 用户级环境变量不会回灌到已开的进程。
`tmp/mcp_gen.py` 读不到变量会直接报错退出（退出码 2）。

```powershell
py -3 tmp/mcp_gen.py <输出前缀> "<prompt>" [negative] [ratio] [transparent]
```

端点 `https://studio-liudef07-qwen-image-212.api-inference.modelscope.net/gradio_api/mcp/`，
JSON-RPC over HTTP，响应是 SSE 包裹的 JSON（`event: message` + `data: {...}`），
`tools/call` 调 `generate`。输出落在 `trae-images/`。

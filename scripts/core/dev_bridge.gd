## 开发/自动化桥（Autoload）—— 平时完全惰性，只有显式带参数才生效。
##
## 启用方式:
##   Web:    http://host/index.html?dev=1&ch=2&skipcut=1
##   桌面:   echo-streets.exe -- --dev=1 --ch=2 --skipcut=1
## 参数:
##   dev=1      打开 JS 指令通道（window.echo_cmd）与状态回推（window.__echo）
##   ch=N       直接从第 N 章开始（0 起）
##   skipcut=1  本局不播章节过场（自动化截图用）
##
## 为什么需要它: 浏览器自动化拿不到 pointer lock（headless 下 requestPointerLock
## 直接 reject），鼠标视角在自动化里是死的；章节跳转也没有入口。桥只做三件事：
## 注入输入事件、跳章/跳波、把只读状态回推给外部。**不提供任何回血/无敌接口**
## （与 GameManager 的词条红线一致）。
extends Node

const PUSH_INTERVAL := 0.2

var _enabled: bool = false
var _push_left: float = 0.0
var _js_cmd: Variant = null
var _hit_count: int = 0

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var query: String = _read_params()
	if query.is_empty():
		return
	var params: Dictionary = _parse(query)
	var ch: int = int(params.get("ch", "-1"))
	if ch >= 0:
		GameManager.set_chapter(ch)
	if String(params.get("skipcut", "0")) == "1":
		CutscenePlayer.force_skip = true
	if String(params.get("dev", "0")) != "1":
		return
	_enabled = true
	EventBus.zombie_hit.connect(func(_z: Node, _d: float, _w: bool) -> void: _hit_count += 1)
	if OS.has_feature("web"):
		_js_cmd = JavaScriptBridge.create_callback(_on_js_cmd)
		var win: JavaScriptObject = JavaScriptBridge.get_interface("window")
		if win != null:
			win.echo_cmd = _js_cmd
	print("[dev] bridge on, params=%s" % JSON.stringify(params))

func _process(delta: float) -> void:
	if not _enabled:
		return
	_push_left -= delta
	if _push_left > 0.0:
		return
	_push_left = PUSH_INTERVAL
	_push_state()

# ── 参数解析 ────────────────────────────────────────────────────

func _read_params() -> String:
	if OS.has_feature("web"):
		var q: Variant = JavaScriptBridge.eval("window.location.search", true)
		return String(q) if q != null else ""
	var parts: PackedStringArray = OS.get_cmdline_user_args()
	return "&".join(parts)

func _parse(query: String) -> Dictionary:
	var out: Dictionary = {}
	var text: String = query.trim_prefix("?").trim_prefix("--")
	for pair: String in text.split("&", false):
		var kv: PackedStringArray = pair.split("=", true, 1)
		if kv.size() == 2:
			out[kv[0].trim_prefix("--")] = kv[1]
	return out

# ── JS 指令入口 ─────────────────────────────────────────────────

func _on_js_cmd(args: Array) -> void:
	if args.is_empty():
		return
	var raw: String = String(args[0])
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	_run(parsed as Dictionary)

func _run(cmd: Dictionary) -> void:
	var t: String = String(cmd.get("t", ""))
	match t:
		"look":
			_inject_look(float(cmd.get("dx", 0.0)), float(cmd.get("dy", 0.0)))
		"act":
			var action: StringName = StringName(String(cmd.get("name", "")))
			if InputMap.has_action(action):
				var down: bool = bool(cmd.get("down", true))
				# 两条路都要走：移动是轮询 Input.get_vector（要 action_press 改状态），
				# 开火/换弹/开镜走 Player._unhandled_input 的事件分支
				# （Input.action_press 不产生事件，只改状态）。
				var ev := InputEventAction.new()
				ev.action = action
				ev.pressed = down
				Input.parse_input_event(ev)
				if down:
					Input.action_press(action)
				else:
					Input.action_release(action)
		"tp":
			_teleport(cmd)
		"wave":
			var spawner: WaveSpawner = _spawner()
			if spawner != null:
				spawner.debug_goto_wave(int(cmd.get("i", 0)))
		"kill":
			_kill_all()
		"boss":
			var level: Node = _level()
			if level != null:
				var enc: Node = level.get_node_or_null(^"BossEncounter")
				if enc != null and enc.has_method(&"debug_spawn"):
					enc.call(&"debug_spawn")
		"skipcut":
			CutscenePlayer.skip_all()
		"advance":
			# 只给自动化取证用：直接走正常换章入口（转场 + 标题卡 + 过场都会照常播），
			# 不跳过任何表现层，这样截帧才能看到黑场标题卡与淡入淡出。
			GameManager.advance_chapter()
		"aim":
			_aim_nearest()
		"time":
			# 只给自动化取证用：把游戏时间放慢好截到枪口火光/血雾这种瞬时帧。
			Engine.time_scale = clampf(float(cmd.get("scale", 1.0)), 0.05, 1.0)
		"reload":
			var player: Node = _player()
			var w: Weapon = player.call(&"active_weapon") as Weapon if player != null else null
			if w != null:
				w.start_reload()
	_push_state()

func _inject_look(dx: float, dy: float) -> void:
	var player: Node = _player()
	if player == null:
		return
	# headless 浏览器拿不到 pointer lock（requestPointerLock 直接 reject），
	# Input.mouse_mode 不是 CAPTURED，Player._unhandled_input 的鼠标分支不会执行。
	# 直接调视角接口，灵敏度口径与 Player 内部一致（基础 × 玩家偏好 × 开镜收窄）。
	var sens: float = float(player.get(&"mouse_sensitivity")) \
		* float(player.get(&"sensitivity_scale")) * 1.0
	player.call(&"_rotate_view", -dx * sens, -dy * sens)

## 自动化取证用：把视角对准最近的活丧尸（躯干高度）。
func _aim_nearest() -> void:
	var player := _player() as Node3D
	if player == null:
		return
	var best: Node3D = null
	var best_d: float = 1e9
	for z: Node in get_tree().get_nodes_in_group(GameLayers.GROUP_ZOMBIE):
		var body := z as Node3D
		if body == null:
			continue
		if z.has_method(&"is_active_zombie") and not z.call(&"is_active_zombie"):
			continue
		var d: float = body.global_position.distance_to(player.global_position)
		if d < best_d:
			best_d = d
			best = body
	if best == null:
		return
	var cam: Camera3D = get_viewport().get_camera_3d()
	var from: Vector3 = cam.global_position if cam != null else player.global_position
	var to: Vector3 = best.global_position + Vector3(0.0, 1.0, 0.0)
	var delta: Vector3 = to - from
	var yaw: float = atan2(-delta.x, -delta.z)
	var pitch: float = atan2(delta.y, Vector2(delta.x, delta.z).length())
	# 必须走 Player 自己的接口：pitch 存在 Player._pitch 里，每帧后坐结算会把
	# CameraRig.rotation.x 覆写回去 —— 直接写节点 rotation 会在开第一枪后失效。
	player.rotate_y(wrapf(yaw - player.rotation.y, -PI, PI))
	player.call(&"_rotate_view", 0.0, pitch - float(player.get(&"_pitch")))

func _teleport(cmd: Dictionary) -> void:
	var player: Node = _player()
	var body := player as Node3D
	if body == null:
		return
	body.global_position = Vector3(float(cmd.get("x", 0.0)), float(cmd.get("y", 0.0)),
		float(cmd.get("z", 0.0)))
	if cmd.has("yaw"):
		body.rotation.y = deg_to_rad(float(cmd.get("yaw", 0.0)))
	if cmd.has("pitch"):
		body.call(&"_rotate_view", 0.0,
			deg_to_rad(float(cmd.get("pitch", 0.0))) - float(body.get(&"_pitch")))

func _kill_all() -> void:
	var src: Node = _player()
	for z: Node in get_tree().get_nodes_in_group(GameLayers.GROUP_ZOMBIE):
		if not z.has_method(&"take_damage"):
			continue
		if z.has_method(&"is_active_zombie") and not z.call(&"is_active_zombie"):
			continue
		z.call(&"take_damage", 99999.0, false, src)

# ── 状态回推 ────────────────────────────────────────────────────

func _push_state() -> void:
	if not OS.has_feature("web"):
		return
	var state: Dictionary = _snapshot()
	JavaScriptBridge.eval("window.__echo = %s;" % JSON.stringify(state), true)

func _snapshot() -> Dictionary:
	var player: Node = _player()
	var spawner: WaveSpawner = _spawner()
	var out: Dictionary = {
		"state": int(GameManager.state()),
		"chapter": GameManager.chapter_index(),
		"kills": GameManager.kill_count(),
		"hits": _hit_count,
		"paused": get_tree().paused,
		"time_scale": Engine.time_scale,
	}
	if spawner != null:
		out["wave"] = spawner.current_wave()
		out["phase"] = int(spawner.current_phase())
		out["alive"] = spawner.debug_alive()
	if player != null:
		var body := player as Node3D
		if body != null:
			var p: Vector3 = body.global_position
			out["pos"] = [snappedf(p.x, 0.01), snappedf(p.y, 0.01), snappedf(p.z, 0.01)]
			out["yaw_deg"] = snappedf(rad_to_deg(body.rotation.y), 0.1)
		var hp: Node = player.get_node_or_null(^"HealthComponent")
		if hp != null and hp.has_method(&"current_health"):
			out["hp"] = float(hp.call(&"current_health"))
		var w: Weapon = player.call(&"active_weapon") as Weapon if player.has_method(&"active_weapon") else null
		if w != null:
			out["mag"] = w.mag_ammo()
			out["reserve"] = w.reserve_ammo()
	var cut: Node = get_tree().root.find_child("CutscenePlayer", true, false)
	if cut != null and cut.has_method(&"is_active"):
		out["cutscene"] = bool(cut.call(&"is_active"))
	var boss: Node = get_tree().root.find_child("Boss", true, false)
	if boss != null and boss.has_method(&"debug_state"):
		out["boss"] = String(boss.call(&"debug_state"))
	return out

# ── 节点查询 ────────────────────────────────────────────────────

func _player() -> Node:
	return get_tree().get_first_node_in_group(GameLayers.GROUP_PLAYER)

func _spawner() -> WaveSpawner:
	return get_tree().get_first_node_in_group(GameLayers.GROUP_WAVE_SPAWNER) as WaveSpawner

func _level() -> Node:
	return get_tree().current_scene

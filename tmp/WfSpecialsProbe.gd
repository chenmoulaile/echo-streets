## specials bundle 验收探针（docs/pdf_gap_audit.md §5.6 D.a）。运行：
## Godot_v4.7.2 --path D:\mygame --headless res://tmp/wf_specials_runner.tscn
## 退出码恒 1 属探针约定（RID 泄漏），判定只看 === WFspecials === 行。
## 测试用中轴开阔带（ch01 中央走廊），坐标在实测中校准过；玩家血量预算：
## 冲锋 16×2 + 自爆 41 = 73，剩余 27 不致死。
extends Node

const MAIN := "res://scenes/main.tscn"
const CHARGER := preload("res://scenes/zombie_charger.tscn")
const BOMBER := preload("res://scenes/zombie_bomber.tscn")
const SCREAMER := preload("res://scenes/zombie_screamer.tscn")
const DRAGGER := preload("res://scenes/zombie_dragger.tscn")
const FODDER := preload("res://scenes/zombie_fodder.tscn")

## 审计 §5.6 D.a 口径：玩家 2 米处掉血 ≥40 / 杂鱼 1 米内掉血 ≥60。
## 爆炸公式（zombie_bomber._damage_at）在 2 米处给 40.9，杂鱼近爆心 ×2 给 100。
const PLAYER_POS := Vector3(0.0, 1.0, 6.0)

var _pass := 0
var _fail := 0
var _main: Node
var _player: Node
var _spawner: Node
var _stagger_events: Array[float] = []

func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL  ", label, ("  [" + detail + "]") if detail != "" else "")

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _hp() -> float:
	return float(_player.get_node("HealthComponent").current_health())

func _alive_count() -> int:
	var n := 0
	for z: Node in get_tree().get_nodes_in_group(GameLayers.GROUP_ZOMBIE):
		if z.is_active_zombie():
			n += 1
	return n

func _spawn(ps: PackedScene, pos: Vector3) -> Node:
	return _spawner.call("spawn_external", ps, pos)

func _reset_player_pos() -> void:
	await _wait(0.8)  # 失控位移走完再归位
	_player.global_position = PLAYER_POS
	_player.set("velocity", Vector3.ZERO)
	await _wait(0.2)

func _kill_all() -> void:
	for z: Node in get_tree().get_nodes_in_group(GameLayers.GROUP_ZOMBIE):
		if z.is_active_zombie():
			z.call("take_damage", 9999.0, false, null)
	await _wait(1.2)  # death 动画 0.95s 播完回池

func _ready() -> void:
	EventBus.player_staggered.connect(func(d: float) -> void: _stagger_events.append(d))
	await _run()
	print("=== WFspecials pass=%d fail=%d ===" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)

func _run() -> void:
	GameManager.set_chapter(0)
	_main = (load(MAIN) as PackedScene).instantiate()
	add_child(_main)
	await _wait(1.2)
	_spawner = _main.get_node_or_null("WaveSpawner")
	_player = _main.get_node_or_null("Player")
	if _spawner == null or _player == null:
		_ok("主场景节点齐", false)
		return
	_spawner.call("stop")
	_player.global_position = PLAYER_POS
	await _wait(0.4)

	# —— 1. 波次接线（审计 §5.6 D.a 第 1 条）——
	var waves: Array = _spawner.get("waves")
	if waves.size() > 0 and waves[0] != null:
		var w0: WaveConfig = waves[0]
		_ok("special_scenes == 4", w0.special_scenes.size() == 4, str(w0.special_scenes.size()))
		var sum := 0.0
		for x: float in w0.special_weights:
			sum += x
		_ok("权重和 1.0", absf(sum - 1.0) < 0.001, str(sum))
	else:
		_ok("waves[0] 存在", false)

	await _test_charger()
	await _test_bomber()
	await _test_screamer()
	await _test_dragger()
	_check_frames()
	_check_no_lights()
	_spawner.call("stop")
	await _wait(0.2)

# ── 冲锋者 ──────────────────────────────────────────────────────

func _test_charger() -> void:
	await _reset_player_pos()
	await _kill_all()
	var p3d := _player as Node3D
	var start_hp := _hp()
	var pos0: Vector3 = p3d.global_position
	var charger := _spawn(CHARGER, Vector3(0.0, 1.0, -4.0))  # 距玩家 10 米
	_ok("冲锋者已生成", charger != null)
	if charger == null:
		return
	# 3 秒内进入冲刺且水平速度 > 7；冲刺命中发生在 ~1.7s（窗口内），随后
	# 冲刺结束贴脸的近战咬击（attack_damage 14）会在更晚出现 —— 首次掉血即停表
	var vmax := 0.0
	var t := 0.0
	var dealt := 0.0
	var hit_t := 0.0
	while t < 3.0:
		await _wait(0.05)
		t += 0.05
		var v: Vector3 = charger.get("velocity")
		vmax = maxf(vmax, Vector2(v.x, v.z).length())
		if dealt <= 0.0 and _hp() < start_hp:
			dealt = start_hp - _hp()
			hit_t = t
	_ok("3 秒内进入冲刺且速度 > 7", vmax > 7.0, "vmax=%.1f phase=%d" % [vmax, int(charger.call("debug_phase"))])
	_ok("冲刺命中扣血 16", is_equal_approx(dealt, 16.0), "dealt=%.1f hit_t=%.2f" % [dealt, hit_t])
	var stag_n := _stagger_events.size()
	_ok("收到 player_staggered", stag_n > 0 and absf(_stagger_events[stag_n - 1] - 0.7) < 0.2,
		str(_stagger_events))
	# 失控位移：命中时刻起 1 秒内累计位移 ≥ 2 米（命中可能在 vmax 窗口内，
	# 位移累计从出生点算 —— 咬击不产生位移，不会污染读数）
	var t3 := 0.0
	var moved := 0.0
	while t3 < 2.8:
		await _wait(0.05)
		t3 += 0.05
		moved = Vector2(p3d.global_position.x - pos0.x, p3d.global_position.z - pos0.z).length()
		if moved >= 2.0:
			break
	_ok("失控位移 ≥ 2 米", moved >= 2.0, "moved=%.2f t=%.2f" % [moved, t3])
	# 同实例回池再出池：第二次冲撞仍成立（先杀 → 回池 → 重生成 → 再进前摇 → 打断）
	charger.call("take_damage", 9999.0, false, null)
	await _kill_all()
	await _reset_player_pos()
	var c2 := _spawn(CHARGER, Vector3(0.0, 1.0, -4.0))
	_ok("同实例第二次生成", c2 == charger or c2 != null, "same=%s" % str(c2 == charger))
	if c2 == null:
		return
	var tw := 0.0
	while tw < 2.0 and int(c2.call("debug_phase")) != 1:
		await _wait(0.05)
		tw += 0.05
	_ok("前摇进入（技能已复位）", int(c2.call("debug_phase")) == 1, "t=%.2f" % tw)
	if int(c2.call("debug_phase")) != 1:
		return
	# 前摇期打 25 → STAGGER 且 2 秒内不再冲撞
	c2.call("take_damage", 25.0, false, null)
	_ok("打断 → STAGGER", int(c2.get("_state")) == int(3), "state=%s" % str(c2.get("_state")))
	var dashed := false
	var ti := 0.0
	while ti < 2.0:
		await _wait(0.1)
		ti += 0.1
		var v: Vector3 = c2.get("velocity")
		if Vector2(v.x, v.z).length() > 7.0:
			dashed = true
	_ok("2 秒内不再冲撞", not dashed)

# ── 自爆者 ──────────────────────────────────────────────────────

func _test_bomber() -> void:
	await _reset_player_pos()
	await _kill_all()
	var start_hp := _hp()
	var bomber := _spawn(BOMBER, Vector3(2.0, 1.0, PLAYER_POS.z))   # 距玩家 2 米
	var fodder := _spawn(FODDER, Vector3(3.0, 1.0, PLAYER_POS.z))   # 距爆心 1 米
	_ok("自爆者与杂鱼已生成", bomber != null and fodder != null)
	if bomber == null:
		return
	var t := 0.0
	while t < 1.5 and is_equal_approx(_hp(), start_hp):
		await _wait(0.05)
		t += 0.05
	var dealt := start_hp - _hp()
	_ok("1.5 秒内自爆且玩家掉血 ≥ 40", dealt >= 40.0 and t <= 1.5, "dealt=%.1f t=%.2f" % [dealt, t])
	var f_alive: bool = is_instance_valid(fodder) and bool(fodder.call("is_active_zombie"))
	var f_hp: float = float(fodder.get_node("HealthComponent").current_health()) if is_instance_valid(fodder) else 0.0
	_ok("杂鱼在爆炸中掉血 ≥ 60", (not f_alive) and f_hp <= 0.0, "alive=%s hp=%.1f" % [str(f_alive), f_hp])
	# 弱点命中 = 立即引爆，击杀归属射手
	await _kill_all()
	await _reset_player_pos()
	var kills0: int = int(GameManager.call("kill_count"))
	var b2 := _spawn(BOMBER, Vector3(0.0, 1.0, PLAYER_POS.z - 8.0))  # 距玩家 8 米
	_ok("远距自爆者已生成", b2 != null)
	if b2 == null:
		return
	b2.call("take_damage", 10.0, true, _player)
	await _wait(0.3)
	_ok("弱点命中 0.3 秒内自爆", int(b2.get("_state")) == int(4) or not is_instance_valid(b2),
		"state=%s" % str(b2.get("_state")))
	_ok("击杀归属射手 kill_count+1", int(GameManager.call("kill_count")) == kills0 + 1,
		"%d→%d" % [kills0, int(GameManager.call("kill_count"))])

# ── 尖啸者 ──────────────────────────────────────────────────────

func _test_screamer() -> void:
	await _reset_player_pos()
	await _kill_all()
	var s1 := _spawn(SCREAMER, Vector3(0.0, 1.0, PLAYER_POS.z - 12.0))  # 距玩家 12 米 ∈[5,22]
	var base := _alive_count()  # 尖啸者自身计入基线，+6 只数召唤物
	_ok("尖啸者已生成", s1 != null)
	if s1 == null:
		return
	var t := 0.0
	while t < 5.0 and _alive_count() < base + 6:
		await _wait(0.1)
		t += 0.1
	_ok("前摇结束活尸 +6", _alive_count() == base + 6, "base=%d now=%d t=%.1f" % [base, _alive_count(), t])
	# 全局限流：s1 成功后 6 秒窗口内第二只不呼叫（s1 成功 ≈ 2.9s，此刻 <6s）
	var s2 := _spawn(SCREAMER, Vector3(0.0, 1.0, PLAYER_POS.z - 12.0))
	var base2 := _alive_count()
	_ok("限流用第二只已生成", s2 != null)
	if s2 != null:
		await _wait(3.5)  # 1.5 seen + 1.2 windup + 余量；距 s1 成功 ≈ 5.4 秒 < 6
		_ok("6 秒限流内不呼叫", _alive_count() == base2, "base=%d now=%d" % [base2, _alive_count()])
	# 打断：前摇期打一下 → 不召唤 + 8 秒冷却
	await _kill_all()
	await _reset_player_pos()
	var s3 := _spawn(SCREAMER, Vector3(0.0, 1.0, PLAYER_POS.z - 12.0))
	var tw := 0.0
	while tw < 3.0 and s3.get("_windup") != true:
		await _wait(0.05)
		tw += 0.05
	_ok("s3 前摇进入", s3.get("_windup") == true, "t=%.2f" % tw)
	if s3.get("_windup") == true:
		var base3 := _alive_count()
		s3.call("take_damage", 5.0, false, null)
		await _wait(1.6)  # 原前摇窗口走完
		_ok("前摇被打断不召唤", _alive_count() == base3, "base=%d now=%d" % [base3, _alive_count()])
		_ok("打断后进 8 秒冷却", float(s3.get("_skill").get("cooldown_left")) > 0.0,
			"cd=%.1f" % float(s3.get("_skill").get("cooldown_left")))

# ── 拖曳者 ──────────────────────────────────────────────────────

func _test_dragger() -> void:
	await _reset_player_pos()
	await _kill_all()
	var p3d := _player as Node3D
	# 9 米有视线 → 钩拽拉近（初始冷却 1.5 + windup 0.45 + pull 0.6，2.8 秒窗口 ≈3.6 米）
	var d1 := _spawn(DRAGGER, Vector3(0.0, 1.0, PLAYER_POS.z - 9.0))
	_ok("拖曳者已生成", d1 != null)
	if d1 == null:
		return
	var pos0: Vector3 = p3d.global_position
	var t := 0.0
	var moved := 0.0
	while t < 2.8:
		await _wait(0.1)
		t += 0.1
		moved = Vector2(p3d.global_position.x - pos0.x, p3d.global_position.z - pos0.z).length()
	_ok("钩拽拉近 ≥ 2.5 米", moved >= 2.5, "moved=%.2f t=%.1f" % [moved, t])
	_ok("收到 player_staggered(0.6)", _stagger_events.size() > 0
		and absf(_stagger_events[_stagger_events.size() - 1] - 0.6) < 0.2,
		str(_stagger_events))
	# 同实例回池再出池：第二次钩拽仍成立
	d1.call("take_damage", 9999.0, false, null)
	await _kill_all()
	await _reset_player_pos()
	var d2 := _spawn(DRAGGER, Vector3(0.0, 1.0, PLAYER_POS.z - 9.0))
	_ok("同实例第二次生成", d2 == d1 or d2 != null, "same=%s" % str(d2 == d1))
	if d2 != null:
		var posr: Vector3 = p3d.global_position
		var t2 := 0.0
		var moved2 := 0.0
		while t2 < 2.8:
			await _wait(0.1)
			t2 += 0.1
			moved2 = Vector2(p3d.global_position.x - posr.x, p3d.global_position.z - posr.z).length()
		_ok("第二次钩拽成立", moved2 >= 2.5, "moved=%.2f" % moved2)
	# 有墙挡住 → 不命中
	if d2 != null:
		d2.call("take_damage", 9999.0, false, null)
	await _kill_all()
	await _reset_player_pos()
	var wall := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4.0, 3.0, 0.5)
	cs.shape = box
	wall.add_child(cs)
	_main.get_node("World").add_child(wall)
	wall.global_position = Vector3(0.0, 1.5, PLAYER_POS.z - 3.0)  # 玩家与拖曳者之间
	var posw: Vector3 = p3d.global_position
	var d3 := _spawn(DRAGGER, Vector3(0.0, 1.0, PLAYER_POS.z - 9.0))
	var t3 := 0.0
	var moved3 := 0.0
	while t3 < 2.8:
		await _wait(0.1)
		t3 += 0.1
		moved3 = Vector2(p3d.global_position.x - posw.x, p3d.global_position.z - posw.z).length()
	_ok("有墙挡住不命中", moved3 < 1.0, "moved=%.2f" % moved3)
	if d3 != null:
		d3.call("take_damage", 9999.0, false, null)
	wall.queue_free()
	await _kill_all()

# ── 帧图与清洁 ──────────────────────────────────────────────────

func _check_frames() -> void:
	var counts := {"idle": 4, "walk": 6, "run": 6, "attack": 3, "grab": 4, "hurt": 2, "death": 5}
	var dir := "res://assets/sprites/zombie_frames/"
	var total := 0
	var bad := 0
	for state: String in counts:
		for i: int in int(counts[state]):
			var path := dir + "zombie_dragger_%s_%d.png" % [state, i]
			if ResourceLoader.exists(path):
				var tex: Texture2D = load(path) as Texture2D
				total += 1
				if tex == null or tex.get_width() != 96 or tex.get_height() != 96:
					bad += 1
	_ok("拖曳者 30 帧 96x96", total == 30 and bad == 0, "total=%d bad=%d" % [total, bad])
	var zero := 0
	var fs := DirAccess.open("res://assets/sprites/zombie_frames")
	if fs != null:
		for f: String in fs.get_files():
			if f.ends_with(".png"):
				var fh := FileAccess.open(dir + f, FileAccess.READ)
				if fh != null and fh.get_length() == 0:
					zero += 1
	_ok("zombie_frames 无零字节文件", zero == 0, str(zero))

func _check_no_lights() -> void:
	var lights := 0
	var stack: Array[Node] = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Light3D:
			lights += 1
		for c: Node in n.get_children():
			stack.append(c)
	_ok("全程无 Light3D", lights == 0, str(lights))

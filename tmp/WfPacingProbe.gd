## pacing bundle 验收探针（docs/pdf_gap_audit.md §5.5 验收 a）。运行：
## Godot_v4.7.2 --path D:\mygame --headless res://tmp/wf_pacing_runner.tscn；退出码恒 1，判定只看 === WFpacing === 行。
extends Node

const MAIN := "res://scenes/main.tscn"
const Chapters := preload("res://scripts/level/chapters.gd")

var _pass := 0
var _fail := 0
var _main: Node

func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
	else:
		_fail += 1
		print("  FAIL  ", label, ("  [" + detail + "]") if detail != "" else "")

func _wait(s: float) -> void:
	await get_tree().create_timer(s).timeout

func _ready() -> void:
	await _run()
	print("=== WFpacing pass=%d fail=%d ===" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)

func _run() -> void:
	# ── 数据层：四章 kind 序列 ────────────────────────────────
	var expect := {
		"chapter_01": ["prep", "advance", "horde", "breath", "climax"],
		"chapter_02": ["prep", "advance", "squad", "breath", "climax"],
		"chapter_03": ["prep", "advance", "hold", "breath", "climax"],
		"chapter_04": ["prep", "advance", "hold", "breath", "climax"],
	}
	for cid: String in expect:
		var data: ChapterData = Chapters.load_chapter(_chapter_index(cid))
		_ok("%s 加载" % cid, data != null)
		if data == null:
			continue
		var kinds: Array[String] = []
		for w: Dictionary in data.waves:
			kinds.append(String(w.get("kind", "advance")))
		_ok("%s kind 序列" % cid, kinds == expect[cid], str(kinds))
		_ok("%s 补给点 ≥ 8" % cid, data.supply_points.size() >= 8,
			"n=%d" % data.supply_points.size())
		_ok("%s validate 无错" % cid, data.validate().is_empty(),
			"; ".join(data.validate()))

	# ── 事件段类型 ──────────────────────────────────────────
	_ok("ch01 事件=HORDE", _event_kind("chapter_01") == WaveConfig.Kind.HORDE)
	_ok("ch02 事件=SQUAD", _event_kind("chapter_02") == WaveConfig.Kind.SQUAD)
	_ok("ch03 事件=HOLD", _event_kind("chapter_03") == WaveConfig.Kind.HOLD)
	_ok("ch04 事件=HOLD", _event_kind("chapter_04") == WaveConfig.Kind.HOLD)

	# ── 弹药预算不等式（每章）───────────────────────────────
	for cid: String in expect:
		var data: ChapterData = Chapters.load_chapter(_chapter_index(cid))
		if data == null:
			continue
		var budget: float = _ammo_budget(data)
		var need: float = _damage_need(data)
		_ok("%s 弹药预算 ≥ 1.2×需求" % cid, budget >= 1.2 * need,
			"budget=%.0f need=%.0f" % [budget, need])

	# ── 运行时：PREP 段 ────────────────────────────────────
	GameManager.set_chapter(0)
	_main = (load(MAIN) as PackedScene).instantiate()
	add_child(_main)
	await _wait(2.0)
	var spawner: WaveSpawner = _main.get_node_or_null("WaveSpawner") as WaveSpawner
	_ok("WaveSpawner 已接线", spawner != null)
	if spawner == null:
		return
	var seg_events: Array = []
	EventBus.wave_segment_changed.connect(func(i, k, l): seg_events.append([i, k, l]))
	var started: Array[int] = []
	EventBus.wave_started.connect(func(i, t): started.append(i))

	# PREP 段：开局 2 秒内无丧尸，收到 ≤20 的倒计时
	await _wait(1.0)
	var alive: int = int(spawner.call("debug_alive"))
	_ok("PREP 段无活体", alive == 0, "alive=%d" % alive)
	_ok("PREP 段 kind=PREP", _cur_kind(spawner) == WaveConfig.Kind.PREP)
	spawner.call("skip_prep")
	await _wait(1.0)
	_ok("skip_prep 后进入 wave 1", started.has(1), str(started))

	# ── 补给箱 ────────────────────────────────────────────
	var crates: Array[Node] = get_tree().get_nodes_in_group("AmmoCrate")
	_ok("AmmoCrate 数量 = supply_points", crates.size() == 8,
		"crates=%d" % crates.size())
	var pistol: Weapon = _main.get_node_or_null("Player/CameraRig/Camera3D/WeaponMount/Pistol") as Weapon
	_ok("手枪存在", pistol != null)
	if pistol != null and not crates.is_empty():
		var before: int = pistol.reserve_ammo()
		var player: Node3D = _main.get_node_or_null("Player") as Node3D
		var crate: AmmoCrate = crates[0] as AmmoCrate
		player.global_position = crate.global_position
		await _wait(1.0)
		var after: int = pistol.reserve_ammo()
		_ok("拾取后手枪备弹 +24", after == before + 24, "before=%d after=%d" % [before, after])
		_ok("箱子拾取后失效", not crate.monitoring)

	# 箱子不在任何 StaticBody3D AABB 内
	var inside: int = _crates_in_walls()
	_ok("补给箱不在墙体 AABB 内", inside == 0, "inside=%d" % inside)

	# ── 守点段（ch03）────────────────────────────────────
	GameManager.set_chapter(2)
	_main.queue_free()
	await _wait(0.3)
	_main = (load(MAIN) as PackedScene).instantiate()
	add_child(_main)
	await _wait(2.0)
	var sp2: WaveSpawner = _main.get_node_or_null("WaveSpawner") as WaveSpawner
	if sp2 != null:
		sp2.call("debug_goto_wave", 2)
		await _wait(0.5)
		_ok("debug_goto_wave 到守点段", _cur_kind(sp2) == WaveConfig.Kind.HOLD,
			"kind=%d" % _cur_kind(sp2))

	print("  (pacing 探针完成)")

# ── 辅助 ──────────────────────────────────────────────────

func _chapter_index(cid: String) -> int:
	match cid:
		"chapter_02": return 1
		"chapter_03": return 2
		"chapter_04": return 3
	return 0

func _event_kind(cid: String) -> int:
	var data: ChapterData = Chapters.load_chapter(_chapter_index(cid))
	if data == null or data.waves.size() < 3:
		return -1
	return WaveConfig.parse(String((data.waves[2] as Dictionary).get("kind", "advance")))

func _cur_kind(spawner: WaveSpawner) -> int:
	var idx: int = int(spawner.call("current_wave"))
	var waves: Array = spawner.get(&"waves")
	if idx < 0 or idx >= waves.size():
		return -1
	return int((waves[idx] as WaveConfig).kind)

## 每章弹药伤害预算：Σ(弹匣+备弹+箱子补给) × damage × pellets
func _ammo_budget(data: ChapterData) -> float:
	var total: float = 0.0
	var crates: int = data.supply_points.size()
	var paths := ["res://data/weapon_pistol.tres", "res://data/weapon_shotgun.tres"]
	for p: String in paths:
		var wd: WeaponData = load(p) as WeaponData
		if wd == null:
			continue
		var per_crate: int = 6 if wd.shotgun_viewmodel else 24
		var reserve: float = float(int(wd.magazine_size) + int(wd.reserve_ammo) + crates * per_crate)
		total += float(wd.damage) * float(wd.pellets) * reserve
	return total

## 每章需求：Σ各波 total × 100 × health 乘数 + BOSS 血量
func _damage_need(data: ChapterData) -> float:
	var need: float = 0.0
	for w: Dictionary in data.waves:
		need += float(int(w.get("total", 0))) * 100.0 * float(w.get("health", 1.0))
	var boss: Dictionary = BossRoster.def_for(data.id)
	if not boss.is_empty():
		need += float(boss.get("max_health", 0.0))
	return need

func _crates_in_walls() -> int:
	var inside: int = 0
	var crates: Array[Node] = get_tree().get_nodes_in_group("AmmoCrate")
	for crate: Node in crates:
		var cpos: Vector3 = (crate as Node3D).global_position
		for body: Node in _all_static_bodies(_main):
			var sb: StaticBody3D = body as StaticBody3D
			if sb == null:
				continue
			var aabb: AABB = _body_aabb(sb)
			if aabb.has_point(cpos + Vector3(0, 0.16, 0)):
				inside += 1
	return inside

func _all_static_bodies(node: Node) -> Array[Node]:
	var out: Array[Node] = []
	if node is StaticBody3D:
		out.append(node)
	for c: Node in node.get_children():
		out.append_array(_all_static_bodies(c))
	return out

func _body_aabb(body: StaticBody3D) -> AABB:
	for c: Node in body.get_children():
		if c is CollisionShape3D:
			var cs: CollisionShape3D = c as CollisionShape3D
			if cs.shape is BoxShape3D:
				var b: BoxShape3D = cs.shape as BoxShape3D
				return AABB(body.global_position - b.size * 0.5, b.size)
	return AABB()
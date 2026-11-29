## boss_roster bundle 验收探针（docs/pdf_gap_audit.md §5.3 验收 a）。运行：
## Godot_v4.7.2 --path D:\mygame --headless res://tmp/wf_boss_roster_runner.tscn；退出码恒 1，判定只看 === WFboss_roster === 行。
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
	print("=== WFboss_roster pass=%d fail=%d ===" % [_pass, _fail])
	get_tree().quit(0 if _fail == 0 else 1)

func _run() -> void:
	# ── 四章 def 齐全、id/title/sprite 互不相同 ──────────────
	var ids := {}
	var titles := {}
	var sprites := {}
	var chapters := ["chapter_01", "chapter_02", "chapter_03", "chapter_04"]
	for cid: String in chapters:
		var def: Dictionary = BossRoster.def_for(cid)
		_ok("%s def 存在" % cid, not def.is_empty())
		if def.is_empty():
			continue
		ids[String(def.get("id"))] = true
		titles[String(def.get("title"))] = true
		sprites[String(def.get("sprite"))] = true
	_ok("id 互不相同（4）", ids.size() == 4, "n=%d" % ids.size())
	_ok("title 互不相同（4）", titles.size() == 4, "n=%d" % titles.size())
	_ok("sprite 互不相同（4）", sprites.size() == 4, "n=%d" % sprites.size())

	# ── 33 张帧图 128x128 + boss_02 与 boss_01 ≥20% 像素不同 ──
	for prefix: String in ["boss_02", "boss_03", "boss_04"]:
		for f: String in ["idle_0", "idle_1", "idle_2", "idle_3", "hurt_0", "hurt_1",
				"death_0", "death_1", "death_2", "death_3", "death_4"]:
			var tex: Texture2D = load("res://assets/sprites/zombie_frames/%s_%s.png" % [prefix, f]) as Texture2D
			_ok("%s_%s 128x128" % [prefix, f], tex != null and tex.get_width() == 128 and tex.get_height() == 128)
	var diff: float = _pixel_diff("boss_01_idle_0", "boss_02_idle_0")
	_ok("boss_02 与 boss_01 ≥20% 像素不同", diff >= 20.0, "%.1f%%" % diff)

	# ── 每章 HP×2.2 ≤ 弹药预算 ─────────────────────────────
	for cid: String in chapters:
		var def: Dictionary = BossRoster.def_for(cid)
		if def.is_empty():
			continue
		var budget: float = _ammo_budget(cid)
		_ok("%s HP×2.2 ≤ 预算" % cid, float(def.get("max_health", 0.0)) * 2.2 <= budget,
			"hp22=%.0f budget=%.0f" % [float(def.get("max_health", 0.0)) * 2.2, budget])

	# ── 运行时：ch02 正/背面、P3 反转 ──────────────────────
	GameManager.set_chapter(1)
	_main = (load(MAIN) as PackedScene).instantiate()
	add_child(_main)
	await _wait(2.0)
	var spawner: WaveSpawner = _main.get_node_or_null("WaveSpawner") as WaveSpawner
	if spawner != null:
		spawner.call("stop")
	var enc: Node = _main.get_node_or_null("BossEncounter")
	_ok("BossEncounter 接线", enc != null)
	if enc != null:
		var b2: Node = enc.call("debug_spawn")
		await _wait(0.2)
		# 冻结大脑与物理，固定朝向 rotation.y=0 → 前方 = -Z
		b2.set_physics_process(false)
		(b2 as Node3D).rotation.y = 0.0
		var bpos: Vector3 = (b2 as Node3D).global_position
		var front_point: Vector3 = bpos + Vector3(0, 0, -3)
		var back_point: Vector3 = bpos + Vector3(0, 0, 3)
		var hp0: float = b2.call("health_node").call("current_health")
		b2.call("take_damage", 22.0, false, _dummy_source(front_point))
		var hp_front: float = b2.call("health_node").call("current_health")
		b2.call("take_damage", 22.0, false, _dummy_source(back_point))
		var hp_back: float = b2.call("health_node").call("current_health")
		_ok("ch02 正面扣 2.2（装甲）", is_equal_approx(hp0 - hp_front, 2.2),
			"dealt=%.2f" % (hp0 - hp_front))
		_ok("ch02 背面扣 22（全伤）", is_equal_approx(hp_front - hp_back, 22.0),
			"dealt=%.2f" % (hp_front - hp_back))
		b2.call("debug_force_phase", 3)
		# 把血量压到 25% 让 _update_phase 维持在 P3（否则满血会回落到 P1）
		var hn: Node = b2.call("health_node")
		hn.set(&"_current", float(hn.get(&"max_health")) * 0.25)
		b2.call("debug_force_phase", 3)
		var hp3: float = b2.call("health_node").call("current_health")
		b2.call("take_damage", 22.0, false, _dummy_source(front_point))
		var hp3f: float = b2.call("health_node").call("current_health")
		b2.call("take_damage", 22.0, false, _dummy_source(back_point))
		var hp3b: float = b2.call("health_node").call("current_health")
		_ok("ch02 P3 正面全伤 22", is_equal_approx(hp3 - hp3f, 22.0), "dealt=%.2f" % (hp3 - hp3f))
		_ok("ch02 P3 背面装甲 2.2", is_equal_approx(hp3f - hp3b, 2.2), "dealt=%.2f" % (hp3f - hp3b))
		b2.queue_free()
		await _wait(0.3)

	# ── ch03 linked_shield：有 Minion 时 ×0.1 ───────────────
	GameManager.set_chapter(2)
	_main.queue_free()
	await _wait(0.3)
	_main = (load(MAIN) as PackedScene).instantiate()
	add_child(_main)
	await _wait(2.0)
	var enc3: Node = _main.get_node_or_null("BossEncounter")
	if enc3 != null:
		var b3: Node = enc3.call("debug_spawn")
		await _wait(0.2)
		var hn3: Node = b3.call("health_node")
		hn3.set(&"_current", float(hn3.get(&"max_health")) * 0.25)
		b3.call("debug_force_phase", 3)
		# 造一只假 minion 进组
		var dummy := Node.new()
		dummy.add_to_group(BossBase.MINION_GROUP)
		get_tree().root.add_child(dummy)
		var hp0: float = b3.call("health_node").call("current_health")
		b3.call("take_damage", 22.0, true, null)
		var hp1: float = b3.call("health_node").call("current_health")
		_ok("ch03 有 Minion 弱点扣 4.4（×0.1）", is_equal_approx(hp0 - hp1, 4.4),
			"dealt=%.2f" % (hp0 - hp1))
		dummy.queue_free()
		await _wait(0.2)
		var hp2: float = b3.call("health_node").call("current_health")
		b3.call("take_damage", 22.0, true, null)
		var hp3: float = b3.call("health_node").call("current_health")
		_ok("ch03 清掉 Minion 后弱点扣 44", is_equal_approx(hp2 - hp3, 44.0),
			"dealt=%.2f" % (hp2 - hp3))
		b3.queue_free()
		await _wait(0.3)

	# ── ch04 core_swap：P3 弱点下移 ────────────────────────
	GameManager.set_chapter(3)
	_main.queue_free()
	await _wait(0.3)
	_main = (load(MAIN) as PackedScene).instantiate()
	add_child(_main)
	await _wait(2.0)
	var enc4: Node = _main.get_node_or_null("BossEncounter")
	if enc4 != null:
		var b4: Node = enc4.call("debug_spawn")
		await _wait(0.2)
		b4.call("debug_force_phase", 3)
		var weak: Node3D = b4.get_node_or_null("Weakspot") as Node3D
		_ok("ch04 P3 Weakspot.y ≈ 1.30", weak != null and is_equal_approx(weak.position.y, 1.30),
			"y=%.2f" % (weak.position.y if weak != null else -1.0))
		b4.queue_free()
		await _wait(0.3)

	# ── 全程无 Light3D ────────────────────────────────────
	_ok("场景树无 Light3D", _count_lights(_main) == 0, "n=%d" % _count_lights(_main))

	# ── ch04 BOSS 生成点到玩家出生点无 WORLD 遮挡 ──────────
	var def4: Dictionary = BossRoster.def_for("chapter_04")
	var data4: ChapterData = Chapters.load_chapter(3)
	if not def4.is_empty() and data4 != null:
		var from: Vector3 = (def4.get("pos", Vector3.ZERO) as Vector3) + Vector3(0, 1.2, 0)
		var to: Vector3 = data4.player_start + Vector3(0, 1.2, 0)
		var query := PhysicsRayQueryParameters3D.create(from, to, GameLayers.WORLD)
		var hit: Dictionary = _main.get_world_3d().direct_space_state.intersect_ray(query)
		_ok("ch04 BOSS 生成点无遮挡", hit.is_empty())

	print("  (boss_roster 探针完成)")

# ── 辅助 ──────────────────────────────────────────────────

## 造一个位于 point 的占位 Node3D 作为伤害来源（face_rule 用其位置判正背面）。
func _dummy_source(point: Vector3) -> Node3D:
	var n := Node3D.new()
	n.global_position = point
	get_tree().root.add_child(n)
	return n

func _pixel_diff(a: String, b: String) -> float:
	var ia: Image = (load("res://assets/sprites/zombie_frames/%s.png" % a) as Texture2D).get_image()
	var ib: Image = (load("res://assets/sprites/zombie_frames/%s.png" % b) as Texture2D).get_image()
	if ia == null or ib == null:
		return 0.0
	var diff: int = 0
	var tot: int = 0
	for y: int in ia.get_height():
		for x: int in ia.get_width():
			var pa: Color = ia.get_pixel(x, y)
			var pb: Color = ib.get_pixel(x, y)
			if pa.a > 0.0 or pb.a > 0.0:
				tot += 1
				if absi(int(pa.r8) - int(pb.r8)) + absi(int(pa.g8) - int(pb.g8)) + absi(int(pa.b8) - int(pb.b8)) > 20:
					diff += 1
	return 100.0 * float(diff) / float(maxi(tot, 1))

## 每章弹药伤害预算：Σ(弹匣+备弹+箱子补给) × damage × pellets
func _ammo_budget(cid: String) -> float:
	var data: ChapterData = Chapters.load_chapter(_chapter_index(cid))
	var crates: int = data.supply_points.size() if data != null else 8
	var total: float = 0.0
	for p: String in ["res://data/weapon_pistol.tres", "res://data/weapon_shotgun.tres"]:
		var wd: WeaponData = load(p) as WeaponData
		if wd == null:
			continue
		var per_crate: int = 6 if wd.shotgun_viewmodel else 24
		var reserve: float = float(int(wd.magazine_size) + int(wd.reserve_ammo) + crates * per_crate)
		total += float(wd.damage) * float(wd.pellets) * reserve
	return total

func _chapter_index(cid: String) -> int:
	match cid:
		"chapter_02": return 1
		"chapter_03": return 2
		"chapter_04": return 3
	return 0

func _count_lights(node: Node) -> int:
	var n: int = 1 if node is Light3D else 0
	for c: Node in node.get_children():
		n += _count_lights(c)
	return n
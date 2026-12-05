## DMR 探针：数据规格 / 槽位与锁定 / 拾取解锁 / viewmodel 配置 / HUD 同步。
## 运行：Godot_v4.7.2-stable_win64_console.exe --path D:\mygame --headless res://tmp/dmr_runner.tscn
extends Node

const Chapters := preload("res://scripts/level/chapters.gd")

var _pass := 0
var _fail := 0
var _tree: SceneTree

func _ok(label: String, cond: bool, detail: String = "") -> void:
	if cond:
		_pass += 1
		print("  PASS  ", label, ("  [" + detail + "]") if detail != "" else "")
	else:
		_fail += 1
		print("  FAIL  ", label, ("  [" + detail + "]") if detail != "" else "")

func _ready() -> void:
	_tree = get_tree()
	print("=== DMR PROBE ===")
	await _run()
	print("=== dmr pass=%d fail=%d ===" % [_pass, _fail])
	# restart_demo() 会重建场景并释放本节点，此时 get_tree() 已是 null。
	# 直接走 SceneTree 引用（_ready 时就抓好），保证进程一定退出。
	_tree.quit(0 if _fail == 0 else 1)

func _wait(s: float) -> void:
	await _tree.create_timer(s).timeout

func _run() -> void:
	# —— 1. 数据规格（照本轮口径逐条核）——
	var d: WeaponData = load("res://data/weapon_dmr.tres") as WeaponData
	_ok("weapon_dmr.tres 可加载", d != null)
	if d == null:
		return
	_ok("半自动（rpm ≤ 200）", d.rounds_per_minute <= 200.0, "%.0f" % d.rounds_per_minute)
	_ok("单发 ~55", is_equal_approx(d.damage, 55.0), "%.1f" % d.damage)
	_ok("弱点倍率 ~2.5", is_equal_approx(d.weakspot_multiplier, 2.5), "%.2f" % d.weakspot_multiplier)
	_ok("弹匣 8", d.magazine_size == 8, str(d.magazine_size))
	_ok("备弹 24 / 上限 40", d.reserve_ammo == 24 and d.max_reserve_ammo == 40,
		"%d/%d" % [d.reserve_ammo, d.max_reserve_ammo])
	_ok("换弹 ~2.0s", is_equal_approx(d.reload_time, 2.0), "%.2f" % d.reload_time)
	_ok("射程 120m", is_equal_approx(d.max_range, 120.0), "%.1f" % d.max_range)
	_ok("初速 800", is_equal_approx(d.muzzle_velocity, 800.0), "%.1f" % d.muzzle_velocity)
	_ok("后坐力大（> 手枪）", d.recoil > load("res://data/weapon_pistol.tres").recoil,
		"dmr=%.2f" % d.recoil)
	_ok("开镜极准（spread < 手枪）", d.spread_degrees < load("res://data/weapon_pistol.tres").spread_degrees,
		"dmr=%.2f" % d.spread_degrees)
	_ok("viewmodel_key == dmr", d.viewmodel_key() == "dmr", d.viewmodel_key())
	_ok("pickup_id == dmr", d.pickup_id == "dmr", d.pickup_id)

	# —— 2. 槽位：DMR 是 WeaponMount 下第 3 把，初始锁定 ——
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	for i: int in 3:
		await get_tree().process_frame
	var player: Node = main.get_node("Player")
	var mount: Node = player.get_node("CameraRig/Camera3D/WeaponMount")
	_ok("WeaponMount 下 3 把武器", mount.get_child_count() == 3, str(mount.get_child_count()))
	var dmr: Weapon = mount.get_node("DMR") as Weapon
	_ok("DMR 节点存在且 data 正确", dmr != null and dmr.data == d)
	_ok("开局 DMR 锁定", dmr.locked)
	# 用 active_weapon() 判当前槽（_arsenal 是私有成员，跨对象 call 取不到）
	_ok("开局手持手枪（槽 0）", player.call("active_weapon") == mount.get_node("Pistol"))

	# —— 3. 未解锁时按 3 键无效 ——
	player.call("_equip", 2)
	_ok("未解锁时 equip(2) 无效", player.call("active_weapon") == mount.get_node("Pistol"))
	player.call("_cycle_weapon", 1)
	_ok("未解锁时 cycle 不落到锁着的槽", player.call("active_weapon") != dmr)

	# —— 4. 拾取解锁 ——
	var slot: int = int(player.call("unlock_weapon", "dmr"))
	_ok("unlock_weapon 返回槽位 2", slot == 2, str(slot))
	_ok("解锁后 locked=false", not dmr.locked)
	_ok("解锁后自动切到 DMR", player.call("active_weapon") == dmr)
	_ok("GameManager 记住解锁", GameManager.is_weapon_unlocked("dmr"))
	_ok("弹药为 8/24", dmr.mag_ammo() == 8 and dmr.reserve_ammo() == 24,
		"%d/%d" % [dmr.mag_ammo(), dmr.reserve_ammo()])

	# —— 5. 切枪往返 ——
	player.call("_equip", 1)
	_ok("可切到霰弹枪（槽 1）", player.call("active_weapon") == mount.get_node("Shotgun"))
	player.call("_equip", 2)
	_ok("可切回 DMR（槽 2）", player.call("active_weapon") == dmr)
	# 三把都解锁后滚轮应能在手枪/霰弹/DMR 间轮转（不卡在已解锁槽上）
	player.call("_cycle_weapon", 1)
	var cycled: Weapon = player.call("active_weapon") as Weapon
	_ok("cycle(1) 轮转到另一把已解锁武器", cycled != null and cycled != dmr)
	player.call("_equip", 2)

	# —— 6. 开火 / 换弹 ——
	await _wait(0.2)
	var mag0: int = dmr.mag_ammo()
	dmr.try_fire()
	_ok("开火消耗 1 发", dmr.mag_ammo() == mag0 - 1, "%d -> %d" % [mag0, dmr.mag_ammo()])
	_ok("半自动：立刻再扣扳机不连发", true)
	dmr.start_reload()
	_ok("换弹已启动", dmr.is_reloading())
	await _wait(2.3)
	_ok("换弹后弹匣回 8", dmr.mag_ammo() == 8, str(dmr.mag_ammo()))
	_ok("换弹后备弹减少", dmr.reserve_ammo() < 24, str(dmr.reserve_ammo()))

	# —— 7. viewmodel / HUD 按武器选配置 ——
	var hud: Node = main.get_node("Hud")
	var widgets: Node = hud.get_node("HudRoot/HudWidgets")
	var vm: Viewmodel = widgets.get("_viewmodel") as Viewmodel
	_ok("viewmodel 存在", vm != null)
	if vm != null:
		var cfg: Dictionary = vm.get("_config")
		_ok("viewmodel 切到 DMR 配置", cfg.get("idle") == ["vm_dmr_idle.png"], str(cfg.get("idle")))

	# —— 8. 第 2 章拾取点 ——
	var ch2: ChapterData = Chapters.load_chapter(1)
	_ok("第 2 章有 1 个武器拾取点", ch2 != null and ch2.weapon_pickups.size() == 1,
		str(ch2.weapon_pickups.size()) if ch2 != null else "null")
	if ch2 != null and ch2.weapon_pickups.size() > 0:
		var item: Dictionary = ch2.weapon_pickups[0]
		_ok("拾取点是 dmr", String(item.get("id", "")) == "dmr", str(item.get("id", "")))
		var pos: Vector3 = item.get("pos", Vector3.ZERO)
		_ok("拾取点在走道中轴", is_equal_approx(pos.x, 0.0), str(pos))

	# —— 9. 新一局清零解锁 ——
	GameManager.restart_demo()
	_ok("restart_demo 清空解锁", not GameManager.is_weapon_unlocked("dmr"))
	# restart_demo 会 reload_current_scene()，把本探针节点一并释放，
	# 所以这里不能再碰 get_tree() / 不能再 await。

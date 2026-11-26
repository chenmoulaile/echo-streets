## WF-20261126 武器搬运验收截帧（必须带窗口，headless 抓不到画面）。
## 运行：Godot_v4.7.2-stable_win64_console.exe --path D:\mygame res://tmp/wf_shot_runner.tscn
## 产出（tmp/wf/）：
##   weapon_pistol_idle_x4.png / weapon_shotgun_idle_x4.png   两把枪 idle 的 4 倍放大图
##   weapon_*_ads_x4.png                                        开镜姿态
##   weapon_shotgun_fire_hud_x4.png                             真实开火（含 HUD 枪口火光）
##   weapon_shotgun_frame_*.png                                 直接驱动 Viewmodel 逐帧截的动画帧
## 动画帧为什么直接驱动 Viewmodel：拔枪 5 帧均分 0.22 秒，每帧 44 毫秒，靠定时器抓会串帧。
extends Node

const OUT := "res://tmp/wf/"

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	await get_tree().create_timer(1.2).timeout

	# 与 tmp/Shot.gd 同一做法：拉几只丧尸到镜头前，画面里有人
	var cam: Camera3D = main.get_node("Player/CameraRig/Camera3D")
	var offs: Array[Vector3] = [
		Vector3(-1.6, -0.9, -4.5), Vector3(1.8, -0.9, -5.5), Vector3(0.2, -0.9, -7.0),
	]
	var placed: int = 0
	for n: Node in get_tree().get_nodes_in_group(GameLayers.GROUP_ZOMBIE):
		if not n.is_active_zombie() or placed >= offs.size():
			continue
		n.set_physics_process(false)
		n.global_position = cam.global_position + offs[placed]
		placed += 1
	await get_tree().create_timer(0.6).timeout

	var player: Node = main.get_node("Player")
	var vm: Viewmodel = _find_viewmodel(main)
	if vm == null:
		push_error("[wf] 找不到 Viewmodel")
		get_tree().quit(1)
		return
	print("[wf] viewport=%s" % str(get_viewport().get_texture().get_size()))

	# ── 手枪 ──
	_report(vm, "pistol idle")
	await _shot("weapon_pistol_idle_x4", true)
	vm.set_aiming(true)
	await get_tree().create_timer(0.5).timeout
	_report(vm, "pistol ADS")
	await _shot("weapon_pistol_ads_x4", true)
	vm.set_aiming(false)
	await get_tree().create_timer(0.5).timeout

	# ── 霰弹枪：走真实的 Player 切枪路径（EventBus → Hud → Viewmodel）──
	player.call(&"_equip", 1, true)
	vm.set_process(false)          # 冻结自动推进，后面逐帧手动驱动
	await get_tree().process_frame
	print("[wf] hud label = %s" % _label_text(main, "HOSHINO"))
	for i: int in range(5):
		_report(vm, "shotgun draw%d" % (i + 1))
		await _shot("weapon_shotgun_frame_draw%d" % (i + 1), i == 2)
		vm.call(&"_tick_draw", 0.045)
	vm.call(&"_tick_draw", 0.05)   # 收尾 → IDLE
	_report(vm, "shotgun idle")
	await _shot("weapon_shotgun_idle_x4", true)

	for tag: String in ["fire1", "fire2", "fire3"]:
		if tag == "fire1":
			vm.play_fire()
		else:
			vm.call(&"_tick_fire", 0.05)
		_report(vm, "shotgun " + tag)
		await _shot("weapon_shotgun_frame_" + tag, tag == "fire1")
	vm.call(&"_tick_fire", 0.05)

	for tag: String in ["reload1", "reload2", "reload3", "reload4"]:
		if tag == "reload1":
			vm.begin_reload(2.2)
		else:
			vm.call(&"_tick_reload", 0.6)
		_report(vm, "shotgun " + tag)
		await _shot("weapon_shotgun_frame_" + tag, tag == "reload1")
	vm.end_reload()
	vm.play_dry()
	_report(vm, "shotgun dry")
	await _shot("weapon_shotgun_frame_dry", false)

	# ── 真实开火 / 换弹 / 开镜（恢复自动推进）──
	vm.set_process(true)
	var shotgun: Node = player.call(&"active_weapon")
	shotgun.call(&"pull_trigger")
	shotgun.call(&"release_trigger")
	await get_tree().create_timer(0.03).timeout
	_report(vm, "shotgun real fire")
	await _shot("weapon_shotgun_fire_hud_x4", true)
	await get_tree().create_timer(0.3).timeout
	shotgun.call(&"start_reload")
	await get_tree().create_timer(0.35).timeout
	_report(vm, "shotgun real reload")
	await _shot("weapon_shotgun_reload_hud_x4", true)
	await get_tree().create_timer(1.0).timeout
	shotgun.call(&"cancel_reload")
	await get_tree().create_timer(0.2).timeout
	vm.set_aiming(true)
	await get_tree().create_timer(0.5).timeout
	_report(vm, "shotgun ADS")
	await _shot("weapon_shotgun_ads_x4", true)
	vm.set_aiming(false)

	print("[wf] done")
	get_tree().quit()

func _report(vm: Viewmodel, tag: String) -> void:
	var tex_path: String = "null"
	if vm.texture != null:
		tex_path = vm.texture.resource_path.get_file()
	print("[wf] %-22s pos=%s size=%s muzzle=%s tex=%s" % [
		tag, str(vm.position), str(vm.size), str(vm.muzzle_position()), tex_path])

func _shot(tag: String, x4: bool) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = get_viewport().get_texture().get_image()
	if img.get_width() != 480 or img.get_height() != 270:
		img.resize(480, 270, Image.INTERPOLATE_NEAREST)
	if x4:
		img.resize(1920, 1080, Image.INTERPOLATE_NEAREST)
	var err: int = img.save_png(OUT + tag + ".png")
	print("[wf] save %s %dx%d err=%d" % [tag, img.get_width(), img.get_height(), err])

func _find_viewmodel(node: Node) -> Viewmodel:
	if node is Viewmodel:
		return node as Viewmodel
	for child: Node in node.get_children():
		var found: Viewmodel = _find_viewmodel(child)
		if found != null:
			return found
	return null

func _label_text(node: Node, needle: String) -> String:
	if node is Label and (node as Label).text.contains(needle):
		return (node as Label).text
	for child: Node in node.get_children():
		var found: String = _label_text(child, needle)
		if not found.is_empty():
			return found
	return ""

## 分镜截图管线：把玩家按 CutsceneData.poses_for 的位姿摆进真实关卡，
## 每章截 5 帧存 assets/cutscene/ch0N_k.png（480x270 —— stretch=viewport 的
## 内部分辨率，与逻辑分辨率一致）。必须带窗口跑，headless 抓不到画面：
##   Godot_v4.7.2-stable_win64_console.exe --path D:/mygame res://tmp/wf_cutscene_shot_runner.tscn
## 文案或章节布局改动后重跑本管线刷新 PNG，然后 --headless --import。
## 隐藏 Hud / TutorialFlow / SettingsPanel、stop WaveSpawner：画面里只要关卡
## 与玩家，不要战斗 UI 与丧尸 —— 过场是"怪还没上来"的静场。
extends Node

const MAIN := "res://scenes/main.tscn"
const OUT_DIR := "res://assets/cutscene/"
const DATA := preload("res://scripts/ui/cutscene_data.gd")

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	for i: int in 4:
		GameManager.set_chapter(i)
		var main: Node = (load(MAIN) as PackedScene).instantiate()
		add_child(main)
		# Level._ready 里有一次 await process_frame + start_level，多等几帧再停刷怪
		for _f: int in 4:
			await get_tree().process_frame
		var spawner: Node = main.get_node_or_null(^"WaveSpawner")
		if spawner != null and spawner.has_method(&"stop"):
			spawner.call(&"stop")
		var hud: CanvasLayer = main.get_node_or_null(^"Hud") as CanvasLayer
		if hud != null:
			hud.visible = false
		var panel: CanvasLayer = main.get_node_or_null(^"SettingsPanel") as CanvasLayer
		if panel != null:
			panel.visible = false
		var tut: Node = main.get_node_or_null(^"TutorialFlow")
		if tut != null:
			tut.process_mode = Node.PROCESS_MODE_DISABLED
		var player: Node3D = main.get_node_or_null(^"Player") as Node3D
		if player == null:
			push_error("[cutscene-shots] ch%d 找不到 Player，跳过" % (i + 1))
			main.queue_free()
			continue
		var rig: Node3D = player.get_node_or_null(^"CameraRig") as Node3D
		var poses: Array[Dictionary] = DATA.poses_for(i)
		for k: int in poses.size():
			var pose: Dictionary = poses[k]
			var pos: Vector3 = pose.get("pos")
			player.global_position = Vector3(pos.x, 0.05, pos.z)
			player.rotation = Vector3(0.0, deg_to_rad(float(pose.get("yaw_deg"))), 0.0)
			player.set(&"_pitch", deg_to_rad(float(pose.get("pitch_deg"))))
			if rig != null:
				rig.rotation.x = deg_to_rad(float(pose.get("pitch_deg")))
			# 等 3 帧让物理落位、后期参数与烘焙光照稳定
			for _f: int in 3:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var img: Image = get_viewport().get_texture().get_image()
			var path: String = "%sch%02d_%d.png" % [OUT_DIR, i + 1, k + 1]
			var err: int = img.save_png(path)
			print("[cutscene-shots] %s %dx%d err=%d" % [path, img.get_width(), img.get_height(), err])
		main.queue_free()
		# 释放后等一帧，让 HUD 的 _exit_tree 断开 EventBus，避免下一章重复连线
		await get_tree().process_frame
		await get_tree().process_frame
	print("[cutscene-shots] done")
	get_tree().quit()

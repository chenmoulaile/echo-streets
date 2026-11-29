## E2E launcher：把探针挂到 root 直下（探针必须活过 reload_current_scene），
## 探针自己 change_scene 到主场景。reload 后本 launcher 会被重建 ——
## 用探针脚本的 static _active 防止重复挂第二只。
extends Node

const Probe := preload("res://tmp/E2eRunProbe.gd")

func _ready() -> void:
	if Probe._active != null and is_instance_valid(Probe._active):
		return
	var probe: Node = Probe.new()
	probe.name = "E2eRunProbe"
	get_tree().root.add_child.call_deferred(probe)

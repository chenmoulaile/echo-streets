extends Node

## 复核探针引导：把探针挂到 root 直属（不在 current_scene 位置上），
## 这样 change_scene 替换 current_scene 时探针存活。

func _ready() -> void:
	var probe := Node.new()
	probe.name = "WfReviewProbe"
	probe.set_script(load("res://tmp/WfReviewProbe.gd"))
	get_tree().root.add_child.call_deferred(probe)

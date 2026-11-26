## cutscene 探针引导器：把探针挂到 root（规格 §5.4 验收 a 的挂载要求，
## 与 TitleFlowBoot 同一套姿势 —— root 下的节点不受 current_scene 变化影响）。
extends Node

const PROBE := preload("res://tmp/WfCutsceneProbe.gd")

func _ready() -> void:
	var p: Node = PROBE.new()
	p.name = "WfCutsceneProbe"
	get_tree().root.add_child.call_deferred(p)

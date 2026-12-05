## 实测所有 full-rect Control 的真实 size，找出其余 size=0 的节点。
extends Node

func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	for i: int in 3:
		await get_tree().process_frame
	print("viewport = %s" % get_viewport().get_visible_rect().size)
	var bad: int = 0
	var stack: Array[Node] = [main]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for c: Node in n.get_children():
			stack.append(c)
		var ctl: Control = n as Control
		if ctl == null:
			continue
		if ctl.anchor_right >= 0.99 and ctl.anchor_bottom >= 0.99:
			var full: bool = ctl.size.x > 400.0 and ctl.size.y > 200.0
			if not full:
				bad += 1
			print("  %-52s size=%-18s %s" % [str(main.get_path_to(ctl)), ctl.size,
				"OK" if full else "<<< ZERO"])
	print("SIZE_PROBE bad=%d" % bad)
	get_tree().quit(0)

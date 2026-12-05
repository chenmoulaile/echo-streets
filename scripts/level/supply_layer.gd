## 补给层：按 ChapterData.supply_points 在关卡里生成弹药补给箱。
## class_name SupplyLayer
## 全 static。build 返回生成的箱子数量（供探针断言）。
## 与 PDF 的对应: 推进段资源拾取（审计 §5.5 E）。
class_name SupplyLayer
extends RefCounted

static func build(data: ChapterData, world: Node3D) -> int:
	if data == null or world == null:
		return 0
	var n: int = 0
	for p: Vector3 in data.supply_points:
		var crate: AmmoCrate = AmmoCrate.new()
		crate.position = p
		world.add_child(crate)
		n += 1
	return n

## 武器拾取点：按 ChapterData.weapon_pickups 生成。返回生成的拾取体数量。
static func build_weapon_pickups(data: ChapterData, world: Node3D) -> int:
	if data == null or world == null:
		return 0
	var n: int = 0
	for item: Dictionary in data.weapon_pickups:
		var pickup: WeaponPickup = WeaponPickup.new()
		pickup.pickup_id = String(item.get("id", ""))
		pickup.position = item.get("pos", Vector3.ZERO) as Vector3
		world.add_child(pickup)
		n += 1
	return n
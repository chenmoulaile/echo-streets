## 局内肉鸽词条池（PDF 二(四)、表 3 的数据源）。常量表，不新增 .tres（R31 的
## res://data/ 词条目录降级为常量表，词条效果全部走运行时乘数钩子）。
## class_name PerkPool
## 挂载节点类型: 无（extends RefCounted，全 static，只做数据与查询）。
## 规则与持有在 perk_state.gd；三选一 UI 在 perk_picker.gd。
## PDF 硬红线（表 3）:
##   单条效果 ≤10% 量级 —— 乘数类词条 pct 全部 ≤ 0.10；
##   同类可叠加但上限 3 条 —— MAX_STACKS = 3，第 4 层不进三选一（perk_state.eligible_ids）；
##   禁无敌 / 瞬间满血 / 无限弹药 —— 对应类别不在 ALLOWED_CATS 白名单里，
##   池中不存在任何能授予这三类效果的词条（探针按白名单把关）。
class_name PerkPool
extends RefCounted

## 同类（同 id）叠加上限
const MAX_STACKS := 3

## 类别白名单 = 池中允许出现的类别全集
const ALLOWED_CATS: Array[String] = [
	"damage", "fire_rate", "reload", "mobility", "regen",
	"magazine", "recoil", "shove", "kill_heal",
]

## 字段约定：
##   id    唯一短名（存档 perks 字段、take/restore 与乘数查表都用它）
##   cat   类别（必须在 ALLOWED_CATS 内）
##   label 英文短名（与 HUD 同一口径：大写）
##   desc  一行英文说明（三选一按钮副文案）
##   pct   乘数类词条的单层幅度（≤ 0.10 = PDF 红线 10%）
##   hp    回复类词条的单层数值（field_medic 即 PDF 的"击杀回 2 血"；
##         regen 每秒 ≤ 10 点 = ≤ 10% 最大血量，慢回复不构成"瞬间满血"）
const POOL: Array[Dictionary] = [
	{"id": "hollow_point", "cat": "damage", "label": "HOLLOW POINT",
		"desc": "DAMAGE +8%", "pct": 0.08},
	{"id": "trigger_tune", "cat": "fire_rate", "label": "TRIGGER TUNE",
		"desc": "FIRE RATE +8%", "pct": 0.08},
	{"id": "fast_hands", "cat": "reload", "label": "FAST HANDS",
		"desc": "RELOAD -10%", "pct": 0.10},
	{"id": "light_boots", "cat": "mobility", "label": "LIGHT BOOTS",
		"desc": "MOVE SPEED +8%", "pct": 0.08},
	{"id": "nano_stitch", "cat": "regen", "label": "NANO STITCH",
		"desc": "REGEN +1 HP/S", "hp": 1.0},
	{"id": "extended_mag", "cat": "magazine", "label": "EXTENDED MAG",
		"desc": "MAG +10%", "pct": 0.10},
	{"id": "soft_stock", "cat": "recoil", "label": "SOFT STOCK",
		"desc": "RECOIL -8%", "pct": 0.08},
	{"id": "ramrod", "cat": "shove", "label": "RAMROD",
		"desc": "SHOVE +8%", "pct": 0.08},
	{"id": "field_medic", "cat": "kill_heal", "label": "FIELD MEDIC",
		"desc": "KILL HEAL +2 HP", "hp": 2.0},
]

## 按 id 查词条定义。不存在时返回空字典（调用方不崩溃）。
static func entry(id: String) -> Dictionary:
	for e: Dictionary in POOL:
		if String(e.get("id", "")) == id:
			return e
	return {}

## 全部词条 id（顺序与 POOL 一致）
static func ids() -> Array[String]:
	var out: Array[String] = []
	for e: Dictionary in POOL:
		out.append(String(e.get("id", "")))
	return out

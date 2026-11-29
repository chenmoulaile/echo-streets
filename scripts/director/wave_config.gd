## 单波次配置（Resource，可在 Inspector 里新建 .tres 编排出整关节奏）
## class_name: WaveConfig
## 挂载节点类型: 不是节点 —— extends Resource，由 WaveSpawner 通过 Array[WaveConfig] 引用
## 依赖信号: 无
## 节点路径假设: 无
## 为什么独立成文件而不是 WaveSpawner 的内部 class:
##   内部 class 没有 class_name，跨文件写 `Array[WaveConfig]` 时类型无法解析，
##   Inspector 也不能把 .tres 拖进导出数组。独立文件两个问题一起解决。
## 与 PDF 的对应: "导演系统输出刷怪间隔与特感投放权重"——本资源是导演输出侧的
##                数据落点；"杂鱼丧尸高密度 + 冲锋者/自爆者/尖啸者/拖曳者"由
##                entries 里的权重表表达。
class_name WaveConfig
extends Resource

## 五段式节奏段类型（PDF 二(一)：整备→推进→事件→喘息→高潮）。
## PREP 整备不刷怪只倒计时；HOLD 守点归零前不算清空；BREATH 喘息低压力；
## CLIMAX 高潮段 BOSS 由 BossEncounter 在本段开始时生成。
enum Kind { PREP, ADVANCE, HORDE, SQUAD, HOLD, BREATH, CLIMAX }

@export_group("波次规模")
## 本波丧尸总数
@export var total_count: int = 12
## 同屏存活上限（PDF 压力测试目标：60）
@export var max_alive: int = 24
## 刷怪间隔（秒）。0 = 一次性全部放出（仅调试用）。
@export var spawn_interval: float = 0.8
## 本波开始前的准备时间（秒），给玩家换弹/走位
@export var prepare_time: float = 3.0
## 清空本波后到下一波的间隔（秒）
@export var rest_time: float = 4.0

@export_group("敌人配比")
## 杂鱼丧尸场景（必填）。其余特感通过 special_scenes 追加。
@export var fodder_scene: PackedScene
## 特感场景列表，与 special_weights 一一对应
@export var special_scenes: Array[PackedScene] = []
## 特感投放权重。权重越高越早/越频繁出现。
@export var special_weights: Array[float] = []
## 特感占总数的比例（0.0~1.0）。0 = 纯杂鱼。
@export var special_ratio: float = 0.0

@export_group("难度曲线")
## 本波丧尸移速乘数（相对 Zombie.move_speed）
@export var speed_multiplier: float = 1.0
## 本波丧尸血量乘数
@export var health_multiplier: float = 1.0

@export_group("节奏段")
## 本段类型（五段式）。PREP 不刷怪、HOLD 守点计时、BREATH 喘息、CLIMAX 高潮。
@export var kind: Kind = Kind.ADVANCE
## 守点段（HOLD）需要坚持的秒数。0 = 非守点段。
@export var hold_time: float = 0.0

## 运行期守点剩余秒数（begin 时置 hold_time，tick 递减）
var _hold_left: float = 0.0

## 段开始时调用：HOLD 段重置守点计时。
func begin() -> void:
	_hold_left = hold_time

## 推进守点计时。返回 true 表示本帧刚归零（供 WaveSpawner 补一次清空判定）。
func tick(delta: float) -> bool:
	if kind != Kind.HOLD or _hold_left <= 0.0:
		return false
	_hold_left -= delta
	if _hold_left <= 0.0:
		_hold_left = 0.0
		return true
	return false

## 本帧是否允许刷怪。PREP 恒 false；HOLD 归零后 false；其余 true。
func allows_spawn() -> bool:
	if kind == Kind.PREP:
		return false
	if kind == Kind.HOLD and _hold_left <= 0.0:
		return false
	return true

## 本段是否允许判定清空。HOLD 归零前 false（守点未结束不算清）。
func allows_clear() -> bool:
	if kind == Kind.HOLD and _hold_left > 0.0:
		return false
	return true

## 是否计时段（PREP 或 HOLD），WaveSpawner 据此每 0.1 秒广播倒计时。
func is_timed() -> bool:
	return kind == Kind.PREP or kind == Kind.HOLD

## 段名（HUD 横幅用）。
static func label(kind_value: int) -> String:
	match kind_value:
		Kind.PREP: return "PREP"
		Kind.ADVANCE: return "ADVANCE"
		Kind.HORDE: return "HORDE"
		Kind.SQUAD: return "SQUAD"
		Kind.HOLD: return "HOLD"
		Kind.BREATH: return "BREATHE"
		Kind.CLIMAX: return "BOSS"
	return "ADVANCE"

## 字符串 → Kind（章节节拍表用短名）。未知回退 ADVANCE。
static func parse(name: String) -> Kind:
	match name.to_lower():
		"prep": return Kind.PREP
		"horde": return Kind.HORDE
		"squad": return Kind.SQUAD
		"hold": return Kind.HOLD
		"breath": return Kind.BREATH
		"climax": return Kind.CLIMAX
	return Kind.ADVANCE

## 校验配置，返回问题列表（空 = 合法）
func validate() -> PackedStringArray:
	var issues: PackedStringArray = []
	if fodder_scene == null:
		issues.append("fodder_scene 未设置")
	# PREP 整备段不刷怪，允许 total_count == 0 且 max_alive == 0；其余段仍须 > 0
	if total_count <= 0 and kind != Kind.PREP:
		issues.append("total_count 必须 > 0")
	if max_alive <= 0 and kind != Kind.PREP:
		issues.append("max_alive 必须 > 0")
	# HOLD 守点段必须给出坚持时长，否则归零判定永不触发
	if kind == Kind.HOLD and hold_time <= 0.0:
		issues.append("HOLD 段 hold_time 必须 > 0")
	if special_scenes.size() != special_weights.size():
		issues.append("special_scenes 与 special_weights 长度必须一致")
	for s: PackedScene in special_scenes:
		if s == null:
			issues.append("special_scenes 含 null 元素")
			break
	return issues

## 按权重抽一个特感场景。无特感配置时返回 null。
func pick_special() -> PackedScene:
	if special_scenes.is_empty():
		return null
	var total: float = 0.0
	for w: float in special_weights:
		total += maxf(w, 0.0)
	if total <= 0.0:
		return special_scenes[0]
	var roll: float = randf() * total
	var acc: float = 0.0
	for i: int in special_scenes.size():
		acc += maxf(special_weights[i], 0.0)
		if roll <= acc:
			return special_scenes[i]
	return special_scenes[special_scenes.size() - 1]

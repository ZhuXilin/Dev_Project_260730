@tool
extends Resource
class_name MapSeedProvider

## 种子插槽基类。换实现即可改抽图方式（固定种子 / 按日种子 / 每日挑战种子）。
## salt 让同一 run_seed 在不同地图线产出不同地图。
@export var salt: int = 0

func get_day_seed(run_seed: int, day: int) -> int:
	return (int(run_seed) + day * 7919 + int(salt)) & 0x7FFFFFFF

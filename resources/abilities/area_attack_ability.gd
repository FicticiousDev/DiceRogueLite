class_name AreaAttackAbility
extends Ability

## Attacks also hit every tile within [member radius] of the target for the same damage; only the main target
## retaliates. Passive: every attack. Active: the one attack it's used on.

## Rings of tiles around the target that are hit too (1: its neighbours)
@export var radius: int = 1


func modify_attack(ctx: AttackContext, use_active: bool) -> void:
	if (use_active or not active) and ctx.target and ctx.target.board:
		ctx.aoe_tiles = _area(ctx.target.board, ctx.target.tile_id)
		ctx.notes.append(display_name)


## Tiles within [member radius] steps of [param centre], not counting it.
func _area(board: Board, centre: int) -> Array[int]:
	var seen: Array[int] = [centre]
	var ring: Array[int] = [centre]
	for _i in radius:
		var next: Array[int] = []
		for tile_id in ring:
			for neighbour in board.get_neighbours(tile_id):
				if not seen.has(neighbour):
					seen.append(neighbour)
					next.append(neighbour)
		ring = next
	seen.erase(centre)
	return seen

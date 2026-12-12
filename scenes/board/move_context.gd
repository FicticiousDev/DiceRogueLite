class_name MoveContext
extends RefCounted

## Inputs and results of a movement range search. Abilities (Phase 08) adjust [cost_func] or [budget]
## before the search; the turn system reads [costs]/[path_to] after it.

var start: int
var budget: int
## Piece doing the moving; its own tile never blocks it
var mover: BoardPiece
## (tile_id: int) -> int. Cost to enter a tile, -1 if it can't be entered.
var cost_func: Callable
## Blink instead of walk: range is hex distance with line of sight, terrain costs ignored
var teleport: bool = false
## Charge instead of walk (never with a teleport): a straight line along one of the six hex directions, terrain costs
## ignored, passing through enemies (see Board.find_reachable)
var charge: bool = false
## Pieces treated as absent, e.g. enemies killed earlier in the plan
var ignored: Array[BoardPiece] = []
## Tiles treated as taken (can't be entered or ended on), e.g. where pieces are forecast to stand by then
var blocked: Array[int] = []
## Walks only within this room (Board.rooms), or anywhere if -1: an enemy guarding its room (Enemy.guarding)
var room: int = -1
## What changed the move (abilities, frozen), for the turn plan's breakdown line
var notes: PackedStringArray = []

## Filled by Board.find_reachable: tile id -> total cost, and the previous tile on the cheapest path
var costs: Dictionary[int, int] = {}
var came_from: Dictionary[int, int] = {}


func _init(start_id: int, move_budget: int, cost: Callable, moving_piece: BoardPiece = null) -> void:
	start = start_id
	budget = move_budget
	cost_func = cost
	mover = moving_piece
	if moving_piece is Enemy and (moving_piece as Enemy).guarding:
		room = (moving_piece as Enemy).room


## True if [piece] doesn't block this move (the mover itself, or ignored).
func ignores(piece: BoardPiece) -> bool:
	return piece != null and (piece == mover or ignored.has(piece))


## Tiles from (excluding) the start to [tile_id], or empty if unreachable.
func path_to(tile_id: int) -> Array[int]:
	var path: Array[int] = []
	if not came_from.has(tile_id):
		return path
	var current := tile_id
	while current != start:
		path.push_front(current)
		current = came_from[current]
	return path

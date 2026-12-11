class_name Player
extends BoardPiece

## A party member's piece, built from its [CharacterData]. The Run places the party around each board's player start.
## A member killed in a level stays where it fell as a hovering ghost ([method become_ghost]): it doesn't act, can't be
## targeted and isn't an obstacle. If the rest of the party clears the level it comes back ([method revive]).

const GHOST_OPACITY: float = 0.4
const GHOST_HOVER: float = 0.35

var character: CharacterData
var attack_range: int = 1
## Index in the party (RunData.party): their health, equipment and own die
var member: int = 0
var dead: bool = false

var _bob: Tween


func _ready() -> void:
	if character:
		cutout.texture = character.texture
		cutout.tint = character.tint
		attack_range = character.attack_range


## Killed: statuses go, the tile is freed and the piece floats up as a see-through ghost, bobbing.
func become_ghost() -> void:
	dead = true
	stunned = false
	poisoned = false
	frozen = false
	frozen_next = false
	burn = 0
	if board.has_tile(tile_id) and board.get_tile(tile_id).piece == self:
		board.get_tile(tile_id).piece = null
		board.refresh_tile(tile_id)
	# Setting the opacity rebuilds the cut-out's body, so it's set once rather than tweened
	cutout.opacity = GHOST_OPACITY
	cutout.casts_shadow = false
	var tween := create_tween()
	tween.tween_property(cutout.body, "position:y", GHOST_HOVER, Anim.t(0.5)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	await tween.finished
	if dead:
		_bob = create_tween().set_loops()
		_bob.tween_property(cutout.body, "position:y", GHOST_HOVER + 0.08, Anim.t(0.9)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_bob.tween_property(cutout.body, "position:y", GHOST_HOVER, Anim.t(0.9)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Back from the dead: lands on its tile again (or the nearest free one, if something has taken it).
func revive() -> void:
	if not dead:
		return
	dead = false
	if _bob:
		_bob.kill()
		_bob = null
	var landing := board.nearest_free(tile_id)
	if landing != -1 and landing != tile_id:
		tile_id = -1
		place(board, landing)
	elif landing == tile_id:
		board.get_tile(tile_id).piece = self
		board.refresh_tile(tile_id)
	var tween := create_tween()
	tween.tween_property(cutout.body, "position:y", 0.0, Anim.t(0.35)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	await tween.finished
	cutout.opacity = 1.0
	cutout.casts_shadow = true
	_land()

class_name BomberBehaviour
extends BossBehaviour

## Has no attack. Walks up to the player; once it ends a move within [member fuse_range] tiles of them it lights its
## fuse, and on its next turn it moves again and then explodes: [member damage] to everything on the tiles around it
## ([method TurnController.blast]), destroying itself. Killed with its fuse lit, it explodes at once.

@export var fuse_range: int = 2
@export var damage: int = 2


func take_turn(turn: TurnController, enemy: Enemy) -> void:
	var path := EnemyAI.find_path(enemy, turn.board, turn.player.tile_id)
	if path.size() > 0:
		await enemy.move_along(path)
	if enemy.fuse_lit:
		await turn.blast(enemy, damage)
		await turn.self_destruct(enemy)
	elif Hex.distance(Hex.coords(enemy.tile_id), Hex.coords(turn.player.tile_id)) <= fuse_range:
		light(enemy)
		await turn.get_tree().create_timer(Anim.t(0.4)).timeout


## Lit: it moves as usual, then the blast covers the tiles around where it ends. Otherwise the fuse lights if it ends
## its move close enough.
func forecast(turn: TurnController, enemy: Enemy, intent: EnemyIntent) -> void:
	turn.forecast_standard(enemy, intent)
	if enemy.fuse_lit:
		intent.area = turn.board.get_neighbours(intent.end_tile())
		intent.area_damage = damage
		intent.note = tr("INTENT_NOTE_EXPLODES")
	elif Hex.distance(Hex.coords(intent.end_tile()), Hex.coords(intent.target)) <= fuse_range:
		intent.note = tr("INTENT_NOTE_FUSE")


func on_death(turn: TurnController, enemy: Enemy) -> void:
	if enemy.fuse_lit:
		await turn.blast(enemy, damage)


func death_note(enemy: Enemy) -> String:
	return tr("NOTE_EXPLODES") % damage if enemy.fuse_lit else ""


func light(enemy: Enemy) -> void:
	enemy.fuse_lit = true
	enemy.popup(tr("POPUP_FUSE_LIT"), Color(1.0, 0.45, 0.2))
	enemy.stats_changed.emit()

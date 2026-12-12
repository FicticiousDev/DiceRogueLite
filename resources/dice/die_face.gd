class_name DieFace
extends Resource

## One face of a die. Every face holds a single action:
## - attack: 1-6 ATTACK, optionally with modifiers: CRIT, STUN, POISON, KNOCKBACK, PENETRATE n, RANGE n (n shown as a
##   number)
## - defence: 1-6 DEFENCE, optionally with a RIPOSTE (the attacker takes half the damage blocked), or a DODGE (avoids a
##   whole hit)
## - move: 1-6 MOVE, optionally with a TELEPORT or a CHARGE
## - insta-kill: a single INSTA_KILL
## - heal: 1-6 HEAL, planned on a party member (HealAction): only the Healer's own heal dice reach others
## - buff: a single BUFF plus [buff_target]; once in the row it adds 1 to every rolled face of that category
## - blank: no symbols, does nothing (only the shared starting dice have one). A face upgrade fills it with one of its
##   die's main symbol (DieType.blank_fill)
## Face upgrades (RunData.die_upgrades, ProgressionData.permanent_upgrades) add one symbol at a time to an attack, defence,
## move or heal face: one more of its main symbol, or an effect from [constant UPGRADE_EFFECTS], up to [constant MAX_SYMBOLS].

## Row grouping and action type, in display order
enum Category { ATTACK, DEFENCE, MOVE, OTHER }

## Most symbols a face can show (each counted: attack 3 + pierce 2 is 5). Face upgrades stop there.
const MAX_SYMBOLS: int = 6
## Effects a face upgrade can add, by the face's category. Each at most once, except [constant STACKING] ones
const UPGRADE_EFFECTS: Dictionary[Category, Array] = {
	Category.ATTACK: [Symbol.Type.CRIT, Symbol.Type.STUN, Symbol.Type.POISON, Symbol.Type.KNOCKBACK, Symbol.Type.PENETRATE,
		Symbol.Type.RANGE],
	Category.DEFENCE: [Symbol.Type.RIPOSTE],
	Category.MOVE: [Symbol.Type.TELEPORT, Symbol.Type.CHARGE],
}
const STACKING: Array[Symbol.Type] = [Symbol.Type.PENETRATE, Symbol.Type.RANGE]
## What each symbol adds to a face's power (DieType.power, which sets the die's rarity), per symbol
const POWER: Dictionary[Symbol.Type, float] = {
	Symbol.Type.ATTACK: 1.0, Symbol.Type.DEFENCE: 1.0, Symbol.Type.MOVE: 0.75, Symbol.Type.CRIT: 2.0,
	Symbol.Type.INSTA_KILL: 6.0, Symbol.Type.DODGE: 3.0, Symbol.Type.TELEPORT: 1.0, Symbol.Type.BUFF: 3.0,
	Symbol.Type.STUN: 2.0, Symbol.Type.POISON: 1.5, Symbol.Type.PENETRATE: 1.0, Symbol.Type.RANGE: 1.0,
	Symbol.Type.KNOCKBACK: 1.5, Symbol.Type.CHARGE: 1.5, Symbol.Type.HEAL: 1.5, Symbol.Type.RIPOSTE: 1.5,
}
## Main symbols with a count: the number that buffs and face upgrades raise
const COUNTED: Array[Symbol.Type] = [Symbol.Type.ATTACK, Symbol.Type.DEFENCE, Symbol.Type.MOVE, Symbol.Type.HEAL]

@export var symbols: Array[FaceSymbol] = []
## What a BUFF face buffs (ATTACK, DEFENCE or MOVE). Ignored on other faces.
@export var buff_target: Symbol.Type = Symbol.Type.ATTACK


## Total of [type] symbols on the face.
func count(type: Symbol.Type) -> int:
	var total := 0
	for face_symbol in symbols:
		if face_symbol.symbol == type:
			total += face_symbol.count
	return total


func has(type: Symbol.Type) -> bool:
	return count(type) > 0


func is_blank() -> bool:
	return symbols.is_empty()


func is_buff() -> bool:
	return has(Symbol.Type.BUFF)


func is_heal() -> bool:
	return has(Symbol.Type.HEAL)


func category() -> Category:
	if is_buff():
		return Category.OTHER
	if has(Symbol.Type.ATTACK) or has(Symbol.Type.CRIT) or has(Symbol.Type.INSTA_KILL):
		return Category.ATTACK
	if has(Symbol.Type.DEFENCE) or has(Symbol.Type.DODGE):
		return Category.DEFENCE
	if has(Symbol.Type.MOVE) or has(Symbol.Type.TELEPORT):
		return Category.MOVE
	return Category.OTHER


## The counted symbol: ATTACK, DEFENCE, MOVE or HEAL for numeric faces, otherwise the face's single symbol.
func main_symbol() -> Symbol.Type:
	for type in COUNTED:
		if has(type):
			return type
	return symbols[0].symbol if symbols.size() > 0 else Symbol.Type.ATTACK


## Number of main symbols (sword/shield/move/heal count).
func value() -> int:
	return count(main_symbol())


## True if the face has a sword/shield/move/heal count that face upgrades (and, but for heals, buffs) can add to.
func is_numeric() -> bool:
	return main_symbol() in COUNTED and value() > 0


## Category a BUFF face buffs.
func buff_category() -> Category:
	match buff_target:
		Symbol.Type.DEFENCE:
			return Category.DEFENCE
		Symbol.Type.MOVE:
			return Category.MOVE
	return Category.ATTACK


## Copy with [amount] extra main symbols, for showing buffed results.
func with_bonus(amount: int) -> DieFace:
	if amount == 0 or not is_numeric():
		return self
	var face: DieFace = duplicate(true)
	for face_symbol in face.symbols:
		if face_symbol.symbol == main_symbol():
			face_symbol.count += amount
			break
	return face


## Every symbol on the face, each counted.
func symbol_count() -> int:
	var total := 0
	for face_symbol in symbols:
		total += face_symbol.count
	return total


## How much the face is worth (see [constant POWER]).
func power() -> float:
	var total := 0.0
	for face_symbol in symbols:
		total += POWER.get(face_symbol.symbol, 1.0) * face_symbol.count
	return total


## Symbols a face upgrade could add: one more of its main symbol, or an effect its category allows that it doesn't
## have yet (pierce and range add up). A blank face can only take [param blank_fill] (its die's main symbol, -1 for
## none). Empty for dodge, buff and insta-kill faces, and full faces.
func upgrade_options(blank_fill: int = -1) -> Array[Symbol.Type]:
	var options: Array[Symbol.Type] = []
	if is_blank():
		if blank_fill >= 0:
			options.append(blank_fill as Symbol.Type)
		return options
	if not is_numeric() or symbol_count() >= MAX_SYMBOLS:
		return options
	options.append(main_symbol())
	for effect: Symbol.Type in UPGRADE_EFFECTS.get(category(), []):
		if effect in STACKING or not has(effect):
			options.append(effect)
	return options


## A copy with one more [type] symbol (a face upgrade).
func upgraded(type: Symbol.Type) -> DieFace:
	var face := copy()
	for face_symbol in face.symbols:
		if face_symbol.symbol == type:
			face_symbol.count += 1
			return face
	var added := FaceSymbol.new()
	added.symbol = type
	face.symbols.append(added)
	return face


## A copy that shares nothing with this face.
func copy() -> DieFace:
	var face := DieFace.new()
	face.buff_target = buff_target
	for face_symbol in symbols:
		var symbol_copy := FaceSymbol.new()
		symbol_copy.symbol = face_symbol.symbol
		symbol_copy.count = face_symbol.count
		face.symbols.append(symbol_copy)
	return face


## Symbols as drawn, including a buff's target.
func display_symbols() -> Array[FaceSymbol]:
	var result: Array[FaceSymbol] = symbols.duplicate()
	if is_buff():
		var target := FaceSymbol.new()
		target.symbol = buff_target
		result.append(target)
	return result


## Identifies the face's look, for texture caching.
func key() -> String:
	var parts: PackedStringArray = []
	for face_symbol in display_symbols():
		parts.append("%d:%d" % [face_symbol.symbol, face_symbol.count])
	return ",".join(parts)


func describe() -> String:
	if is_buff():
		return tr("DIE_FACE_BUFF") % Symbol.Type.keys()[buff_target]
	var parts: PackedStringArray = []
	for face_symbol in symbols:
		parts.append("%d %s" % [face_symbol.count, Symbol.Type.keys()[face_symbol.symbol]])
	return " + ".join(parts) if parts.size() > 0 else tr("DIE_FACE_BLANK")

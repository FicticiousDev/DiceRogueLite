class_name ShopStock
extends RefCounted

## Picks a shop's offers and prices them. A shop has [constant OFFERS] offers: always one face upgrade (UpgradeOffer),
## then dice or items (each [constant ITEM_CHANCE] an item), any of which may be another face upgrade instead
## ([constant UPGRADE_CHANCE]). Die and item rarity follows the number of biomes visited this run (BiomeData.stage,
## 1-4): with rarities numbered common = 1 ... mythic = 6, the first die or item is always rarer than that count (the
## first biome's shop has an uncommon or better, the last biome's a legendary or better); the others roll like a level
## award from the tier at that count, by [constant TIER_ODDS] (less skewed to the base tier than DiceLoot's). When a
## tier has nothing left (unavailable, or already on sale), the next tier up that has something is used (then down),
## as with loot. Face upgrades are dearer in each biome and with each one bought this run
## (RunData.upgrades_bought), to soak up spare gold.

const OFFERS: int = 4
## Chance each offer after the guaranteed face upgrade and the rarer die or item is another face upgrade
const UPGRADE_CHANCE: float = 0.25
## Price of a face upgrade in the first biome, how much more in each later one, and with each bought this run
const UPGRADE_PRICE: int = 25
const UPGRADE_PRICE_PER_STAGE: int = 10
const UPGRADE_PRICE_PER_PURCHASE: int = 10
const ITEM_CHANCE: float = 0.5
## Chance of the base tier, one tier higher and two tiers higher
const TIER_ODDS: Array[float] = [0.55, 0.365, 0.085]
## Price per rarity, common to mythic
const PRICES: Array[int] = [10, 20, 35, 55, 80, 120]


## Offers for a shop after [visited] biomes: dice and items in random order, then the face upgrades. Seed [rng] for a
## stock that repeats.
static func roll(rng: RandomNumberGenerator, visited: int) -> Array[Resource]:
	var base := clampi(visited - 1, 0, Rarity.Tier.MYTHIC)
	var upgrades := 1
	# The guaranteed rarer offer is picked first, so it never has to fall back below its tier
	var tiers: Array[int] = [mini(base + 1, Rarity.Tier.MYTHIC)]
	for i in OFFERS - 2:
		if rng.randf() < UPGRADE_CHANCE:
			upgrades += 1
		else:
			tiers.append(mini(base + DiceLoot.roll_step(rng, TIER_ODDS), Rarity.Tier.MYTHIC))
	var offers: Array[Resource] = []
	for tier in tiers:
		var offer := _pick(rng, tier, offers)
		if offer:
			offers.append(offer)
	for i in range(offers.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var swap := offers[i]
		offers[i] = offers[j]
		offers[j] = swap
	for i in upgrades:
		var upgrade := UpgradeOffer.new()
		upgrade.base_price = UPGRADE_PRICE + UPGRADE_PRICE_PER_STAGE * maxi(visited - 1, 0)
		offers.append(upgrade)
	return offers


## Gold for a die or item, by its rarity, or a face upgrade (dearer for each bought this run).
static func price(offer: Resource) -> int:
	if offer is UpgradeOffer:
		return (offer as UpgradeOffer).base_price + UPGRADE_PRICE_PER_PURCHASE * SaveManager.run_data.upgrades_bought
	return PRICES[int(offer.get("rarity"))]


## A random available die or item of [tier] that isn't in [taken]. Falls back to the other kind, then to the next
## tier up that has one (then down).
static func _pick(rng: RandomNumberGenerator, tier: int, taken: Array[Resource]) -> Resource:
	var item_first := rng.randf() < ITEM_CHANCE
	var tiers: Array = range(tier, Rarity.Tier.MYTHIC + 1)
	tiers.append_array(range(tier - 1, -1, -1))
	for candidate: int in tiers:
		for items in [item_first, not item_first]:
			var choices: Array = EquipmentLoot.available(candidate) if items else DiceLoot.loot_dice(candidate)
			choices = choices.filter(func(offer: Resource): return not taken.has(offer) and offer.get("rarity") == candidate)
			if choices.size() > 0:
				return choices[rng.randi() % choices.size()]
	return null

class_name UpgradeOffer
extends Resource

## A face upgrade on sale in a shop (ShopStock). Buying it opens the FaceUpgradeScreen for the run's pool; it's only paid
## for if a face is upgraded. The price also rises with each face upgrade bought this run (ShopStock.price).

## Price before the run's purchases are added (by the shop's biome)
@export var base_price: int = 25

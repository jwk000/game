@tool
extends Resource
class_name ItemData
##
## ItemData - Static definition for an inventory/equipment/consumable item.
##
## .tres files in: resources/items/{rarity}/{item_id}.tres
##
## Reference: docs/08-economy-progression/README.md (equipment system)

@export_group("Identity")
@export var item_id: StringName = &""
@export var display_name: String = "Unnamed Item"
@export_multiline var description: String = ""
@export var icon: Texture2D = null

# ─── Type ────────────────────────────────────────────────────────────────────
enum ItemType {
	CONSUMABLE = 0,    # Health potion, mana potion, scroll
	EQUIPMENT = 1,     # Hero gear (4 slots)
	MATERIAL = 2,      # Crafting / upgrade materials
	CURRENCY = 3,      # Special currency (NOT gold/wood; e.g. relics)
	BLUEPRINT = 4,     # Recipe / blueprint
}
@export var item_type: ItemType = ItemType.CONSUMABLE

# ─── Rarity (per GDD: 5 tiers) ───────────────────────────────────────────────
enum Rarity {
	COMMON = 0,        # 普通 - white
	UNCOMMON = 1,      # 优良 - green
	RARE = 2,          # 稀有 - blue
	EPIC = 3,          # 史诗 - purple
	LEGENDARY = 4,     # 传奇 - orange
}
@export var rarity: Rarity = Rarity.COMMON

@export_group("Equipment Slot")
## Equipment slot (only relevant for ItemType.EQUIPMENT).
enum EquipSlot {
	NONE = 0,
	WEAPON = 1,
	ARMOR = 2,
	ACCESSORY = 3,
	TRINKET = 4,   # 4 slots per hero per GDD §3.7
}
@export var equip_slot: EquipSlot = EquipSlot.NONE
## Hero level required to equip.
@export_range(1, 10, 1) var requires_hero_level: int = 1

# ─── Stat Bonuses (for equipment) ────────────────────────────────────────────
@export_group("Stat Bonuses")
@export var hp_bonus: int = 0
@export var mp_bonus: int = 0
@export var damage_bonus: int = 0
@export var armor_bonus: int = 0
@export var attack_speed_bonus: float = 0.0   # +0.1 = +10%
@export var move_speed_bonus: int = 0
## Free-form additional stats: {"crit_chance": 0.05, "lifesteal": 0.10}
@export var custom_stats: Dictionary = {}

# ─── Active Effect (consumable / on-use equipment) ───────────────────────────
@export_group("Active Effect")
## Consumable: how many uses per battle (potions = 1).
@export_range(0, 99, 1) var charges: int = 0
## Cooldown for active equipment effects (sec).
@export var cooldown_sec: float = 0.0
## Granted ability when equipped/used (e.g. health potion grants Heal ability).
@export var granted_ability: Resource = null  # AbilityData

# ─── Stack & Trade ───────────────────────────────────────────────────────────
@export_group("Stacking")
@export_range(1, 999, 1) var max_stack: int = 1   # Stackable consumables
@export var is_tradable: bool = true
@export var is_destroyable: bool = true

# ─── Economy ─────────────────────────────────────────────────────────────────
@export_group("Economy")
@export var sell_value_gold: int = 0
@export var shop_price_gold: int = 0
## Required currency type if not gold (e.g. "honor", "premium").
@export var shop_price_currency: StringName = &"gold"


# ─── Helpers ─────────────────────────────────────────────────────────────────

func is_equipment() -> bool:
	return item_type == ItemType.EQUIPMENT


func is_consumable() -> bool:
	return item_type == ItemType.CONSUMABLE


func get_rarity_color() -> Color:
	match rarity:
		Rarity.COMMON:    return Color(0.85, 0.85, 0.85)  # White
		Rarity.UNCOMMON:  return Color(0.30, 0.85, 0.30)  # Green
		Rarity.RARE:      return Color(0.30, 0.55, 0.95)  # Blue
		Rarity.EPIC:      return Color(0.70, 0.40, 0.95)  # Purple
		Rarity.LEGENDARY: return Color(0.95, 0.55, 0.15)  # Orange
		_: return Color.WHITE


func validate() -> Array[String]:
	var errs: Array[String] = []
	if item_id == &"":
		errs.append("item_id is empty")
	if item_type == ItemType.EQUIPMENT and equip_slot == EquipSlot.NONE:
		errs.append("equipment must specify equip_slot")
	if max_stack < 1:
		errs.append("max_stack must be >= 1")
	return errs


func _to_string() -> String:
	return "[ItemData id=%s type=%s rarity=%s]" % [
		item_id, ItemType.keys()[item_type], Rarity.keys()[rarity],
	]

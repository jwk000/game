extends Control
class_name UnitInfoPanel
##
## UnitInfoPanel — shows stats for the currently-selected unit (v0.0.8 T120).
##
## Layout: bottom-left corner, 320×220, fades in when EventBus.unit_selected
## fires and out on .unit_deselected.
##
## Content (top → bottom):
##   1. Display name + race tag (e.g. "Silver Knight  ·  HUMAN")
##   2. Role + faction tint dot
##   3. HP bar + numeric (e.g. "180/200")
##   4. MP bar + numeric (hidden if max_mp == 0)
##   5. Stat grid:    ATK   ARMOR   RANGE   SPEED
##                    23    4 (Hv)  1       270
##
## Refresh strategy: redraw on selection change AND every 0.25s while
## selected (HP/MP changes during combat). 0.25s is fine because the
## numeric label is read by the player not by automation.
##
## Architecture: this panel doesn't know about UnitSelector. It listens
## to EventBus.unit_selected directly, so it'd work with a hypothetical
## "controller selects via gamepad" system without modification.

const REFRESH_INTERVAL_S: float = 0.25
const PANEL_W: float = 360.0
const PANEL_H: float = 220.0
const MARGIN_PX: float = 16.0
const BAR_H: float = 14.0
const FONT_HEADER: int = 22
const FONT_BODY: int = 18
const FADE_S: float = 0.15

# Faction → small color dot
const COLOR_FRIENDLY: Color = Color(0.30, 0.55, 0.95)
const COLOR_ENEMY: Color = Color(0.95, 0.30, 0.30)
const COLOR_NEUTRAL: Color = Color(0.70, 0.70, 0.70)
const COLOR_HP: Color = Color(0.30, 0.85, 0.30)
const COLOR_MP: Color = Color(0.30, 0.55, 0.95)
const COLOR_BAR_BG: Color = Color(0.10, 0.12, 0.14, 0.85)
const COLOR_PANEL_BG: Color = Color(0.06, 0.07, 0.09, 0.92)
const COLOR_TEXT: Color = Color(0.92, 0.92, 0.92)
const COLOR_TEXT_DIM: Color = Color(0.65, 0.65, 0.68)


# ─── State ───────────────────────────────────────────────────────────────────

var _current_unit: Node = null
var _refresh_timer: Timer = null

# UI children (built lazily in _ready).
var _bg: ColorRect = null
var _name_label: Label = null
var _role_label: Label = null
var _faction_dot: ColorRect = null
var _hp_bar_bg: ColorRect = null
var _hp_bar_fg: ColorRect = null
var _hp_label: Label = null
var _mp_bar_bg: ColorRect = null
var _mp_bar_fg: ColorRect = null
var _mp_label: Label = null
var _stats_grid: GridContainer = null


# ─── Lifecycle ───────────────────────────────────────────────────────────────

func _ready() -> void:
	_build_ui()
	visible = false
	modulate.a = 0.0  # start fully transparent for fade-in
	mouse_filter = Control.MOUSE_FILTER_PASS

	# Subscribe to selection events.
	EventBus.unit_selected.connect(_on_unit_selected)
	EventBus.unit_deselected.connect(_on_unit_deselected)
	# Auto-deselect when the selected unit dies — otherwise we'd show a
	# corpse's stale HP=0 panel.
	EventBus.unit_died.connect(_on_unit_died)

	_refresh_timer = Timer.new()
	_refresh_timer.wait_time = REFRESH_INTERVAL_S
	_refresh_timer.one_shot = false
	_refresh_timer.autostart = false
	_refresh_timer.timeout.connect(_refresh_dynamic)
	# Run timer on real time so paused battles still update if the
	# panel is open and player toggles speed/etc.
	_refresh_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_refresh_timer)


func _exit_tree() -> void:
	if EventBus.unit_selected.is_connected(_on_unit_selected):
		EventBus.unit_selected.disconnect(_on_unit_selected)
	if EventBus.unit_deselected.is_connected(_on_unit_deselected):
		EventBus.unit_deselected.disconnect(_on_unit_deselected)
	if EventBus.unit_died.is_connected(_on_unit_died):
		EventBus.unit_died.disconnect(_on_unit_died)


# ─── UI Build ────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	# Anchor bottom-left, with margin.
	anchor_left = 0.0
	anchor_top = 1.0
	anchor_right = 0.0
	anchor_bottom = 1.0
	offset_left = MARGIN_PX
	offset_top = -PANEL_H - MARGIN_PX
	offset_right = MARGIN_PX + PANEL_W
	offset_bottom = -MARGIN_PX

	_bg = ColorRect.new()
	_bg.color = COLOR_PANEL_BG
	_bg.anchor_right = 1.0
	_bg.anchor_bottom = 1.0
	_bg.offset_right = 0.0
	_bg.offset_bottom = 0.0
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bg)

	# ── Header row: name + faction dot
	_faction_dot = ColorRect.new()
	_faction_dot.color = COLOR_NEUTRAL
	_faction_dot.position = Vector2(12, 14)
	_faction_dot.size = Vector2(14, 14)
	_faction_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_faction_dot)

	_name_label = Label.new()
	_name_label.position = Vector2(34, 6)
	_name_label.size = Vector2(PANEL_W - 40, 30)
	_name_label.text = ""
	_name_label.add_theme_font_size_override("font_size", FONT_HEADER)
	_name_label.add_theme_color_override("font_color", COLOR_TEXT)
	add_child(_name_label)

	_role_label = Label.new()
	_role_label.position = Vector2(12, 38)
	_role_label.size = Vector2(PANEL_W - 24, 22)
	_role_label.text = ""
	_role_label.add_theme_font_size_override("font_size", FONT_BODY)
	_role_label.add_theme_color_override("font_color", COLOR_TEXT_DIM)
	add_child(_role_label)

	# ── HP row
	_hp_bar_bg = ColorRect.new()
	_hp_bar_bg.position = Vector2(12, 70)
	_hp_bar_bg.size = Vector2(PANEL_W - 24, BAR_H)
	_hp_bar_bg.color = COLOR_BAR_BG
	_hp_bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_bar_bg)

	_hp_bar_fg = ColorRect.new()
	_hp_bar_fg.position = Vector2(12, 70)
	_hp_bar_fg.size = Vector2(PANEL_W - 24, BAR_H)
	_hp_bar_fg.color = COLOR_HP
	_hp_bar_fg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hp_bar_fg)

	_hp_label = Label.new()
	_hp_label.position = Vector2(12, 86)
	_hp_label.size = Vector2(PANEL_W - 24, 22)
	_hp_label.text = ""
	_hp_label.add_theme_font_size_override("font_size", FONT_BODY)
	_hp_label.add_theme_color_override("font_color", COLOR_TEXT)
	add_child(_hp_label)

	# ── MP row
	_mp_bar_bg = ColorRect.new()
	_mp_bar_bg.position = Vector2(12, 116)
	_mp_bar_bg.size = Vector2(PANEL_W - 24, BAR_H)
	_mp_bar_bg.color = COLOR_BAR_BG
	_mp_bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_mp_bar_bg)

	_mp_bar_fg = ColorRect.new()
	_mp_bar_fg.position = Vector2(12, 116)
	_mp_bar_fg.size = Vector2(PANEL_W - 24, BAR_H)
	_mp_bar_fg.color = COLOR_MP
	_mp_bar_fg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_mp_bar_fg)

	_mp_label = Label.new()
	_mp_label.position = Vector2(12, 132)
	_mp_label.size = Vector2(PANEL_W - 24, 22)
	_mp_label.text = ""
	_mp_label.add_theme_font_size_override("font_size", FONT_BODY)
	_mp_label.add_theme_color_override("font_color", COLOR_TEXT)
	add_child(_mp_label)

	# ── Stats grid (4 columns: ATK / ARMOR / RANGE / SPEED)
	_stats_grid = GridContainer.new()
	_stats_grid.columns = 4
	_stats_grid.position = Vector2(12, 162)
	_stats_grid.size = Vector2(PANEL_W - 24, 50)
	_stats_grid.add_theme_constant_override("h_separation", 12)
	_stats_grid.add_theme_constant_override("v_separation", 2)
	add_child(_stats_grid)


# ─── EventBus handlers ──────────────────────────────────────────────────────

func _on_unit_selected(unit: Node) -> void:
	if unit == null or not is_instance_valid(unit):
		_on_unit_deselected()
		return
	_current_unit = unit
	_refresh_static()
	_refresh_dynamic()
	_show()
	if _refresh_timer != null:
		_refresh_timer.start()


func _on_unit_deselected() -> void:
	_current_unit = null
	if _refresh_timer != null:
		_refresh_timer.stop()
	_hide()


func _on_unit_died(unit: Node, _killer: Node) -> void:
	if unit == _current_unit:
		_on_unit_deselected()


# ─── Refresh ────────────────────────────────────────────────────────────────

# Static fields (name, role, max stats, faction tint) — only on selection.
func _refresh_static() -> void:
	if _current_unit == null:
		return
	var u: Node = _current_unit
	var data: Resource = u.get("data")
	var faction = u.get("faction")

	# Faction dot
	if _faction_dot != null:
		_faction_dot.color = _faction_color(faction)

	# Name
	var name_text: String = "Unknown"
	var race_text: String = ""
	if data != null:
		name_text = data.get("display_name") if data.get("display_name") != null else "Unknown"
		race_text = _race_label(data.get("race"))
	if _name_label != null:
		_name_label.text = "%s  ·  %s" % [name_text, race_text] if race_text != "" else name_text

	# Role
	if _role_label != null and data != null:
		_role_label.text = _role_label_text(data.get("role"))

	# Stats grid: rebuild from scratch (cheap — 8 labels).
	_rebuild_stats_grid(data)

	# MP row visibility
	var max_mp: int = int(data.get("max_mp")) if data != null else 0
	var has_mp: bool = max_mp > 0
	if _mp_bar_bg != null: _mp_bar_bg.visible = has_mp
	if _mp_bar_fg != null: _mp_bar_fg.visible = has_mp
	if _mp_label != null: _mp_label.visible = has_mp


# Dynamic fields (HP/MP current values) — every REFRESH_INTERVAL_S.
func _refresh_dynamic() -> void:
	if _current_unit == null or not is_instance_valid(_current_unit):
		_on_unit_deselected()
		return
	var u: Node = _current_unit
	var data: Resource = u.get("data")
	var max_hp: int = int(data.get("max_hp")) if data != null else 1
	var cur_hp: int = int(u.get("current_hp"))
	if _hp_label != null:
		_hp_label.text = "HP %d / %d" % [cur_hp, max_hp]
	if _hp_bar_fg != null and max_hp > 0:
		var hp_w: float = (PANEL_W - 24.0) * (float(cur_hp) / float(max_hp))
		_hp_bar_fg.size = Vector2(maxf(0.0, hp_w), BAR_H)

	if data != null:
		var max_mp: int = int(data.get("max_mp"))
		if max_mp > 0:
			var cur_mp: int = int(u.get("current_mp"))
			if _mp_label != null:
				_mp_label.text = "MP %d / %d" % [cur_mp, max_mp]
			if _mp_bar_fg != null:
				var mp_w: float = (PANEL_W - 24.0) * (float(cur_mp) / float(max_mp))
				_mp_bar_fg.size = Vector2(maxf(0.0, mp_w), BAR_H)


# ─── Stats grid (re-built per selection) ────────────────────────────────────

func _rebuild_stats_grid(data: Resource) -> void:
	if _stats_grid == null:
		return
	for c in _stats_grid.get_children():
		c.queue_free()
	if data == null:
		return

	# Headers row
	var headers: Array[String] = ["ATK", "ARMOR", "RANGE", "SPEED"]
	for h in headers:
		_stats_grid.add_child(_make_stat_label(h, COLOR_TEXT_DIM, FONT_BODY))

	# Values row
	var atk: int = int(data.get("base_damage"))
	var armor_v: int = int(data.get("armor_value"))
	var armor_t: int = int(data.get("armor_type"))
	var rng: int = int(data.get("attack_range"))
	var spd: int = int(data.get("move_speed"))

	var armor_letter: String = _armor_letter(armor_t)
	_stats_grid.add_child(_make_stat_label(str(atk), COLOR_TEXT, FONT_BODY))
	_stats_grid.add_child(_make_stat_label("%d %s" % [armor_v, armor_letter], COLOR_TEXT, FONT_BODY))
	_stats_grid.add_child(_make_stat_label(str(rng), COLOR_TEXT, FONT_BODY))
	_stats_grid.add_child(_make_stat_label(str(spd), COLOR_TEXT, FONT_BODY))


func _make_stat_label(text: String, color: Color, font_size: int) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", font_size)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l


# ─── Show / Hide w/ fade ────────────────────────────────────────────────────

func _show() -> void:
	visible = true
	var tween: Tween = create_tween()
	tween.tween_property(self, "modulate:a", 1.0, FADE_S)


func _hide() -> void:
	if not visible:
		return
	var tween: Tween = create_tween()
	tween.tween_property(self, "modulate:a", 0.0, FADE_S)
	tween.tween_callback(func() -> void: visible = false)


# ─── Display helpers ────────────────────────────────────────────────────────

func _faction_color(faction) -> Color:
	# faction is GameEnums.Faction (int). Avoid hard import; compare numbers.
	# 0=NEUTRAL 1=FRIENDLY 2=ENEMY (per scripts/core/game_enums.gd, see test).
	match int(faction):
		1: return COLOR_FRIENDLY
		2: return COLOR_ENEMY
		_: return COLOR_NEUTRAL


func _race_label(race) -> String:
	# Per GameEnums.Race: 0 NEUTRAL / 1 HUMAN / 2 ORC / 3 UNDEAD.
	match int(race):
		1: return "HUMAN"
		2: return "ORC"
		3: return "UNDEAD"
		_: return ""


func _role_label_text(role) -> String:
	# Per GameEnums.UnitRole. Lowercase for visual tone (English short).
	match int(role):
		0: return "main melee"
		1: return "main ranged"
		2: return "support healer"
		3: return "support caster"
		4: return "elite heavy"
		5: return "elite fast"
		6: return "flyer"
		7: return "siege"
		_: return ""


func _armor_letter(armor_type) -> String:
	# AttackType armors per matrix in docs/06-combat-skills.
	match int(armor_type):
		0: return "Lt"  # LIGHT
		1: return "Md"  # MEDIUM
		2: return "Hv"  # HEAVY
		3: return "Fr"  # FORTIFIED
		_: return ""


# ─── Test helpers ───────────────────────────────────────────────────────────

func get_displayed_name() -> String:
	return _name_label.text if _name_label != null else ""


func get_displayed_hp_text() -> String:
	return _hp_label.text if _hp_label != null else ""


func get_displayed_mp_text() -> String:
	return _mp_label.text if _mp_label != null else ""


func is_mp_row_visible() -> bool:
	return _mp_label != null and _mp_label.visible


func get_current_unit() -> Node:
	return _current_unit

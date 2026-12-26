class_name Params
extends RefCounted

# All tuning values live here. Edit and rerun; no other file needs changes.
# Action feel is the primary validation target, so these are deliberately
# exposed rather than buried in logic.

# --- Player action ---
var move_speed := 190.0
var accel := 650.0
var decel := 2600.0
var air_control := 0.75
var air_accel := 1800.0   # 変更前の accel(2400) * air_control(0.75) と同等
var gravity := 1150.0
var fall_gravity_mult := 1.45
var jump_velocity := -420.0
var jump_cut_mult := 0.45
var coyote_time := 0.10
var jump_buffer_time := 0.18
var max_fall_speed := 820.0
var runup_jump_bonus := 0.20      # max extra jump height from horizontal speed
var brake_penalty := 0.55         # decel scale at full speed (harder to stop)

# --- Tower / loop ---
var loop_distance := 260.0        # first loop: start and goal close
var loop_distance_step := 36.0    # grows each loop...
var loop_distance_max := 560.0    # ...to barely reachable with the deck
var loop_distance_short := 360.0
var loop_distance_long := 560.0
var reset_distance := 340.0       # next loop distance after deck reset
var tower_rise_speed := 8.0       # deadline rise px/s, first loop
var tower_rise_step := 2.5        # faster each loop
var tower_rise_max := 34.0
var reset_pushback_mp_cap := 12.0      # max MP spent on deadline pushback per loop
var reset_pushback_sec_per_mp := 0.8   # seconds of deadline rise pushed back per MP spent
var platform_width := 300.0
var run_time_limit := 180.0       # sec; height within the limit is the score

# --- Deck (roguelike build; per-kind caps, random initial draw) ---
# Initial deck: deck_total slots drawn from the Wide/Small/High capped
# pool (Sturdy is shop-only). Caps are the shop addition limits.
var deck_wide := 3
var deck_small := 5
var deck_high := 2
var deck_sturdy := 1
var deck_total := 5
var deck_max := 9
var shop_costs := {"wide": 4.0, "small": 8.0, "high": 20.0, "sturdy": 30.0}  # purchase price (2x the old swap price)
var shop_reroll_cost := 5.0  # MP to reroll the free shop offer
var deadline_jump_power_scale := 15.0  # deadline start rises this many px per unit of deck jump power

# --- Blocks: size in px, jump_mult applies when jumping from it ---
var block_defs := {
	"wide":  {"size": Vector2(128, 20), "jump_mult": 1.0, "friction": 0.18, "durability": 6.0,  "color": Color(0.35, 0.75, 0.45)},
	"small": {"size": Vector2(40, 20),  "jump_mult": 1.0, "friction": 1.0, "durability": 4.0,  "color": Color(0.95, 0.80, 0.35)},
	"high":  {"size": Vector2(28, 28),  "jump_mult": 1.35, "friction": 1.0, "durability": 3.0, "color": Color(0.85, 0.45, 0.85)},
	"sturdy": {"size": Vector2(40, 20), "jump_mult": 1.0, "friction": 1.0, "durability": 9999.0, "color": Color(0.55, 0.55, 0.60)},
}

# --- MP / combo ---
var mp_base := 1.0
var combo_growth := 1.35          # MP gain = mp_base * combo_growth^(combo-1)
var combo_window := 1.0           # sec after landing to jump again or combo ends
var combo_keep_speed := 20.0      # px/s above which horizontal movement keeps combo alive
var same_body_combo_limit := 2    # credited jumps per footing within one combo
var mp_max := 36.0                # MP cap (3x the E cost); stops runaway farming
var mp_speed_cost := 12.0         # spend to raise next loop distance
var mp_speed_step := 90.0

# --- Placement ---
var grid := 80.0
var board_seed := 12345  # common seed for obstacle layout; override with -- --board-seed=N (desktop) or ?seed=N (Web)
var player_clearance := 12.0      # no-placement margin around player

# --- BGM: 2-operator FM synthesized in code at startup (no audio assets,
# so the same source works for Web and native builds) ---
var bgm_tempo := 112.0    # BPM; the loop is 8 bars of 4/4
var bgm_volume_db := -12.0

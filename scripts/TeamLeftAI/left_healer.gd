extends Unit
#=KEEP==========================================================
const LeftAI = preload("res://scripts/TeamLeftAI/left_ai.gd")

enum State { FOLLOW, FLEE }

const KITE_RADIUS: float = 90.0
const KITE_CLEAR_RADIUS: float = 130.0
const BACK_OFFSET: float = 150.0
const MIN_HURT_FOR_GROUP: int = 3

var fsm: LeftAI.StateMachine = LeftAI.StateMachine.new()
var ability_tree: LeftAI.DecisionNode

func _ready() -> void:
	# State Machine
	fsm.add_state(State.FOLLOW, _follow_update)
	fsm.add_state(State.FLEE, _flee_update)
	fsm.change_state(State.FOLLOW)

	# Decision Tree - building nodes
	var single_heal: LeftAI.DecisionNode = LeftAI.DecisionNode.question(
		func() -> bool: return heal_timer.is_stopped() and _get_lowest_ally() != null,
		LeftAI.DecisionNode.action(_do_single_heal),
		LeftAI.DecisionNode.action(_do_nothing)
	)
	
	# creating the ability tree
	ability_tree = LeftAI.DecisionNode.question(
		_can_group_heal,
		LeftAI.DecisionNode.action(_do_group_heal),
		single_heal
	)

func _physics_process(delta: float) -> void:
	# if game is over, do nothing
	if not GameManager.match_started or GameManager.match_over:
		return
	
	# heals at every frame
	ability_tree.run()
	
	# flee to nearest ally if an enemy is within 90px
	var nearest_enemy: Unit = _get_nearest_enemy()
	if nearest_enemy != null and position.distance_to(nearest_enemy.position) <= KITE_RADIUS:
		fsm.change_state(State.FLEE)
		
	# Checks that apply in every state go here, before fsm.update().
	fsm.update(delta)
#===============================================================

#=EDIT==========================================================

#=STATE MACHINE UPDATE==========================================
func _follow_update() -> void:
	var allies: Array[Unit] = _get_allies()
	var enemies: Array[Unit] = _get_enemies()
	if allies.is_empty():
		return
	
	# stay behind the team
	# calculates ally and enemy centers and moves backward
	var ally_center: Vector2 = _get_centroid(allies)
	var back_dir: Vector2 = Vector2.LEFT if team_id == 0 else Vector2.RIGHT
	if not enemies.is_empty():
		var enemy_center: Vector2 = _get_centroid(enemies)
		if ally_center.distance_to(enemy_center) > 1.0:
			back_dir = (ally_center - enemy_center).normalized()
			
	# calculates goal position and moves towards
	var goal: Vector2 = _clamp_arena(ally_center + back_dir * BACK_OFFSET)
	_move_toward(goal, 6.0)	

func _flee_update() -> void:
	var nearest_enemy: Unit = _get_nearest_enemy()
	# checks for threat, goes back to follow if not
	if nearest_enemy == null or position.distance_to(nearest_enemy.position) > KITE_CLEAR_RADIUS:
		fsm.change_state(State.FOLLOW)
		return
	
	# go to nearest living fighter
	var guard: Unit = _get_nearest_fighter()
	if guard != null:
		_move_toward(guard.position, 24.0)
	else:
		var away: Vector2 = (position - nearest_enemy.position).normalized()
		_move_toward(_clamp_arena(position + away * 100.0), 4.0)


#=DECISION TREE LEAVES==========================================
func _do_nothing() -> void:
	pass
	
func _can_group_heal() -> bool:
	# checks for the cooldown timer
	if not special_heal_timer.is_stopped():
		return false
	var hurt_count: int = 0
	# make sure that the allies are within radius 
	for ally in _get_allies():
		if position.distance_to(ally.position) <= special_heal_radius and ally.current_health <= ally.max_health - 10.0:
			hurt_count += 1
	return hurt_count >= MIN_HURT_FOR_GROUP
	
func _do_group_heal() -> void:
	heal_group()
	
func _do_single_heal() -> void:
	var target: Unit = _get_lowest_ally()
	if target != null:
		single_heal(target)
	
#=HELPER METHODS==============================================

# takes the vector and distance to move player
func _move_toward(goal: Vector2, stop_dist: float) -> void:
	var to_goal: Vector2 = goal - position
	var dist: float = to_goal.length()
	
	if dist <= stop_dist:
		velocity = Vector2.ZERO
	else:
		velocity = to_goal.normalized() * MOVEMENT_SPEED
	move_and_slide()
	
# filters by team and returns living allies
func _get_allies() -> Array[Unit]:
	var raw: Array[Unit] = GameManager.left_team_units if team_id == 0 else GameManager.right_team_units
	var alive: Array[Unit] = []
	for u in raw:
		if is_instance_valid(u) and not u.is_dead:
			alive.append(u)
	return alive

# filters by team and returns living enemies
func _get_enemies() -> Array[Unit]:
	var raw: Array[Unit] = GameManager.right_team_units if team_id == 0 else GameManager.left_team_units
	var alive: Array[Unit] = []
	for u in raw:
		if is_instance_valid(u) and not u.is_dead:
			alive.append(u)
	return alive
	
# loops through all allies and returns which is the lowest
func _get_lowest_ally() -> Unit:
	var best: Unit = null
	var lowest: float = INF
	for ally in _get_allies():
		if position.distance_to(ally.position) <= heal_range:
			if ally.current_health <= ally.max_health - 10.0 and ally.current_health < lowest:
				lowest = ally.current_health
				best = ally
	return best

# loops through all enemies and returns the closest one
func _get_nearest_enemy() -> Unit:
	var best: Unit = null
	var best_dist: float = INF
	for e in _get_enemies():
		var d: float = position.distance_to(e.position)
		if d < best_dist:
			best_dist = d
			best = e
	return best

# filters by team and returns which fighting ally is closest
func _get_nearest_fighter() -> Unit:
	var prefix: String = "left" if team_id == 0 else "right"
	var best: Unit = null
	var best_dist: float = INF
	for u in _get_allies():
		if u.is_in_group(prefix + " fighter"):
			var d: float = position.distance_to(u.position)
			if d < best_dist:
				best_dist = d
				best = u
	return best
	
# Finds the center point of all allies (for formations)
func _get_centroid(units: Array[Unit]) -> Vector2:
	var sum: Vector2 = Vector2.ZERO
	for u in units: 
		sum += u.position
	return sum / float(units.size())
	
# clamps the movement points to make sure it stays within the
# playable boundaries
func _clamp_arena(pos: Vector2) -> Vector2:
	return Vector2(clampf(pos.x, 30.0, 1120.0), clampf(pos.y, 40.0, 610.0))
	
# ====================================================
# DO NOT MODIFY CODE BELOW.
# ONLY CALL THE FUNCTIONS WHEN NEEDED.
# Functions to call: 
# - single_heal(target: Unit): Choose a single ally unit to heal for 10 health. The range for
# the single heal is 350 pixels from the healer. The cooldown is 3 seconds.
# - heal_group(): Heal all allies in a 90 pixel radius around the healer. All allies are healed
# for 20 health. The cooldown is 12 seconds. 
# ====================================================
@export var heal_amount: float = 10.0
@export var heal_range: float = 350.0
@export var heal_cooldown: float = 3.0
@export var special_heal_amount: float = 20.0
@export var special_heal_radius: float = 90.0
@export var special_heal_cooldown: float = 12.0
var heal_timer: Timer
var special_heal_timer: Timer

# Variables for the group healing circle visual.
var show_heal_radius: bool = false
var heal_radius_elapsed: float = 0.0
var heal_radius_duration: float = 0.6

# Variables for the single healing circle visual.
var show_single_heal: bool = false
var single_heal_target: Unit = null
var single_heal_elapsed: float = 0.0
var single_heal_duration: float = 0.6
var single_heal_radius: float = 20.0

func _process(delta: float) -> void:
	# Group heal circle.
	if show_heal_radius:
		heal_radius_elapsed += delta
		if heal_radius_elapsed >= heal_radius_duration:
			show_heal_radius = false
		queue_redraw()
		
	# Single heal circle.
	if show_single_heal:
		single_heal_elapsed += delta
		if single_heal_elapsed >= single_heal_duration:
			show_single_heal = false
			single_heal_target = null
		queue_redraw()

func _draw() -> void:
	# Group heal circle around healer.
	if show_heal_radius:
		draw_circle(Vector2.ZERO, special_heal_radius, Color(0.2, 1.0, 0.4, 0.5))
		
	# Single heal circle underneath the target.
	if show_single_heal and is_instance_valid(single_heal_target):
		var target_position = to_local(single_heal_target.position)
		draw_circle(target_position, single_heal_radius, Color(0.2, 1.0, 0.4, 0.5))

func create_timers() -> void:
	# Single healing timer.
	heal_timer = Timer.new()
	heal_timer.wait_time = heal_cooldown
	heal_timer.one_shot = true
	add_child(heal_timer)
	
	# Group healing timer.
	special_heal_timer = Timer.new()
	special_heal_timer.wait_time = special_heal_cooldown
	special_heal_timer.one_shot = true
	add_child(special_heal_timer)

# Heals one friendly unit.
func single_heal(target: Unit) -> void:
	if not heal_timer.is_stopped():
		return
	
	if not is_instance_valid(target) or target.is_dead:
		return
	
	if not is_ally(target):
		return
	
	if target.position.distance_to(position) > heal_range:
		return
	
	if target.current_health >= target.max_health:
		return
	
	target.heal(heal_amount)
	heal_timer.start()
	single_heal_target = target
	single_heal_elapsed = 0.0
	show_single_heal = true
	queue_redraw()

# Heals all friendly units within the radius.
func heal_group() -> void:
	if not special_heal_timer.is_stopped():
		return
	
	var allies: Array = []
	
	if team_id == 0:
		allies = GameManager.left_team_units
	else:
		allies = GameManager.right_team_units
	
	for ally in allies:
		if not is_instance_valid(ally) or ally.is_dead:
			continue
		
		if position.distance_to(ally.position) <= special_heal_radius:
			if ally.current_health < ally.max_health:
				ally.heal(special_heal_amount)
				
	special_heal_timer.start()
	show_heal_radius = true
	heal_radius_elapsed = 0.0
	queue_redraw()

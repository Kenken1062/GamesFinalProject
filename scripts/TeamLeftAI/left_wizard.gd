extends Unit

const LeftAI = preload("res://scripts/TeamLeftAI/left_ai.gd")

enum State { FORMATION, POSITION, ATTACK, KITE, RETREAT }

# Tuning Constants
const RETREAT_HP: float = 35.0
const RETURN_HP: float = 70.0
const KITE_RADIUS: float = 90.0
const KITE_CLEAR_RADIUS: float = 130.0
const STANDOFF_MIN: float = 220.0
const STANDOFF_MAX: float = 300.0
const STANDOFF_MARGIN: float = 40.0
const ALIGN_TOLERANCE: float = 20.0
const ALIGN_EXIT: float = 30.0
const SLOT_BACK_OFFSET: float = 130.0
const SLOT_SPACING: float = 40.0
const CLUSTER_RADIUS: float = 50.0
const LAST_ENEMIES: int = 3

var fsm: LeftAI.StateMachine = LeftAI.StateMachine.new()
var ability_tree: LeftAI.DecisionNode
var target: Unit = null


func _ready() -> void:
	# State Machine
	fsm.add_state(State.FORMATION, _formation_update)
	fsm.add_state(State.POSITION, _position_update)
	fsm.add_state(State.ATTACK, _attack_update)
	fsm.add_state(State.KITE, _kite_update)
	fsm.add_state(State.RETREAT, _retreat_update)
	fsm.change_state(State.FORMATION)
	
	# Decision Tree building nodes from the leaves up
	var wait: LeftAI.DecisionNode = LeftAI.DecisionNode.action(_do_nothing)
	var fireball_cluster_leaf: LeftAI.DecisionNode = LeftAI.DecisionNode.action(_do_fireball_cluster)
	var lightning_leaf: LeftAI.DecisionNode = LeftAI.DecisionNode.action(_do_lightning)
	var fireball_single_leaf: LeftAI.DecisionNode = LeftAI.DecisionNode.action(_do_fireball_single)
	
	# Q4: Is fireball ready and 3 or less enemies left?
	var last_enemies: LeftAI.DecisionNode = LeftAI.DecisionNode.question(_can_fireball_few_enemies, fireball_single_leaf, wait)
	# Q3: Is lightning ready?
	var lightning: LeftAI.DecisionNode = LeftAI.DecisionNode.question(_can_lightning, lightning_leaf, last_enemies)
	# Q2: Is fireball ready and 2+ enemies within range of target?
	var fireball: LeftAI.DecisionNode = LeftAI.DecisionNode.question(_can_fireball_cluster, fireball_cluster_leaf, lightning)
	# Q1: Is target lined up?
	ability_tree = LeftAI.DecisionNode.question(_is_lined_up, fireball, wait)

func _physics_process(delta: float) -> void:
	if not GameManager.match_started or GameManager.match_over:
		return
	
	# Retreat when at low HP and healer is alive
	if current_health < RETREAT_HP and _get_healer() != null and fsm.current_state != State.RETREAT:
		fsm.change_state(State.RETREAT)
	
	fsm.update(delta)

# State Machine Update

# Stands behind fighters until an enemy is close enough to shoot
func _formation_update() -> void:
	_move_toward(_get_slot(), 4.0)
	
	var nearest_distance: float = _get_nearest_enemy_distance()
	if nearest_distance <= KITE_RADIUS:
		fsm.change_state(State.KITE)
	elif nearest_distance <= STANDOFF_MAX:
		target = _get_nearest_enemy()
		fsm.change_state(State.POSITION)

# Moves to the standoff band and lines up with the target
func _position_update() -> void:
	if not _update_target():
		return
	
	var to_target: Vector2 = target.position - position
	_move_toward(_get_standoff_goal(to_target), 4.0)
	
	if to_target.length() <= STANDOFF_MAX and absf(to_target.y) <= ALIGN_TOLERANCE:
		fsm.change_state(State.ATTACK)

# Holds the line and runs the ability tree
func _attack_update() -> void:
	if not _update_target():
		return
	
	var to_target: Vector2 = target.position - position
	# leaves at a wider alignment than it entered at
	if to_target.length() > STANDOFF_MAX + STANDOFF_MARGIN or absf(to_target.y) > ALIGN_EXIT:
		fsm.change_state(State.POSITION)
		return
	
	_move_toward(_get_standoff_goal(to_target), 4.0)
	_run_ability_tree()

# Backs away from the closest enemy while still firing
func _kite_update() -> void:
	target = _get_nearest_enemy()
	if target == null:
		fsm.change_state(State.FORMATION)
		return
	
	var away: Vector2 = position - target.position
	if away.length() > KITE_CLEAR_RADIUS:
		fsm.change_state(State.POSITION)
		return
	
	_move_toward(_clamp_arena(position + away.normalized() * KITE_CLEAR_RADIUS), 4.0)
	_run_ability_tree()

# Walks to the healer and keeps firing at the closest enemy
func _retreat_update() -> void:
	var healer: Unit = _get_healer()
	if healer == null or current_health >= RETURN_HP:
		fsm.change_state(State.FORMATION)
		return
	
	target = _get_nearest_enemy()
	_move_toward(healer.position, 30.0)
	_run_ability_tree()

# Decision Tree Leaves

func _do_nothing() -> void:
	pass

func _do_fireball_cluster() -> void:
	fireball_attack((_get_cluster_front().position - position).normalized())

func _do_lightning() -> void:
	lightning_attack(_aim().normalized())

func _do_fireball_single() -> void:
	fireball_attack(_aim().normalized())

# Decision Tree Questions

func _is_lined_up() -> bool:
	return absf(_aim().y) <= ALIGN_TOLERANCE

func _can_lightning() -> bool:
	return lightning_timer.is_stopped()

func _is_fireball_ready() -> bool:
	return fireball_timer.is_stopped()

func _can_fireball_cluster() -> bool:
	if not _is_fireball_ready():
		return false
	return _enemies_within(target.position, CLUSTER_RADIUS).size() >= 2

func _can_fireball_few_enemies() -> bool:
	return _is_fireball_ready() and _get_enemies().size() <= LAST_ENEMIES

# the fireball explodes on the first enemy so aim at the member of the targets cluster that is closest
func _get_cluster_front() -> Unit:
	var front: Unit = target
	for enemy in _enemies_within(target.position, CLUSTER_RADIUS):
		if position.distance_to(enemy.position) < position.distance_to(front.position):
			front = enemy
	return front

# Helper Methods

# Shared checks for position and attack, returns false if the state changed
# keeps the same target until it dies
func _update_target() -> bool:
	if _get_nearest_enemy_distance() <= KITE_RADIUS:
		fsm.change_state(State.KITE)
		return false
	
	if _get_nearest_enemy_distance() > STANDOFF_MAX + STANDOFF_MARGIN:
		fsm.change_state(State.FORMATION)
		return false
	
	if not is_instance_valid(target) or target.is_dead:
		target = _get_nearest_enemy()
	return target != null

# Runs the tree when there is a living target to aim at
func _run_ability_tree() -> void:
	if is_instance_valid(target) and not target.is_dead:
		ability_tree.run()

# Vector from the unit to its target
func _aim() -> Vector2:
	return target.position - position

# Matches the target's y and backs it off if closer than the standoff 
func _get_standoff_goal(to_target: Vector2) -> Vector2:
	var goal: Vector2 = Vector2(position.x, target.position.y)
	var distance: float = to_target.length()
	if distance < STANDOFF_MIN:
		goal.x -= signf(to_target.x) * (STANDOFF_MIN - distance)
	return _clamp_arena(goal)

# formation slot behind the fighters
func _get_slot() -> Vector2:
	var forward: float = 1.0 if team_id == 0 else -1.0
	var anchor: Vector2 = _get_centroid(_get_allies())
	var back_offset: float = 0.0
	
	var fighters: Array[Unit] = _get_allies_in_group("fighters")
	if not fighters.is_empty():
		anchor = _get_centroid(fighters)
		back_offset = SLOT_BACK_OFFSET
	
	# rank among units of this type cwnters the row on the anchor
	var mates: Array[Unit] = _get_allies_in_group("wizard")
	var rank: int = maxi(mates.find(self), 0)
	var spread: float = (rank - (mates.size() - 1) / 2.0) * SLOT_SPACING
	
	return _clamp_arena(Vector2(anchor.x - forward * back_offset, anchor.y + spread))

# Takes the vector and distance to move player
func _move_toward(goal: Vector2, stop_dist: float) -> void:
	# calculates direction vector
	var to_goal: Vector2 = goal - position
	var dist: float = to_goal.length()
	var desired_vel: Vector2 = Vector2.ZERO
	
	# only moves if needed 
	if dist > stop_dist:
		var speed_scale: float = clamp(dist / 20.0, 0.25, 1.0)
		desired_vel = to_goal.normalized() * MOVEMENT_SPEED * speed_scale
		
	# buffer around fighter so near allies don't clump
	for ally in _get_allies():
		if ally != self:
			var diff: Vector2 = position - ally.position
			var d: float = diff.length()
			if d > 0.0 and d< 24.0:
				desired_vel += diff.normalized() * (MOVEMENT_SPEED * 0.5)
				
	velocity = desired_vel.limit_length(MOVEMENT_SPEED)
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

# returns living allies of one type such as fighters
func _get_allies_in_group(role: String) -> Array[Unit]:
	var prefix: String = "left" if team_id == 0 else "right"
	var found: Array[Unit] = []
	for u in _get_allies():
		if u.is_in_group(prefix + " " + role):
			found.append(u)
	return found

# filters enemies within a certain radius 
func _enemies_within(center: Vector2, radius: float) -> Array[Unit]:
	var result: Array[Unit] = []
	for e in _get_enemies():
		if center.distance_to(e.position) <= radius:
			result.append(e)
	return result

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

# distance to the closest enemy or INF when there are none
func _get_nearest_enemy_distance() -> float:
	var nearest: Unit = _get_nearest_enemy()
	if nearest == null:
		return INF
	return position.distance_to(nearest.position)

# returns the healer unit or null if it is dead
func _get_healer() -> Unit:
	var healers: Array[Unit] = _get_allies_in_group("healer")
	if healers.is_empty():
		return null
	return healers[0]

# Finds the center point of a group of units
func _get_centroid(units: Array[Unit]) -> Vector2:
	var sum: Vector2 = Vector2.ZERO
	for u in units:
		sum += u.position
	return sum / float(units.size())

# clamps the movement points to make sure unit stays within boundaries
func _clamp_arena(pos: Vector2) -> Vector2:
	return Vector2(clampf(pos.x, 30.0, 1120.0), clampf(pos.y, 40.0, 610.0))

# ====================================================
# DO NOT MODIFY CODE BELOW.
# ONLY CALL THE FUNCTIONS WHEN NEEDED.
# Functions to call: 
# - lightning_attack(direction: Vector2): Shoots a single lightning bolt that does 15 damage at 
# the given direction. The lightning bolt goes until it either hits an enemy or goes off the screen. 
# The cooldown is 2 seconds.
# - fireball_attack(direction: Vector2): Shoots a fireball at the given direction. The fireball 
# goes until it either hits an enemy or goes off the screen. If the fireball hits an enemy, it 
# explodes and does 20 damage to all enemies within 50 pixel radius. The cooldown is 8 seconds.
# ====================================================
@export var lightning_scene: PackedScene
@export var fireball_scene: PackedScene

@export var lightning_range: float = 400.0
@export var lightning_cooldown: float = 2.0
@export var fireball_range: float = 400.0
@export var fireball_cooldown: float = 8.0
var lightning_timer: Timer
var fireball_timer: Timer

# Create the timers for the ability cooldowns.
# You should not be calling this function, it is done for you.
func create_timers() -> void:
	# Lightning cooldown.
	lightning_timer = Timer.new()
	lightning_timer.wait_time = lightning_cooldown
	lightning_timer.one_shot = true
	add_child(lightning_timer)
	
	# Fireball cooldown.
	fireball_timer = Timer.new()
	fireball_timer.wait_time = fireball_cooldown
	fireball_timer.one_shot = true
	add_child(fireball_timer)

# Shoot a lightning bolt at the nearest enemy.
func lightning_attack(direction: Vector2) -> void:
	if not lightning_timer.is_stopped():
		return
	
	var lightning = lightning_scene.instantiate()
	lightning.team_id = team_id
	lightning.direction = direction
	
	get_tree().current_scene.add_child(lightning)
	lightning.global_position = global_position
	
	lightning_timer.start()

# Shoot a fireball at the nearest enemy.
func fireball_attack(direction: Vector2) -> void:
	if not fireball_timer.is_stopped():
		return
	
	var fireball = fireball_scene.instantiate()
	fireball.team_id = team_id
	fireball.direction = direction
	
	get_tree().current_scene.add_child(fireball)
	fireball.position = position
	
	fireball_timer.start()

extends Unit

# Tuning Constants
const ALIGN_TOLERANCE: float = 10.0
const CONE_RANGE: float = 250.0
const CONE_MIN_ENEMIES: int = 2
const POINT_BLANK_RANGE: float = 80.0
const KITE_RADIUS: float = 90.0
const STANDOFF_MIN: float = 160.0
const STANDOFF_MAX: float = 220.0
const MOVE_DEADBAND: float = 5.0

var target: Unit = null
var dir: Vector2 = Vector2.ZERO
var decision_tree: RefCounted = null

func _ready() -> void:
	pass

func _physics_process(delta: float) -> void:
	if team_ai == null or is_dead:
		return
	
	if decision_tree == null:
		build_decision_tree()
	
	target = choose_target()
	if target == null:
		velocity = Vector2.ZERO
		return
	
	dir = target.position - position
	
	movement()
	decision_tree.run()

# Targets the nearest enemy
func choose_target() -> Unit:
	var nearest: Unit = get_nearest_enemy(position)
	if nearest != null and position.distance_to(nearest.position) <= KITE_RADIUS:
		return nearest
	
	return nearest

func movement() -> void:
	var move: Vector2 = Vector2.ZERO
	var distance: float = dir.length()
	
	if absf(dir.y) > MOVE_DEADBAND:
		move.y = signf(dir.y)
	
	if distance > STANDOFF_MAX:
		move.x = signf(dir.x)
	elif distance < STANDOFF_MIN:
		move.x - -signf(dir.x)
	
	velocity = move.normalized() * MOVEMENT_SPEED
	move_and_slide()

# Axe thrower decision tree
# Q1 Is target lined up -> Q2 Is the cone ready and are 2+ enemies in cone range
# -> Q3 Is the single throw ready? -> Q4 Is cone ready and target within range
func build_decision_tree() -> void:
	var node_class: GDScript = team_ai.DecisionNode
	
	# Leaves
	var hold: RefCounted = node_class.action(do_nothing)
	var cone: RefCounted = node_class.action(throw_cone)
	var single: RefCounted = node_class.action(throw_single)
	
	# Questions
	var q4: RefCounted = node_class.question(is_cone_ready_and_point_blank, cone, hold)
	var q3: RefCounted = node_class.question(is_single_ready, single, q4)
	var q2: RefCounted = node_class.question(is_cone_ready_and_group_in_cone, cone, q3)
	var q1: RefCounted = node_class.question(is_lined_up, q2, hold)
	
	decision_tree = q1

# Q1: Lined up with Target? 
func is_lined_up() -> bool:
	return absf(dir.y) <= ALIGN_TOLERANCE

# Q2: Is cone ready and 2+ enemies in the cone?
func is_cone_ready_and_group_in_cone() -> bool:
	return is_cone_ready() and count_enemies_in_cone() >= CONE_MIN_ENEMIES

# Q3: Is single throw ready?
func is_single_ready() -> bool:
	return attack_timer != null and attack_timer.is_stopped()

# Q4: Is cone ready and target within range
func is_cone_ready_and_point_blank() -> bool:
	return is_cone_ready() and dir.length() <= POINT_BLANK_RANGE

# Leaf: Cone throw
func throw_cone() -> void:
	cone_throw(dir)

# Leaf: single throw
func throw_single() -> void:
	single_throw(dir)

# Leaf: Hold fire or wait on a cooldown
func do_nothing() -> void:
	pass

# Tree Helper
func is_cone_ready() -> bool:
	return special_timer != null and special_timer.is_stopped()

# Counts living enemies within CONE_RANGE and within cone_angle of dir
func count_enemies_in_cone() -> int:
	var count: int = 0
	var half_angle: float = deg_to_rad(cone_angle)
	
	for enemy: Unit in enemies_within(position, CONE_RANGE):
		if absf(dir.angle_to(enemy.position - position)) <= half_angle:
			count += 1
	
	return count

# Battlefield helper
# returns the living enemy, units dead units are erased from the array
func get_enemies() -> Array[Unit]:
	var source: Array[Unit] = GameManager.left_team_units
	if team_id == 0:
		source = GameManager.right_team_units
	
	var living: Array[Unit] = []
	for enemy: Unit in source:
		if is_instance_valid(enemy) and not enemy.is_dead:
			living.append(enemy)
	return living

# Returns the closest alive enemy to from_position or null if none remain
func get_nearest_enemy(from_position: Vector2) -> Unit:
	var nearest: Unit = null
	var nearest_distance: float = INF
	
	for enemy: Unit in get_enemies():
		var distance: float = from_position.distance_to(enemy.position)
		if distance < nearest_distance:
			nearest_distance = distance
			nearest = enemy
	return nearest

# Returns the living enemies within radius of center
func enemies_within(center: Vector2, radius: float) -> Array[Unit]:
	var found: Array[Unit] = []
	for enemy: Unit in get_enemies():
		if center.distance_to(enemy.position) <= radius:
			found.append(enemy)
	return found

# ====================================================
# DO NOT MODIFY CODE BELOW.
# ONLY CALL THE FUNCTIONS WHEN NEEDED.
# Functions to call: 
# - single_throw(direction: Vector2): Throws a single axe for 10 damage at the given direction. 
# The axe goes until it either hits an enemy or goes off the screen. The cooldown is 2 seconds.
# - cone_throw(direction: Vector2): Throws three axes for 10 damage each in a 25 degree cone at a given 
# direction. The axes go until they either hit an enemy or go off the screen. The cooldown is 6 seconds.
# ====================================================
@export var axe_scene: PackedScene

@export var attack_cooldown: float = 3.0
@export var special_cooldown: float = 6.0
@export var cone_angle: float = 25.0
var attack_timer: Timer
var special_timer: Timer

# Create the timers for the ability cooldowns.
# You should not be calling this function, it is done for you.
func create_timers() -> void:
	# Single throw attack timer.
	attack_timer = Timer.new()
	attack_timer.wait_time = attack_cooldown
	attack_timer.one_shot = true
	add_child(attack_timer)

	# Cone throw attack timer.
	special_timer = Timer.new()
	special_timer.wait_time = special_cooldown
	special_timer.one_shot = true
	add_child(special_timer)

# Throws one axe directly in a given direction.
func single_throw(direction: Vector2) -> void:
	if not attack_timer.is_stopped():
		return
		
	throw_axe(direction)
	
	attack_timer.start()

# Throws three axes in a cone at a given direction.
func cone_throw(direction: Vector2) -> void:
	if not special_timer.is_stopped():
		return
	
	var angle = deg_to_rad(cone_angle)
	
	# Center axe.
	throw_axe(direction)
	
	# Upper axe.
	throw_axe(direction.rotated(-angle))
	
	# Lower axe.
	throw_axe(direction.rotated(angle))
	
	special_timer.start()

# Spawn an axe projectile.
func throw_axe(direction: Vector2) -> void:
	var axe = axe_scene.instantiate()
	axe.team_id = team_id
	axe.direction = direction.normalized()
	
	get_tree().current_scene.add_child(axe)
	axe.global_position = global_position

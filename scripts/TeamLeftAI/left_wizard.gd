extends Unit

# Tuning Constants
const ALIGN_TOLERANCE: float = 20.0
const CLUSTER_RADIUS: float = 50.0
const CLUSTER_MIN_ENEMIES: int = 2
const LAST_ENEMIES: int = 3
const KITE_RADIUS: float = 90.0
const STANDOFF_MIN: float = 220.0
const STANDOFF_MAX: float = 300.0
const MOVE_DEADBAND: float = 5.0

var target: Unit = null
var dir: Vector2 = Vector2.ZERO
var fireball_dir: Vector2 = Vector2.ZERO
var decision_tree: RefCounted = null

func _ready() -> void:
	pass

func _physics_process(delta: float) -> void:
	# team_ai is assigned by main.gd after the unit enters the tree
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

# Match the target's y then standoff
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

# Wizard Decision Tree
# Q1 Lined up with target? -> Q2 Is fireball ready and are there 2+ enemies in lined up for it
# -> Q3 Is lightning ready? -> Q4 Is fireball ready and are there less than 3 enemies?
func build_decision_tree() -> void:
	var node_class: GDScript = team_ai.DecisionNode
	
	# Leaves
	var hold: RefCounted = node_class.action(do_nothing)
	var fireball_cluster: RefCounted = node_class.action(cast_fireball_cluster)
	var lightning: RefCounted = node_class.action(cast_lightning)
	var fireball_single: RefCounted = node_class.action(cast_fireball_at_target)
	
	# Questions
	var q4: RefCounted = node_class.question(is_fireball_ready_and_few_enemies, fireball_single, hold)
	var q3: RefCounted = node_class.question(is_lightning_ready, lightning, q4)
	var q2: RefCounted = node_class.question(is_fireball_ready_and_cluster, fireball_cluster, q3)
	var q1: RefCounted = node_class.question(is_lined_up, q2, hold)
	
	decision_tree = q1

# Q1: Lined up with Target? 
func is_lined_up() -> bool:
	return absf(dir.y) <= ALIGN_TOLERANCE

# Q2: Is fireball rady and 2+ enemies nearby the target
func is_fireball_ready_and_cluster() -> bool:
	if not is_fireball_ready():
		return false
	
	var cluster: Array[Unit] = enemies_within(target.position, CLUSTER_RADIUS)
	if cluster.size() < CLUSTER_MIN_ENEMIES:
		return false
	
	# Aim at the front of the cluster since the fireball explodes on the first enemy it touches
	var front: Unit = cluster[0]
	for enemy: Unit in cluster:
		if position.distance_to(enemy.position) < position.distance_to(front.position):
			front = enemy
	
	fireball_dir = front.position - position
	return true

# Q3: Is Lightning ready?
func is_lightning_ready() -> bool:
	return lightning_timer != null and lightning_timer.is_stopped()

# Q4: Fireball ready and 3 or fewer enemies left?
func is_fireball_ready_and_few_enemies() -> bool:
	return is_fireball_ready() and get_enemies().size() <= LAST_ENEMIES

# Leaf: fireball at the front of the cluster
func cast_fireball_cluster() -> void:
	fireball_attack(fireball_dir.normalized())

# Leaf: lightning at target
func cast_lightning() -> void:
	lightning_attack(dir.normalized())

# Leaf: fireball at a single target
func cast_fireball_at_target() -> void:
	fireball_attack(dir.normalized())

# Leaf: Hold fire or wait on a cooldown
func do_nothing() -> void:
	pass

# Tree Helper
func is_fireball_ready() -> bool:
	return fireball_timer != null and fireball_timer.is_stopped()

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

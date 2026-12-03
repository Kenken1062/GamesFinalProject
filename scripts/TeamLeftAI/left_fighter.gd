extends Unit
#=KEEP==========================================================
const LeftAI = preload("res://scripts/TeamLeftAI/left_ai.gd")

enum State { FORMATION, CHASE, MELEE, RETREAT }

const RETREAT_HP: float = 35.0
const RETURN_HP: float = 70.0
const MELEE_RANGE: float = 40.0
const AGGRO_RADIUS: float = 150.0
const GUARD_RADIUS: float = 150.0

var fsm: LeftAI.StateMachine = LeftAI.StateMachine.new()
var ability_tree: LeftAI.DecisionNode
var target: Unit = null

func _ready() -> void:
	# State Machine
	fsm.add_state(State.CHASE, _chase_update)
	fsm.add_state(State.MELEE, _melee_update)
	fsm.add_state(State.RETREAT, _retreat_update)
	fsm.change_state(State.FORMATION)

	# Decision Tree - creating action nodes
	var finisher: LeftAI.DecisionNode = LeftAI.DecisionNode.question(
		_can_cleave_finish,
		LeftAI.DecisionNode.action(_do_cleave_finisher),
		LeftAI.DecisionNode.action(_do_nothing)
	)
	var sword: LeftAI.DecisionNode = LeftAI.DecisionNode.question(
		func() -> bool: return sword_timer.is_stopped(),
		LeftAI.DecisionNode.action(_do_sword),
		finisher
	)
	var cleave: LeftAI.DecisionNode = LeftAI.DecisionNode.question(
		func() -> bool: return cleave_timer.is_stopped() and _enemies_within(MELEE_RANGE).size() >= 2,
		LeftAI.DecisionNode.action(_do_cleave_group),
		sword
	)
	# creating the ability tree
	ability_tree = LeftAI.DecisionNode.question(
		func() -> bool: return not _enemies_within(MELEE_RANGE).is_empty(),
		cleave,
		LeftAI.DecisionNode.action(_do_nothing)
	)

func _physics_process(delta: float) -> void:
	if not GameManager.match_started or GameManager.match_over:
		return
		
	# retreats when at low HP and finds healer
	var healer: Unit = _get_healer()
	if current_health < RETREAT_HP and healer != null and fsm.current_state != State.RETREAT:
		fsm.change_state(State.RETREAT)
		
	# Checks that apply in every state go here, before fsm.update().
	fsm.update(delta)
#===============================================================

#=EDIT==========================================================
#=STATE MACHINE UPDATE==========================================
func _chase_update() -> void:
	# prioritizes any enemy diving the healer
	var diver: Unit = _get_backline_threat()
	if diver != null:
		target = diver
	# defaults to nearest enemy if no immediate threat
	elif not is_instance_valid(target) or target.is_dead:
		target = _get_nearest_enemy()
	
	# all enemies are dead	
	if target == null:
		return
		
	_move_toward(target.position, 24.0)
	
	if position.distance_to(target.position) <= MELEE_RANGE:
		fsm.change_state(State.MELEE)
	

func _melee_update() -> void:
	# checks to make sure there are available targets
	# and that they are within radius for melee
	if not is_instance_valid(target) or target.is_dead:
		target = _get_nearest_enemy()
		
	if target == null or position.distance_to(target.position) > MELEE_RANGE:
		fsm.change_state(State.CHASE)
		return
		
	# stays close for melee swing
	_move_toward(target.position, 24.0)
	ability_tree.run()
		
func _retreat_update() -> void:
	# checks that healer is alive and goes to chase state if not
	var healer: Unit = _get_healer()
	if healer == null or current_health >= RETURN_HP:
		fsm.change_state(State.CHASE)
		return
	
	_move_toward(healer.position, 30.0)
	ability_tree.run() 	


#=DECISION TREE LEAVES==========================================
func _do_nothing() -> void:
	pass
	
func _do_cleave_group() -> void:
	cleave_attack(_enemies_within(MELEE_RANGE))
	
func _do_sword() -> void:
	# looks for lowest enemy in range
	var lowest: Unit = null
	for e in _enemies_within(MELEE_RANGE):
		if lowest == null or e.current_health < lowest.current_health:
			lowest = e
	if lowest != null:
		sword_attack(lowest)
	
func _can_cleave_finish() -> bool:
	# checks for cooldown timer
	if not cleave_timer.is_stopped():
		return false
	# checks if enemies in range will die to one swing
	for e in _enemies_within(MELEE_RANGE):
		if e.current_health <= 15.0:
			return true		
	return false
	
# cleave attakcs enemies in range at low health
func _do_cleave_finisher() -> void:
	for e in _enemies_within(MELEE_RANGE):
		if e.current_health <= 15.0:
			cleave_attack([e])
			return


#=HELPER METHODS==============================================

# takes the vector and distance to move player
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
	
# filters enemies within a certain radius 
func _enemies_within(radius: float) -> Array[Unit]:
	var result: Array[Unit] = []
	for e in _get_enemies():
		if position.distance_to(e.position) <= radius:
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
	
# filters by team and returns the healer unit
func _get_healer() -> Unit:
	var prefix: String = "left" if team_id == 0 else "right"
	for u in _get_allies():
		if u.is_in_group(prefix + " healer"):
			return u
	return null

# looks for threats close to the healer or wizard 
func _get_backline_threat() -> Unit:
	var prefix: String = "left" if team_id == 0 else "right"
	var enemies: Array[Unit] = _get_enemies()
	for u in _get_allies():
		if u.is_in_group(prefix + " healer") or u.is_in_group(prefix + " wizard"):
			for e in enemies:
				if u.position.distance_to(e.position) <= GUARD_RADIUS:
					return e
	return null 
	

# ====================================================
# DO NOT MODIFY CODE BELOW.
# ONLY CALL THE FUNCTIONS WHEN NEEDED.
# Functions to call: 
# - sword_attack(target: Unit): Swings the fighter's sword at the given target that is 
# within a range of 40 pixels one time and deals 15 damage. The cooldown is 2.5 seconds.
# - cleave_attack(targets: Array[Unit]): Swings the fighter's sword in an arc at a
# group of enemy units and hits up to three enemies. The cooldown is 7 seconds.
# The distance a fighter can hit a target at is 40.0
# ====================================================
@export var attack_damage: float = 15.0
@export var cleave_damage: float = 15.0
@export var attack_cooldown: float = 2.5
@export var cleave_cooldown: float = 7.0
@export var attack_distance: float = 40.0
var sword_timer: Timer
var cleave_timer: Timer

# Create the timers for the ability cooldowns.
# You should not be calling this function, it is done for you.
func create_timers() -> void:
	# Sword attack timer.
	sword_timer = Timer.new()
	sword_timer.wait_time = attack_cooldown
	sword_timer.one_shot = true
	add_child(sword_timer)

	# Cleave timer.
	cleave_timer = Timer.new()
	cleave_timer.wait_time = cleave_cooldown
	cleave_timer.one_shot = true
	add_child(cleave_timer)

# Sword attack damages one enemy.
func sword_attack(target: Unit) -> void:
	if not sword_timer.is_stopped():
		return
		
	if not is_instance_valid(target) or target.is_dead:
		return
		
	if position.distance_to(target.position) > attack_distance:
		return
		
	target.take_damage(attack_damage)
	sword_timer.start()

# Cleave attack damages up to three enemies.
func cleave_attack(targets: Array[Unit]) -> void:
	if not cleave_timer.is_stopped():
		return
		
	var close_targets: int = 0
	for target in targets:
		if position.distance_to(target.position) <= attack_distance:
			close_targets += 1
		
	if close_targets == 0:
		return
		
	var hit_count = 0
	for target in targets:
		if hit_count >= 3:
			break
			
		if not is_instance_valid(target) or target.is_dead:
			continue
			
		target.take_damage(cleave_damage)
		hit_count += 1
		
	cleave_timer.start()

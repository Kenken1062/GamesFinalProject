extends Node

var team_id: int
var team_units: Array[Unit] = []

func _ready() -> void:
	pass

func _physics_process(delta: float) -> void:
	pass

# -- Generic State Machine Class --
## Simple state machine. Each unit makes an enum of its states and gives each
## state an update function. The update function decides when to switch
## states by calling change_state().
class StateMachine:
	var current_state: int = -1
	var time_in_state: float = 0.0

	var _update_funcs: Dictionary[int, Callable] = {}
	var _enter_funcs: Dictionary[int, Callable] = {}

	## Registers a state. enter_func is optional and runs once each time the
	## state is entered.
	func add_state(state: int, update_func: Callable,
			enter_func: Callable = Callable()) -> void:
		_update_funcs[state] = update_func
		_enter_funcs[state] = enter_func

	## Switches to new_state. Does nothing if already in that state.
	func change_state(new_state: int) -> void:
		if new_state == current_state:
			return

		current_state = new_state
		time_in_state = 0.0

		if _enter_funcs[new_state].is_valid():
			_enter_funcs[new_state].call()

	## Runs the current state's update function. Call this from the unit's
	## _physics_process().
	func update(delta: float) -> void:
		time_in_state += delta
		_update_funcs[current_state].call()

# -- Decision Node Class --
## One node in a binary decision tree. A question node checks a condition and
## runs its true or false branch. An action node runs a function.
class DecisionNode:
	var condition: Callable
	var true_node: DecisionNode
	var false_node: DecisionNode
	var action_func: Callable

	## Makes a question node.
	static func question(new_condition: Callable, new_true_node: DecisionNode,
			new_false_node: DecisionNode) -> DecisionNode:
		var node: DecisionNode = DecisionNode.new()
		node.condition = new_condition
		node.true_node = new_true_node
		node.false_node = new_false_node
		return node

	## Makes an action (leaf) node.
	static func action(new_action_func: Callable) -> DecisionNode:
		var node: DecisionNode = DecisionNode.new()
		node.action_func = new_action_func
		return node

	## Walks down the tree from this node and runs the chosen action.
	func run() -> void:
		if action_func.is_valid():
			action_func.call()
		elif condition.call():
			true_node.run()
		else:
			false_node.run()

# ====================================================
# DO NOT CALL OR MODIFY CODE BELOW.
# ====================================================
func setup(new_team_id: int, units: Array[Unit]) -> void:
	team_id = new_team_id
	team_units = units

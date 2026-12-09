@tool
class_name PushButton
extends Node3D

## Text label displayed on the button.
@export var text: String = "STOP":
	set(value):
		text = value
		if _text:
			_text.text = text

## When true, button stays pressed until clicked again (toggle mode).
@export var toggle: bool = false:
	set(value):
		toggle = value
		if not toggle:
			pressed = false

## When true, output is inverted (false when pressed).
@export var normally_closed: bool = false:
	set(value):
		normally_closed = value
		_update_output()

## Current pressed state of the button.
@export var pressed: bool = false:
	set(value):
		pressed = value
		_update_output()

		if not toggle and pressed:
			_reset_pushbutton()
			_play_momentary_tween()
		elif _button_mesh:
			if pressed:
				_button_mesh.position = Vector3(0, 0, _button_pressed_z_pos)
			else:
				_button_mesh.position = Vector3.ZERO

## Final output signal after applying normally_closed logic (read-only).
@export var output: bool = false:
	set(value):
		if value != output:
			_write_pushbutton_state(value)
		output = value

## When true, the button illuminates (lamp indicator).
@export var lamp: bool = false:
	set(value):
		lamp = value
		if _button_mesh:
			_ensure_unique_material()
			var mat := _button_mesh.get_surface_override_material(0)
			if value:
				mat.emission_energy_multiplier = 1.0
			else:
				mat.emission_energy_multiplier = 0.0

## Color of the button and its lamp emission.
@export var button_color: Color = Color.RED:
	set(value):
		button_color = value
		if _button_mesh:
			_ensure_unique_material()
			var mat := _button_mesh.get_surface_override_material(0)
			mat.albedo_color = value
			mat.emission = value

var _button_pressed_z_pos: float = -0.04
var _pushbutton_tag := OIPCommsTag.new()
var _lamp_tag := OIPCommsTag.new()
var _material_made_unique: bool = false
var _pulse_id: int = 0
var _press_tween: Tween = null

@onready var _text: Label3D = $Text
@onready var _button_mesh: MeshInstance3D = $Meshes/Button

@export_category("Communications")
## Enable communication with external PLC/control systems.
@export var enable_comms: bool = false
@export var pushbutton_tag_group_name: String
## The tag group for writing button output state.
@export_custom(0, "tag_group_enum") var pushbutton_tag_groups: String:
	get:
		return pushbutton_tag_group_name
	set(value):
		pushbutton_tag_group_name = value
## The tag name for the button output in the selected tag group.[br]Datatype: [code]BOOL[/code][br][br]Format varies by protocol:[br][b]EIP:[/b] CIP tag names[br][b]Modbus:[/b] prefix+number (e.g. [code]co0[/code])[br][b]OPC UA:[/b] full NodeId (e.g. [code]ns=2;s=MyVariable[/code] or [code]ns=2;i=12345[/code]).
@export var pushbutton_tag_name: String = ""
@export var lamp_tag_group_name: String
## The tag group for reading lamp control signals.
@export_custom(0, "tag_group_enum") var lamp_tag_groups: String:
	get:
		return lamp_tag_group_name
	set(value):
		lamp_tag_group_name = value
## The tag name for the lamp control in the selected tag group.[br]Datatype: [code]BOOL[/code][br][br]Format varies by protocol:[br][b]EIP:[/b] CIP tag names[br][b]Modbus:[/b] prefix+number (e.g. [code]co0[/code])[br][b]OPC UA:[/b] full NodeId (e.g. [code]ns=2;s=MyVariable[/code] or [code]ns=2;i=12345[/code]).
@export var lamp_tag_name: String = ""


func _validate_property(property: Dictionary) -> void:
	if property.name == "output":
		property.usage = PROPERTY_USAGE_EDITOR | PROPERTY_USAGE_READ_ONLY
	elif not OIPCommsSetup.validate_tag_property(property, "pushbutton_tag_group_name", "pushbutton_tag_groups", "pushbutton_tag_name"):
		OIPCommsSetup.validate_tag_property(property, "lamp_tag_group_name", "lamp_tag_groups", "lamp_tag_name")


func _enter_tree() -> void:
	pushbutton_tag_group_name = OIPCommsSetup.default_tag_group(pushbutton_tag_group_name)
	lamp_tag_group_name = OIPCommsSetup.default_tag_group(lamp_tag_group_name)
	if not Simulation.started.is_connected(_on_simulation_started):
		Simulation.started.connect(_on_simulation_started)
	if not Simulation.stopped.is_connected(_on_simulation_stopped):
		Simulation.stopped.connect(_on_simulation_stopped)
	OIPCommsSetup.connect_comms(self, _tag_group_initialized, _tag_group_polled)


func _ready() -> void:
	_text.text = text
	button_color = button_color
	lamp = lamp


func _ensure_unique_material() -> void:
	if not _button_mesh or _material_made_unique:
		return
		
	var current_override := _button_mesh.get_surface_override_material(0)
	if current_override:
		var unique_mat := current_override.duplicate() as Material
		_button_mesh.set_surface_override_material(0, unique_mat)
	else:
		var mat: StandardMaterial3D = _button_mesh.mesh.surface_get_material(0).duplicate()
		_button_mesh.set_surface_override_material(0, mat)
	
	_material_made_unique = true


func _exit_tree() -> void:
	_pulse_id += 1
	if _press_tween and _press_tween.is_valid():
		_press_tween.kill()
	if Simulation.started.is_connected(_on_simulation_started):
		Simulation.started.disconnect(_on_simulation_started)
	if Simulation.stopped.is_connected(_on_simulation_stopped):
		Simulation.stopped.disconnect(_on_simulation_stopped)
	OIPCommsSetup.disconnect_comms(self, _tag_group_initialized, _tag_group_polled)


func use() -> void:
	if not toggle and pressed:
		# Re-clicking while still inside the momentary pulse refreshes the pulse and resends the bit.
		_reset_pushbutton()
		_play_momentary_tween()
		_write_pushbutton_state(output)
		return
	pressed = not pressed


func _write_pushbutton_state(value: bool) -> void:
	if not enable_comms or pushbutton_tag_name.is_empty():
		return
	if _pushbutton_tag.tag_group_name.is_empty():
		_pushbutton_tag.register(pushbutton_tag_group_name, pushbutton_tag_name, OIPComms.TAG_TYPE_BOOL)
	_pushbutton_tag.write_bit(value)


func get_interaction_info() -> Dictionary:
	var label_str: String = text
	if label_str.is_empty():
		label_str = String(name)
	var mode_str: String = "Toggle" if toggle else "Momentary"
	var state_str: String = "PRESSED (ACTIVE)" if pressed else "RELEASED (STANDBY)"
	var out_str: String = "TRUE (ON)" if output else "FALSE (OFF)"
	var lamp_str: String = " | Lamp: ON" if lamp else ""
	var comms_str: String = ""
	if enable_comms and not pushbutton_tag_name.is_empty():
		comms_str = " | Tag: %s" % pushbutton_tag_name

	return {
		"name": "Push Button [%s]" % label_str,
		"description": "Industrial operator push button (%s) for triggering PLC/control signals." % mode_str,
		"state": "State: %s | Output: %s%s%s" % [state_str, out_str, lamp_str, comms_str],
		"action": "Right Click to Press"
	}


func _play_momentary_tween() -> void:
	if not _button_mesh:
		return
	if _press_tween and _press_tween.is_valid():
		_press_tween.kill()
	_press_tween = create_tween()
	_press_tween.tween_property(_button_mesh, "position", Vector3(0, 0, _button_pressed_z_pos), 0.025)
	_press_tween.tween_interval(0.10)
	_press_tween.tween_property(_button_mesh, "position", Vector3.ZERO, 0.025)


func _reset_pushbutton() -> void:
	_pulse_id += 1
	var active_pulse: int = _pulse_id
	await get_tree().create_timer(0.15).timeout
	if active_pulse != _pulse_id or toggle:
		return
	pressed = false


func _update_output() -> void:
	var new_output := pressed
	if normally_closed:
		new_output = !pressed
	output = new_output


func _on_simulation_started() -> void:
	if enable_comms:
		_pushbutton_tag.register(pushbutton_tag_group_name, pushbutton_tag_name, OIPComms.TAG_TYPE_BOOL)
		_lamp_tag.register(lamp_tag_group_name, lamp_tag_name, OIPComms.TAG_TYPE_BOOL)


func _on_simulation_stopped() -> void:
	_pulse_id += 1
	if not toggle and pressed:
		pressed = false


func _tag_group_initialized(tag_group_name_param: String) -> void:
	if _pushbutton_tag.on_group_initialized(tag_group_name_param):
		_pushbutton_tag.write_bit(output)
	_lamp_tag.on_group_initialized(tag_group_name_param)


func _tag_group_polled(tag_group_name_param: String) -> void:
	if not enable_comms:
		return

	if _lamp_tag.matches_group(tag_group_name_param):
		lamp = _lamp_tag.read_bit()

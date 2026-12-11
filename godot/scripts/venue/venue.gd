extends Node3D
## T006: root of a venue scene (res://scenes/venues/<id>.tscn). Builds itself from `def`
## (a venue_def.gd resource in res://venues/) when it enters the tree. Integration (main scene)
## either uses the venue's own table and net (`table`, `net`) or recolours its own table with
## apply_to_table(). The crowd reacts through set_excitement(x).
##
## Public API:
##   apply_to_table(table_node, net_node = null)  recolour a table.glb / net.glb instance
##   set_excitement(x)                            0 calm .. 1 roaring (crowd bob + arms)
##   set_quality_high(on)                         SSR + glow + SSAO (PLAN section 6 High)
##   table, net, key_light, crowd, environment    built nodes / resources
##   info()                                       counts for tests and reports

const VenueBuilder := preload("res://scripts/venue/venue_builder.gd")

@export var def: Resource
@export var quality_high := false
## Build automatically in _ready (tests may turn it off and call build() themselves).
@export var auto_build := true

var builder
var table: Node3D
var net: Node3D
var key_light: SpotLight3D
var crowd: MultiMeshInstance3D
var environment: Environment
var excitement := 0.25


func _ready() -> void:
	if auto_build and builder == null:
		build()


func build() -> void:
	if builder != null:
		return
	assert(def != null, "venue.gd: def is not set")
	builder = VenueBuilder.new(self, def, quality_high)
	builder.build()
	table = builder.table
	net = builder.net
	key_light = builder.key_light
	crowd = builder.crowd
	environment = builder.environment
	excitement = def.crowd_excitement


func apply_to_table(table_node: Node, net_node: Node = null) -> void:
	if builder == null:
		build()
	builder.apply_to_table(table_node, net_node)


func set_excitement(x: float) -> void:
	excitement = clampf(x, 0.0, 1.0)
	if builder and builder.crowd_material:
		builder.crowd_material.set_shader_parameter("excitement", excitement)


func set_quality_high(on: bool) -> void:
	quality_high = on
	if builder:
		builder.set_quality_high(on)


func info() -> Dictionary:
	return {
		"id": def.id if def else "",
		"crowd": builder.crowd_count() if builder else 0,
		"lights": find_children("*", "Light3D", true, false).size(),
	}

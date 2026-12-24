class_name System_WaveGroup
extends Node

## A fixed approach and departure times (seconds from Wave start).
## Use groups instead of the Wave's shuffled Enemy counts for coordinated arrivals.
@export var spawn_area: MeshInstance3D
@export var enemy_type: Resource_EnemyType
@export var spawn_times: PackedFloat32Array

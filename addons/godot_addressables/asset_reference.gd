@tool
class_name GodotAssetReference
extends Resource
## An address reference that does not create a direct dependency on the target.

@export var address := ""


func get_address() -> String:
	return address

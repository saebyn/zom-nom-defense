extends Button
class_name UI_HotbarBuildingEntry

@onready var _content: MarginContainer = $Margin


func _ready() -> void:
  _content.minimum_size_changed.connect(_fit_content)
  _fit_content()


func load_building(building: Resource_BuildingType) -> void:
  %BuildingIcon.texture = building.icon
  %BuildingName.text = building.name
  %ScrapCost.text = "%d Scrap" % building.cost
  %Description.text = building.description


func _fit_content() -> void:
  # Button children don't contribute to its minimum size automatically.
  custom_minimum_size.y = _content.get_combined_minimum_size().y

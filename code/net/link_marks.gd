class_name LinkMarks
extends Control
## Four little bars that show how good somebody's connection is.

const COLOURS := [Color(1.0, 0.35, 0.3), Color(1.0, 0.35, 0.3), Color(1.0, 0.75, 0.3), Color(0.6, 1.0, 0.7), Color(0.6, 1.0, 0.7)]
const WORDS := ["Very bad", "Bad", "Weak", "Good", "Great"]
var marks := 4


func _init() -> void:
	custom_minimum_size = Vector2(24, 20)


func _draw() -> void:
	draw_on(self, Vector2(2, 17), marks)


## at: the bottom left corner.
static func draw_on(on: CanvasItem, at: Vector2, count: int) -> void:
	for i in 4:
		var tall := 4.0 + i * 3.0
		on.draw_rect(Rect2(at.x + i * 5.0, at.y - tall, 3.5, tall), COLOURS[count] if i < maxi(count, 1) else Color(1, 1, 1, 0.22))

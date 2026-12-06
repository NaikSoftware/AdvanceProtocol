class_name DashedFrame
extends Control
## Штрихова рамка «вільне місце»: StyleBoxFlat штрихів не вміє, а суцільна рамка читається як вимкнена кнопка.

const COLOR: Color = Color(0.8902, 0.8745, 0.8275, 0.55)
const DASH: float = 6.0
const GAP: float = 5.0

## Скільки рамка заходить за правий край вузла: вузол лежить у полі вмісту плити, а рамка має
## обводити всю плиту, яка праворуч лишає внутрішній відступ. Тримати рівним content_margin_right
## стилю плити (StartSeatOpen у hud_theme.tres), інакше рамка не дійде до краю.
@export var outset_right: float = 0.0


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size + Vector2(outset_right, 0.0)).grow(-0.5)
	var corners: Array[Vector2] = [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
	for i in 4:
		var a: Vector2 = corners[i]
		var b: Vector2 = corners[(i + 1) % 4]
		var step: float = DASH + GAP
		var n: int = int((a.distance_to(b)) / step)
		var dir: Vector2 = (b - a).normalized()
		for k in n + 1:
			var from: Vector2 = a + dir * (k * step)
			var to: Vector2 = a + dir * minf(k * step + DASH, a.distance_to(b))
			draw_line(from, to, COLOR, 1.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()

extends Control
## A small archive orrery: the sun crosses a pixel sky from dawn to midnight
## and the sky takes the colour of the hour.

const U := 2.0
var day_fraction := 0.0:
	set(value):
		var stepped := snappedf(clampf(value, 0.0, 1.0), 1.0 / 48.0)
		if not is_equal_approx(stepped, day_fraction):
			day_fraction = stepped
			queue_redraw()

const SKY := [Color("e58a5a"), Color("5fa7d6"), Color("6fb8e0"), Color("d77a62"), Color("40305f"), Color("141a36")]

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(26, 16)

func _sky(t: float) -> Color:
	var f := t * (SKY.size() - 1)
	var i := mini(int(f), SKY.size() - 2)
	return (SKY[i] as Color).lerp(SKY[i + 1], f - i)

func _draw() -> void:
	var n := 13
	var rows := 8
	var sky := _sky(day_fraction)
	for y in rows:
		for x in n:
			var dx := float(x) - 6.0
			var dy := float(rows - 1 - y) + 0.5
			var r := sqrt(dx * dx + dy * dy)
			var c := Color.TRANSPARENT
			if r > 6.6: continue
			if r > 5.7: c = UITheme.INK
			elif r > 4.8: c = UITheme.BRASS_LIGHT if dx < 0.0 else UITheme.BRASS_MID
			else: c = sky.lerp(Color("0b1018"), 0.15 + 0.25 * float(y) / rows)
			draw_rect(Rect2(Vector2(x, y) * U, Vector2.ONE * U), c)
	draw_rect(Rect2(Vector2(0, rows - 1) * U, Vector2(n, 1) * U), UITheme.INK)
	draw_rect(Rect2(Vector2(1, rows - 2) * U, Vector2(n - 2, 1) * U), UITheme.BRASS_DARK)
	# The disc follows a half circle inside the brass ring.
	var angle := PI * (1.0 - day_fraction)
	var p := Vector2(6.0 + cos(angle) * 3.4, rows - 2 - sin(angle) * 3.6).round()
	var night := day_fraction > 0.72
	var disc := Color("eef4ff") if night else Color("ffe08a")
	draw_rect(Rect2((p - Vector2(1, 1)) * U, Vector2(2, 2) * U), disc)
	if not night:
		draw_rect(Rect2((p - Vector2(1, 1)) * U, Vector2(1, 1) * U), Color.WHITE)

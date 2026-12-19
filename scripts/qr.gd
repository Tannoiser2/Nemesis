class_name Qr
extends Control
## Disegna un QR code a partire dai moduli (stringa di 0 e 1, lato n*n) calcolati dalla pagina web.

var bit := "":
	set(v):
		bit = v
		queue_redraw()

func _draw() -> void:
	var n = int(round(sqrt(bit.length())))
	draw_rect(Rect2(Vector2.ZERO, size), Color.WHITE)
	if n <= 0:
		return
	var m = 4
	var lato = minf(size.x, size.y) / float(n + m * 2)
	for y in n:
		for x in n:
			if bit[y * n + x] == "1":
				draw_rect(Rect2((x + m) * lato, (y + m) * lato, lato + 0.5, lato + 0.5), Color.BLACK)

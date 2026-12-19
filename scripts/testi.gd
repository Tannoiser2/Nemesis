class_name Testi
## Carte e tessere: se esiste la versione tradotta in italiano (assets/carte_it, assets/stanze_it) si usa quella.

static func carica_tradotta(path: String) -> Texture2D:
	var it := path.replace("/assets/carte/", "/assets/carte_it/").replace("/assets/stanze/", "/assets/stanze_it/")
	if it != path and ResourceLoader.exists(it):
		return load(it)
	return load(path) if ResourceLoader.exists(path) else null

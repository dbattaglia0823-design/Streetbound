extends "res://tests/fixtures/authored_friend_world_probe.gd"
## Real authored current-map race; no fixed legacy route is needed.
func scenario() -> Dictionary:
	return {"port":28409,"invite":"user://streetbound_friend_authored_28409.txt","id":"race-1","label":"FRIEND DRAG WORLD","kind":"street","count":3}

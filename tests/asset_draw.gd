extends SceneTree
## Capture the production draw functions on a neutral transparent canvas for visual inventory.
const Scene = preload("res://scripts/world/coast_scenery.gd")
const Skyline = preload("res://scripts/visual/skyline_assets.gd")
const PROPS := {
	"planter":[2.8,2.8,"7b9a73"], "stunt_ramp":[21,16,"bdb9a7"],
	"dock":[5,27,"b7a582"], "grandstand":[35,16,"a0b5ab"],
	"garden":[8,2.4,"91aa7c"], "player_garage":[24,30,"c9b398"],
	"barrier":[3,1,"bdb9a7"], "bush":[2.5,2.5,"7b9a73"],
	"drag_scoreboard":[4,10,"bdb9a7"], "drag_tree":[3,10,"bdb9a7"],
	"sign":[1.6,1.4,"bdb9a7"], "rock":[5.36924,4.02693,"c3c1ab"], "lamp":[1,1,"d4c6a5"]
}

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var viewport:=SubViewport.new()
	viewport.size=Vector2i(384,384)
	viewport.transparent_bg=true
	viewport.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var item:=Scene.new()
	viewport.add_child(item)
	item.position=Vector2(192,192)
	var original:bool="--skyline-original" in OS.get_cmdline_user_args()
	var samples:=PROPS.duplicate() if original else {}
	for paint in Skyline.FINISHES:
		samples["iso-"+paint.to_lower()]=[12,4,paint]
	for key in samples:
		var spec:Array=samples[key]
		var prop:Dictionary={"kind":key,"size":[spec[0],spec[1]],"color":spec[2],"p":[0,0],"angle":0.0,"seed":0}
		if str(key).begins_with("iso-"):
			prop.kind="industrial_prop"
			prop.color="bdb9a7"
			prop.asset_path=Skyline.BOX_DIR+str(spec[2])+" Shipping Container.png"
			if Skyline.yard_key(prop.asset_path)!=key or (Skyline.drawable(key)!=null)==original:
				printerr("FAIL ISO route ",key)
				quit(1)
				return
		if key=="player_garage":
			prop.kind="garage"
			prop.poi="Laurel Motor House"
		item.prop_list.clear()
		item.prop_list.append(prop)
		var span:=maxf(float(spec[0]),float(spec[1]))*20.0
		item.scale=Vector2.ONE*(312.0/maxf(56.0,span))
		item.queue_redraw()
		await process_frame
		await RenderingServer.frame_post_draw
		var frame:=viewport.get_texture().get_image()
		var bounds:=frame.get_used_rect()
		if not bounds.has_area():
			printerr("FAIL empty original ",key)
			quit(1)
			return
		var payload:=Marshalls.raw_to_base64(frame.get_region(bounds).save_webp_to_buffer(true,.94))
		for i in range(0,payload.length(),4096):
			print("NATURE draw-",key," ",payload.substr(i,4096))
	print("SOURCE DRAW PASS ",samples.size())
	quit()

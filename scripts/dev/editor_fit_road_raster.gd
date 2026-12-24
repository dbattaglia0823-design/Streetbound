extends Node
## Whole-source road art only, using the same native paint functions as the
## live canvases. Absolute Z and sibling ordering are preserved per band.
const Planner=preload("res://scripts/dev/editor_draft_scenery_cache.gd")
var entries:Array[Dictionary]=[]
var key:Array=[]
var generation:=0
var ready_cache:=false
var pending:=false
var density:=0.0
var builds:=0
var failed:=false
var failed_required:=0.0

func has_attempt(requested_key:Array,required:float)->bool:
	return key==requested_key and ((failed and is_equal_approx(required,failed_required)) or ((pending or ready_cache) and density>=required))

func invalidate()->void:
	generation+=1;ready_cache=false;pending=false;failed=false;failed_required=0.0
	for entry in entries:
		for source in entry.sources:
			if is_instance_valid(source.node):source.node.visibility_layer=source.mask
		if is_instance_valid(entry.sprite):entry.sprite.hide();entry.sprite.queue_free()
		if is_instance_valid(entry.viewport):entry.viewport.queue_free()
	entries.clear();key=[];density=0.0

func _exit_tree()->void:
	invalidate()

func configure(owner_canvas:Node2D,bands:Dictionary,requested_key:Array,region:Rect2,required:float)->void:
	if has_attempt(requested_key,required):return
	invalidate()
	var plan:=Planner.plan_capture(region,required,bands.size())
	if plan.is_empty():
		key=requested_key.duplicate(true);failed=true;failed_required=required
		return
	# Check every source is a live sibling. Never mask an unrelated
	# canvas or group across the interleaving of other scene children.
	for band in bands:
		for source in bands[band]:
			if not is_instance_valid(source.node) or source.node.get_parent()!=owner_canvas or source.node.z_index!=int(band) or source.node.visibility_layer==0:
				key=requested_key.duplicate(true);failed=true;failed_required=required
				return
	key=requested_key.duplicate(true);density=float(plan.density);pending=true;builds+=1
	var token:=generation
	var raster:Vector2i=plan.raster;var capture:Rect2=plan.region
	for band in bands:
		var viewport:=SubViewport.new()
		viewport.disable_3d=true;viewport.transparent_bg=true;viewport.gui_disable_input=true
		viewport.world_2d=World2D.new();viewport.size=raster
		viewport.render_target_clear_mode=SubViewport.CLEAR_MODE_ALWAYS
		viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
		add_child(viewport)
		var scale_factor:=Vector2(raster)/capture.size
		var transform:=Transform2D.IDENTITY.scaled(scale_factor)
		transform.origin=-capture.position*scale_factor
		viewport.canvas_transform=transform
		var originals:Array=[]
		var last_index:=-1
		for source in bands[band]:
			var live:Node2D=source.node
			var duplicate:=Node2D.new()
			var callback:Callable=source.paint
			duplicate.draw.connect(func():callback.call(duplicate))
			duplicate.material=live.material
			viewport.add_child(duplicate)
			originals.append({"node":live,"mask":live.visibility_layer})
			last_index=maxi(last_index,live.get_index())
		var sprite:=Sprite2D.new()
		sprite.centered=false;sprite.texture=viewport.get_texture();sprite.position=capture.position
		sprite.scale=capture.size/Vector2(raster);sprite.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
		sprite.z_as_relative=false;sprite.z_index=int(band)
		var material:=CanvasItemMaterial.new();material.blend_mode=CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
		sprite.material=material;sprite.hide();owner_canvas.add_child(sprite)
		owner_canvas.move_child(sprite,last_index+1)
		entries.append({"viewport":viewport,"sprite":sprite,"sources":originals})
	_finish(token)

func _finish(token:int)->void:
	await RenderingServer.frame_post_draw
	if token!=generation or not pending:return
	for entry in entries:
		entry.viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
		entry.sprite.show()
		for source in entry.sources:
			if is_instance_valid(source.node):source.node.visibility_layer=0
	pending=false;ready_cache=true

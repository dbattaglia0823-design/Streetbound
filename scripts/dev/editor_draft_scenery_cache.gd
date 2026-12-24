extends Node2D
## Camera-padded actual draft artwork raster. The authoritative shapes,
## picking, draw-order layers and moving props remain on the editor's native
## canvases. A dirty/undersampled/new region falls back to those live canvases
## until every ordered static texture has actually rendered.
const Artwork=preload("res://scripts/world/coast_scenery.gd")
const MAX_DIMENSION:=4096
const MAX_LAYERS:=6
const MAX_TEXELS:=12*1024*1024
const PAD_SCREEN_PX:=160.0
const CAPTURE_IDLE_MSEC:=120
const SPARE_ZOOM_DENSITY:=1.2
var original:Node2D
var original_mask:int=1
var cache_region:=Rect2()
var density:=0.0
var entries:Array[Dictionary]=[]
var generation:=0
var pending:=false
var cache_ready:=false
var builds:=0
var hits:=0
var last_build_ms:=0.0
var capture_prop_count:=0
var source_prop_count:=0
var _build_started:=0
var _request_view:=Rect2()
var _request_zoom:=0.0
var _request_since:=0

func _ready()->void:
	name="DraftSceneryRasterCache"
	process_mode=Node.PROCESS_MODE_ALWAYS

func invalidate()->void:
	generation+=1;pending=false;cache_ready=false
	if is_instance_valid(original):original.visibility_layer=original_mask
	for entry in entries:
		entry.sprite.hide()
		entry.viewport.queue_free()
		entry.sprite.queue_free()
	entries.clear()
	cache_region=Rect2();density=0.0
	original=null

func _exit_tree()->void:
	if is_instance_valid(original):original.visibility_layer=original_mask

static func plan_capture(view:Rect2,required:float,layer_count:int)->Dictionary:
	if layer_count<1 or layer_count>MAX_LAYERS or not view.has_area() or required<=0.0:return {}
	# Anchor the capture at the current display region and keep enough
	# density for the next typical zoom step. Display-density fallback
	# remains sharp; never undersample the active zoom.
	var target:=required*SPARE_ZOOM_DENSITY
	var raster:=Vector2i.ZERO
	var region:=Rect2()
	# First try sufficient extra density for a common 1.13× scroll step.
	# Budget overflow falls back to the current true display density.
	for candidate in [target,required]:
		var view_pixels:=Vector2i((view.size*candidate).ceil())
		var pad:=int(PAD_SCREEN_PX)
		while pad>=0:
			raster=view_pixels+Vector2i.ONE*2*pad
			if raster.x<=MAX_DIMENSION and raster.y<=MAX_DIMENSION and raster.x*raster.y*layer_count<=MAX_TEXELS:
				region=Rect2(view.position-Vector2.ONE*pad/candidate,Vector2(raster)/candidate)
				break
			if pad==0:break
			pad=maxi(0,pad-32)
		if region.has_area():break
	if not region.has_area():return {}
	return {"region":region,"raster":raster,"density":minf(float(raster.x)/region.size.x,float(raster.y)/region.size.y)}

## Exact, conservative bounds only for known simple source ink. Keep
## unfamiliar/textured art, lots, forecourts and special signs unconditionally.
## This only reduces the offscreen raster capture list, never source selection,
## visible geometry or collision registration.
static func prop_may_render_in(prop:Dictionary,region:Rect2,origin_m:Vector2=Vector2.ZERO)->bool:
	var raw:Array=prop.get("p",[])
	if raw.size()!=2:return true
	var center:Vector2=(Vector2(float(raw[0]),float(raw[1]))-origin_m)*20.0
	var kind:String=str(prop.get("kind",""))
	if kind in ["tree","pine","palm","lamp"] and not prop.has("asset_path") and not prop.has("poi") and not prop.has("downtown_pilot_style"):
		var size:Array=prop.get("size",[])
		if size.size()!=2:return true
		# Nominal sprite quad or original procedural canopy/light. More than
		# the full diagonal plus 64px covers all branches, shadows and fixed
		# lamp fixtures even at tiny authored asset sizes.
		var reach:=Vector2(float(size[0]),float(size[1])).length()*20.0+64.0
		return region.grow(reach).has_point(center)
	if kind in ["sidewalk","guardrail"]:
		var key:String="sidewalk" if kind=="sidewalk" else "guardrail"
		var raw_points:Array=prop.get(key+"_points",[])
		var axes:Array=prop.get(key+"_scale",[1.0,1.0])
		if raw_points.size()<2 or axes.size()!=2:return true
		var scale_axes:=Vector2(float(axes[0]),float(axes[1]))
		var angle:=float(prop.get("angle",0.0))
		var bounds:=Rect2(center,Vector2.ZERO)
		for raw_point in raw_points:
			if not raw_point is Array or raw_point.size()!=2:return true
			var point:Vector2=(Vector2(float(raw_point[0]),float(raw_point[1]))*20.0*scale_axes).rotated(angle)+center
			bounds=bounds.expand(point)
		# Actual path stroke/radii, including scaled rounded pavement tips,
		# guardrail posts, edge line and antialiasing. Full width (not half)
		# plus margin is intentionally conservative.
		var width:float=float(prop.get(key+"_width",3.0 if key=="sidewalk" else .65))
		var margin:float=(absf(width)*20.0*1.12+32.0)*maxf(1.0,maxf(absf(scale_axes.x),absf(scale_axes.y)))
		return region.intersects(bounds.grow(margin),true)
	return true

static func capture_props(props:Array[Dictionary],region:Rect2,origin_m:Vector2)->Array[Dictionary]:
	var captured:Array[Dictionary]=[]
	for prop in props:
		if prop_may_render_in(prop,region,origin_m):captured.append(prop)
	return captured

func configure(source:Node2D,batches:Array[Node2D],view:Rect2,zoom:float,display_scale:float,enabled:bool)->void:
	if not enabled or not is_instance_valid(source) or not source.is_visible_in_tree() or DisplayServer.get_name()=="headless":
		if is_instance_valid(original) or not entries.is_empty():invalidate()
		return
	# Source may be hidden by a renderer visibility mask, not by the user's
	# layer visibility property. Do not hide or alter the editable data.
	var required:float=zoom*maxf(1.0,display_scale)
	if original==source and cache_region.encloses(view) and density+0.000001>=required:
		if cache_ready:
			hits+=1
			source.visibility_layer=0
		return
	invalidate()
	# Only allocate after navigation settles when the previous padded view
	# no longer covers the window. Pointer moves within a stable camera
	# still reuse cached scenery, including while a prop is dragged.
	if view!=_request_view or required!=_request_zoom:
		_request_view=view;_request_zoom=required;_request_since=Time.get_ticks_msec()
		return
	if Time.get_ticks_msec()-_request_since<CAPTURE_IDLE_MSEC:return
	var cameras:Array[Node2D]=[source]
	for batch in batches:
		if is_instance_valid(batch) and not batch.prop_list.is_empty():cameras.append(batch)
	if cameras.size()>MAX_LAYERS or not view.has_area() or required<=.0:return
	var planned:=plan_capture(view,required,cameras.size())
	if planned.is_empty():return
	var region:Rect2=planned.region
	var raster:Vector2i=planned.raster
	cache_region=region
	density=minf(float(raster.x)/region.size.x,float(raster.y)/region.size.y)
	original=source;original_mask=source.visibility_layer
	pending=true;builds+=1;_build_started=Time.get_ticks_usec()
	capture_prop_count=0;source_prop_count=0
	var token:=generation
	for live in cameras:
		var viewport:=SubViewport.new()
		viewport.disable_3d=true;viewport.transparent_bg=true;viewport.gui_disable_input=true
		viewport.world_2d=World2D.new()
		viewport.size=raster
		viewport.render_target_clear_mode=SubViewport.CLEAR_MODE_ALWAYS
		viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
		add_child(viewport)
		var scale_factor:=Vector2(raster)/region.size
		var tr:=Transform2D.IDENTITY.scaled(scale_factor)
		tr.origin=-region.position*scale_factor
		viewport.canvas_transform=tr
		var copy:=Node2D.new();copy.set_script(Artwork)
		copy.origin_m=live.origin_m
		copy.prop_list=capture_props(live.prop_list,region,live.origin_m)
		source_prop_count+=live.prop_list.size();capture_prop_count+=copy.prop_list.size()
		copy.filter_default_draw_order=live.filter_default_draw_order
		copy.ignore_editor_mask=live.ignore_editor_mask
		copy.suppressed_preview_id=live.suppressed_preview_id
		viewport.add_child(copy)
		copy.material=live.material
		var sprite:=Sprite2D.new()
		sprite.centered=false;sprite.texture=viewport.get_texture();sprite.position=region.position
		sprite.scale=region.size/Vector2(raster)
		sprite.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
		sprite.z_as_relative=false;sprite.z_index=live.z_index
		var mat:=CanvasItemMaterial.new();mat.blend_mode=CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
		sprite.material=mat
		sprite.hide();add_child(sprite)
		entries.append({"viewport":viewport,"sprite":sprite})
	_finish_capture(token)

func _finish_capture(token:int)->void:
	await RenderingServer.frame_post_draw
	if token!=generation or not is_instance_valid(original):return
	if not original.is_visible_in_tree():invalidate();return
	for entry in entries:
		entry.viewport.render_target_update_mode=SubViewport.UPDATE_DISABLED
		entry.sprite.show()
	pending=false;cache_ready=true
	last_build_ms=float(Time.get_ticks_usec()-_build_started)/1000.0
	original.visibility_layer=0

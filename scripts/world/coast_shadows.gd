extends Node2D
## One cached shadow canvas per streamed chunk, sampled sun direction.
## Procedural buildings, trees and gardens cast depth as well as atlas sprites.
const Art = preload("res://scripts/world/coast_art.gd")
const Scenery = preload("res://scripts/world/coast_scenery.gd")
const DowntownPilot = preload("res://scripts/world/downtown_block_pilot.gd")
const Finish = preload("res://scripts/visual/motor_finish.gd")
var prop_list: Array[Dictionary] = []
var origin_m := Vector2.ZERO

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

var _last_sun:=Vector2.ZERO
var _last_night:=-1.0
func refresh_sun() -> void:
	if _last_sun.distance_squared_to(Finish.sun)>.0025 or absf(_last_night-Finish.night)>.08:
		queue_redraw()

func _draw() -> void:
	_last_sun=Finish.sun
	_last_night=Finish.night
	var daylight:=1.0-clampf(Finish.night,0.0,1.0)
	# One detailed cast silhouette plus a soft contact field.
	# Fade the directional sun cast away at night, retaining contact
	# depth. The same cached radial texture as the lamp system avoids
	# GPU readbacks, additional shaders/viewports and extra draw calls.
	var ambient:Texture2D=Finish.texture()
	for prop in prop_list:
		if Scenery.editor_hidden.has(Scenery.editor_key(prop)):
			continue
		var kind: String = str(prop.kind)
		if kind in ["lot","forecourt","field","start_line","finish_line"]:
			continue
		var size := Vector2(float(prop.size[0]),float(prop.size[1])) * 20.0
		var center := (Vector2(float(prop.p[0]),float(prop.p[1]))-origin_m) * 20.0
		var vegetation := kind in ["tree","pine","palm","bush","garden","planter","island"]
		var structural := kind in ["house","coastal_house","lodge","building","shop",
			"warehouse","garage","workshop","showroom","fuel","cafe",
			"office","hotel","road_prop","industrial_prop"]
		if not (vegetation or structural or kind == "rock" or kind == "parked_car"):
			continue
		# Use the shorter axis so rotating a long fence or trailer cannot
		# accidentally give it a tower-sized shadow.
		var span:=minf(size.x,size.y)
		var rise:=minf(span*.48,56.0) if vegetation else minf(span*.28,86.0)
		if kind in ["road_prop","industrial_prop"]:rise=minf(span*.52,31.0)
		var projection := Finish.sun*rise
		var angle := float(prop.angle)
		# Keep projected building silhouettes consistent with the custom art.
		# Otherwise the old workshop atlas casts a mismatched shadow beside
		# the new office/hotel/retail roofs in the selected block.
		var artwork: Texture2D = DowntownPilot.sprite(
			int(prop.downtown_pilot_style)) if prop.has("downtown_pilot_style") else \
			Art.sprite_for_prop(prop)
		if prop.has("asset_path"):artwork=Art.project_sprite(str(prop.asset_path),prop.get("asset_region",[]))
		if prop.has("asset_path") and artwork!=null:
			var displayed:=Art.display_sprite(str(prop.asset_path),artwork)
			if displayed!=artwork:
				var fitted:=Art.display_rect(str(prop.asset_path),artwork,displayed,size,kind)
				center+=fitted.get_center().rotated(angle)
				size=fitted.size
				artwork=displayed
		if prop.has("facade_path") and Art.Skyline.displays_facade(str(prop.facade_path)):
			var skin:=Art.project_sprite(str(prop.facade_path))
			if skin!=null:
				var fitted:=preload("res://scripts/dev/building_selection_footprint.gd").selection_rect(artwork,size)
				center+=fitted.get_center().rotated(angle)
				size=fitted.size
				artwork=skin
		var foliage:=Art.foliage_display_sprite(prop,artwork)
		if foliage!=artwork:
			var fitted:=Art.foliage_display_rect(artwork,foliage,size)
			center+=fitted.get_center().rotated(angle)
			size=fitted.size
			artwork=foliage
		var rect:=Rect2(-size*.5,size)
		var soft_margin:=clampf(span*.13,6.0,28.0)
		var ink:=Color(.055,.070,.082,1.0)
		draw_set_transform(center+projection,angle)
		if artwork!=null and daylight>.06:
			# A single restrained cast preserves the actual tree/roof
			# silhouette without the old stacked hard outline bands. A
			# nonexistent sun at deep night does not cast a shadow.
			var opacity:float=(.185 if vegetation else .205)*daylight
			draw_texture_rect(artwork,rect,false,Color(ink,opacity))
		draw_set_transform(center+projection*.08,angle)
		# A feathered ambient contact field replaces both duplicate
		# hard silhouettes. Keep it under the actual sprite footprint.
		draw_texture_rect(ambient,rect.grow(soft_margin*1.15),false,Color(ink,lerpf(.38,.57,daylight)))
	draw_set_transform(Vector2.ZERO)

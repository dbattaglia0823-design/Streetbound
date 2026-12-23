extends Node2D
## One cached shadow canvas per streamed chunk, sampled sun direction.
## Procedural buildings, trees and gardens cast depth as well as atlas sprites.
const Art = preload("res://scripts/world/coast_art.gd")
const Scenery = preload("res://scripts/world/coast_scenery.gd")
const DowntownPilot = preload("res://scripts/world/downtown_block_pilot.gd")
var prop_list: Array[Dictionary] = []
var origin_m := Vector2.ZERO

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

var _last_sun:=Vector2.ZERO
func refresh_sun() -> void:
	if _last_sun.distance_squared_to(preload("res://scripts/visual/motor_finish.gd").sun)>.0025:
		queue_redraw()

func _draw() -> void:
	_last_sun=preload("res://scripts/visual/motor_finish.gd").sun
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
		var projection := preload("res://scripts/visual/motor_finish.gd").sun*rise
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
		draw_set_transform(center+projection,angle)
		if artwork != null:
			# Reuse the loaded silhouette for the sun shadow, penumbra and
			# contact band. Sprite alpha also preserves openings and foliage.
			var rect:=Rect2(-size*.5,size)
			var blur:=clampf(span*.035,1.5,11.0)
			var ink:=Color(.035,.051,.078,.24 if vegetation else .26)
			draw_texture_rect(artwork,rect.grow(blur),false,Color(ink,.085))
			draw_texture_rect(artwork,rect,false,ink)
			draw_set_transform(center+projection*.15,angle)
			draw_texture_rect(artwork,rect.grow(blur*.72),false,Color(ink,.26))
		else:
			# Procedural roofs and planters also cast a shadow. Two very
			# restrained passes provide penumbra without dynamic lighting.
			for softness in [1.10,1.0]:
				var rect := Rect2(-size*.5*softness,size*softness)
				draw_rect(rect,Color(.10,.14,.16,.065 if softness>1.0 else .105),true)
			if vegetation:
				draw_circle(Vector2.ZERO,minf(size.x,size.y)*.44,Color(.12,.18,.14,.11))
	draw_set_transform(Vector2.ZERO)

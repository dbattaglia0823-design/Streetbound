extends RefCounted
## Three small driving shortcuts share one predictable lane. Keep clear of
## the lower-left dashboard, lower-right race entry/status, bottom-center
## Rest button, upper-left status stack, clock, minimap and result receipt.
## Separate CanvasLayers retain their original navigation and modal behavior.

const GARAGE:=0
const UPGRADES:=1
const BUILDER:=2
const EDGE:=8.0
const HEIGHT:=32.0
const SPACING:=6.0
const SLOT_COUNT:=3.0
const DASH_WIDTH:=438.0
const DASH_HEIGHT:=197.0
const RIGHT_RACE_WIDTH:=342.0
const RIGHT_RACE_MARGIN:=18.0
const REST_TOP:=84.0

static func rect_for(viewport:Vector2,slot:int)->Rect2:
	var dash_factor:=maxf(.05,minf(1.0,minf((viewport.x-32.0)/DASH_WIDTH,(viewport.y-28.0)/DASH_HEIGHT)))
	var left:=16.0+DASH_WIDTH*dash_factor+EDGE
	var right:=viewport.x-minf(RIGHT_RACE_WIDTH,maxf(170.0,viewport.x-36.0))-RIGHT_RACE_MARGIN-EDGE
	var gap:=right-left
	var bottom:=viewport.y-REST_TOP-EDGE
	if gap>=456.0:
		var w:=minf(164.0,(gap-(SLOT_COUNT-1.0)*SPACING)/SLOT_COUNT)
		var total:=SLOT_COUNT*w+(SLOT_COUNT-1.0)*SPACING
		var start:=left+(gap-total)*.5
		return Rect2(start+slot*(w+SPACING),bottom-HEIGHT,w,HEIGHT)
	var total_height:=SLOT_COUNT*HEIGHT+(SLOT_COUNT-1.0)*SPACING
	# At 960×600, the 130px gap between the dashboard and race status
	# fits an accessible vertical stack without covering either card.
	if gap>=126.0:
		var w:=minf(160.0,gap)
		return Rect2(left+(gap-w)*.5,bottom-total_height+slot*(HEIGHT+SPACING),w,HEIGHT)
	# Extremely narrow logical windows: place above the dashboard and
	# between the left status stack and right race start card. The normal
	# 960/1440/2048 layouts use the safer bottom lane above.
	var status_width:=320.0*minf(1.0,maxf(.35,(viewport.x-32.0)/750.0))
	var safe_left:=16.0+status_width+EDGE
	var compact_scale:=maxf(.65,minf(minf(1.0,viewport.x/1200.0),viewport.y/775.0))
	var safe_right:=viewport.x-338.0*compact_scale-RIGHT_RACE_MARGIN-EDGE
	var compact_width:=maxf(80.0,minf(160.0,safe_right-safe_left))
	var x:=clampf((safe_left+safe_right-compact_width)*.5,EDGE,maxf(EDGE,viewport.x-compact_width-EDGE))
	var y:=maxf(44.0,viewport.y-DASH_HEIGHT*dash_factor-12.0-EDGE-total_height)
	return Rect2(x,y+slot*(HEIGHT+SPACING),compact_width,HEIGHT)

static func place(button:Button,viewport:Vector2,slot:int)->void:
	if not is_instance_valid(button):return
	var rect:=rect_for(viewport,slot)
	button.set_anchors_preset(Control.PRESET_TOP_LEFT)
	button.clip_text=true
	button.add_theme_font_size_override("font_size",14 if rect.size.x>=150.0 else 12)
	button.custom_minimum_size=rect.size
	button.position=rect.position
	button.size=rect.size

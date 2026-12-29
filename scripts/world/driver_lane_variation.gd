extends RefCounted
## Stable personality for normal drivers, bounded inside their allocated lane.
## Variation is expressed in physical lane stations, not a per-frame random
## steer. Junction/grade/transition paths remain the authored center path.
const PPM:=20.0
const MAX_OFFSET_M:=.78
const TAPER_PX:=23.0*PPM
const ROAD_KINDS:=["local","arterial","highway","rural","mountain"]

static func profile(serial:int)->Dictionary:
	var slot:=posmod(serial,7)
	return {"bias_m":[-.48,.28,.53,-.20,.02,-.54,.38][slot],
		"wander_m":.15+.035*float(posmod(serial*3,4)),
		"phase":float(posmod(serial*37,101))/101.0*TAU,
		"wavelength_m":98.0+float(posmod(serial*29,85)),
		"pace":.965+.007*float(posmod(serial*5,6))}

static func offset_px(edge:Dictionary,station_px:float,lane_width_m:float,half_body_px:float,style:Dictionary,gain:float=1.0)->float:
	if style.is_empty() or gain<=0.0 or bool(edge.get("connector",true)) or bool(edge.get("grade_road",false)):return 0.0
	if str(edge.get("kind","")) not in ROAD_KINDS:return 0.0
	# Leave the whole physical body plus a 0.55m safety margin inside its
	# directional lane. Even wide trucks must not ride the dividing line.
	var room_px:=maxf(0.0,lane_width_m*PPM*.5-half_body_px-.55*PPM)
	if room_px<=0.0:return 0.0
	var length:=float(edge.length_px)
	var taper:=smoothstep(0.0,TAPER_PX,minf(station_px,length-station_px))
	var offset:=float(style.bias_m)+float(style.wander_m)*sin(float(style.phase)+station_px/(float(style.wavelength_m)*PPM)*TAU)
	return clampf(offset*PPM,-minf(room_px,MAX_OFFSET_M*PPM),minf(room_px,MAX_OFFSET_M*PPM))*taper*clampf(gain,0.0,1.0)

static func apply(sample:Dictionary,edge:Dictionary,station_px:float,lane_width_m:float,half_body_px:float,style:Dictionary,gain:float=1.0,with_tangent:bool=true)->Dictionary:
	# This hot path samples many future traffic stations every physics
	# second. Evaluate the same bounded curve once; its analytic derivative
	# replaces two additional full style/road/phase evaluations.
	if style.is_empty() or gain<=0.0 or bool(edge.get("connector",true)) or bool(edge.get("grade_road",false)) or str(edge.get("kind","")) not in ROAD_KINDS:return sample
	var limit:=minf(MAX_OFFSET_M*PPM,maxf(0.0,lane_width_m*PPM*.5-half_body_px-.55*PPM))
	if limit<=0.0:return sample
	var length:=float(edge.length_px)
	var distance:=minf(station_px,length-station_px)
	if distance<=0.0:return sample
	var x:=clampf(distance/TAPER_PX,0.0,1.0)
	var taper:=x*x*(3.0-2.0*x)
	var angular:=TAU/(float(style.wavelength_m)*PPM)
	var phase:=float(style.phase)+station_px*angular
	var amplitude:=float(style.wander_m)*PPM
	var raw:=float(style.bias_m)*PPM+amplitude*sin(phase)
	var bounded:=clampf(raw,-limit,limit)
	var strength:=clampf(gain,0.0,1.0)
	var offset:=bounded*taper*strength
	if absf(offset)<.001:return sample
	var tangent:Vector2=sample.tangent
	var side:=Vector2(-tangent.y,tangent.x)
	sample.position=Vector2(sample.position)+side*offset
	if with_tangent:
		var slope:=amplitude*cos(phase)*angular if absf(raw)<limit else 0.0
		var taper_slope:=6.0*x*(1.0-x)/TAPER_PX*(1.0 if station_px<length*.5 else -1.0)
		slope=(slope*taper+bounded*taper_slope)*strength
		sample.tangent=(tangent+side*slope).normalized()
		sample.angle=Vector2(sample.tangent).angle()+PI*.5
	return sample

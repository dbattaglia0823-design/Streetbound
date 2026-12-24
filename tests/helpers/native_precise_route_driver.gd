extends "res://scripts/world/race_ai_driver.gd"
## QA-only human-like low-speed lane following for tight property entrances
## and at-grade intersections. Uses exactly the normal vehicle command input;
## no changes to the vehicle pose, velocity, physics or world collision.
var park_stop:=false
func _physics_process(_dt:float)->void:
	if not active or not is_instance_valid(car) or route.size()<2:return
	var speed:=car.linear_velocity.length()
	var station:=_nearest_station(car.global_position)
	last_station_px=station if _projection_reset else maxf(last_station_px,station)
	_projection_initialized=true
	var ahead:=clampf(2.0+speed*.25,2.0,4.0)
	var target:=_point_at(station+ahead*PPM)
	var bearing:=target-car.global_position
	if bearing.length_squared()<1.0:car.command=Vector4.ZERO;return
	var heading:=wrapf(bearing.angle()-Vector2.UP.rotated(car.rotation).angle(),-PI,PI)
	var steer:=clampf(heading*3.2,-1.0,1.0)
	var desired:=minf(cruise_speed_mps,_corner_speed(station))
	desired=minf(desired,lerpf(2.8,cruise_speed_mps,clampf(1.0-absf(heading)/1.3,0.0,1.0)))
	if park_stop:
		var remaining:=maxf(0.0,(stations[-1]-station)/PPM)
		desired=minf(desired,maxf(.32,sqrt(2.5*remaining)))
		if remaining<.04 and bearing.length()<PPM*.18:car.command=Vector4(0,1,steer,0);return
	var throttle:=throttle_limit*clampf((desired-speed)/2.0,0.0,1.0)
	var brake:=clampf((speed-desired)/3.0,0.0,1.0)
	car.command=Vector4(throttle,brake,steer,0.0)

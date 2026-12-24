extends RefCounted
## Rated crank torque/power already include net full-boost output (including
## the compressor drive cost for a supercharger). This is a transient
## manifold pressure model, never an additional output multiplier over 1.
static func kind(config:VehicleConfig)->String:
	if config.boost_max_psi<=.05:return "none"
	if config.boost_type in ["turbo","supercharger"]:return config.boost_type
	# Legacy standalone resources and fixtures set only boost_max_psi.
	return "supercharger" if config.audio_induction=="supercharger" else "turbo"

static func target_psi(config:VehicleConfig,rpm:float,load:float,cut:bool=false)->float:
	if cut or not is_finite(rpm) or not is_finite(load) or kind(config)=="none":return 0.0
	var pressure_start:=config.idle_rpm+300.0
	var pressure_full:=maxf(pressure_start+500.0,config.redline_rpm*.65)
	var spool:=smoothstep(pressure_start,pressure_full,rpm)
	if kind(config)=="supercharger":
		# Positive displacement blower is belt-driven. At loaded low RPM
		# it supplies charge before exhaust flow could spool a turbo.
		var loaded_start:=config.idle_rpm+100.0
		var loaded_full:=maxf(loaded_start+450.0,config.redline_rpm*.33)
		spool=.28+.72*smoothstep(loaded_start,loaded_full,rpm)
	return maxf(config.boost_max_psi,0.0)*clampf(load,0.0,1.0)*spool

static func step_pressure(config:VehicleConfig,current:float,rpm:float,load:float,dt:float,cut:bool=false)->float:
	if kind(config)=="none":return 0.0
	var target:=target_psi(config,rpm,load,cut)
	var blower:=kind(config)=="supercharger"
	var response:=12.0 if blower and target<current else 7.0 if target<current else 1.0/maxf(config.boost_spool_seconds,.10)
	return clampf(lerpf(current,target,1.0-exp(-response*maxf(dt,0.0))),0.0,config.boost_max_psi)

static func torque_fraction(config:VehicleConfig,psi:float)->float:
	if kind(config)=="none":return 1.0
	# Preserve existing turbo calibration. The installed net power/torque
	# accounts for the blower's mechanical cost; do not subtract it twice.
	var share:=clampf(.15+(config.boost_max_psi-17.0)*.005,.065,.20)
	return lerpf(1.0-share,1.0,clampf(psi/maxf(config.boost_max_psi,.05),0.0,1.0))

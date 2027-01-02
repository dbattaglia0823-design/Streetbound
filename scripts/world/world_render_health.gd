extends RefCounted
## Read-only archive-to-chunk contract. Never rebuilds or substitutes map data.
const Rails=preload("res://scripts/world/guardrail_geometry.gd")

static func audit(data: Dictionary) -> Dictionary:
	var report := {"compatible":false,"status":"ARCHIVE DATA MISSING","errors":[],"expected":{}}
	var errors: Array = report.errors
	if data.get("format","")!="streetbound.streamed-world" or int(data.get("version",0))!=1:
		errors.append("Unsupported archive format/version")
	if data.get("units","")!="metres" or float(data.get("pixels_per_metre",0))!=20:
		errors.append("Expected metres and 20 pixels/metre")
	if float(data.get("chunk_size",0))<=0: errors.append("Invalid chunk size")
	for key in ["roads","segments","props","chunks","spawn","junctions","walls","terrain","surface_index"]:
		if not data.has(key): errors.append("Missing archive field: "+key)
	if not errors.is_empty():
		report.status="INCOMPATIBLE ARCHIVE"
		return report
	# A custom Test Drive can intentionally start on blank terrain. Production
	# Legacy unmarked archives still require populated geometry; both use the same chunks.
	var custom: bool=bool(data.get("editor_custom_test_drive",false)) or bool(data.get("editor_published_world",false))
	if (data.roads.is_empty() or data.segments.is_empty() or data.props.is_empty()) and not custom:
		errors.append("Source road/scenery arrays are empty")
		return report
	if custom and (data.roads.is_empty()!=data.segments.is_empty()):
		errors.append("Custom roads and sampled segments disagree")
		return report
	var size := float(data.chunk_size)
	for key in data.chunks:
		var raw: PackedStringArray = str(key).split(",")
		if raw.size()!=2 or not raw[0].is_valid_int() or not raw[1].is_valid_int():
			errors.append("Invalid chunk key: "+str(key))
			continue
		for field in ["segments","props","junctions","walls","relief","rails"]:
			var source: String = {"relief":"relief_faces","rails":"mountain_rails"}.get(field,field)
			for index in data.chunks[key].get(field,[]):
				if int(index)<0 or int(index)>=data.get(source,[]).size():
					errors.append("Invalid %s index in chunk %s"%[field,key])
	# Check independent source coordinates, not just assignment totals. A
	# nonempty archive can still have all its content assigned to wrong keys.
	for field in ["segments","props"]:
		for index in data[field].size():
			var item: Dictionary = data[field][index]
			var p: Vector2
			if field=="props":
				if item.has("guardrail_layers") and (str(item.get("kind",""))!="guardrail" or not Rails.valid_layers(item.guardrail_layers)):
					errors.append("Prop %d has invalid guardrail layers"%index)
				if item.has("guardrail_art_layer") and (str(item.get("kind",""))!="guardrail" or not Rails.valid_art_layer(item.get("guardrail_layers"),item.guardrail_art_layer)):
					errors.append("Prop %d has invalid guardrail artwork layer"%index)
				p=Vector2(float(item.p[0]),float(item.p[1]))
			else: p=(Vector2(float(item.a[0]),float(item.a[1]))+Vector2(float(item.b[0]),float(item.b[1])))*.5
			var cell := Vector2i((p/size).floor())
			var key := "%d,%d"%[cell.x,cell.y]
			if not report.expected.has(key): report.expected[key]={"segments":0,"props":0}
			report.expected[key][field]+=1
			var assigned: Array = data.chunks.get(key,{}).get(field,[])
			if not assigned.has(float(index)) and not assigned.has(index):
				if errors.size()<20: errors.append("Missing %s assignment %d in %s"%[field,index,key])
	report.compatible=errors.is_empty()
	report.status="COMPATIBLE v1 / metres / 20 px/m" if errors.is_empty() else "CHUNK ASSIGNMENT ERROR"
	return report

static func snapshot(world: Node2D) -> Dictionary:
	var out := {"segments":0,"props":0,"batches":0,"road_nodes":0,"scenery_nodes":0,
		"visible_batches":0,"visible_props":0,"render_failures":0,
		"visible_road_nodes":0,"visible_scenery_nodes":0,"warming_road_nodes":0,"warming_scenery_nodes":0,"grade_hidden_scenery_nodes":0,"empty":0,"unexpected_empty":0,
		"failed":world.failed_chunks.size(),"status":"READY"}
	for chunk in world.chunks.values():
		if not chunk.stream_active: continue
		out.segments+=chunk.content.get("segments",[]).size()
		out.props+=chunk.content.get("props",[]).size()
		out.batches+=chunk.road_batches.size()
		if chunk.road_batches.is_empty() and chunk.prop_list.is_empty(): out.empty+=1
		if (not chunk.content.get("segments",[]).is_empty() and chunk.road_batches.is_empty()) or (not chunk.content.get("props",[]).is_empty() and chunk.prop_list.is_empty()):
			out.unexpected_empty+=1
		var rendered_batches: Array=[]
		var rendered_props: Array=[]
		var warming_batches: Array=[]
		var warming_props: Array=[]
		var grade_hidden_props:Array=[]
		# Count deliberate offscreen staging separately; it is not a missing
		# renderer or a hidden active road in the current camera's view.
		var safe_warm:bool=chunk.has_pending_visual_warmup() and chunk.offscreen_visual_safe()
		# Do not traverse private partition children: their parent owns the
		# entire batch. The explicitly layered stage-4 roads own complete
		# road rendering, while ordinary roads use stage 1 for pavement.
		# Clip Controls own authored sidewalk, guardrail and parking pieces;
		# count their real scenery child once, never the clipping wrapper.
		var canvases: Array=chunk.get_children()
		for child in chunk.get_children():
			if child is Control:
				for clipped in child.get_children():
					if clipped.get_script()==preload("res://scripts/world/coast_scenery.gd"):canvases.append(clipped)
		for child in canvases:
			var staged:bool=safe_warm and child is CanvasItem and (chunk._visual_warm_pending.has(child) or (child.get_parent() is CanvasItem and chunk._visual_warm_pending.has(child.get_parent())))
			if child.get_script()==preload("res://scripts/world/coast_roads.gd"):
				out.road_nodes+=1
				if child.is_visible_in_tree():
					out.visible_road_nodes+=1
					if child.render_stage in [1,4]:
						for batch in child.road_batches:
							if not rendered_batches.has(batch):rendered_batches.append(batch)
				elif staged:
					out.warming_road_nodes+=1
					if child.render_stage in [1,4]:warming_batches.append_array(child.road_batches)
			elif child.get_script()==preload("res://scripts/world/coast_scenery.gd"):
				out.scenery_nodes+=1
				if child.is_visible_in_tree():
					out.visible_scenery_nodes+=1
					for prop in child.prop_list:
						if not rendered_props.has(prop):rendered_props.append(prop)
				elif staged:
					out.warming_scenery_nodes+=1
					warming_props.append_array(child.prop_list)
				elif child in chunk.graded_scenery and not chunk.scenery_layer_visible(int(child.get_meta("road_layer")),int(world.viewed_road_layer)):
					out.grade_hidden_scenery_nodes+=1
					grade_hidden_props.append_array(child.prop_list)
		out.visible_batches+=rendered_batches.size()
		out.visible_props+=rendered_props.size()
		var missing_batch: bool=chunk.road_batches.any(func(batch):return not rendered_batches.has(batch) and not warming_batches.has(batch))
		var missing_prop: bool=chunk.prop_list.any(func(prop):return not rendered_props.has(prop) and not warming_props.has(prop) and not grade_hidden_props.has(prop))
		if chunk.visible and (missing_batch or missing_prop):out.render_failures+=1
	if not world.archive_audit.get("compatible",false): out.status=world.archive_audit.get("status","ARCHIVE DATA MISSING")
	elif not world.initialization_complete: out.status="WORLD INITIALIZATION FAILED"
	elif out.failed>0 or out.unexpected_empty>0: out.status="CHUNK CONSTRUCTION FAILED"
	elif (out.segments>0 and out.road_nodes==0) or (out.props>0 and out.scenery_nodes==0): out.status="RENDER NODES MISSING"
	elif out.road_nodes!=out.visible_road_nodes+out.warming_road_nodes or out.scenery_nodes!=out.visible_scenery_nodes+out.warming_scenery_nodes+out.grade_hidden_scenery_nodes: out.status="RENDER LAYERS HIDDEN"
	elif out.render_failures>0: out.status="RENDER CONTENT MISSING"
	elif out.segments==0 and out.props==0: out.status="TERRAIN-ONLY AREA"
	return out

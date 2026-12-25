extends SceneTree
## Actual streamed native batches, signed grade bands and collision shape proof.
const Scenery=preload("res://scripts/world/coast_scenery.gd")
const Art=preload("res://scripts/world/coast_art.gd")
const Chunk=preload("res://scripts/world/coast_chunk.gd")
const Elevation=preload("res://scripts/world/road_elevation.gd")
const Traffic=preload("res://scripts/world/traffic_car.gd")
const Pub=preload("res://scripts/world/world_publication.gd")
const PPM:=20.0
var failures:=0
class FixtureWorld extends MorrowCoast:
	var fixture:Dictionary
	func _ready()->void:
		_initialize_archive(fixture,true,false)
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,detail:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,detail]);if not ok:failures+=1
func frames(n:int)->void:
	for i in n:await process_frame
	await physics_frame
func effective_z(node:CanvasItem)->int:
	var z:=node.z_index
	var ancestor:=node.get_parent()
	if node.z_as_relative and ancestor is CanvasItem:z+=effective_z(ancestor)
	return z
func visible_alpha_rect(texture:Texture2D)->Rect2:
	var image:=texture.get_image()
	if image==null:return Rect2()
	if image.is_compressed() and image.decompress()!=OK:return Rect2()
	var lo:=image.get_size();var hi:=Vector2i(-1,-1)
	for y in image.get_height():
		for x in image.get_width():
			if image.get_pixel(x,y).a>=31.0/255.0:
				lo=Vector2i(mini(lo.x,x),mini(lo.y,y));hi=Vector2i(maxi(hi.x,x),maxi(hi.y,y))
	if hi.x<lo.x or hi.y<lo.y:return Rect2()
	return Rect2(Vector2(lo)/Vector2(image.get_size()),Vector2(hi-lo+Vector2i.ONE)/Vector2(image.get_size()))


func inspect_foliage_display()->void:
	# New art is never a collision or serialized-asset source. Independently
	# validate the actual imported alpha bounds hard-coded in the draw-only fit.
	var bounds:Dictionary={};var imports_ok:=true
	for i in Art.TOOLKIT_TREES.size():
		var texture:Texture2D=Art.TOOLKIT_TREES[i]
		var measured:=visible_alpha_rect(texture);bounds[texture]=measured
		imports_ok=imports_ok and measured.position.is_equal_approx(Art.TOOLKIT_FOLIAGE_BOUNDS[i].position) and measured.size.is_equal_approx(Art.TOOLKIT_FOLIAGE_BOUNDS[i].size)
	for i in Art.FOLIAGE_DETAIL.size():
		var texture:Texture2D=Art.FOLIAGE_DETAIL[i]
		var measured:=visible_alpha_rect(texture);bounds[texture]=measured
		var image:=texture.get_image()
		imports_ok=imports_ok and image!=null and image.has_mipmaps() and texture.get_size()==Vector2(384,384) and measured.position.is_equal_approx(Art.DETAIL_FOLIAGE_BOUNDS[i].position) and measured.size.is_equal_approx(Art.DETAIL_FOLIAGE_BOUNDS[i].size)
	check("four_original_mipmapped_foliage_textures_match_measured_visible_bounds",imports_ok)
	var counts:Dictionary={};var errors:Array=[]
	var candidate:Dictionary=Pub.resolve_manifest(JSON.parse_string(FileAccess.get_file_as_string("res://worlds/crown-harbor.json")))
	var data:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(str(candidate.archive)))
	for prop in data.props:
		var kind:=str(prop.kind)
		if kind not in ["tree","pine","palm"] or prop.has("asset_path"):continue
		var authored:=Art.sprite_for_prop(prop)
		var displayed:=Art.foliage_display_sprite(prop,authored)
		if not bounds.has(authored) or not bounds.has(displayed) or displayed==authored:
			errors.append([prop.get("authoring_id",""),"route"]);continue
		var size:=Vector2(float(prop.size[0]),float(prop.size[1]))*PPM
		var fit:=Art.foliage_display_rect(authored,displayed,size)
		var prior:Rect2=bounds[authored];var new:Rect2=bounds[displayed]
		var expected:=Rect2(-size*.5+prior.position*size,prior.size*size)
		var actual:=Rect2(fit.position+new.position*fit.size,new.size*fit.size)
		var expected_texture:Texture2D=Art.FOLIAGE_DETAIL[2] if kind=="pine" else (Art.FOLIAGE_DETAIL[3] if kind=="palm" else Art.FOLIAGE_DETAIL[posmod(int(prop.seed),2)])
		if actual.position.distance_to(expected.position)>.001 or actual.size.distance_to(expected.size)>.001 or displayed!=expected_texture or Art.sprite_for_prop(prop)!=authored:
			errors.append([prop.get("authoring_id",""),"extent/source",actual,expected])
		counts[kind]=int(counts.get(kind,0))+1
	check("actual_Crown_implicit_foliage_preserves_every_authored_visible_extent_and_original_source",int(counts.get("tree",0))>0 and int(counts.get("pine",0))>0 and int(counts.get("palm",0))>0 and errors.is_empty(),[counts,errors.slice(0,5)])
	for name in ["OakTree.png","PalmTree.png","Oak.svg","Palm.svg","Pine.svg"]:
		var path:String="Map Building Assets/Nature/"+str(name)
		var explicit:=Art.project_sprite(path)
		check("explicit_original_tree_art_untouched_"+str(name),explicit!=null and Art.foliage_display_sprite({"kind":"tree","asset_path":path},explicit)==explicit)
	var fallback:Texture2D=Art.TOOLKIT_TREES[0]
	check("other_scenery_and_legacy_explicit_route_untouched",Art.foliage_display_sprite({"kind":"planter"},fallback)==fallback and Art.foliage_display_sprite({"kind":"tree","poi":"landmark"},fallback)==fallback)


func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated QA profile required");quit(1);return
	var original_sha:=FileAccess.get_sha256(Pub.MANIFEST)
	inspect_foliage_display()
	var game:Node=load("res://scenes/main.tscn").instantiate();root.add_child(game);await frames(25)
	var world:Node=game.ground;var car:VehicleController2D=game.vehicle
	game.vehicle_ownership.persist_enabled=false;car.set_physics_process(false)
	var traffic:Node=world.get_node("AmbientTraffic");traffic.enabled=false;traffic.clear_traffic()
	var cells:Dictionary={}
	var tree_count:=0
	for prop in world.data.props:
		if not Scenery.is_tree_canopy(prop):continue
		if int(prop.get("editor_draw_order",0))<0:continue
		var at:=Vector2(prop.p[0],prop.p[1])
		var cell:=Vector2i((at/float(world.chunk_m)).floor())
		cells[cell]=true;tree_count+=1
	var seen:Dictionary={};var batches:=0;var defects:Array=[]
	for cell in cells:
		var at:Vector2=(Vector2(cell)+Vector2(.5,.5))*float(world.chunk_m)*PPM
		car.global_position=at;world.stream_at(at)
		if not world.chunks.has(cell):world._build_chunk(cell)
		await frames(4)
		var chunk:Node=world.chunks.get(cell)
		if not is_instance_valid(chunk):defects.append([cell,"chunk missing"]);continue
		var crown:Node=chunk.get_node_or_null("TreeCanopies")
		if not is_instance_valid(crown):continue
		batches+=1
		if effective_z(crown)!=Elevation.SURFACE_CANOPY_Z or effective_z(crown)<=effective_z(car):
			defects.append([cell,"bad actual canopy band",effective_z(crown),effective_z(car)])
		for prop in crown.prop_list:
			var key:=Scenery.editor_key(prop)
			if not Scenery.is_tree_canopy(prop) or not is_instance_valid(chunk.sun_shadows) or not chunk.sun_shadows.prop_list.any(func(p):return Scenery.editor_key(p)==key):
				defects.append([key,"tree/shadow assignment"])
			seen[key]=true
		for child in chunk.get_children():
			if child==crown or child.get_script()!=Scenery:continue
			for prop in child.prop_list:
				if Scenery.is_tree_canopy(prop) and int(prop.get("editor_draw_order",0))>=0:defects.append([Scenery.editor_key(prop),"duplicate ordinary art"])
		for deck in chunk.deck_art:
			if effective_z(deck)<=effective_z(crown):defects.append([cell,"canopy above raised road",effective_z(deck)])
	check("all_actual_world_tree_canopies_batched_once_and_ground_shadows_retained",seen.size()==tree_count and defects.is_empty() and batches<=cells.size(),[seen.size(),tree_count,batches,defects.slice(0,10)])
	check("surface_and_headlight_depth",effective_z(car)==Elevation.SURFACE_VEHICLE_Z and effective_z(car.get_node("RearLights"))<Elevation.SURFACE_CANOPY_Z)
	# Render a genuine local fixture chunk, using the production art and
	# collider builder. All five original individual tree assets are
	# recognized even when a saved map describes them as generic buildings.
	var fixture_cell:=Vector2i(100,100)
	var origin:Vector2=Vector2(fixture_cell)*float(world.chunk_m)
	var candidates:Array[Dictionary]=[]
	for kind in ["tree","pine","palm","drag_tree","bush","rock"]:
		candidates.append({"kind":kind})
	for path in ["OakTree.png","PalmTree.png","Oak.svg","Palm.svg","Pine.svg","Rock.svg","Boulder.png","Bush1.png"]:
		candidates.append({"kind":"building","asset_path":"Map Building Assets/Nature/"+path})
	candidates.append({"kind":"tree","editor_draw_order":-2})
	var indices:Array=[]
	for i in candidates.size():
		var p:Dictionary={"authoring_id":"canopy-qa-%d"%i,"kind":"tree","p":[origin.x+10+float(i)*10,origin.y+30],"size":[8.0,8.0],"radius":.7,"solid":i==0,"angle":0.0,"color":"74966f","seed":i+10}
		p.merge(candidates[i],true);indices.append(world.data.props.size());world.data.props.append(p)
	var test_chunk:Node2D=Chunk.new();test_chunk.z_index=-6
	test_chunk.setup(world,fixture_cell,{"props":indices});world.add_child(test_chunk);test_chunk.set_stream_active(true);await frames(8)
	var crown:Node=test_chunk.get_node_or_null("TreeCanopies")
	var fixture_ids:Array=[]
	if is_instance_valid(crown):
		for prop in crown.prop_list:fixture_ids.append(prop.authoring_id)
	check("all_original_tree_kinds_and_five_authored_tree_paths_only",fixture_ids.size()==8 and ["canopy-qa-0","canopy-qa-1","canopy-qa-2","canopy-qa-6","canopy-qa-7","canopy-qa-8","canopy-qa-9","canopy-qa-10"].all(func(id):return id in fixture_ids),fixture_ids)
	var solid:CollisionShape2D=null
	for child in test_chunk.collider_body.get_children():
		if child is CollisionShape2D and child.get_meta("editor_prop_key","")=="authored:canopy-qa-0":solid=child;break
	check("trunk_same_small_circle_radius",solid!=null and solid.shape is CircleShape2D and is_equal_approx(solid.shape.radius,.7*PPM))
	var centre:=Vector2(origin.x+10,origin.y+30)*PPM
	car.rotation=0.0;car.global_position=centre+Vector2(3.0,6.0)*PPM
	await frames(2)
	var clear_hit:=car.move_and_collide(Vector2(0,-12)*PPM)
	check("actual_car_can_travel_under_crown_overhang",clear_hit==null and absf(car.global_position.y-centre.y+6*PPM)<.01)
	car.global_position=centre+Vector2(0,6)*PPM;await frames(2)
	var trunk_hit:=car.move_and_collide(Vector2(0,-12)*PPM)
	check("actual_car_still_blocked_by_trunk",trunk_hit!=null and trunk_hit.get_collider()==test_chunk.collider_body)
	# The real render-only network vehicle entry method and real traffic
	# elevation path both share the same layer contract (no physics spoof).
	var replica:VehicleController2D=load("res://scenes/vehicle.tscn").instantiate()
	replica.z_index=Elevation.SURFACE_VEHICLE_Z;game.add_child(replica)
	replica.set_physics_process(false);await frames(2)
	var civilian:Node=Traffic.new();game.add_child(civilian);civilian.set_physics_process(false);await frames(2)
	for grade in [0.0,6.0,12.0,-6.0,-12.0,0.0]:
		replica.apply_remote_grade_visual(grade)
		civilian.set_lane_grade(world,-1,grade,false)
		var expected_above:bool=grade!=0.0
		check("signed_remote_and_traffic_grade_"+str(grade),(effective_z(replica)>Elevation.SURFACE_CANOPY_Z)==expected_above and (effective_z(civilian)>Elevation.SURFACE_CANOPY_Z)==expected_above,[effective_z(replica),effective_z(civilian)])
	# Bake fixture is the existing road elevation source used by drive tests.
	# Add only an in-memory tree at the known crossing, then build the actual
	# +1 deck and -1 tunnel drawing passes around it.
	var args:=OS.get_cmdline_user_args()
	if args.size()==1:
		var fixture:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(args[0]))
		var tile_id:=Vector2i((Vector2(500,400)/float(fixture.chunk_size)).floor())
		var tile_key:="%d,%d"%[tile_id.x,tile_id.y]
		var fixture_prop:Dictionary={"authoring_id":"canopy-graded-crossing","kind":"tree","p":[500.,400.],"size":[8.,8.],"radius":.7,"solid":true,"angle":0.0,"color":"74966f","seed":99}
		fixture.chunks[tile_key].props.append(fixture.props.size());fixture.props.append(fixture_prop)
		var graded:=FixtureWorld.new();graded.fixture=fixture;graded.editor_render_only=true;root.add_child(graded)
		graded._build_chunk(tile_id);await frames(6)
		var tile:Node=graded.chunks.get(tile_id)
		var actual_crown:Node=tile.get_node_or_null("TreeCanopies") if is_instance_valid(tile) else null
		var deck_z:Array=[];var tunnel_z:Array=[]
		if is_instance_valid(actual_crown):
			tile.update_grade_visibility(-1,0)
			for deck in tile.deck_art:deck_z.append(effective_z(deck))
			for tunnel in tile.tunnel_art:
				if tunnel.visible:tunnel_z.append(effective_z(tunnel))
		check("actual_raised_deck_and_tunnel_composite_above_ground_tree",is_instance_valid(actual_crown) and not deck_z.is_empty() and not tunnel_z.is_empty() and deck_z.all(func(z):return z>effective_z(actual_crown)) and tunnel_z.all(func(z):return z>effective_z(actual_crown)),[deck_z,tunnel_z])
		graded.queue_free()
	else:check("baked_elevation_fixture_required",false)
	check("real_map_source_selection_unchanged",FileAccess.get_sha256(Pub.MANIFEST)==original_sha)
	print("TREE CANOPY LAYERS: ","PASS" if failures==0 else "FAIL")
	game.queue_free();await frames(3);quit(0 if failures==0 else 1)

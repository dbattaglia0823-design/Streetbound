extends SceneTree
## Real editor palette and production baked native scenery/collider proof.
const Art=preload("res://scripts/world/coast_art.gd")
const Fit=preload("res://scripts/dev/building_selection_footprint.gd")
const Scenery=preload("res://scripts/world/coast_scenery.gd")
const Pub=preload("res://scripts/world/world_publication.gd")
const Edit=preload("res://scripts/dev/native_map_edit_session.gd")
const MANIFEST="res://assets/Map Building Assets/Harbor/Crown Harbor/ART_SOURCE.json"
const PPM:=20.0
class FixtureWorld extends MorrowCoast:
	var fixture:Dictionary
	func _ready()->void:_initialize_archive(fixture,true,false)
var failures:=0
func _initialize()->void:call_deferred("run")
func check(label:String,ok:bool,value:Variant="")->void:
	print("%s %s %s"%["PASS" if ok else "FAIL",label,value]);if not ok:failures+=1
func frames(n:int)->void:
	for i in n:await process_frame
	await physics_frame
func render_ids(node:Node,found:Dictionary)->void:
	if node.get_script()==Scenery:
		for prop in node.prop_list:found[str(prop.get("authoring_id",""))]=true
	for child in node.get_children():render_ids(child,found)
func run()->void:
	var profile:=OS.get_environment("STREETBOUND_QA_PROFILE").simplify_path().to_lower()
	if profile.is_empty() or not OS.get_user_data_dir().simplify_path().to_lower().begins_with(profile+"/"):
		printerr("FAIL isolated QA profile required");quit(1);return
	var args:=OS.get_cmdline_user_args()
	if args.size()!=1:printerr("FAIL baked art fixture required");quit(1);return
	var expected:Array=JSON.parse_string(FileAccess.get_file_as_string(MANIFEST)).assets
	var active_sha:=FileAccess.get_sha256(Pub.MANIFEST)
	var editor:Node=load("res://scenes/world_editor.tscn").instantiate()
	root.add_child(editor);await frames(12)
	var e:Node=editor.native_world_editor
	check("native_picker_contains_all_six_catalog_entries",expected.all(func(item):return e.asset_entries.any(func(entry):return str(entry.get("path",""))==str(item.path))),e.asset_entries.size())
	for item in expected:
		var matches:Array=e.asset_entries.filter(func(row):return str(row.get("path",""))==str(item.path))
		if matches.size()!=1:check("unique_palette_"+str(item.path),false,matches.size());continue
		var entry:Dictionary=matches[0]
		var tex:Texture2D=entry.texture
		check("native_editor_actual_art_"+str(item.path),tex!=null and tex.get_size()==Vector2(item.pixelSize[0],item.pixelSize[1]) and entry.project_id==item.projectId and entry.world_size==item.worldSize and entry.kind==item.type and entry.collision==item.collision)
		var image:Image=tex.get_image()
		if image.is_compressed():image.decompress()
		check("true_transparent_cutout_"+str(item.path),image.get_pixel(0,0).a<=.04 and image.get_pixel(image.get_width()-1,0).a<=.04 and image.get_pixel(0,image.get_height()-1).a<=.04 and image.get_pixel(image.get_width()-1,image.get_height()-1).a<=.04 and image.get_used_rect().has_area())
		var size:=Vector2(item.worldSize[0],item.worldSize[1])
		var id:String=e.authoring.add_project_prop(str(item.path),str(item.type),Vector2(250,200),size,str(item.projectId),[],str(item.collision),str(entry.name))
		var prop:Dictionary=e.authoring.prop_at_id(id)
		check("actual_picker_placement_preserves_base_metres_and_editor_default_"+str(item.path),not id.is_empty() and prop.assetPath==item.path and Vector2(prop.assetSize[0],prop.assetSize[1]).is_equal_approx(size) and prop.assetCollision==item.collision and is_equal_approx(float(prop.scale),Edit.DEFAULT_ASSET_SCALE) and e.gizmos._prop_size(prop).is_equal_approx(size*PPM*Edit.DEFAULT_ASSET_SCALE),prop)
		if not id.is_empty():
			var edited:bool=e.authoring.edit_entity(id,{"scale":1.0},Vector2(prop.x,prop.y))
			check("actual_editor_scale_one_uses_canonical_dimensions_"+str(item.path),edited and e.gizmos._prop_size(e.authoring.prop_at_id(id)).is_equal_approx(size*PPM))
			if edited:e.authoring.undo()
			e.authoring.undo()
	editor.queue_free();await frames(4)
	# Fixture was built through real source validator and native world baker.
	var ground:=FixtureWorld.new()
	ground.fixture=JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	ground.editor_render_only=true
	root.add_child(ground);await frames(8)
	check("real_baked_fixture_initializes",ground.initialization_complete)
	var render_count:=0;var collider_count:=0
	for i in expected.size():
		var item:Dictionary=expected[i]
		var key:="prop-crown-art-%d"%i
		var props:Array=ground.data.props.filter(func(p):return str(p.get("authoring_id",""))==key)
		if props.size()!=1:check("baked_asset_"+key,false);continue
		var baked:Dictionary=props[0]
		var at:=Vector2(baked.p[0],baked.p[1])
		var cell:=Vector2i((at/float(ground.chunk_m)).floor())
		ground.stream_at(at*PPM)
		if not ground.chunks.has(cell):ground._build_chunk(cell)
		var chunk:Node=ground.chunks.get(cell)
		if not is_instance_valid(chunk):check("chunk_"+key,false);continue
		chunk.set_stream_active(true);await frames(4)
		var drawn:Dictionary={}
		render_ids(chunk,drawn)
		check("real_native_render_batch_"+key,drawn.has(key))
		if drawn.has(key):render_count+=1
		var wanted:="authored:"+key
		var found:CollisionShape2D=null
		if is_instance_valid(chunk.collider_body):
			for node in chunk.collider_body.get_children():
				if node is CollisionShape2D and node.get_meta("editor_prop_key","")==wanted:found=node;break
		if item.collision=="none":
			check("marina_yacht_is_non_solid",found==null and not bool(baked.solid))
			continue
		if found==null or not found.shape is RectangleShape2D:check("actual_solid_"+key,false);continue
		var nominal:=Vector2(baked.size[0],baked.size[1])*PPM
		var real_fit:=Fit.collision_rect(Art.project_sprite(str(item.path)),nominal,str(baked.kind),str(item.path))
		var actual_center:=found.global_position-at*PPM
		var query:=PhysicsPointQueryParameters2D.new();query.position=found.global_position;query.collision_mask=1
		var hits:Array[Dictionary]=ground.get_world_2d().direct_space_state.intersect_point(query,32)
		var live:bool=hits.any(func(hit):return hit.collider==chunk.collider_body and chunk.collider_body.shape_owner_get_owner(chunk.collider_body.shape_find_owner(int(hit.shape)))==found)
		var correct:bool=found.shape.size.is_equal_approx(real_fit.size) and actual_center.distance_to(real_fit.get_center())<.03 and live and real_fit.size.x<=nominal.x+.01 and real_fit.size.y<=nominal.y+.01
		check("actual_fitted_physics_"+key,correct,[found.shape.size/PPM,real_fit.size/PPM,live])
		if correct:collider_count+=1
	check("all_six_rendered_five_physical_one_decorative",render_count==6 and collider_count==5,[render_count,collider_count])
	check("old_map_selection_unmodified",FileAccess.get_sha256(Pub.MANIFEST)==active_sha)
	var output:=OS.get_environment("STREETBOUND_CAPTURE_OUTPUT")
	if not output.is_empty() and DisplayServer.get_name()!="headless":
		var camera:=Camera2D.new();root.add_child(camera);camera.enabled=true
		for label in ["north","harbor"]:
			var position_m:Vector2=Vector2(272,230) if label=="north" else Vector2(455,403)
			camera.global_position=position_m*PPM;camera.zoom=Vector2.ONE*(.36 if label=="north" else .26)
			ground.stream_at(position_m*PPM);camera.force_update_scroll();await frames(35)
			await RenderingServer.frame_post_draw
			check("native_capture_"+label,root.get_texture().get_image().save_png(output.path_join("Crown_Harbor_"+label+".png"))==OK)
	print("CROWN HARBOR ART NATIVE: ","PASS" if failures==0 else "FAIL")
	ground.queue_free();await frames(3);quit(0 if failures==0 else 1)

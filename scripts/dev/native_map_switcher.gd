extends RefCounted
const Library=preload("res://scripts/dev/native_map_library.gd")
const Session=preload("res://scripts/dev/native_map_edit_session.gd")
const Terrain=preload("res://scripts/dev/custom_map_terrain.gd")
const WorldPublication=preload("res://scripts/world/world_publication.gd")
const ReleaseComparison=preload("res://scripts/dev/map_release_comparison.gd")
const Python=preload("res://scripts/dev/map_python.gd")
const RELEASE="res://tools/world_release.py"
const PUBLISHER="res://tools/publish_custom_world.py"
var selector: OptionButton
var fresh_copy_dialog: ConfirmationDialog
var fresh_copy_choices: OptionButton
var dialog: ConfirmationDialog
var map_name: LineEdit
var width: SpinBox
var height: SpinBox
var base: OptionButton
var weather_option: OptionButton
var publish_button: Button
var restore_button: Button
var import_published_button: Button
var delete_button: Button
var delete_dialog: ConfirmationDialog
var delete_file:=""
var delete_sha:=""
var delete_revision:=-1
var delete_session: RefCounted
var publication_status: Label
var publish_dialog: ConfirmationDialog
var restore_dialog: ConfirmationDialog
var custom:=false
var current_file:=""
var loaded_label:=""
var loaded_identity:=""
var loaded_archive:=""
var loaded_race_count:=-1
var publication_counts: Dictionary={}
var original_session
var original_world: Dictionary={}
var original_world_node: MorrowCoast
var custom_world: MorrowCoast
var terrain: Node2D
var revision:=-1
var drag_revision:=""
var recovery_revision:=-1
var recovery_error:=""
var recovery_note:=""
var recovery_source_sha:=""
var stale_recovery_revision:=-1
var stale_recovery_path:=""
var recovery_conflict:=false
var recovery_conflict_invalid:=false
var _publisher_thread:Thread
var _publisher_started_ms:=0
var _publisher_restore:=false
var _publisher_notice_ms:=0
var _publisher_file:=""
var _publisher_source_hash:=""
var _publisher_loading_token:=0

func build(e,parent: Node) -> void:
	loaded_label=str(e.world.data.get("name","Current world"))
	loaded_identity=str(e.world.data.get("editor_world_id",WorldPublication.current().id))
	loaded_archive=str(e.world.loaded_archive_path)
	loaded_race_count=e.world.data.get("editor_races",[]).size()
	var row:=HBoxContainer.new();parent.add_child(row)
	selector=OptionButton.new();selector.name="MapPicker";selector.custom_minimum_size=Vector2(150,28)
	selector.fit_to_longest_item=false;selector.size_flags_horizontal=Control.SIZE_EXPAND_FILL;row.add_child(selector)
	selector.tooltip_text="PLAY snapshot = compiled map currently loaded. Editable draft = your local source. Bundled baseline = the original packaged map."
	selector.item_selected.connect(func(index):_select_with_loading(e,index))
	reload_list()
	dialog=ConfirmationDialog.new();dialog.title="Create a new map";dialog.ok_button_text="Create map";dialog.min_size=Vector2i(390,280);dialog.process_mode=Node.PROCESS_MODE_ALWAYS;e.add_child(dialog)
	var fields:=VBoxContainer.new();dialog.add_child(fields)
	var help:=Label.new();help.text="Choose the map size in metres.";fields.add_child(help)
	map_name=LineEdit.new();map_name.placeholder_text="Map name";map_name.max_length=60;fields.add_child(map_name)
	width=e._number(fields,"Width m",600,24000,2400);width.step=100;width.value=2400
	height=e._number(fields,"Height m",600,24000,1800);height.step=100;height.value=1800
	base=e._options(fields,"Base terrain",["grass","forest","beach","desert","ocean"])
	dialog.confirmed.connect(func():create_map(e))
## Explicit Save updates an already-active custom world; F6 remains a sandbox.
## First publication or switching PLAY worlds still requires confirmation.
## This workflow writes a real res:// release world and a switchable manifest.
func build_publish_ui(e,parent: Node) -> void:
	parent.add_child(HSeparator.new())
	var heading:=Label.new()
	heading.text="GAME WORLD / PUBLISH"
	parent.add_child(heading)
	# Keep the fixed-height BuilderHeader reserved for map selection.
	# Weather lives with publish options in the scrollable settings sidebar,
	# preventing this control from pushing the header into BuilderTools.
	var rain_row := HBoxContainer.new()
	parent.add_child(rain_row)
	var rain_label := Label.new()
	rain_label.text="Map weather"
	rain_row.add_child(rain_label)
	weather_option=OptionButton.new()
	for choice in ["Clear","Light rain","Rain","Heavy rain"]:
		weather_option.add_item(choice)
	rain_row.add_child(weather_option)
	weather_option.tooltip_text="Weather for this custom map's Test Drive and published game. Save the source before publishing."
	weather_option.item_selected.connect(func(index: int): _change_weather(e,index))
	_sync_weather(e)
	publication_status=Label.new()
	publication_status.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(publication_status)
	e._btn("World Release Center...",parent,func():open_release_center(e))
	delete_button=e._btn("Delete current map...",parent,func():_show_delete(e))
	delete_button.tooltip_text="Remove this local custom map from the map selector. A recovery copy is retained."
	delete_dialog=ConfirmationDialog.new()
	delete_dialog.title="Delete custom map?"
	delete_dialog.ok_button_text="Delete map"
	delete_dialog.min_size=Vector2i(460,220)
	delete_dialog.process_mode=Node.PROCESS_MODE_ALWAYS
	delete_dialog.confirmed.connect(func():_delete_current(e))
	e.add_child(delete_dialog)
	publish_button=e._btn("Build Game World...",parent,func():_show_publish(e))
	publish_button.tooltip_text="Package the selected saved custom map as the main playable world. Test Drive remains a sandbox."
	var activate_button=e._btn("Activate bundled PLAY map...",parent,func():_show_catalog_activation(e))
	activate_button.tooltip_text="Choose the exact verified bundled publication, without overwriting local drafts."
	import_published_button=e._btn("Open Current PLAY Source...",parent,func():_open_published_with_loading(e))
	import_published_button.tooltip_text="Open the exact current PLAY version as an editable map. A separate copy is created if the local draft differs."
	restore_button=e._btn("Restore Bundled Testing Map...",parent,func():_show_restore(e))
	restore_button.tooltip_text="Switch PLAY to the original bundled Testing Map, not the current edited version. Drafts and history are preserved."
	publish_dialog=ConfirmationDialog.new()
	publish_dialog.title="Build selected map as main game world"
	publish_dialog.ok_button_text="Validate & Publish"
	publish_dialog.min_size=Vector2i(550,275)
	publish_dialog.process_mode=Node.PROCESS_MODE_ALWAYS
	publish_dialog.confirmed.connect(func():_publish_with_loading(e,false))
	e.add_child(publish_dialog)
	restore_dialog=ConfirmationDialog.new()
	restore_dialog.title="Restore bundled Testing Map baseline?"
	restore_dialog.dialog_text="Only the PLAY selection changes. Drafts, published maps and backups are kept."
	restore_dialog.ok_button_text="Restore bundled baseline"
	restore_dialog.min_size=Vector2i(550,260)
	restore_dialog.process_mode=Node.PROCESS_MODE_ALWAYS
	restore_dialog.confirmed.connect(func():_publish_with_loading(e,true))
	e.add_child(restore_dialog)
	_refresh_publication_ui()

## Count races from the immutable source identity, never from a same-named
## draft. Cache verified publication metadata instead of reparsing on each save.
func publication_race_count(map:Dictionary)->int:
	var key:=str(map.get("source",""))+"|"+str(map.get("source_sha256",""))
	if publication_counts.has(key):return int(publication_counts[key])
	var source:Variant=JSON.parse_string(FileAccess.get_file_as_string(str(map.get("source",""))))
	var count:int=source.get("races",[]).size() if source is Dictionary and source.get("races",[]) is Array else -1
	if count>=0:publication_counts[key]=count
	return count

static func race_count_text(count:int)->String:
	if count<0:return "race count unavailable"
	return "%d race%s"%[count,"" if count==1 else "s"]

func publication_label(map:Dictionary)->String:
	var kind: String="bundled baseline" if str(map.get("archive",""))==WorldPublication.DEFAULT_ARCHIVE else "published snapshot"
	return "%s (%s, %s)"%[str(map.get("name","Map")),kind,race_count_text(publication_race_count(map))]

func _refresh_publication_ui() -> void:
	if not is_instance_valid(publication_status):return
	var active: Dictionary=WorldPublication.current()
	var status_text := "\nEditor: loaded PLAY snapshot."
	if not custom and loaded_archive!=str(active.get("archive","")):
		status_text="\nEditor: "+loaded_label+" ("+race_count_text(loaded_race_count)+", previously loaded snapshot). Reopen Map Builder to load the current PLAY version."
	elif not custom:
		status_text+="\nOpen Current PLAY Source to edit a separate local draft."
	if custom:
		status_text="\nEditor: separate editable draft. Build Game World changes PLAY."
		if bool(active.get("published",false)) and current_file==str(active.get("id","")):
			status_text="\nEditor: editable PLAY source. Saved source differs from PLAY. Save to update." if needs_play_sync(active,current_file,FileAccess.get_sha256(Library.folder().path_join(current_file))) else "\nEditor: editable PLAY source. Saved revision matches PLAY. Unsaved edits stay local until saved."
	publication_status.text="PLAY loads: "+publication_label(active)+status_text
	publish_button.disabled=not custom
	import_published_button.disabled=not bool(active.get("published",false))
	if is_instance_valid(delete_button):delete_button.disabled=not custom or current_file==str(active.get("id",""))
	var baseline:=WorldPublication.default_world()
	restore_button.text="Restore Bundled Testing Map ("+race_count_text(publication_race_count(baseline))+")..."
	restore_button.disabled=str(active.get("archive",""))==WorldPublication.DEFAULT_ARCHIVE

func _can_delete(e) -> bool:
	if not e.active or not e.source_ready or not custom or current_file.is_empty():
		e._notice("Select a saved custom map. The bundled Testing Map cannot be deleted.");return false
	if current_file==str(WorldPublication.current().get("id","")):
		e._notice("Restore the bundled baseline or publish another world before deleting the active game's source.");return false
	if e._editing_locked() or not e.draft_points.is_empty() or not e.pending_drag.is_empty():
		e._notice("Finish or cancel the current edit before deleting a map.");return false
	return true

func _show_delete(e) -> void:
	if not _can_delete(e):return
	delete_file=current_file
	delete_session=e.authoring
	delete_revision=e.authoring.edit_revision
	delete_sha=FileAccess.get_sha256(Library.folder().path_join(current_file))
	if delete_sha.is_empty():
		e._notice("The saved map could not be read.");return
	delete_dialog.dialog_text="Remove '%s' from your map library?\n\nThe map and its current edits will be moved to a recovery folder. Existing backups, bundled presets, published archives and career saves are kept. The editor will return to the previously loaded snapshot."%str(e.authoring.doc.get("name",current_file))
	delete_dialog.popup_centered()

func _delete_current(e) -> void:
	if not _can_delete(e):return
	if current_file!=delete_file or e.authoring!=delete_session or e.authoring.edit_revision!=delete_revision or FileAccess.get_sha256(Library.folder().path_join(current_file))!=delete_sha:
		e._notice("The map changed after confirmation. Reopen Delete current map.");return
	var file:=current_file
	var label:=str(e.authoring.doc.get("name",file))
	# Preserve the latest in-memory edits in the recoverable copy. On a write
	# error leave the current session open; no deletion is attempted.
	if e.authoring.dirty and not save_current(e):return
	var result:=Library.trash_map(file,str(WorldPublication.current().get("id","")),FileAccess.get_sha256(Library.folder().path_join(file)))
	if not bool(result.get("ok",false)):
		e._notice(str(result.get("error","Map deletion failed.")));return
	delete_session=null
	delete_file="";delete_sha=""
	restore(e)
	e._refresh_authoring()
	e._fit_map()
	e._notice("Deleted "+label+". Recovery copy: "+str(result.folder))

func _open_published_source(e) -> void:
	var current: Dictionary=WorldPublication.current()
	if not bool(current.get("published",false)):
		e._notice("No published custom game world is available.")
		return
	if not ready_to_switch(e):return
	var parsed: Variant=JSON.parse_string(FileAccess.get_file_as_string(str(current.source)))
	var probe:=Session.new()
	if not parsed is Dictionary or not probe._valid_source(parsed):
		e._notice("Published source snapshot could not be opened. The current map was kept.")
		return
	var requested: String=str(current.id)
	var existing: Dictionary=Library.load_map(requested) if FileAccess.file_exists(
		Library.folder().path_join(requested)) else {}
	if not existing.is_empty() and probe._fingerprint(existing)!=probe._fingerprint(parsed):
		# Never overwrite the player's newer local draft while importing an
		# older published version from the project source snapshot.
		requested="published-copy-%d.world.json"%Time.get_ticks_usec()
		e._notice("Saved another copy because the local map had newer edits.")
	if existing.is_empty() or requested!=str(current.id):
		if Library.save(parsed,requested).is_empty():
			e._notice("Unable to import published source into the writable map library.")
			return
	activate(e,parsed,requested)
	reload_list()
	e._notice("Loaded editable source for published game world "+str(parsed.get("name","Custom Map"))+".")

func _show_publish(e) -> void:
	if not custom:
		e._notice("Select a custom map before publishing.")
		return
	if not _can_publish(e):return
	publish_dialog.dialog_text="Publish '%s' as the real game world?\n\nThis will package saved roads, junctions, terrain, art references, races, markers, and dealerships. The compiler requires at least one drivable road and exactly one Player Spawn marker. Spawn placement is unrestricted; choose a location where the car can drive away. It will back up the previous game selection. Your Testing Map world and career save remain untouched.\n\nAfter publishing, return to the title screen and select PLAY."%str(e.authoring.doc.get("name","Custom Map"))
	publish_dialog.popup_centered()

func _show_catalog_activation(e) -> void:
	if not ready_to_switch(e):return
	var dialog:=ConfirmationDialog.new()
	dialog.title="Choose bundled PLAY world"
	dialog.ok_button_text="Activate selected world"
	dialog.dialog_text="The current PLAY selection will be backed up. Local drafts, career saves and published map history remain unchanged."
	var choices:=OptionButton.new()
	for map in WorldPublication.catalog():
		choices.add_item(str(map.name)+" (bundled, "+race_count_text(publication_race_count(map))+")");choices.set_item_metadata(choices.item_count-1,str(map.id))
	dialog.add_child(choices)
	e.add_child(dialog)
	dialog.get_ok_button().disabled=choices.item_count==0
	dialog.confirmed.connect(func():
		if choices.selected<0:dialog.queue_free();return
		var identity:=str(choices.get_item_metadata(choices.selected))
		var args:=PackedStringArray([ProjectSettings.globalize_path("res://tools/map_python_process.py"),"--project",
			ProjectSettings.globalize_path("res://"),"--backup-dir",
			ProjectSettings.globalize_path(Library.folder().path_join("publish-backups")),"--select",identity])
		if _loading(e).busy():dialog.queue_free();return
		var token:=_loading(e).begin("Activating map","Verifying the selected bundled publication…")
		if not await _loading(e).present(token):dialog.queue_free();return
		var result:=Python.run(args)
		_loading(e).finish(token)
		if int(result.code)==0:
			e._notice("PLAY now loads "+str(WorldPublication.current().name)+". Return to the title screen to play.")
			_refresh_publication_ui();reload_list()
		else:e._notice("Map activation failed; previous PLAY selection kept: "+str(result.output).left(280))
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered()


func _show_restore(e) -> void:
	if e._editing_locked() or not e.draft_points.is_empty() or not e.pending_drag.is_empty():
		e._notice("Finish or cancel your current edit before changing the game world.")
		return
	var active:=WorldPublication.current()
	var baseline:=WorldPublication.default_world()
	restore_dialog.dialog_text="Current PLAY: "+publication_label(active)+".\n\nReplace with: "+publication_label(baseline)+".\n\nThis switches to the original bundled archive, not your edited map. Local drafts, published archives, backups and career saves remain intact. Return to the title menu to play the restored map."
	restore_dialog.popup_centered()

func _can_publish(e) -> bool:
	if not e.active or not custom or not e.source_ready:
		e._notice("Open a saved custom map to publish it.")
		return false
	if e._editing_locked() or not e.draft_points.is_empty() or not e.pending_drag.is_empty() or \
			(is_instance_valid(e.bridge) and e.bridge.phase!=""):
		e._notice("Finish or cancel the current edit and save before publishing.")
		return false
	if not e.authoring._valid_source(e.authoring.doc):
		e._notice("Map has invalid race dependencies, markers, or geometry. Fix them before publishing.")
		return false
	return true

func _publish_with_loading(e,restore_default:bool)->void:
	if _loading(e).busy():return
	var token:=_loading(e).begin("Publishing map","Validating the saved map…")
	if not await _loading(e).present(token):return
	if not _publish(e,restore_default):_loading(e).finish(token)

func _publish(e,restore_default: bool,source_already_saved: bool=false) -> bool:
	if _publisher_thread!=null or e.bridge.phase!="":
		e._notice("Wait for the current map rebuild to finish.");return false
	if not restore_default:
		if not _can_publish(e) or (not source_already_saved and not save_current(e)):return false
	if not FileAccess.file_exists(PUBLISHER):
		e._notice("Missing production publisher script. No game files were changed.")
		return false
	var project: String=ProjectSettings.globalize_path("res://")
	var backups: String=ProjectSettings.globalize_path(Library.folder().path_join("publish-backups"))
	var args:=PackedStringArray([ProjectSettings.globalize_path(PUBLISHER),
		"--project",project,"--backup-dir",backups])
	if restore_default:
		args.append("--restore")
	else:
		args.append_array(PackedStringArray([
			"--source",ProjectSettings.globalize_path(Library.folder().path_join(current_file))]))
	# Actual publisher remains transactional, but never block Godot's UI
	# thread for a potentially slow compile or filesystem publication.
	_publisher_thread=Thread.new()
	_publisher_started_ms=Time.get_ticks_msec()
	_publisher_notice_ms=0
	_publisher_restore=restore_default
	_publisher_file=current_file
	_publisher_source_hash=FileAccess.get_sha256(Library.folder().path_join(current_file)) if not restore_default else ""
	e.bridge.phase="publishing_custom"
	args[0]=ProjectSettings.globalize_path("res://tools/map_python_process.py")
	var error:=_publisher_thread.start(Python.run.bind(args))
	if error!=OK:
		_publisher_thread=null
		e.bridge.phase=""
		e._notice("Could not start map publisher. Saved draft kept.")
		return false
	_publisher_loading_token=_loading(e).generation if _loading(e).busy() else 0
	if _publisher_loading_token!=0:_loading(e).set_stage("Validating and rebuilding PLAY…",_publisher_loading_token)
	e._notice("Saved source. Validating and rebuilding PLAY in the background...")
	return true

func poll_publisher(e)->void:
	if _publisher_thread==null:return
	if _publisher_thread.is_alive():
		var elapsed:=Time.get_ticks_msec()-_publisher_started_ms
		if elapsed>=_publisher_notice_ms+1000:
			_publisher_notice_ms=elapsed
			e._notice("Validating and rebuilding PLAY... %.1f s. Saved draft retained."%(elapsed/1000.0))
		return
	var result:Dictionary=_publisher_thread.wait_to_finish()
	_publisher_thread=null
	e.bridge.phase=""
	_refresh_publication_ui()
	e._refresh_authoring()
	if _publisher_loading_token!=0:_loading(e).finish(_publisher_loading_token);_publisher_loading_token=0
	if int(result.code)!=0:
		e._notice(("Map selection was not confirmed: " if _publisher_restore else "Draft saved; PLAY publication not confirmed: ")+str(result.output).left(500))
		return
	var active_map:=WorldPublication.current()
	if (_publisher_restore and str(active_map.archive)!=WorldPublication.DEFAULT_ARCHIVE) or (not _publisher_restore and (str(active_map.id)!=_publisher_file or str(active_map.source_sha256)!=_publisher_source_hash)):
		e._notice("Publisher returned but PLAY does not match the saved source. Review the current PLAY map; draft retained.")
		return
	var detail:Variant=JSON.parse_string(str(result.output).strip_edges())
	if _publisher_restore:
		e._notice("Bundled Testing Map ("+race_count_text(publication_race_count(WorldPublication.default_world()))+") is now the active PLAY world. Published maps and backups were preserved.")
	else:
		var summary:Dictionary=detail if detail is Dictionary else {}
		e._notice("Published %s to PLAY: %d roads, %d junctions, %d races. Return to the title menu to play it."%[
			str(summary.get("name",e.authoring.doc.name)),int(summary.get("roads",0)),
			int(summary.get("junctions",0)),int(summary.get("races",0))])
	reload_list()

func _change_weather(e,index: int) -> void:
	if not custom or not e.source_ready or e._editing_locked():
		_sync_weather(e)
		return
	var values := [0.0,0.3,0.65,1.0]
	if index < 0 or index >= values.size():
		return
	var next: Dictionary=e.authoring.doc.duplicate(true)
	next["rain_intensity"]=values[index]
	if e.authoring._commit(next):
		e._notice("Map weather changed. Save to retain it in Test Drive and published PLAY.")
	else:
		_sync_weather(e)


func _sync_weather(e) -> void:
	if not is_instance_valid(weather_option):
		return
	weather_option.disabled=not custom
	var value: float=float(e.authoring.doc.get("rain_intensity",0.0)) if custom else 0.0
	var values := [0.0,0.3,0.65,1.0]
	var best := 0
	for i in values.size():
		if absf(values[i]-value)<absf(values[best]-value):
			best=i
	weather_option.select(best)


func reload_list() -> void:
	var active:=WorldPublication.current()
	var loaded_is_play:bool=loaded_archive==str(active.get("archive",""))
	selector.clear()
	selector.add_item(loaded_label+(" (PLAY snapshot, " if loaded_is_play else " (loaded snapshot, ")+race_count_text(loaded_race_count)+")")
	selector.set_item_metadata(0,"")
	for map in WorldPublication.catalog():
		# A matching map ID is not enough: the user's newer PLAY archive
		# can have the original bundled ID but completely different races.
		if str(map.archive)==loaded_archive:continue
		var baseline_copy:bool=str(map.archive)==WorldPublication.DEFAULT_ARCHIVE
		if baseline_copy:
			selector.add_item(str(map.name)+" (bundled baseline, "+race_count_text(publication_race_count(map))+", new copy)")
			selector.set_item_metadata(selector.item_count-1,"catalog-copy:"+str(map.id))
		else:
			selector.add_item(str(map.name)+" (bundled)");selector.set_item_metadata(selector.item_count-1,"catalog:"+str(map.id))
	for map in Library.list_maps():
		var role: String="editable draft"
		if str(map.file)==str(active.get("id","")):
			role="editable PLAY source" if FileAccess.get_sha256(Library.folder().path_join(str(map.file)))==str(active.get("source_sha256","")) else "editable PLAY source, saved revision differs"
		selector.add_item(str(map.name)+" ("+role+")");selector.set_item_metadata(selector.item_count-1,map.file)
	for i in selector.item_count:
		if str(selector.get_item_metadata(i))==current_file:selector.select(i)
func ready_to_switch(e,preserve_clean: bool=false) -> bool:
	if e.gate_shape_edit.active:e._notice("Apply or cancel the gate shape before switching maps.");return false
	if e._editing_locked() or not e.draft_points.is_empty() or not e.pending_drag.is_empty():e._notice("Finish or cancel the current edit before switching maps.");return false
	if custom:
		if preserve_clean and not e.authoring.dirty and FileAccess.file_exists(Library.folder().path_join(current_file)):
			if _publisher_thread!=null:e._notice("Wait for the current map rebuild to finish.");return false
			return true
		return save_current(e)
	if e.source_ready and e.authoring.dirty:e._notice("Save or discard active map edits before switching maps.");return false
	return true
func open_catalog(e,identity: String) -> bool:
	for map in WorldPublication.catalog():
		if str(map.id)!=identity:continue
		return _open_bundled_preset(e,str(map.source),identity,str(map.name))
	e._notice("Bundled map publication is missing or damaged.")
	return false


## Always import into a new local identity; the ordinary bundled selection
## still reopens its existing personal draft. This never calls publication.
func show_fresh_copy(e) -> void:
	if is_instance_valid(fresh_copy_dialog):
		fresh_copy_dialog.popup_centered()
		return
	fresh_copy_dialog=ConfirmationDialog.new()
	fresh_copy_dialog.title="Import fresh bundled copy"
	fresh_copy_dialog.ok_button_text="Import copy"
	fresh_copy_dialog.dialog_text="Creates a new editable map from the latest bundled source. Existing drafts and PLAY are unchanged."
	fresh_copy_dialog.min_size=Vector2i(420,170)
	fresh_copy_dialog.process_mode=Node.PROCESS_MODE_ALWAYS
	fresh_copy_choices=OptionButton.new()
	for map in WorldPublication.catalog():
		fresh_copy_choices.add_item(str(map.name)+" (bundled, "+race_count_text(publication_race_count(map))+")")
		fresh_copy_choices.set_item_metadata(fresh_copy_choices.item_count-1,str(map.id))
	fresh_copy_dialog.add_child(fresh_copy_choices)
	e.add_child(fresh_copy_dialog)
	fresh_copy_dialog.get_ok_button().disabled=fresh_copy_choices.item_count==0
	fresh_copy_dialog.confirmed.connect(func():
		var identity:=str(fresh_copy_choices.get_item_metadata(fresh_copy_choices.selected)) if fresh_copy_choices.selected>=0 else ""
		fresh_copy_dialog.queue_free()
		if not identity.is_empty():_fresh_copy_with_loading(e,identity))
	fresh_copy_dialog.canceled.connect(fresh_copy_dialog.queue_free)
	fresh_copy_dialog.popup_centered()

func import_fresh_copy(e,identity: String) -> bool:
	var selected: Dictionary={}
	for map in WorldPublication.catalog():
		if str(map.id)==identity:selected=map;break
	if selected.is_empty():
		e._notice("Bundled map publication is missing or damaged.")
		return false
	var source: Variant=JSON.parse_string(FileAccess.get_file_as_string(str(selected.source)))
	var probe:=Session.new()
	if not source is Dictionary or not probe._valid_source(source):
		e._notice("Bundled map source could not be validated.")
		return false
	if not ready_to_switch(e,true):return false
	# Cryptographically random identity plus an explicit collision check;
	# never reuse even an orphaned recovery journal or temporary file.
	var token:=Crypto.new().generate_random_bytes(16).hex_encode()
	var stem:=identity.trim_suffix(".world.json").left(45)
	var file:=stem+"-copy-"+token+".world.json"
	var path:=Library.folder().path_join(file)
	if FileAccess.file_exists(path) or FileAccess.file_exists(path+".tmp") or FileAccess.file_exists(path+".draft.json") or FileAccess.file_exists(path+".draft.json.tmp"):
		e._notice("New copy identity already exists; try again.")
		return false
	var doc:Dictionary=source.duplicate(true)
	var suffix: String=" (fresh copy "+token.left(8)+")"
	doc.name=str(selected.name).left(60-suffix.length())+suffix
	if Library.save(doc,file).is_empty():
		e._notice("Unable to create the new bundled copy; current map kept.")
		return false
	activate(e,doc,file,false)
	reload_list()
	e._notice("Imported "+str(doc.name)+". Existing drafts and PLAY are unchanged.")
	return true


## An immutable bundled starter is copied only once to the local map library.
## Existing edits (or corrupt drafts) are never overwritten when reopening.
func _open_bundled_preset(e,resource_path: String,file_name: String,label: String) -> bool:
	if not ready_to_switch(e):return false
	var probe:=Session.new()
	var file:=file_name
	var destination:=Library.folder().path_join(file)
	var source: Variant=JSON.parse_string(FileAccess.get_file_as_string(resource_path))
	if not source is Dictionary or not probe._valid_source(source) or not bool(source.get("customMap",false)):
		e._notice("Bundled "+label+" map could not be validated.")
		return false
	var doc: Dictionary=source
	if FileAccess.file_exists(destination):
		var saved: Dictionary=Library.load_map(file)
		if not saved.is_empty() and probe._valid_source(saved):
			doc=saved
		else:
			# Keep an invalid personal file for manual recovery; make a new copy.
			file=file_name.trim_suffix(".world.json")+"-copy-%d.world.json"%Time.get_ticks_usec()
	if not FileAccess.file_exists(Library.folder().path_join(file)):
		if Library.save(doc,file).is_empty():
			e._notice("Could not save "+label+" into your writable map library.")
			return false
	activate(e,doc,file)
	reload_list()
	e._notice(label+" loaded as a separate editable custom map. F6 test drives it without changing PLAY.")
	return true

func show_create(e) -> void:
	if ready_to_switch(e):map_name.text="Untitled map";dialog.popup_centered();map_name.grab_focus()
func create_map(e) -> void:
	if map_name.text.strip_edges().is_empty():dialog.popup_centered();e._notice("Enter a map name.");return
	if not ready_to_switch(e):return
	var doc:=Library.create(map_name.text,int(width.value),int(height.value),e._option_value(base))
	var file:=Library.save(doc)
	if file.is_empty():e._notice("Map could not be written. Check the saved-map folder.");return
	activate(e,doc,file);reload_list();e._notice("New blank map created. Choose terrain, roads or scenery; Ctrl+S saves this map separately.")
func _select_with_loading(e,index:int)->void:
	if _loading(e).busy():reload_list();return
	if str(selector.get_item_metadata(index))==current_file:return
	if not ready_to_switch(e):reload_list();return
	var token:=_loading(e).begin("Opening map","Loading the selected draft and building editor geometry…")
	if not await _loading(e).present(token):return
	select(e,index);_loading(e).finish(token)

func _fresh_copy_with_loading(e,identity:String)->void:
	if _loading(e).busy():return
	var token:=_loading(e).begin("Importing map","Validating the bundled source and creating an editable copy…")
	if not await _loading(e).present(token):return
	import_fresh_copy(e,identity);_loading(e).finish(token)

func _open_published_with_loading(e)->void:
	if _loading(e).busy():return
	var token:=_loading(e).begin("Opening published map","Validating the immutable source snapshot…")
	if not await _loading(e).present(token):return
	_open_published_source(e);_loading(e).finish(token)

func select(e,index: int) -> void:
	var file:=str(selector.get_item_metadata(index))
	if file==current_file:return
	if not ready_to_switch(e):reload_list();return
	if file.is_empty():restore(e);e._refresh_authoring();e._fit_map();return
	if file.begins_with("catalog-copy:"):
		if not import_fresh_copy(e,file.trim_prefix("catalog-copy:")):reload_list()
		return
	if file.begins_with("catalog:"):
		if not open_catalog(e,file.trim_prefix("catalog:")):reload_list()
		return
	if not open_saved(e,file):reload_list()

## A recovery is a draft, never an automatic overwrite of the saved file.
## Prefer the latest source with targeted repair, then a valid journal or
## automatic backup. All non-road entities are retained during repair.
static func recover_source(file: String) -> Dictionary:
	var doc:=Library.load_map(file)
	var probe:=Session.new()
	if not doc.is_empty() and probe._valid_source(doc):return {"doc":doc,"message":""}
	if bool(doc.get("customMap",false)) and doc.get("world") is Dictionary and doc.get("roads") is Array:
		var trial:=doc.duplicate(true)
		var extent:=Vector2(float(trial.world.get("width",0)),float(trial.world.get("height",0)))
		var repaired: Array[String]=[]
		if extent.is_finite() and extent.x>=600.0 and extent.y>=600.0 and extent.x<=24000.0 and extent.y<=24000.0:
			for i in trial.roads.size():
				var road: Variant=trial.roads[i]
				if not road is Dictionary or not road.get("points") is Array or road.points.size()<2:continue
				var profile: Variant=road.get("elevation",{})
				if not profile is Dictionary:continue
				var layers: Array=[profile.get("start_layer",0),profile.get("end_layer",0)]
				if profile.get("point_layers") is Array:layers.append_array(profile.point_layers)
				if not layers.any(func(layer: Variant)->bool:return (layer is int or layer is float) and (float(layer)==-1.0 or float(layer)==-2.0)):continue
				var safe:=true
				var outside:=false
				for point in road.points:
					if not point is Dictionary or not point.has("x") or not point.has("y"):
						safe=false;break
					var at:=Vector2(float(point.x),float(point.y))
					if not at.is_finite():safe=false;break
					if at!=at.clamp(Vector2.ZERO,extent):outside=true
				if not safe or not outside:continue
				var fix:=Session.edge_tunnel_profile(road,extent,true)
				if fix.has("road"):
					trial.roads[i]=fix.road
					repaired.append(str(road.id))
			if not repaired.is_empty() and probe._valid_source(trial):
				return {"doc":trial,"message":"Recovered edge tunnel(s): "+", ".join(repaired)+". Review the adjusted entrance and underground end. Original save is unchanged until Save."}
	if Library._safe_filename(file):
		var journal:=Library.folder().path_join(file+".draft.json")
		if FileAccess.file_exists(journal):
			var parsed:Dictionary=Library.read_recovery(journal).get("doc",{})
			if probe._valid_source(parsed):
				return {"doc":parsed,"message":"Saved map is invalid. Opened the valid recovery journal as a draft; original save retained."}
		for name in Library.backups(file):
			var backup:=Library.load_backup(file,name)
			if not backup.is_empty() and probe._valid_source(backup):
				return {"doc":backup,"message":"Saved map could not be repaired. Opened the newest valid automatic backup as a draft; later edits may be missing. Original save retained."}
	return {"doc":{},"message":"Saved map is invalid and no valid recovery was found. Original file retained: "+Library.folder().path_join(file)}


func open_saved(e,file: String) -> bool:
	var recovery:=recover_source(file)
	if recovery.doc.is_empty():
		e._notice(str(recovery.message));return false
	var recovering:=not str(recovery.message).is_empty()
	activate(e,recovery.doc,file,not recovering,recovering)
	if recovering:e._notice(str(recovery.message))
	reload_list()
	return true

const StandaloneArt=preload("res://scripts/world/coast_art.gd")

## Remove invalid project props from the working draft, never from the saved
## file. Normal Save creates a backup of the unmodified original.
static func clean_stale_art(doc: Dictionary) -> Array[String]:
	var issues: Array[String]=[]
	var kept: Array=[]
	for prop in doc.get("props",[]):
		var id:=str(prop.get("assetId",""))
		var path:=str(prop.get("assetPath",""))
		if not prop.get("assetRegion",[]).is_empty() or "sprite sheets" in path.to_lower():
			issues.append("Retired sheet: "+str(prop.id));continue
		if id.begins_with("project-") or not path.is_empty():
			var resolved:=StandaloneArt.standalone_path(path)
			if resolved.is_empty():
				# Keep missing individual placements so users can restore files.
				issues.append("Missing or ambiguous: "+path)
			else:
				var relative:=resolved.trim_prefix("res://assets/")
				if relative!=path:
					prop.assetPath=relative
					prop.assetId="project-"+relative.sha256_text().substr(0,24)
		var appearance: Dictionary=prop.get("sourceAppearance",{})
		if not appearance.get("asset_region",[]).is_empty() or "sprite sheets" in str(appearance.get("asset_path","")).to_lower():
			prop.erase("sourceAppearance")
		elif appearance.has("asset_path"):
			var resolved:=StandaloneArt.standalone_path(str(appearance.asset_path))
			if not resolved.is_empty():
				appearance.asset_path=resolved.trim_prefix("res://assets/")
				appearance.asset_id="project-"+str(appearance.asset_path).sha256_text().substr(0,24)
			else:issues.append("Missing or ambiguous: "+str(appearance.asset_path))
		kept.append(prop)
	doc["props"]=kept
	var assets: Array=[]
	for asset in doc.get("assets",[]):
		if asset is Dictionary:
			var path:=str(asset.get("path",asset.get("assetPath","")))
			if not asset.get("region",[]).is_empty() or not asset.get("assetRegion",[]).is_empty() or "sprite sheets" in path.to_lower():continue
			if str(asset.get("id","")).begins_with("project-"):
				var resolved:=StandaloneArt.standalone_path(path)
				if not resolved.is_empty():
					var relative:=resolved.trim_prefix("res://assets/")
					asset.id="project-"+relative.sha256_text().substr(0,24)
					if asset.has("assetPath"):asset.assetPath=relative
					else:asset.path=relative
		assets.append(asset)
	doc["assets"]=assets
	return issues

func activate(e,doc: Dictionary,file: String,load_journal: bool=true,recovering:bool=false) -> void:
	if not custom:
		original_session=e.authoring;original_world=e.world.data;original_world_node=e.world
	custom=true;current_file=file
	recovery_revision=-1;recovery_error="";recovery_note="";recovery_conflict=false;recovery_conflict_invalid=false;stale_recovery_revision=-1;stale_recovery_path=""
	recovery_source_sha=FileAccess.get_sha256(Library.folder().path_join(file))
	_refresh_publication_ui()
	e._apply_landmark_layer()
	e.authoring=Session.new();e.authoring.doc=doc.duplicate(true);e.authoring.initial=doc.duplicate(true)
	e.authoring.unlocked_road_layer=e.road_selection_layer if e.lock_other_roads else 99
	e.authoring.baseline_hash=e.authoring._fingerprint(doc);e.authoring.draft_baseline_hash=e.authoring.baseline_hash;e.authoring.edit_revision+=1
	var journal:=Library.folder().path_join(file+".draft.json")
	if recovering:
		# A corrupt source is not a saved version of the recovered draft. Mark
		# dirty before the first refresh can run journal cleanup.
		e.authoring.draft_baseline_hash=""
		e.authoring.dirty=true;e.authoring.edit_revision+=1
		if FileAccess.file_exists(journal):
			var old_doc:Dictionary=Library.read_recovery(journal).get("doc",{})
			if not e.authoring._valid_source(old_doc):
				recovery_conflict=true;recovery_conflict_invalid=true
			elif e.authoring._fingerprint(old_doc)!=e.authoring._fingerprint(doc):recovery_conflict=true
	elif load_journal and FileAccess.file_exists(journal):
		var record:=Library.read_recovery(journal)
		var recovered:Dictionary=record.get("doc",{})
		if e.authoring._valid_source(recovered):
			var journal_sha:=str(record.get("saved_sha",""))
			if not journal_sha.is_empty() and journal_sha!=recovery_source_sha:
				recovery_conflict=true
			else:
				e.authoring.doc=recovered;e.authoring.history.append(doc.duplicate(true));e.authoring.dirty=e.authoring._fingerprint(recovered)!=e.authoring.baseline_hash
		else:
			# Invalid journal bytes can still help manual repair. Preserve them
			# rather than deleting them as an apparently clean saved document.
			recovery_conflict=true;recovery_conflict_invalid=true
	var before_cleanup: Dictionary=e.authoring.doc.duplicate(true)
	var removed_art:=clean_stale_art(e.authoring.doc)
	if before_cleanup!=e.authoring.doc:
		e.authoring.dirty=true;e.authoring.edit_revision+=1
	_sync_weather(e)
	# Cached world render canvases retain their original world owner. Swapping
	# that owner's data underneath queued draw calls left stale road/bridge
	# indices referencing empty arrays, even when their parent was hidden.
	if not is_instance_valid(custom_world):
		custom_world=MorrowCoast.new();custom_world.editor_render_only=true
		# Do not add this data-only world to the tree: _ready loads the active world.
	e.world=custom_world;e.gizmos.world=custom_world
	e.world.data=original_world.duplicate(false);e.world.data.size=[doc.world.width,doc.world.height]
	for key in ["roads","segments","props","terrain","junctions","bridges","pois","relief_faces","mountain_rails"]:e.world.data[key]=[]
	for key in ["chunks","nodes","surface_index"]:e.world.data[key]={}
	e.world.data.road_width_scale=1.0
	e.world.data.spawn={"position":[doc.world.width*.5,doc.world.height*.5],"rotation":0.0}
	e.source_ready=true;e.source_id="";e.source_anchor=-1;e.source_revision="";e.selected={};e.synced_preview_revision=-1;e._entity_revision=-1
	e.gizmos.custom_terrain=true;e.gizmos.network=null;e.gizmos.network_is_draft=false;e.gizmos.preview_junctions=[]
	e.gizmos.bridge_overrides={};e.gizmos.bridge_redraw_roads={}
	if terrain==null:
		terrain=Terrain.new();terrain.z_index=-8;e.get_parent().add_child(terrain)
	revision=-1;drag_revision="";e._refresh_authoring();e._fit_map();update_view(e)
	if not removed_art.is_empty():e._notice("Asset issues (%d): %s. Missing individual placements retained; retired sheets removed."%[removed_art.size(),removed_art[0]])
	elif before_cleanup!=e.authoring.doc:e._notice("Moved assets relinked. Save to retain their new paths.")
## Only an explicit save of the same published map may synchronize PLAY.
## Compare exact saved bytes with the immutable published source, not display names.
static func needs_play_sync(active: Dictionary,file: String,saved_sha: String) -> bool:
	if not bool(active.get("published",false)) or file.is_empty() or file!=str(active.get("id","")) or saved_sha.is_empty():return false
	var published_source: String=str(active.get("source",""))
	return not published_source.is_empty() and FileAccess.get_sha256(published_source)!=saved_sha

func save_current(e,sync_play: bool=false) -> bool:
	if e.gate_shape_edit.active:e._notice("Apply or cancel the gate shape before saving.");return false
	if _publisher_thread!=null:
		e._notice("Wait for the current map rebuild to finish.");return false
	if not custom:return true
	if not e.authoring._valid_source(e.authoring.doc):e._notice("Map validation failed; saved version was kept.");return false
	var file:=current_file
	var saved_sha:=FileAccess.get_sha256(Library.folder().path_join(file)) if not file.is_empty() else ""
	# F6 and normal switching call Save even on clean drafts. Preserve the
	# exact saved bytes and backup history when the known valid revision and
	# semantic document have not changed (JSON parse normalizes integers).
	var clean_baseline:bool=not file.is_empty() and not e.authoring.dirty and not recovery_source_sha.is_empty() and e.authoring._fingerprint(e.authoring.doc)==e.authoring.draft_baseline_hash
	# Both dirty and clean editors must match the exact opened revision.
	# A recovered missing file has an empty saved hash; a new/save-as
	# document has no current identity. Both still allow an explicit save.
	if not file.is_empty() and saved_sha!=recovery_source_sha:
		if not e.authoring.dirty:
			e._notice("Saved map changed outside this editor. Close and reopen it before saving or Test Drive; the newer file was kept.");return false
		var retained:=_retain_stale_draft(e)
		if retained.is_empty():
			e._notice("Saved map changed outside this editor. The newer file was kept; your unsaved edits are still open, but recovery could not be written.")
		else:
			e._notice("Saved map changed outside this editor. The newer file was kept; your edits are retained in "+retained.get_file()+". Reopen the map before saving or Test Drive.")
		return false
	if recovery_conflict and not _preserve_recovery_conflict(e):return false
	if not clean_baseline:
		# Validate the exact JSON representation the next editor/Test Drive
		# will read. A dirty or recovered draft still uses the real save path.
		var roundtrip: Variant=JSON.parse_string(JSON.stringify(e.authoring.doc,"\t",true,true))
		if not roundtrip is Dictionary or not e.authoring._valid_source(roundtrip):
			e._notice("Map failed saved-format validation; previous file kept. Review road bounds and tunnel grades.");return false
		file=Library.save(e.authoring.doc,current_file)
		if file.is_empty():e._notice("Could not save map; your unsaved draft is still open.");return false
	current_file=file
	recovery_source_sha=FileAccess.get_sha256(Library.folder().path_join(file));recovery_note=""
	e.authoring.accepted_remote(e.authoring.doc.duplicate(true));save_recovery(e);reload_list()
	_refresh_publication_ui()
	if sync_play and needs_play_sync(WorldPublication.current(),file,FileAccess.get_sha256(Library.folder().path_join(file))):
		# A failed compile leaves the draft saved and the previous PLAY archive active.
		_publish(e,false,true)
	else:
		e._notice("Saved "+str(e.authoring.doc.name)+".")
	return true
func _preserve_recovery_conflict(e)->bool:
	if not recovery_conflict:return true
	var path:=Library.folder().path_join(current_file+".draft.json")
	var retained:=Library.preserve_recovery(path)
	if retained.is_empty():
		recovery_error="An unmerged recovery file could not be moved safely. Retry after checking disk access."
		e._notice(recovery_error)
		return false
	recovery_conflict=false;recovery_error=""
	recovery_note=("A recovery file could not be validated and was kept separately as " if recovery_conflict_invalid else "A recovery from a different saved revision was kept separately as ")+retained.get_file()+". The saved or recovered map is open."
	recovery_conflict_invalid=false
	e._notice(recovery_note)
	return true

## Retain exact stale edits without replacing another editor's journal.
func _retain_stale_draft(e)->String:
	var journal:=Library.folder().path_join(current_file+".draft.json")
	var payload:=Library.recovery_payload(e.authoring.doc,recovery_source_sha)
	var expected:=payload.sha256_text()
	if FileAccess.get_sha256(journal)==expected:return journal
	if stale_recovery_revision==e.authoring.edit_revision and not stale_recovery_path.is_empty() and FileAccess.get_sha256(stale_recovery_path)==expected:return stale_recovery_path
	var retained:=journal+".conflict-%d-%s.json"%[Time.get_ticks_usec(),Crypto.new().generate_random_bytes(8).hex_encode()]
	if FileAccess.file_exists(retained) or not Library.write_recovery(retained,payload):return ""
	stale_recovery_revision=e.authoring.edit_revision;stale_recovery_path=retained
	return retained

func save_recovery(e) -> bool:
	if current_file.is_empty():return not e.authoring.dirty
	if recovery_revision==e.authoring.edit_revision:return true
	var path:=Library.folder().path_join(current_file+".draft.json")
	# The newer source may already have its own journal. Never overwrite
	# or clear that journal from this stale editor's automatic recovery.
	if FileAccess.get_sha256(Library.folder().path_join(current_file))!=recovery_source_sha:
		if not e.authoring.dirty:return true
		var retained:=_retain_stale_draft(e)
		if retained.is_empty():
			recovery_error="Saved map changed outside this editor; recovery draft could not be written. Your edits are still open."
			e._notice(recovery_error);return false
		recovery_error="";recovery_revision=e.authoring.edit_revision
		e._notice("Saved map changed outside this editor; your edits were retained in "+retained.get_file()+".")
		return true
	if recovery_conflict and not _preserve_recovery_conflict(e):return false
	var ok:=Library.write_recovery(path,Library.recovery_payload(e.authoring.doc,recovery_source_sha)) if e.authoring.dirty else Library.clear_recovery(path)
	if not ok:
		recovery_error="Recovery draft could not be written. Your edits are still open; retry Save or check disk access." if e.authoring.dirty else "Saved map is intact, but the old recovery file could not be cleared. Retry Save or check disk access."
		e._notice(recovery_error)
		return false
	var resolved_error:=not recovery_error.is_empty()
	recovery_error=""
	recovery_revision=e.authoring.edit_revision
	if resolved_error:e._notice("Recovery draft saved." if e.authoring.dirty else "Recovery file cleared.")
	return true
func refresh(e,preview: Dictionary={}) -> void:
	var drag_key:=JSON.stringify(e.pending_drag) if e.pending_drag.get("kind","") in ["region","region_point"] else ""
	if revision!=e.authoring.edit_revision or drag_key!=drag_revision:
		revision=e.authoring.edit_revision;drag_revision=drag_key;terrain.update_map(preview if not preview.is_empty() else preload("res://scripts/dev/native_editor_workspace.gd").preview(e.authoring.road_preview_source(e.pending_drag)))
		e.world.data.size=[e.authoring.doc.world.width,e.authoring.doc.world.height]
		# Undo/redo and source switching must update the visible weather preset.
		_sync_weather(e)
	terrain.visible=e.layer_flags.terrain
func update_view(e) -> void:
	if is_instance_valid(e.overview_renderer):e.overview_renderer.visible=false
	if is_instance_valid(e.render_tiles):
		# A custom draft has its own static native art; do not continue
		# constructing hidden baked-map detail tiles behind that editor.
		if not e.render_tiles.tiles.is_empty() or not e.render_tiles.pending.is_empty():e.render_tiles._suspend_tiles()
		e.render_tiles.visible=false
	e.gizmos.set_view(e.editor_camera.global_position,e.get_viewport().get_visible_rect().size,e.editor_camera.zoom.x)
	e.zoom_label.text="%.1f%%"%(e.editor_camera.zoom.x*100)
	e.status.text="EDITING %s  |  %d x %d m  |  %d roads  |  %d regions  |  %d objects  |  %s"%[e.authoring.doc.name,e.authoring.doc.world.width,e.authoring.doc.world.height,e.authoring.doc.roads.size(),e.authoring.doc.regions.size(),e.authoring.doc.props.size(),race_count_text(e.authoring.doc.get("races",[]).size())]
func restore(e) -> void:
	if not custom:return
	e.world=original_world_node;e.gizmos.world=e.world;e.authoring=original_session;custom=false;current_file="";recovery_error="";recovery_note="";recovery_conflict=false
	e.authoring.unlocked_road_layer=e.road_selection_layer if e.lock_other_roads else 99
	_sync_weather(e)
	_refresh_publication_ui()
	e._apply_landmark_layer()
	if is_instance_valid(custom_world):custom_world.free();custom_world=null
	e.source_id="";e.source_anchor=-1;e.synced_preview_revision=-1;e._entity_revision=-1
	e.gizmos.custom_terrain=false;e.gizmos.network=e.traffic_network
	if terrain!=null:terrain.queue_free();terrain=null
	if is_instance_valid(e.overview_renderer):e.overview_renderer.visible=true
	reload_list()

func dispose() -> void:
	if _publisher_thread!=null and _publisher_thread.is_started():
		_publisher_thread.wait_to_finish()
		_publisher_thread=null
	if is_instance_valid(custom_world):custom_world.free();custom_world=null

func _release_command(arguments: Array[String]) -> Dictionary:
	if not FileAccess.file_exists(RELEASE):return {"result":"blocked","error":"Missing release tool; use the source project."}
	var args:=PackedStringArray([ProjectSettings.globalize_path(RELEASE),"--project",ProjectSettings.globalize_path("res://")])
	args.append_array(PackedStringArray(arguments))
	var result:=Python.run(args)
	var code:=int(result.code)
	var parsed:Variant=JSON.parse_string(str(result.output).strip_edges())

	if parsed is Dictionary:
		if code!=0:parsed.result="blocked"
		return parsed
	return {"result":"blocked","error":str(result.output).left(1000)}

func open_release_center(e) -> void:
	if not e.active or not e.source_ready:return
	var window:=AcceptDialog.new();window.title="World Release Center";window.ok_button_text="Close"
	window.process_mode=Node.PROCESS_MODE_ALWAYS;e.add_child(window)
	var scroll:=ScrollContainer.new();scroll.custom_minimum_size=Vector2(620,520);window.add_child(scroll)
	var box:=VBoxContainer.new();box.size_flags_horizontal=Control.SIZE_EXPAND_FILL;scroll.add_child(box)
	var status:=RichTextLabel.new();status.custom_minimum_size=Vector2(600,250);status.size_flags_vertical=Control.SIZE_EXPAND_FILL;box.add_child(status)
	status.text="Read-only release preflight, package export, backup comparison and verified rollback. Publishing still requires explicit confirmation. Static checks do not certify driving or FPS."
	var revision: int=e.authoring.edit_revision
	var session: RefCounted=e.authoring
	var file: String=current_file
	var valid:=func()->bool:return e.active and e.source_ready and session==e.authoring and revision==e.authoring.edit_revision and file==current_file and not e._editing_locked()
	var saved:=func()->bool:
		return valid.call() and custom and not e.authoring.dirty and not file.is_empty() and e.pending_drag.is_empty() and e.draft_points.is_empty()
	var show_result:=func(result: Dictionary):
		if result.get("result","")=="blocked":status.text="BLOCKED: "+str(result.get("error","Unknown failure"));return
		status.text=JSON.stringify(result,"  ")
	e._btn("Validate saved map / dependencies",box,func():
		if not saved.call():status.text="Save the map and reopen Release Center first.";return
		show_result.call(_release_command(["--preflight",ProjectSettings.globalize_path(Library.folder().path_join(file))])))
	e._btn("Export portable map ZIP (does not activate)",box,func():
		if not saved.call():status.text="Save the map and reopen Release Center first.";return
		var path:=Library.folder().path_join("releases").path_join(file.trim_suffix(".world.json")+"-%d.zip"%Time.get_ticks_usec())
		show_result.call(_release_command(["--export",ProjectSettings.globalize_path(Library.folder().path_join(file)),"--output",ProjectSettings.globalize_path(path)])))
	e._btn("Verify a release ZIP",box,func():
		var picker:=FileDialog.new();picker.file_mode=FileDialog.FILE_MODE_OPEN_FILE;picker.access=FileDialog.ACCESS_FILESYSTEM
		picker.filters=PackedStringArray(["*.zip ; Streetbound map release"])
		window.add_child(picker);picker.file_selected.connect(func(path: String):
			show_result.call(_release_command(["--verify",path]));picker.queue_free())
		picker.canceled.connect(picker.queue_free);picker.popup_centered_ratio(.7))
	e._btn("Install verified ZIP as PLAY world...",box,func():
		if not valid.call():return
		var picker:=FileDialog.new();picker.file_mode=FileDialog.FILE_MODE_OPEN_FILE;picker.access=FileDialog.ACCESS_FILESYSTEM
		picker.filters=PackedStringArray(["*.zip ; Streetbound map release"])
		window.add_child(picker)
		picker.file_selected.connect(func(path: String):
			picker.queue_free()
			var confirm:=ConfirmationDialog.new();confirm.title="Activate verified map package?"
			confirm.dialog_text="Requires matching project artwork and compiler. No external assets will be installed. The previous PLAY world is backed up; the current draft and career remain unchanged."
			window.add_child(confirm)
			confirm.confirmed.connect(func():
				if valid.call():
					var backup_root:=Library.folder().path_join("publish-backups")
					show_result.call(_release_command(["--install",path,"--backup-dir",ProjectSettings.globalize_path(backup_root)]))
					_refresh_publication_ui();reload_list()
				confirm.queue_free())
			confirm.canceled.connect(confirm.queue_free);confirm.popup_centered())
		picker.canceled.connect(picker.queue_free);picker.popup_centered_ratio(.7))
	var versions:=OptionButton.new();box.add_child(versions)
	for name in Library.backups(file):
		versions.add_item(name);versions.set_item_metadata(versions.item_count-1,name)
	var compare_button: Button=e._btn("Compare selected automatic backup → current draft",box,func():
		if not valid.call() or versions.selected<0:return
		var before:=Library.load_backup(file,str(versions.get_item_metadata(versions.selected)))
		if before.is_empty():status.text="Backup unavailable.";return
		status.text=ReleaseComparison.text(before,e.authoring.doc))
	compare_button.disabled=versions.item_count==0
	var recover_button: Button=e._btn("Restore selected backup into draft (undoable)",box,func():
		if not valid.call() or versions.selected<0:return
		var before:=Library.load_backup(file,str(versions.get_item_metadata(versions.selected)))
		if not before.is_empty() and e.authoring.restore_snapshot(before):
			e._refresh_authoring();e._fit_map();window.hide();window.queue_free()
		else:status.text="Restore refused; source validation or locked layers prevented it.")
	recover_button.disabled=versions.item_count==0
	var published:=OptionButton.new();box.add_child(published)
	var backups_path: String=Library.folder().path_join("publish-backups")
	var dir:=DirAccess.open(backups_path)
	if dir!=null:
		var names:=dir.get_files();names.sort();names.reverse()
		for name in names:
			if name.begins_with("active-world-") and name.ends_with(".json"):
				published.add_item(name);published.set_item_metadata(published.item_count-1,name)
	var rollback_button: Button=e._btn("Roll back published PLAY world...",box,func():
		if not valid.call() or published.selected<0:return
		var path: String=backups_path.path_join(str(published.get_item_metadata(published.selected)))
		var confirm:=ConfirmationDialog.new();confirm.title="Restore historical published world?"
		confirm.dialog_text="Only the active PLAY world selection changes. Drafts and career saves stay unchanged. Archive and artwork integrity will be verified."
		window.add_child(confirm);confirm.confirmed.connect(func():
			if valid.call():
				show_result.call(_release_command(["--rollback",ProjectSettings.globalize_path(path),"--backup-dir",ProjectSettings.globalize_path(backups_path)]))
				_refresh_publication_ui();reload_list()
			confirm.queue_free())
		confirm.canceled.connect(confirm.queue_free);confirm.popup_centered())
	rollback_button.disabled=published.item_count==0
	e._btn("Show current multiplayer world identity",box,func():
		status.text=JSON.stringify(WorldPublication.network_identity(),"  ")+"\nFriends must use the same game build and exact compiled map. Package checksums are not a live server or automatic download.")
	window.confirmed.connect(window.queue_free);window.canceled.connect(window.queue_free)
	window.popup_centered()

const LoadingScreen=preload("res://scripts/ui/loading_overlay.gd")
func _loading(e)->LoadingScreen:
	return e.get_node("/root/LoadingOverlay") as LoadingScreen

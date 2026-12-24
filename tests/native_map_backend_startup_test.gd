extends SceneTree
## Deterministic regression for Windows HTTPRequest closed-port no-callback
## behavior. No socket or actual Python process is needed in this test.
const Bridge=preload("res://scripts/dev/native_map_bridge.gd")
const Publication=preload("res://scripts/world/world_publication.gd")
class StartupFixture extends Bridge:
	var launches:=0
	func start_backend()->bool:
		launches+=1
		return true
var failures:Array[String]=[]
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool)->void:
	print("%s %s"%["PASS" if ok else "FAIL",label])
	if not ok:failures.append(label)
func fixture()->StartupFixture:
	var bridge:=StartupFixture.new()
	root.add_child(bridge)
	bridge.set_process(false)
	return bridge
func _run()->void:
	await create_timer(.05).timeout
	var b:=fixture()
	b.phase="status"
	b.request_deadline_ms=Time.get_ticks_msec()-1
	b._process(0.0)
	check("no_status_callback_watchdog_starts_backend",b.launches==1 and b.phase=="starting_backend" and b.backend_ready_deadline_ms>Time.get_ticks_msec())
	var deadline:=b.backend_ready_deadline_ms
	b.phase="status"
	b.request_deadline_ms=Time.get_ticks_msec()-1
	b._process(0.0)
	check("repeated_probe_does_not_launch_duplicate",b.launches==1 and b.phase=="starting_backend" and b.backend_ready_deadline_ms==deadline)
	b.backend_ready_deadline_ms=Time.get_ticks_msec()-1
	b._process(0.0)
	check("startup_deadline_fails_once_and_unlocks",b.launches==1 and b.phase=="" and b.last_error.contains("did not become ready"))
	var existing:=fixture()
	existing.phase="status"
	existing._status_unavailable(true)
	check("connected_unresponsive_service_not_replaced",existing.launches==0 and existing.phase=="" and existing.last_error.contains("existing local service"))
	var wrong:=fixture()
	wrong.phase="status"
	wrong.local_baked_sha="a".repeat(64)
	var status:Dictionary={"projectRoot":"C:/different-project","projectLaunchRoot":"C:/different-project","worldSha":wrong.local_baked_sha,"worldId":Publication.current().id,"live":true,"sourceExists":true,"token":"x".repeat(32)}
	wrong._received(HTTPRequest.RESULT_SUCCESS,200,PackedStringArray(),JSON.stringify(status).to_utf8_buffer())
	check("identical_archive_other_project_rejected_before_post",wrong.phase=="" and wrong.last_error.contains("another project"))
	var match_path:=fixture()
	status.projectRoot=ProjectSettings.globalize_path("res://")
	check("same_project_identity_matches",match_path._status_matches_project(status))
	status.worldId="wrong.world.json"
	match_path.phase="status"
	match_path.local_baked_sha="a".repeat(64)
	match_path._received(HTTPRequest.RESULT_SUCCESS,200,PackedStringArray(),JSON.stringify(status).to_utf8_buffer())
	check("same_project_wrong_world_rejected_before_post",match_path.phase=="" and match_path.last_error.contains("Map changed"))
	print("NATIVE MAP BACKEND STARTUP: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)

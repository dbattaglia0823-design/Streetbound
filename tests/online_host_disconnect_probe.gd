extends SceneTree
## Real graceful host leave while an admitted guest is still connected.
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func check(label: String, ok: bool) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", label])
	if not ok: failures.append(label)

func wait_for(predicate: Callable) -> bool:
	for tick in range(300):
		if predicate.call(): return true
		await create_timer(0.05).timeout
	return predicate.call()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or not str(ProjectSettings.get_setting("application/config/custom_user_dir_name")).begins_with("Streetbound_Elevated"):
		push_error("Run only in the disposable Streetbound_Elevated QA profile.")
		quit(1)
		return
	var role := args[0]
	var port := int(args[1])
	var invite := args[2]
	var finished := invite + ".finished"
	var session := root.get_node("OnlineSession")
	if role == "host":
		check("host_starts", session.host_session("Disconnect Host", port))
		var file := FileAccess.open(invite, FileAccess.WRITE)
		file.store_string(session.get_invite_code())
		file.close()
		check("host_admitted_guest", await wait_for(func() -> bool:
			return session.players.size() == 2 and session.world_ready_peers.size() == 1))
		await create_timer(0.2).timeout
		# Leave through the normal user action while the guest remains connected.
		session.leave_session()
		check("guest_handles_real_host_leave", await wait_for(func() -> bool:
			return FileAccess.file_exists(finished)))
	else:
		check("guest_finds_invite", await wait_for(func() -> bool:
			return FileAccess.file_exists(invite)))
		check("guest_connects", session.join_invite(FileAccess.get_file_as_string(invite), "Disconnect Guest"))
		check("guest_admitted", await wait_for(func() -> bool:
			return session.active and session.players.size() == 2))
		session.mark_world_ready()
		check("guest_enters_reconnect_after_host_leave", await wait_for(func() -> bool:
			return session.reconnecting and not session.active))
		await create_timer(0.3).timeout
		session.leave_session()
		check("guest_can_leave_reconnect", not session.active and not session.joining and not session.reconnecting)
		if failures.is_empty():
			var file := FileAccess.open(finished, FileAccess.WRITE)
			file.store_string("PASS")
			file.close()
	print("ONLINE HOST DISCONNECT %s: %s" % [role.to_upper(), "PASS" if failures.is_empty() else str(failures)])
	quit(0 if failures.is_empty() else 1)

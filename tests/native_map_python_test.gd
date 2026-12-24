extends SceneTree
const Python=preload("res://scripts/dev/map_python.gd")
var failures:Array[String]=[]
func _initialize()->void:call_deferred("_run")
func check(label:String,ok:bool)->void:
	print("%s %s"%["PASS" if ok else "FAIL",label])
	if not ok:failures.append(label)
func _discover(name:String)->Array[String]:
	if name=="py.exe":return ["C:/Windows/py.exe"]
	if name=="python.exe":return ["C:/Users/Tester/AppData/Local/Microsoft/WindowsApps/python.exe","C:/Program Files/Inkscape/bin/python.exe"]
	return []
func _run()->void:
	var candidates:=Python.candidate_specs("Windows",_discover)
	check("store_alias_not_executed",candidates.size()==2)
	var tested:Array[String]=[]
	var fallback:=Python.choose(candidates,func(candidate:Dictionary)->bool:
		tested.append(str(candidate.program));return str(candidate.program).ends_with("Inkscape/bin/python.exe"))
	check("broken_py_launcher_falls_back_to_actual_python",tested.size()==2 and str(fallback.get("program","")).ends_with("Inkscape/bin/python.exe") and fallback.get("prefix",[]).is_empty())
	check("working_launcher_keeps_version_prefix",Python.arguments_python(candidates[0],PackedStringArray(["C:/map folder/script.py"]))==PackedStringArray(["-3","C:/map folder/script.py"]))
	check("all_failed_interpreters_return_no_selection",Python.choose(candidates,func(_candidate:Dictionary)->bool:return false).is_empty())
	var selected:=Python.resolve()
	check("actual_native_python_capability_probe",not selected.is_empty())
	var result:=Python.run(PackedStringArray(["-c","print('native-python-executed')"]))
	check("actual_python_executes_without_shell",int(result.code)==0 and str(result.output).contains("native-python-executed"))
	print("NATIVE MAP PYTHON: ","PASS" if failures.is_empty() else str(failures))
	quit(0 if failures.is_empty() else 1)

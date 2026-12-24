extends RefCounted
## Locate a real working Python, not just a launcher executable. Windows can
## have py.exe installed without a registered interpreter, and Store aliases
## may open a purchase/install dialog instead of running Python.
const PROBE := "import sys, json, hashlib, pathlib, http.server, threading, zipfile, xml.etree.ElementTree; sys.exit(1) if sys.version_info < (3, 9) else print('STREETBOUND_MAP_PYTHON_OK')"
const ERROR_MESSAGE := "Working Python 3.9+ is required for map rebuilds. Install Python from python.org or use a working Python on PATH. Your draft has not been published."

static func _where(name:String)->Array[String]:
	var output:Array=[]
	var paths:Array[String]=[]
	if OS.execute("where.exe",PackedStringArray([name]),output,true)!=0:return paths
	for line in str(output[0] if not output.is_empty() else "").replace("\r","").split("\n",false):
		var location:=line.strip_edges()
		if not location.is_empty():paths.append(location)
	return paths

static func candidate_specs(platform:String,discover:Callable)->Array[Dictionary]:
	var result:Array[Dictionary]=[]
	if platform=="Windows":
		for name in ["py.exe","python.exe","python3.exe"]:
			for raw in discover.call(name):
				var path:=str(raw).strip_edges()
				var normalized:=path.replace("\\","/").to_lower()
				if path.is_empty() or "/windowsapps/" in normalized or not normalized.ends_with("/"+name):continue
				var item:Dictionary={"program":path,"prefix":PackedStringArray(["-3"] if name=="py.exe" else [])}
				if not result.has(item):result.append(item)
	else:
		for name in ["python3","python"]:
			result.append({"program":name,"prefix":PackedStringArray()})
	return result

static func _works(candidate:Dictionary)->bool:
	var args:PackedStringArray=candidate.prefix.duplicate()
	args.append_array(PackedStringArray(["-I","-c",PROBE]))
	var output:Array=[]
	return OS.execute(str(candidate.program),args,output,true)==0 and str(output).contains("STREETBOUND_MAP_PYTHON_OK")

static func choose(candidates:Array[Dictionary],probe:Callable)->Dictionary:
	for candidate in candidates:
		if bool(probe.call(candidate)):return candidate
	return {}

static func resolve()->Dictionary:
	return choose(candidate_specs(OS.get_name(),_where),_works)

static func arguments_python(candidate:Dictionary,args:PackedStringArray)->PackedStringArray:
	var result:PackedStringArray=candidate.prefix.duplicate()
	result.append_array(args)
	return result

static func run(args:PackedStringArray)->Dictionary:
	var selected:=resolve()
	if selected.is_empty():return {"code":-1,"output":ERROR_MESSAGE}
	var output:Array=[]
	var code:=OS.execute(str(selected.program),arguments_python(selected,args),output,true)
	return {"code":code,"output":str(output[0]) if not output.is_empty() else ""}

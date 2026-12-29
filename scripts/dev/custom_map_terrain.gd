extends Node2D
const PPM=20.0
const Roads=preload("res://scripts/world/coast_roads.gd")
const Ground=preload("res://scripts/world/coast_chunk.gd")
const HeightField=preload("res://scripts/world/authored_height_field.gd")
var height_key: String=""
var height_texture: ImageTexture
const COLORS={"grass":"#a3b789","forest":"#658768","city":"#a7ada8","beach":"#d7c89b","mountain":"#8b9992","rock":"#9d9c8d","desert":"#d6bd83","farmland":"#9eae73","dirt":"#795b3d","gravel":"#827e70","asphalt":"#737776"}
var doc: Dictionary={}
var land_material: ShaderMaterial
var water_material: ShaderMaterial
var water_cache: Dictionary={}
var terrain_stamp:=-1
var rebuild_count:=0
func update_map(source: Dictionary) -> void:
 var terrain_only: Dictionary={"world":source.world,"regions":source.regions,"terrainHeight":source.get("terrainHeight",{})}
 var stamp: int=hash(terrain_only)
 if stamp==terrain_stamp:return
 terrain_stamp=stamp;rebuild_count+=1
 doc=terrain_only.duplicate(true)
 if land_material==null:
  land_material=ShaderMaterial.new();land_material.shader=preload("res://scripts/world/mountain_ground.gdshader")
  var blank:=Image.create(1,1,false,Image.FORMAT_RGBA8);blank.fill(Color(0,0,0,0))
  land_material.set_shader_parameter("relief",ImageTexture.create_from_image(blank))
  water_material=ShaderMaterial.new();water_material.shader=preload("res://scripts/dev/custom_water.gdshader")
 for child in get_children():remove_child(child);child.queue_free()
 var extent:=Vector2(doc.world.width,doc.world.height)
 var height_source: Dictionary=doc.get("terrainHeight",{})
 var field_key:=JSON.stringify(height_source).sha256_text()
 if field_key!=height_key:
  height_key=field_key;height_texture=HeightField.texture(height_source)
 HeightField.bind_material(land_material,height_texture,extent)
 var base={"base_layer":true,"biome":doc.world.get("base","grass"),"points":[{"x":0,"y":0},{"x":extent.x,"y":0},{"x":extent.x,"y":extent.y},{"x":0,"y":extent.y}]}
 var ordered: Array=doc.regions.duplicate()
 # Explicit original indices make equal-layer ordering stable in Godot.
 var indices: Array=range(ordered.size())
 indices.sort_custom(func(a: int,b: int)->bool:
  var first:=int(ordered[a].get("drawOrder",-1))
  var second:=int(ordered[b].get("drawOrder",-1))
  return a<b if first==second else first<second)
 var layers: Array=[base]
 for index in indices:layers.append(ordered[index])
 # Use the exact same material-boundary decisions as the playable archive.
 var policy_source: Array=[]
 for region in layers:
  var raw: Array=[]
  for point in region.points:raw.append([point.x,point.y])
  policy_source.append({"kind":region.biome,"points":raw,"editor_base_terrain":bool(region.get("base_layer",false)),"editor_draw_order":int(region.get("drawOrder",-1))})
 var widths:=Ground.terrain_transition_widths(policy_source)
 for region_index in layers.size():
  var region: Dictionary=layers[region_index]
  var points:=PackedVector2Array()
  for p in region.points:points.append(Vector2(p.x,p.y)*PPM)
  if points.size()<3 or Geometry2D.triangulate_polygon(points).is_empty():continue
  var canvas:=Node2D.new();var water: bool=region.biome in ["lake","ocean"]
  canvas.material=water_material if water else land_material
  canvas.z_as_relative=false
  canvas.z_index=-12 if bool(region.get("base_layer",false)) else Roads.surface_draw_z(int(region.get("drawOrder",-1)),0)
  add_child(canvas)
  if water:
   var holes: Array=[];var following:=false
   for later in layers:
    if later==region:following=true;continue
    if following and later.biome not in ["lake","ocean"]:holes.append(later.points)
   var key:=JSON.stringify([region,holes])
   if not water_cache.has(key):
    if water_cache.size()>32:water_cache.clear()
    var shader:=water_material.duplicate() as ShaderMaterial
    var field:=shore_field(region.points,holes)
    shader.set_shader_parameter("shore_distance",field.texture)
    shader.set_shader_parameter("shore_bounds",Vector4(field.bounds.position.x,field.bounds.position.y,field.bounds.size.x,field.bounds.size.y))
    shader.set_shader_parameter("distance_scale",field.scale)
    shader.set_shader_parameter("ocean",region.biome=="ocean")
    water_cache[key]=shader
   canvas.material=water_cache[key]
   canvas.draw.connect(func():canvas.draw_colored_polygon(points,Color.WHITE))
  else:
   var biome: String=region.biome
   var ink: Color=Ground.PAVED_COLORS.get(biome,Color(COLORS.get(biome,"#a3b789")))
   var source_points:=PackedVector2Array()
   if not bool(region.get("base_layer",false)):
    for p in points:source_points.append(p/PPM)
   var width:=float(widths.get(region_index,0.0))
   canvas.draw.connect(func():Ground.draw_feathered_terrain(canvas,points,ink,biome,source_points,Vector2.ZERO,false,width))

func shore_field(points: Array,holes: Array) -> Dictionary:
 var bounds:=Rect2(Vector2(points[0].x,points[0].y),Vector2.ZERO)
 for p in points:bounds=bounds.expand(Vector2(p.x,p.y))
 var cell:=maxf(.25,maxf(bounds.size.x,bounds.size.y)/256.0)
 bounds=bounds.grow(cell*2)
 var width:=maxi(4,ceili(bounds.size.x/cell));var height:=maxi(4,ceili(bounds.size.y/cell))
 bounds.size=Vector2(width,height)*cell
 var distances:=PackedFloat32Array();distances.resize(width*height);distances.fill(0)
 fill_mask(distances,width,height,bounds.position,cell,points,100000.0)
 for hole in holes:fill_mask(distances,width,height,bounds.position,cell,hole,0)
 for y in range(1,height-1):
  for x in range(1,width-1):
   var i:=y*width+x
   distances[i]=minf(distances[i],minf(minf(distances[i-1],distances[i-width])+1,minf(distances[i-width-1],distances[i-width+1])+1.4142))
 for y in range(height-2,0,-1):
  for x in range(width-2,0,-1):
   var i:=y*width+x
   distances[i]=minf(distances[i],minf(minf(distances[i+1],distances[i+width])+1,minf(distances[i+width-1],distances[i+width+1])+1.4142))
 var image:=Image.create(width,height,false,Image.FORMAT_RF)
 for y in height:
  for x in width:image.set_pixel(x,y,Color(maxf(0,distances[y*width+x]-.5)*cell,0,0))
 return {"texture":ImageTexture.create_from_image(image),"bounds":bounds,"scale":1.0}

func fill_mask(distances: PackedFloat32Array,width: int,height: int,origin: Vector2,cell: float,points: Array,value: float) -> void:
 for y in height:
  var at: float=origin.y+(y+.5)*cell;var intersections: Array[float]=[]
  for i in points.size():
   var a: Dictionary=points[i];var b: Dictionary=points[(i+1)%points.size()]
   if (a.y>at)!=(b.y>at):intersections.append(float(a.x)+(at-float(a.y))*(float(b.x)-float(a.x))/(float(b.y)-float(a.y)))
  intersections.sort()
  for i in range(0,intersections.size()-1,2):
   for x in range(maxi(0,ceili((intersections[i]-origin.x)/cell-.5)),mini(width,ceili((intersections[i+1]-origin.x)/cell-.5))):distances[y*width+x]=value

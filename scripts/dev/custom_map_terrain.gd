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
var canvas_rebuild_count:=0
var region_canvases: Dictionary={}
func update_map(source: Dictionary) -> void:
 var terrain_only: Dictionary={"world":source.world,"regions":source.regions,"terrainHeight":source.get("terrainHeight",{})}
 var stamp: int=hash(terrain_only)
 if stamp==terrain_stamp:return
 terrain_stamp=stamp;rebuild_count+=1
 var height_changed: bool=doc.is_empty() or doc.get("terrainHeight",{})!=terrain_only.terrainHeight
 doc=terrain_only.duplicate(true)
 if land_material==null:
  land_material=ShaderMaterial.new();land_material.shader=preload("res://scripts/world/mountain_ground.gdshader")
  var blank:=Image.create(1,1,false,Image.FORMAT_RGBA8);blank.fill(Color(0,0,0,0))
  land_material.set_shader_parameter("relief",ImageTexture.create_from_image(blank))
  water_material=ShaderMaterial.new();water_material.shader=preload("res://scripts/dev/custom_water.gdshader")
 var extent:=Vector2(doc.world.width,doc.world.height)
 var height_source: Dictionary=doc.get("terrainHeight",{})
 if height_changed:
  height_key=JSON.stringify(height_source).sha256_text();height_texture=HeightField.texture(height_source)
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
 # Each retained canvas contains immutable geometry and draw parameters.
 # Ordered IDs are independent from display order so editing one plot does
 # not recreate the rest. Reorder siblings even when their ink is reused.
 var active: Dictionary={}
 var order: Array[Node2D]=[]
 var bounds: Array[Rect2]=[]
 for layer in layers:bounds.append(polygon_bounds(layer.points))
 for region_index in layers.size():
  var region: Dictionary=layers[region_index]
  var identity: String="@base" if bool(region.get("base_layer",false)) else str(region.get("id","@index-%d"%region_index))
  var water: bool=region.biome in ["lake","ocean"]
  var width:=float(widths.get(region_index,0.0))
  var z: int=-12 if bool(region.get("base_layer",false)) else Roads.surface_draw_z(int(region.get("drawOrder",-1)),0)
  var holes: Array=water_holes(layers,bounds,region_index) if water else []
  var water_key: String=JSON.stringify([region.biome,region.points,holes]) if water else ""
  # A boundary width change in another region also invalidates its canvas.
  # Only draw inputs matter: a name change doesn't replace visible ink.
  var key:=JSON.stringify([region.biome,region.points,z,width,water_key,bool(region.get("base_layer",false))])
  var old: Dictionary=region_canvases.get(identity,{})
  var canvas: Node2D
  if old.get("key","")==key and is_instance_valid(old.get("canvas")):
   canvas=old.canvas
  else:
   var points:=PackedVector2Array()
   for point in region.points:points.append(Vector2(point.x,point.y)*PPM)
   if points.size()<3 or Geometry2D.triangulate_polygon(points).is_empty():continue
   canvas=Node2D.new()
   canvas.z_as_relative=false
   canvas.z_index=z
   if water:
    if not water_cache.has(water_key):
     if water_cache.size()>32:water_cache.clear()
     var shader:=water_material.duplicate() as ShaderMaterial
     var field:=shore_field(region.points,holes)
     shader.set_shader_parameter("shore_distance",field.texture)
     shader.set_shader_parameter("shore_bounds",Vector4(field.bounds.position.x,field.bounds.position.y,field.bounds.size.x,field.bounds.size.y))
     shader.set_shader_parameter("distance_scale",field.scale)
     shader.set_shader_parameter("ocean",region.biome=="ocean")
     water_cache[water_key]=shader
    canvas.material=water_cache[water_key]
    canvas.draw.connect(func():canvas.draw_colored_polygon(points,Color.WHITE))
   else:
    canvas.material=land_material
    var biome: String=region.biome
    var ink: Color=Ground.PAVED_COLORS.get(biome,Color(COLORS.get(biome,"#a3b789")))
    var source_points:=PackedVector2Array()
    if not bool(region.get("base_layer",false)):
     for point in points:source_points.append(point/PPM)
    canvas.draw.connect(func():Ground.draw_feathered_terrain(canvas,points,ink,biome,source_points,Vector2.ZERO,false,width))
   add_child(canvas)
   canvas_rebuild_count+=1
  active[identity]={"canvas":canvas,"key":key}
  order.append(canvas)
 # Remove superseded/hidden/deleted ink before arranging same-Z siblings.
 for identity in region_canvases:
  var prior: Node2D=region_canvases[identity].canvas
  if is_instance_valid(prior) and (not active.has(identity) or active[identity].canvas!=prior):
   remove_child(prior);prior.queue_free()
 region_canvases=active
 for index in order.size():
  if order[index].get_index()!=index:move_child(order[index],index)


static func polygon_bounds(points: Array) -> Rect2:
 if points.is_empty():return Rect2()
 var bounds:=Rect2(Vector2(points[0].x,points[0].y),Vector2.ZERO)
 for point in points:bounds=bounds.expand(Vector2(point.x,point.y))
 return bounds


## A hole writes zero only, so land outside the water polygon's bounding
## box cannot change a single raster sample (including the zero-valued
## padded exterior). Conservative inclusive rectangles preserve exact
## scanline behavior for all overlapping land and shared boundaries.
static func water_holes(layers:Array,bounds:Array[Rect2],index:int)->Array:
 var holes: Array=[]
 for later in range(index+1,layers.size()):
  if layers[later].biome in ["lake","ocean"]:continue
  if bounds[index].intersects(bounds[later],true):holes.append(layers[later].points)
 return holes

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

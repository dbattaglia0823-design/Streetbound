extends RefCounted
## Exact building edge and corner snapping in world metres. Authoring permits
## intentional overlaps; snapping never performs collision separation.
const EDGE_SNAP_RADIUS_M:=3.5
const CORNER_ALIGN_RADIUS_M:=1.5

static func _consider(at: Vector2,candidate: Vector2,tolerance: float,
		alignment: bool,best: Dictionary) -> Dictionary:
	var distance: float=at.distance_to(candidate)
	if distance>tolerance+0.000001:return best
	# Prefer an exact corner/centre join to a slightly closer edge-only join
	# only when the two corrections are very similar.
	var score: float=distance-(0.9 if alignment else 0.0)
	if score<float(best.get("score",INF)):
		return {"position":candidate,"score":score,"distance":distance}
	return best

## Returns an exact snapped position, not rounded to the editor's metre grid.
## Empty means no nearby edge or corner; callers may then use ordinary grid snap.
static func match(at: Vector2,size: Vector2,angle: float,neighbors: Array,
		tolerance: float=EDGE_SNAP_RADIUS_M) -> Dictionary:
	var best: Dictionary={}
	var own_half: Vector2=size*.5
	for other in neighbors:
		var center: Vector2=other.p
		var remote_size: Vector2=other.size
		var remote_angle: float=float(other.angle)
		var remote_half: Vector2=remote_size*.5
		# Rotate-correct corner anchors also work for dissimilar roof angles.
		for own_x in [-1.0,1.0]:
			for own_y in [-1.0,1.0]:
				var own_corner:=Vector2(own_half.x*own_x,own_half.y*own_y).rotated(angle)
				for other_x in [-1.0,1.0]:
					for other_y in [-1.0,1.0]:
						var remote_corner:=Vector2(remote_half.x*other_x,remote_half.y*other_y).rotated(remote_angle)
						var candidate: Vector2=center+remote_corner-own_corner
						# Coincident/internal corners are not exterior joins. Leave
						# overlapping footprints exactly where the author placed them.
						var min_extent: float=minf(minf(size.x,size.y),minf(remote_size.x,remote_size.y))
						if candidate.distance_to(center)>=min_extent*.8:
							best=_consider(at,candidate,tolerance,true,best)
		# A parallel pair can share a wall without requiring their corners to
		# match. Include two-axis centre/corner anchors as precise alternatives.
		var turn: float=wrapf(angle-remote_angle,-PI,PI)
		if absf(sin(turn*2.0))>.01:continue
		var own: Vector2=size if absf(cos(turn))>.5 else Vector2(size.y,size.x)
		var half: Vector2=(own+remote_size)*.5
		var local: Vector2=(at-center).rotated(-remote_angle)
		for axis in 2:
			var across: int=1-axis
			for side in [-1.0,1.0]:
				var face: float=side*half[axis]
				# The closest point on the wall is allowed to slide along it.
				# Do not pull to a corner when farther than the corner radius.
				var plain: Vector2=local
				plain[axis]=face
				if absf(local[across])<=half[across]+tolerance:
					best=_consider(at,center+plain.rotated(remote_angle),tolerance,false,best)
				var centre_offset: float=(remote_size[across]-own[across])*.5
				for anchor in [0.0,centre_offset,-centre_offset,
						half[across],-half[across]]:
					if absf(local[across]-anchor)>CORNER_ALIGN_RADIUS_M:continue
					var aligned: Vector2=plain
					aligned[across]=anchor
					best=_consider(at,center+aligned.rotated(remote_angle),tolerance,true,best)
	return best

static func position(at: Vector2,size: Vector2,angle: float,neighbors: Array,
		tolerance: float=EDGE_SNAP_RADIUS_M,clearance: float=0.0) -> Vector2:
	var found: Dictionary=match(at,size,angle,neighbors,tolerance)
	return Vector2(found.position) if not found.is_empty() else at

# Only the five original attached-row facades have deliberately blank canvas
# margins at each party wall. Do not infer rowhouse semantics from "skinny".
static func attached_asset(path: String) -> bool:
	var clean:=path.trim_prefix("res://assets/").to_lower()
	for i in range(1,6):
		if clean=="map building assets/buildings/city buildings/connectedbuilding%d.png"%i:return true
	return false

static func _overlap(a: Vector2,ar: Rect2,aa: float,b: Vector2,br: Rect2,ba: float) -> bool:
	var delta: Vector2=(a+ar.get_center().rotated(aa))-(b+br.get_center().rotated(ba))
	for axis in [Vector2.RIGHT.rotated(aa),Vector2.DOWN.rotated(aa),Vector2.RIGHT.rotated(ba),Vector2.DOWN.rotated(ba)]:
		var reach: float=axis.rotated(-aa).abs().dot(ar.size*.5)+axis.rotated(-ba).abs().dot(br.size*.5)
		if absf(delta.dot(axis))>=reach-.015:return false
	return true

## Same-facing facade rows meet at fitted X walls and aligned +Y fronts.
## A proposed snap must not insert a third overlapping collider.
static func attached_match(at: Vector2,rect: Rect2,angle: float,neighbors: Array) -> Dictionary:
	var best: Dictionary={}
	for other in neighbors:
		if not other.has("attached_rect") or bool(other.get("blocker_only",false)):continue
		var turn:=wrapf(angle-float(other.angle),-PI,PI)
		if absf(turn)>.001:continue
		var remote: Rect2=other.attached_rect
		for side in [-1,1]:
			var x:=remote.end.x-rect.position.x if side==1 else remote.position.x-rect.end.x
			var local:=Vector2(x,remote.end.y-rect.end.y)
			var candidate:Vector2=Vector2(other.p)+local.rotated(angle)
			if candidate.distance_to(at)>EDGE_SNAP_RADIUS_M:continue
			var blocked:=false
			for third in neighbors:
				if third==other:continue
				var bounds:Rect2=third.get("attached_rect",Rect2(-Vector2(third.size)*.5,Vector2(third.size)))
				if _overlap(candidate,rect,angle,Vector2(third.p),bounds,float(third.angle)):
					blocked=true;break
			if not blocked:best=_consider(at,candidate,EDGE_SNAP_RADIUS_M,true,best)
	return best

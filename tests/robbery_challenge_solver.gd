extends RefCounted
## Test-only public-board player; never loaded by the game. Keep a memory
## dictionary between actual action messages. Does not inspect private
## challenge state, RNG, hidden cards, or a memorized sequence after Ready.

static func next_action(session:RefCounted,memory:Dictionary)->int:
	var view:Dictionary=session.challenge_view()
	if view.is_empty() or view.phase=="complete":return -1
	var kind:String=view.kind
	var tiles:Array=view.tiles
	var enabled:Array=tiles.filter(func(t:Dictionary)->bool:return not bool(t.disabled))
	match kind:
		"generic":
			for tile in enabled:
				if int(tile.symbol)==int(view.sequence[0]):return int(tile.id)
		"convenience":
			for tile in enabled:
				if int(tile.symbol)==int(view.sequence[view.progress]):return int(tile.id)
		"warehouse":
			# Public subset sum, prefer minimum changes and deselect first so
			# intermediate UI commands never overshoot the displayed goal.
			var current:=0
			for tile in tiles:
				if tile.selected:current|=1<<int(tile.id)
			var best:=-1;var cost:=999
			for mask in range(1,1<<tiles.size()):
				var total:=0;var changes:=0
				for tile in tiles:
					var bit:=1<<int(tile.id)
					if mask&bit:total+=int(tile.label)
					if (mask&bit)!=(current&bit):changes+=1
				if total==int(view.goal) and changes<cost:best=mask;cost=changes
			if best<0:return -1
			for tile in enabled:
				var bit:=1<<int(tile.id)
				if (current&bit) and not (best&bit):return int(tile.id)
			for tile in enabled:
				var bit:=1<<int(tile.id)
				if (best&bit) and not (current&bit):return int(tile.id)
		"jewelry":
			for tile in enabled:
				if int(tile.symbol)!=int(view.sequence[int(tile.id)]):return int(tile.id)
		"pawn":
			if view.phase=="reveal":
				memory["pawn"]=view.sequence.duplicate()
				return 6
			var sequence:Array=memory.get("pawn",[])
			if int(view.progress)>=sequence.size():return -1
			for tile in enabled:
				if int(tile.symbol)==int(sequence[view.progress]):return int(tile.id)
		"bank":
			var seen:Dictionary=memory.get("bank",{})
			var disabled_counts:Dictionary={}
			for tile in tiles:
				var symbol:=int(tile.symbol);var id:=int(tile.id)
				if symbol>=0:seen[id]=symbol
				if symbol>=0 and tile.disabled and tile.selected:disabled_counts[symbol]=int(disabled_counts.get(symbol,0))+1
			memory.bank=seen
			# Matched symbols occur twice; an unpaired face-up card occurs
			# once in the disabled group. A mismatched pair remains enabled.
			var open_symbol:=-1
			for symbol in disabled_counts:
				if int(disabled_counts[symbol])==1:open_symbol=int(symbol);break
			if open_symbol>=0:
				for tile in enabled:
					if int(seen.get(int(tile.id),-1))==open_symbol:return int(tile.id)
				for tile in enabled:
					if not seen.has(int(tile.id)):return int(tile.id)
			else:
				for a in enabled:
					for b in enabled:
						if a.id!=b.id and seen.has(int(a.id)) and seen.has(int(b.id)) and int(seen[int(a.id)])==int(seen[int(b.id)]):return int(a.id)
				for tile in enabled:
					if not seen.has(int(tile.id)):return int(tile.id)
	return -1

static func solve(session:RefCounted,memory:Dictionary={},cadence:float=0.0)->bool:
	# Each step uses exactly the same public command validator as a popup or
	# host. Cadence lets tests simulate real elapsed interaction time.
	for _step in 64:
		var view:Dictionary=session.challenge_view()
		if view.get("phase","")=="complete":return true
		var tile:=next_action(session,memory)
		if tile<0:return false
		if cadence>0.0:session.tick(cadence)
		if not session.apply_action("challenge",tile):return false
	return false

extends RefCounted
## The browser builder's workspace, using native controls and the live world.
const MiniMap=preload("res://scripts/dev/native_editor_minimap.gd")
const TransformArrows=preload("res://scripts/dev/native_transform_arrows.gd")
const INK=Color("#eaf0f7")
const MUTED=Color("#94a7bd")

static func heading(parent: Node, text: String) -> Label:
	var label:=Label.new();label.text=text;label.add_theme_color_override("font_color",MUTED)
	label.add_theme_font_size_override("font_size",11);parent.add_child(label);return label

static func field(parent: Node, title: String, control: Control) -> void:
	heading(parent,title);control.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	parent.add_child(control)

static func column(panel: Node) -> VBoxContainer:
	var box:=VBoxContainer.new();box.add_theme_constant_override("separation",7)
	panel.add_child(box);return box

static func scroll_column(panel: Node) -> VBoxContainer:
	var scroll:=ScrollContainer.new();scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var box:=column(scroll);box.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	return box

## Menus use native PopupMenu navigation and the exact existing callbacks.
## Explicit IDs remain stable across separators and compact layout changes.
static func actions_menu(e,parent:Node,label:String,identity:String,entries:Array)->MenuButton:
	var menu:=MenuButton.new();menu.name=identity;menu.text=label+" ▾";menu.flat=false
	menu.focus_mode=Control.FOCUS_ALL;menu.custom_minimum_size=Vector2(0,33)
	menu.add_theme_font_size_override("font_size",12)
	var normal:=StyleBoxFlat.new();normal.bg_color=Color("#1d2b3d");normal.border_color=Color("#334257")
	normal.set_border_width_all(1);normal.set_corner_radius_all(8);normal.set_content_margin_all(6)
	menu.add_theme_stylebox_override("normal",normal)
	var hover:=normal.duplicate() as StyleBoxFlat;hover.bg_color=Color("#44382b");hover.border_color=e.ACCENT
	menu.add_theme_stylebox_override("hover",hover);menu.add_theme_stylebox_override("pressed",hover)
	parent.add_child(menu)
	var popup:=menu.get_popup();popup.name=identity+"Items"
	var popup_skin:=StyleBoxFlat.new();popup_skin.bg_color=Color("#101d2c");popup_skin.border_color=Color("#40536b")
	popup_skin.set_border_width_all(1);popup_skin.set_corner_radius_all(6);popup_skin.set_content_margin_all(6)
	popup.add_theme_stylebox_override("panel",popup_skin)
	var popup_hover:=popup_skin.duplicate() as StyleBoxFlat;popup_hover.bg_color=Color("#33483f");popup_hover.border_color=Color("#68ede0")
	popup.add_theme_stylebox_override("hover",popup_hover)
	popup.add_theme_color_override("font_color",INK);popup.add_theme_color_override("font_hover_color",Color("#68ede0"))
	popup.add_theme_color_override("font_separator_color",MUTED)
	popup.add_theme_font_size_override("font_size",13)
	popup.add_theme_constant_override("v_separation",8)
	var callbacks:Dictionary={}
	for entry in entries:
		if entry.size()==1:popup.add_separator(str(entry[0]));continue
		var id:int=int(entry[0]);popup.add_item(str(entry[1]),id);callbacks[id]=entry[2]
		if entry.size()>3:popup.set_item_tooltip(popup.get_item_index(id),str(entry[3]))
	popup.id_pressed.connect(func(id:int):
		if callbacks.has(id):callbacks[id].call())
	return menu

static func tool_button(e,parent:Node,caption:String,mode:String,tip:String)->Button:
	var button:Button=e._btn(caption,parent,e._choose_tool.bind(mode))
	button.custom_minimum_size.x=0;button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	button.tooltip_text=tip;e.mode_buttons[mode]=button
	return button

static func primary_button(button:Button,color:Color)->void:
	var skin:=button.get_theme_stylebox("normal").duplicate() as StyleBoxFlat
	skin.bg_color=Color("#243e41");skin.border_color=color
	button.add_theme_stylebox_override("normal",skin)
	button.add_theme_color_override("font_color",color)

static func build(e) -> void:
	var theme:=Theme.new();theme.default_font_size=13
	theme.set_color("font_color","Label",INK)
	for kind in ["LineEdit","OptionButton","SpinBox"]:
		var skin:=StyleBoxFlat.new();skin.bg_color=Color("#0d1622")
		skin.border_color=Color("#334257");skin.set_border_width_all(1)
		skin.set_corner_radius_all(5);skin.set_content_margin_all(6)
		theme.set_stylebox("normal",kind,skin)
	e.root_ui.theme=theme
	var header=e._panel(Vector2.ZERO,Vector2.ZERO);header.name="BuilderHeader"
	header.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	header.position=Vector2(10,8)
	# A content-sized flow row stays compact on desktop and wraps only
	# when the window is genuinely too narrow for all native hit targets.
	var row:=HFlowContainer.new();row.name="HeaderControls"
	row.add_theme_constant_override("h_separation",8);row.add_theme_constant_override("v_separation",5)
	header.add_child(row)
	var brand:=VBoxContainer.new();brand.name="MapPickerGroup";brand.size_flags_horizontal=Control.SIZE_SHRINK_BEGIN;row.add_child(brand)
	var title:=heading(brand,"STREETBOUND  /  WORLD DESIGN");title.add_theme_color_override("font_color",e.ACCENT)
	e.map_switcher.build(e,brand)
	e.map_switcher.selector.clip_text=true
	e.map_switcher.selector.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
	e.map_menu=actions_menu(e,row,"Map","MapActionsMenu",[
		[0,"New map…",func():e.map_switcher.show_create(e)],
		[1,"Fresh bundled copy…",func():e.map_switcher.show_fresh_copy(e),"Import independently without changing existing drafts or PLAY."],
		["Current draft"],
		[2,"Reload world",e._reload_world],
		[3,"Discard unsaved edits",e._discard_draft,"Restore the saved draft and remove its unsaved edits."]])
	e.map_menu.get_popup().set_item_disabled(e.map_menu.get_popup().get_item_index(2),true)
	e.apply_button=e._btn("Save to Game",row,e._apply_draft);e.apply_button.name="SaveMapButton"
	e.apply_button.tooltip_text="Save to Game • Ctrl+S"
	primary_button(e.apply_button,e.ACCENT)
	var test:Button=e._btn("Test Drive",row,e._test_drive);test.name="TestDriveButton"
	test.tooltip_text="Test this draft without changing PLAY • F6";primary_button(test,Color("#68ede0"))
	var edit_actions:=HBoxContainer.new();edit_actions.name="HeaderEditActions";edit_actions.add_theme_constant_override("separation",5);row.add_child(edit_actions)
	e.canvas_undo=e._btn("Undo",edit_actions,e._undo);e.canvas_undo.name="CanvasUndo";e.canvas_undo.custom_minimum_size.x=48
	e.canvas_undo.tooltip_text="Undo • Ctrl+Z"
	e.canvas_redo=e._btn("Redo",edit_actions,e._redo);e.canvas_redo.name="CanvasRedo";e.canvas_redo.custom_minimum_size.x=48
	e.canvas_redo.tooltip_text="Redo • Ctrl+Y"
	e.finish_button=e._btn("Finish",edit_actions,e._finish_shape);e.finish_button.name="CanvasFinish";e.finish_button.custom_minimum_size.x=70
	e.finish_button.tooltip_text="Finish • Enter";e.finish_button.hide()
	e.cancel_button=e._btn("Cancel",edit_actions,e._cancel_gesture);e.cancel_button.name="CanvasCancel";e.cancel_button.custom_minimum_size.x=53
	e.cancel_button.tooltip_text="Cancel • Esc";e.cancel_button.hide()
	for control:Control in [e.map_menu,e.apply_button,test,edit_actions]:
		control.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	var toolbar=e._panel(Vector2.ZERO,Vector2.ZERO);toolbar.name="BuilderTools"
	toolbar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	toolbar.offset_left=10;toolbar.offset_right=-10;toolbar.offset_top=74;toolbar.offset_bottom=131
	var tools:=HBoxContainer.new();tools.add_theme_constant_override("separation",5);toolbar.add_child(tools)
	tool_button(e,tools,"Select / Edit","move_prop","Select or move objects • V")
	var selection:=actions_menu(e,tools,"Selection","SelectionToolsMenu",[
		[0,"Box select",e._choose_tool.bind("select_box"),"B"],
		[1,"Road / path points",e._choose_tool.bind("anchor")]])
	e.tool_menu_modes[selection]=["select_box","anchor"]
	for i in selection.get_popup().item_count:selection.get_popup().set_item_as_radio_checkable(i,true)
	tools.add_child(VSeparator.new())
	tool_button(e,tools,"Road","draw_road","Draw road • R")
	tool_button(e,tools,"Terrain","draw_terrain","Draw terrain region • T")
	tool_button(e,tools,"Scenery","place:house","Place scenery • P")
	tool_button(e,tools,"Marker","place_marker","Place game marker • M")
	var draw:=actions_menu(e,tools,"Draw","DrawToolsMenu",[
		[0,"Parking lot",e._parking_tool],
		[1,"Sidewalk",e._choose_tool.bind("draw_sidewalk")],
		[2,"Guardrail",e._choose_tool.bind("draw_guardrail")],
		[3,"Circular road",e._choose_tool.bind("place_circle_road")],
		[4,"Stunt ramp",e._choose_tool.bind("place:stunt_ramp")],
		[5,"Dealership areas & stock",e._open_dealership_editor]])
	e.tool_menu_modes[draw]=["draw_sidewalk","draw_guardrail","place_circle_road","place:stunt_ramp","place_dealership"]
	for i in 5:draw.get_popup().set_item_as_radio_checkable(i,true)
	var events_button:Button=e._btn("Events",tools,e.open_event_browser);events_button.name="OpenEventsHub";e.event_hub_button=events_button
	events_button.custom_minimum_size.x=0;events_button.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	events_button.tooltip_text="Create or edit races, contracts, garages and locations."
	tools.add_child(VSeparator.new())
	tool_button(e,tools,"Pan","pan","Pan view • H or right/middle drag")
	actions_menu(e,tools,"Edit","EditActionsMenu",[
		[0,"Undo",e._undo,"Ctrl+Z"],[1,"Redo",e._redo,"Ctrl+Y"],
		[2,"History",e._open_history],[3,"Bulk edit",e._open_bulk_edit],
		["Selection"],[4,"Select all",e._select_all,"Ctrl+A"],[5,"Duplicate",e._duplicate_selected,"Ctrl+D"],
		[6,"Copy",e._copy_selected_group,"Ctrl+C"],[7,"Paste",e._paste_selected_group,"Ctrl+V"]])
	var build_tools:=actions_menu(e,tools,"Build / Tools","BuildToolsMenu",[
		[0,"Prefabs",e._open_prefabs],[1,"Build city",e._open_construction],
		[2,"Landscape",e._open_landscape],["Measure"],
		[3,"Measure points",e.workspace_tools.begin_measure],[4,"Measure selection",e.workspace_tools.measure_selection],
		["All tools"],[5,"Command palette",e._open_workspace_commands,"Ctrl+K"]])
	e.tool_menu_modes[build_tools]=["measure","landscape_brush","draw_river"]
	e.settings_panel=e._panel(Vector2.ZERO,Vector2.ZERO);e.settings_panel.name="ToolSettings"
	var left_tabs:=TabContainer.new();left_tabs.name="ToolAndWorldTabs";e.settings_tabs=left_tabs
	e.settings_panel.add_child(left_tabs)
	var tool_scroll:=ScrollContainer.new();tool_scroll.name="Tool"
	tool_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	left_tabs.add_child(tool_scroll)
	var settings:=column(tool_scroll);settings.size_flags_horizontal=Control.SIZE_EXPAND_FILL;tool_scroll.follow_focus=true
	var world_scroll:=ScrollContainer.new();world_scroll.name="World"
	world_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	left_tabs.add_child(world_scroll)
	var world_settings:=column(world_scroll);world_settings.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var events_scroll:=ScrollContainer.new();events_scroll.name="Events"
	events_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	left_tabs.add_child(events_scroll)
	var events:=column(events_scroll);events.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	e.build_event_browser(events)
	heading(settings,"TOOL / PLACEMENT SETTINGS")
	e.mode_label=Label.new();e.mode_label.text="SELECT / EDIT";settings.add_child(e.mode_label)
	e.hitbox_view_button=e._btn("Hitboxes: OFF",settings,e._toggle_hitbox_view)
	e.hitbox_view_button.tooltip_text="Show solid scenery collision footprints in the editor only. Does not change collisions or gameplay."
	e.grid_button=e._btn("Snap to grid: 1 m",settings,e._toggle_snap)
	e.grid_button.tooltip_text="Align free placement to the selected grid spacing. Building edge and corner snaps take precedence."
	var spacing: SpinBox=e._number(settings,"Grid spacing m",.25,100,1)
	spacing.step=.25;spacing.value=1
	spacing.value_changed.connect(e._set_grid_spacing)
	var angle: SpinBox=e._number(settings,"Angle snap ° (0 = off)",0,90,0)
	angle.step=5;angle.value=0;angle.value_changed.connect(e._set_angle_spacing)
	e.building_snap_button=e._btn("Building edges: on",settings,e._toggle_building_snap)
	e.building_snap_button.tooltip_text="Snap building walls and corners exactly together, ignoring the grid. Buildings may overlap intentionally. Hold Alt to bypass all snaps."
	e.map_switcher.build_publish_ui(e,world_settings)
	e._btn("Environmental finishing",world_settings,func():e.workspace_tools.open_environment_finishing())
	e._btn("Dealership areas & stock",world_settings,e._open_dealership_editor)
	e._btn("Gameplay authoring",world_settings,func():e.gameplay_authoring.open(e))
	e._btn("World Validation Center",world_settings,func():e.gameplay_authoring.open_validation(e))
	heading(world_settings,"MAP BUILDER PERFORMANCE")
	for item in [["Keep recent detail tiles","warm_tile_cache"],["Adaptive tile streaming","adaptive_tile_streaming"],["Optimize live drag previews","optimize_drag"],["Show performance statistics","performance_stats"]]:
		var setting: String=str(item[1])
		var toggle:=CheckButton.new()
		toggle.text=str(item[0]);toggle.button_pressed=bool(e.get(setting))
		toggle.toggled.connect(func(value: bool)->void:
			e.set(setting,value);e._apply_performance_settings())
		world_settings.add_child(toggle)
	var budget: SpinBox=e._number(world_settings,"Tile build budget (ms)",2,16,5)
	budget.value_changed.connect(func(value: float)->void:e.tile_budget_ms=value;e._apply_performance_settings())
	e.sidewalk_settings=column(settings);heading(e.sidewalk_settings,"SIDEWALK")
	e.sidewalk_width=e._number(e.sidewalk_settings,"Walk width m",.8,12,3);e.sidewalk_width.step=.1;e.sidewalk_width.value=3
	e.guardrail_settings=column(settings);heading(e.guardrail_settings,"GUARDRAIL")
	e.guardrail_width=e._number(e.guardrail_settings,"Rail width m",.35,2.5,.65)
	e.guardrail_width.step=.05;e.guardrail_width.value=.65
	e.tool_options=VBoxContainer.new();settings.add_child(e.tool_options)
	e.race_settings=column(e.tool_options);e.race_editor.build(e,e.race_settings)
	e.gate_shape_edit.build(e,e.tool_options)
	e.dealership_settings=column(e.tool_options);heading(e.dealership_settings,"DEALERSHIP PLACEMENT")
	e._btn("Dealership areas & stock",e.dealership_settings,e._open_dealership_editor)
	e.road_settings=column(e.tool_options);heading(e.road_settings,"ROAD DESIGNER")
	heading(e.road_settings,"Road type")
	e.road_preset=e._options(e.road_settings,"Road type",e.ROAD_PRESETS)
	e._label_road_presets(e.road_preset)
	e.road_preset.item_selected.connect(e._change_road_preset)
	# Internal legacy selectors retain the source schema and existing geometry tools.
	e.road_class=e._options(e.road_settings,"Internal road class",["city","highway","street","track","alley","onramp","railway","country","mountain"])
	e.road_class.hide()
	e.road_class.set_item_text(3,"Race track")
	e.road_class.set_item_text(4,"Alleyway")
	e.road_class.set_item_text(5,"On-ramp / off-ramp")
	e.road_surface=e._options(e.road_settings,"Internal road surface",["asphalt","concrete","gravel","dirt","track","sand"])
	e.road_surface.hide()
	e.road_width=e._number(e.road_settings,"Width (m)",6,160,10)
	e.road_sidewalk_width=e._number(e.road_settings,"Sidewalk m",0,8,3.696)
	e.road_sidewalk_width.step=0.1
	e.road_sidewalk_width.value=3.7
	e.road_sidewalk_width.tooltip_text="Automatic sidewalk width per side on ground-level city roads. 0 disables sidewalks."
	e.road_sidewalk_width.value_changed.connect(e._change_sidewalk_width)
	e.road_lanes=e._number(e.road_settings,"Lanes",1,6,2)
	e.road_class.item_selected.connect(e._change_road_type)
	e.road_surface.item_selected.connect(e._change_road_surface)
	for spin in [e.road_width,e.road_lanes]:spin.value_changed.connect(func(_value: float)->void:e._change_road_settings())
	e.road_elevation_controls=column(e.road_settings)
	e.rail_tunnel_controls=column(e.road_elevation_controls)
	heading(e.rail_tunnel_controls,"RAILWAY EDGE TUNNEL")
	e.rail_tunnel_start=e._number(e.rail_tunnel_controls,"Tunnel start %",0,100,25)
	e.rail_tunnel_start.step=.0001
	e.rail_tunnel_start.tooltip_text="Select the start of the final tunnel section. Only 10 m total to the map edge is required."
	e._btn("Use selected point as tunnel start",e.rail_tunnel_controls,e._rail_use_selected_point)
	e._btn("Set 10 m from nearest edge",e.rail_tunnel_controls,e._rail_set_minimum_edge)
	e.rail_tunnel_access=CheckButton.new();e.rail_tunnel_access.text="Allow player entry";e.rail_tunnel_controls.add_child(e.rail_tunnel_access)
	e._btn("Add edge tunnel",e.rail_tunnel_controls,e._apply_rail_tunnels)
	e.rail_tunnel_list=OptionButton.new();e.rail_tunnel_controls.add_child(e.rail_tunnel_list)
	e._btn("Toggle selected map-edge access",e.rail_tunnel_controls,e._toggle_saved_rail_entry)
	e._btn("Remove selected tunnel",e.rail_tunnel_controls,e._remove_rail_tunnel)
	e.rail_tunnel_controls.hide()
	e.regular_structure_controls=column(e.road_elevation_controls)
	heading(e.regular_structure_controls,"Road structure")
	e.road_structure=OptionButton.new()
	for choice in [["Regular road","regular"],["Tunnel","tunnel"],["Underground area","underground"],["Overpass","overpass"],["Legacy custom profile","legacy"]]:
		e.road_structure.add_item(choice[0])
		e.road_structure.set_item_metadata(e.road_structure.item_count-1,choice[1])
	e.road_structure.set_item_disabled(4,true)
	e.regular_structure_controls.add_child(e.road_structure)
	e._btn("Apply road structure",e.regular_structure_controls,e._apply_road_structure)
	var legacy_toggle:=CheckButton.new()
	legacy_toggle.text="Advanced legacy height controls"
	e.regular_structure_controls.add_child(legacy_toggle)
	var legacy_panel:=column(e.regular_structure_controls)
	legacy_panel.hide()
	legacy_toggle.toggled.connect(func(on: bool)->void:legacy_panel.visible=on)
	e.road_start_layer=e._number(legacy_panel,"Start layer",-2,2,0)
	e.road_end_layer=e._number(legacy_panel,"End layer",-2,2,0)
	e._btn("Apply road elevation",legacy_panel,e._change_road_elevation)
	var point_toggle := CheckButton.new()
	point_toggle.text="Individual point elevations"
	legacy_panel.add_child(point_toggle)
	var point_panel := column(legacy_panel)
	point_panel.visible=false
	point_toggle.toggled.connect(func(on: bool)->void:point_panel.visible=on)
	heading(point_panel,"Layers -2 to +2; 50 m per layer change")
	e.road_point_elevation_fields=column(point_panel)
	e._btn("Apply point elevations",point_panel,e._apply_point_elevations)
	e.road_jump_enabled=CheckBox.new()
	e.road_jump_enabled.text="Legacy road jump"
	e.road_elevation_controls.add_child(e.road_jump_enabled)
	e.road_jump_options=column(e.road_elevation_controls)
	e.road_jump_reverse=CheckBox.new()
	e.road_jump_reverse.text="Launch toward road start"
	e.road_jump_options.add_child(e.road_jump_reverse)
	var fields: Dictionary = preload("res://scripts/world/road_jump.gd").FIELDS
	for key in fields:
		var spec: Array = fields[key]
		var input: SpinBox = e._number(e.road_jump_options,str(spec[3]),spec[0],spec[1],spec[2])
		input.step = .05
		input.value = float(spec[2])
		e.road_jump_fields[key] = input
	e.road_jump_enabled.toggled.connect(func(on: bool)->void:e.road_jump_options.visible=on)
	e.road_jump_apply=e._btn("Apply / remove legacy jump",e.road_elevation_controls,e._change_road_jump)
	e.road_shapes.build(e,e.road_settings)
	e.terrain_settings=column(e.tool_options);heading(e.terrain_settings,"TERRAIN MATERIAL")
	e.terrain_biome=e._options(e.terrain_settings,"Biome",["grass","forest","rock","mountain","beach","lake","ocean","farmland","city","desert","dirt","gravel","asphalt","parking lot"])
	e.terrain_biome.tooltip_text="Parking lot: click two opposite corners for a rectangle, or three or more vertices for a polygon, then Finish."
	e.terrain_biome.item_selected.connect(func(_index: int)->void:e._change_terrain_settings())
	e.terrain_creation_actions=column(e.terrain_settings)
	e._btn("Draw mountain barrier",e.terrain_creation_actions,e._mountain_tool)
	e._btn("Draw Parking Lot",e.terrain_creation_actions,e._parking_tool)
	e.terrain_barrier=CheckBox.new();e.terrain_barrier.text="Block vehicles";e.terrain_barrier.focus_mode=Control.FOCUS_ALL
	e.terrain_barrier.toggled.connect(e._terrain_barrier_toggled);e.terrain_settings.add_child(e.terrain_barrier)
	e.terrain_elevation=e._number(e.terrain_settings,"Height m",0,2000,80)
	e.terrain_elevation.editable=false
	e.terrain_elevation.value_changed.connect(func(_value: float)->void:e._change_terrain_settings())
	var mountain_help:=Label.new();e.mountain_help=mountain_help
	mountain_help.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	mountain_help.add_theme_font_size_override("font_size",11)
	mountain_help.text="Solid barriers block vehicles. Draw their outline along a map edge."
	e.terrain_settings.add_child(mountain_help)
	e.marker_settings=column(e.tool_options);heading(e.marker_settings,"GAME MARKER")
	e.marker_kind=e._options(e.marker_settings,"Marker type",preload("res://scripts/world/authored_marker_rules.gd").TYPES.filter(func(kind):return kind not in ["race_start","checkpoint","finish"]))
	e._btn("Races & contracts",e.marker_settings,e.open_event_browser).tooltip_text="Browse and place linked race and contract objectives in Events."
	e.marker_editor.build(e,e.marker_settings)
	e.asset_dock=PanelContainer.new();e.asset_dock.name="NativeAssetBrowser"
	e.asset_dock.add_theme_stylebox_override("panel",StyleBoxEmpty.new());settings.add_child(e.asset_dock)
	var assets:=column(e.asset_dock);heading(assets,"SCENERY LIBRARY")
	e.asset_search=LineEdit.new();e.asset_search.name="AssetSearch";e.asset_search.placeholder_text="Search game assets..."
	e.asset_search.text_changed.connect(func(_value: String)->void:e._queue_asset_search());assets.add_child(e.asset_search)
	e.asset_category=OptionButton.new()
	for title_text in ["All assets","Houses","Buildings","Garages","Nature","Industrial","Roadside","Ground decals","Sprite sheets","Favorites","Parking lots","Player vehicles","Traffic vehicles","Police vehicles","Underground Meetup"]:e.asset_category.add_item(title_text)
	e.asset_category.item_selected.connect(func(_index: int)->void:
		e.asset_search_revision+=1
		e.asset_result_limit=60
		e._filter_assets());assets.add_child(e.asset_category)
	e.asset_count=heading(assets,"")
	e.asset_grid=GridContainer.new();e.asset_grid.columns=2
	e.asset_grid.add_theme_constant_override("h_separation",6);e.asset_grid.add_theme_constant_override("v_separation",6)
	assets.add_child(e.asset_grid);e._btn("Refresh assets",assets,e._scan_asset_library)
	e._btn("Toggle selected favorite",assets,e._toggle_asset_favorite)
	settings.add_child(HSeparator.new())
	e.tool_help=heading(settings,"Select a tool or map object.")
	e.tool_help.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	# The view controls now float in their own small top-right panel.
	# They no longer reserve an empty strip across the entire map.
	e.canvas_bar=e._panel(Vector2.ZERO,Vector2.ZERO);e.canvas_bar.name="CanvasActions"
	var zoom_controls:=HBoxContainer.new();zoom_controls.name="ViewportZoomControls"
	zoom_controls.add_theme_constant_override("separation",4)
	e.canvas_bar.add_child(zoom_controls)
	e._btn("−",zoom_controls,e._zoom_button.bind(1.0/1.35)).custom_minimum_size.x=30
	e.zoom_label=heading(zoom_controls,"35%");e.zoom_label.custom_minimum_size.x=52;e.zoom_label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	e._btn("+",zoom_controls,e._zoom_button.bind(1.35)).custom_minimum_size.x=30
	e._btn("Fit",zoom_controls,e._fit_map).custom_minimum_size.x=36
	e._btn("Spawn",zoom_controls,e._recenter).custom_minimum_size.x=52
	e.inspector_panel=e._panel(Vector2.ZERO,Vector2.ZERO);e.inspector_panel.name="SelectedObjectInspector"
	e.inspector_tabs=TabContainer.new();e.inspector_tabs.name="InspectorTabs"
	e.inspector_panel.add_child(e.inspector_tabs)
	var inspector_scroll:=ScrollContainer.new();inspector_scroll.name="Inspector"
	inspector_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_AUTO
	e.inspector_tabs.add_child(inspector_scroll)
	var inspector:=column(inspector_scroll);inspector.size_flags_horizontal=Control.SIZE_EXPAND_FILL;inspector_scroll.follow_focus=true
	var layer_scroll:=ScrollContainer.new();layer_scroll.name="Layers"
	layer_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	e.inspector_tabs.add_child(layer_scroll)
	var layer_column:=column(layer_scroll);layer_column.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var object_scroll:=ScrollContainer.new();object_scroll.name="Objects"
	object_scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	e.inspector_tabs.add_child(object_scroll)
	var objects:=column(object_scroll);objects.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	heading(layer_column,"WORLD LAYERS")
	e._btn("Named layers",layer_column,func():e.workspace_tools.open_layers())
	var layers:=GridContainer.new();layers.columns=2;layer_column.add_child(layers)
	for item in [["Terrain","terrain"],["Roads","roads"],["Scenery","scenery"],["Markers","markers"],["Grid","grid"]]:
		var check:=CheckBox.new();check.text=item[0];check.button_pressed=item[1]!="grid"
		check.focus_mode=Control.FOCUS_ALL;check.toggled.connect(e._set_layer.bind(item[1]));layers.add_child(check)
	heading(layer_column,"LEVEL SELECTION FILTER")
	var road_picker:=OptionButton.new()
	for layer_caption in ["All objects","Level -2 (-12 m)","Level -1 (-6 m)","Level 0 (ground)","Level +1 (6 m)","Level +2 (12 m)"]:road_picker.add_item(layer_caption)
	road_picker.tooltip_text="Restrict road, scenery, and contact selection to the chosen physical level. Hide other levels to isolate the artwork."
	layer_column.add_child(road_picker);road_picker.item_selected.connect(e._set_road_selection_layer)
	var isolate:=CheckBox.new();isolate.text="Hide other levels";layer_column.add_child(isolate);isolate.toggled.connect(e._set_road_isolation)
	var lock:=CheckBox.new();lock.text="Lock other road objects";layer_column.add_child(lock);lock.toggled.connect(e._set_other_road_lock)
	e.road_layer_settings=column(layer_column);heading(e.road_layer_settings,"ROAD DEBUG OVERLAYS")
	e.lane_button=e._btn("Lanes: on",e.road_layer_settings,e._toggle_lanes);e.lane_button.custom_minimum_size=Vector2(96,28)
	e.junction_button=e._btn("Junctions: on",e.road_layer_settings,e._toggle_junctions);e.junction_button.custom_minimum_size=Vector2(96,28)
	heading(inspector,"INSPECTOR")
	e.inspector_scenery_level=e._number(inspector,"Scenery road level (6 m)",-2,2,0)
	e.inspector_scenery_level.step=1
	e.inspector_scenery_level.editable=false
	e.inspector_scenery_level.tooltip_text="Physical level of ordinary scenery; automatically follows the placement road. -1 is underground, 0 ground."
	e.inspector_scenery_level.value_changed.connect(func(_value:float)->void:e._commit_inspector("roadLayer"))
	e.inspector_draw_order=e._number(inspector,"Draw order (Z)",-5,10,0)
	e.inspector_draw_order.name="DrawOrderZ"
	e.inspector_draw_order.step=1
	e.inspector_draw_order.editable=false
	e.inspector_draw_order.tooltip_text="Select one road, scenery asset or terrain region. Positive draws above, negative below; terrain defaults to -1, roads and scenery to 0."
	e.inspector_draw_order.value_changed.connect(func(_value: float)->void:e._commit_inspector("drawOrder"))
	e.draw_order_hint=heading(inspector,"Select one road, asset or terrain region to change its visual layer.")
	e.draw_order_hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	e._btn("Replace assets",inspector,func():e.workspace_tools.open_replace())
	var align_tools:=OptionButton.new()
	for arrange_caption in ["Arrange selected scenery…","Align X centres","Align Y centres","Equal X spacing","Equal Y spacing"]:align_tools.add_item(arrange_caption)
	inspector.add_child(align_tools)
	align_tools.item_selected.connect(func(index: int)->void:
		if index>0:e._arrange_selection("align" if index<=2 else "distribute",0 if index in [1,3] else 1)
		align_tools.select(0))
	e.selected_preview=TextureRect.new();e.selected_preview.name="SelectedAssetPreview"
	e.selected_preview.custom_minimum_size=Vector2(210,60);e.selected_preview.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	e.selected_preview.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED;inspector.add_child(e.selected_preview);e.selected_preview.hide()
	e.details=Label.new();e.details.name="SelectedWorldObject";e.details.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	e.details.add_theme_font_size_override("font_size",12);inspector.add_child(e.details)
	e.selection_fields=column(inspector)
	e.inspector_name_fields=column(e.selection_fields)
	e.inspector_name=LineEdit.new();field(e.inspector_name_fields,"Name",e.inspector_name)
	e.inspector_name.text_submitted.connect(func(_value: String)->void:e._commit_inspector())
	e.inspector_name.focus_exited.connect(e._commit_inspector)
	# One instance of each tool-specific editor. The context router moves
	# these controls here for selected objects, or back for placement.
	e.inspector_context_fields=column(e.selection_fields)
	e.inspector_context_fields.name="SelectedObjectSettings"
	e.inspector_road_type_fields=column(e.selection_fields)
	heading(e.inspector_road_type_fields,"ROAD CONNECTIONS / TRAFFIC")
	# Compatibility alias for callers of the former second selector.
	e.inspector_road_type=e.road_preset
	e.inspector_traffic_enabled=CheckBox.new()
	e.inspector_traffic_enabled.name="RoadTrafficEnabled"
	e.inspector_traffic_enabled.text="Allow ambient traffic"
	e.inspector_traffic_enabled.tooltip_text="This road only: allow or prevent civilian vehicles and roaming patrols. Player, race opponents and pursuit routes are unaffected."
	e.inspector_road_type_fields.add_child(e.inspector_traffic_enabled)
	e.inspector_traffic_enabled.toggled.connect(e._change_road_traffic)
	e.inspector_junction_start=e._options(e.inspector_road_type_fields,"Start connection",["auto","intersection","merge","square"])
	e.inspector_junction_end=e._options(e.inspector_road_type_fields,"End connection",["auto","intersection","merge","square"])
	for picker in [e.inspector_junction_start,e.inspector_junction_end]:
		picker.set_item_text(0,"Automatic")
		picker.set_item_text(1,"Rounded intersection")
		picker.set_item_text(2,"On-ramp")
		picker.set_item_text(3,"Square intersection")
		picker.tooltip_text="Swap connection type at this end without changing road geometry. Use the branch road of a three-arm junction."
	e.inspector_junction_style=e._options(e.inspector_road_type_fields,"Intersection corners along road",["rounded","square"])
	e.inspector_junction_style.item_selected.connect(e._change_junction_style)
	e._btn("Auto guardrails...",e.inspector_road_type_fields,e._open_auto_guardrails)
	e.road_rotation_step=e._number(e.inspector_road_type_fields,"Rotate whole road °",-360,360,180)
	e._btn("Apply road rotation",e.inspector_road_type_fields,e._rotate_whole_road)
	e.inspector_junction_start.item_selected.connect(e._change_junction_mode.bind(false))
	e.inspector_junction_end.item_selected.connect(e._change_junction_mode.bind(true))
	var xy:=HBoxContainer.new();e.selection_fields.add_child(xy)
	e.inspector_x=e._number(xy,"X m",0,100000,0);e.inspector_x.custom_minimum_size.x=100
	e.inspector_y=e._number(xy,"Y m",0,100000,0);e.inspector_y.custom_minimum_size.x=100
	for spin in [e.inspector_x,e.inspector_y]:TransformArrows.attach(spin)
	e.inspector_x.value_changed.connect(func(_value: float)->void:e._commit_inspector("x"))
	e.inspector_y.value_changed.connect(func(_value: float)->void:e._commit_inspector("y"))
	e.inspector_collision=CheckBox.new();e.inspector_collision.text="Enable hitbox";inspector.add_child(e.inspector_collision)
	e.inspector_collision.tooltip_text="Physical collision for this placed asset only. Visuals and selection are unchanged."
	e.inspector_collision.toggled.connect(func(_enabled: bool)->void:e._commit_inspector("collisionEnabled"))
	e.prop_transforms=VBoxContainer.new();inspector.add_child(e.prop_transforms)
	e.inspector_parking_panel=column(e.prop_transforms)
	heading(e.inspector_parking_panel,"PARKING & ROAD ACCESS")
	e.inspector_parking_access=Label.new()
	e.inspector_parking_access.name="ParkingAccessReview"
	e.inspector_parking_access.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	e.inspector_parking_access.add_theme_font_size_override("font_size",12)
	e.inspector_parking_panel.add_child(e.inspector_parking_access)
	e.inspector_parking_direction=e._options(e.inspector_parking_panel,"Direction of parked cars relative to the lot",["auto","horizontal","vertical"])
	e.inspector_parking_direction.name="ParkingSpotDirection"
	e.inspector_parking_direction.item_selected.connect(e._change_parking_direction)
	e.inspector_parking_panel.hide()
	e.inspector_building_snap=CheckBox.new();e.inspector_building_snap.text="Snap to other buildings";e.prop_transforms.add_child(e.inspector_building_snap)
	e.inspector_building_snap.tooltip_text="This asset only. Disable wall/corner snapping; road-facing and grid remain independent."
	e.inspector_building_snap.toggled.connect(func(_enabled: bool)->void:e._commit_inspector("buildingSnap"))
	e.inspector_road_facing=CheckBox.new();e.inspector_road_facing.text="Face nearby road";e.prop_transforms.add_child(e.inspector_road_facing)
	e.inspector_road_facing.tooltip_text="This asset only. Align its front and curb clearance while placing or moving beside a road. Building-edge snapping still works. Alt temporarily bypasses both."
	e.inspector_road_facing.toggled.connect(func(_enabled: bool)->void:e._commit_inspector("roadFacing"))
	e.inspector_road_front=OptionButton.new();e.inspector_road_front.tooltip_text="Which side of the unrotated artwork is the building's front?"
	for front in [["Artwork front: bottom",90],["Artwork front: right",0],["Artwork front: top",270],["Artwork front: left",180]]:
		e.inspector_road_front.add_item(front[0]);e.inspector_road_front.set_item_metadata(e.inspector_road_front.item_count-1,front[1])
	e.prop_transforms.add_child(e.inspector_road_front)
	e.inspector_road_front.item_selected.connect(func(_index: int)->void:e._commit_inspector("roadFront"))
	e.inspector_rotation=e._number(e.prop_transforms,"Rotation °",-3600,3600,0)
	e.inspector_scale=e._number(e.prop_transforms,"Scale",0.2,5,1);e.inspector_scale.step=.05
	e.inspector_scale_x=e._number(e.prop_transforms,"X size multiplier",0.2,5,1);e.inspector_scale_x.step=.05
	e.inspector_scale_y=e._number(e.prop_transforms,"Y size multiplier",0.2,5,1);e.inspector_scale_y.step=.05
	for spin in [e.inspector_rotation,e.inspector_scale,e.inspector_scale_x,e.inspector_scale_y]:TransformArrows.attach(spin)
	e.asset_dimensions_label=heading(e.prop_transforms,"")
	e._btn("Reset asset size",e.prop_transforms,e._reset_asset_size)
	e.asset_default_size_button=e._btn("Set default size",e.prop_transforms,e._set_default_asset_size)
	e.asset_default_size_button.tooltip_text="Remember this asset’s current scale and X/Y size for future placements across maps."
	for pair in [[e.inspector_rotation,"rotation"],[e.inspector_scale,"scale"],[e.inspector_scale_x,"scaleX"],[e.inspector_scale_y,"scaleY"]]:
		var field_name: String=pair[1]
		pair[0].value_changed.connect(func(_value: float)->void:e._commit_inspector(field_name))
	# Terrain size edits change the underlying polygon, not just a display scale.
	e.terrain_transforms=VBoxContainer.new();inspector.add_child(e.terrain_transforms)
	heading(e.terrain_transforms,"TERRAIN FOOTPRINT")
	e.inspector_terrain_width=e._number(e.terrain_transforms,"Width m",2,72000,10)
	e.inspector_terrain_height=e._number(e.terrain_transforms,"Height m",2,72000,10)
	for spin in [e.inspector_terrain_width,e.inspector_terrain_height]:
		spin.step=0.5
	e.inspector_terrain_width.value_changed.connect(func(_value: float)->void:e._commit_terrain_size("x"))
	e.inspector_terrain_height.value_changed.connect(func(_value: float)->void:e._commit_terrain_size("y"))
	# A single editable percentage drives both actions, with the input centered.
	var terrain_buttons:=HBoxContainer.new();e.terrain_transforms.add_child(terrain_buttons)
	e.terrain_shrink_button=e._btn("Shrink",terrain_buttons,e._resize_region_by_percentage.bind(-1.0))
	e.inspector_terrain_percent=SpinBox.new()
	e.inspector_terrain_percent.min_value=0.1
	e.inspector_terrain_percent.max_value=500.0
	e.inspector_terrain_percent.step=0.1
	e.inspector_terrain_percent.value=10.0
	e.inspector_terrain_percent.suffix="%"
	e.inspector_terrain_percent.tooltip_text="Percentage to resize the terrain; shrinking requires less than 100%"
	e.inspector_terrain_percent.custom_minimum_size.x=88
	e.inspector_terrain_percent.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	terrain_buttons.add_child(e.inspector_terrain_percent)
	e.terrain_expand_button=e._btn("Expand",terrain_buttons,e._resize_region_by_percentage.bind(1.0))
	var terrain_help:=heading(e.terrain_transforms,"Drag the terrain interior to move it. Enter a percentage above, then Shrink or Expand; or edit width and height directly.")
	terrain_help.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	e.point_picker=OptionButton.new();inspector.add_child(e.point_picker)
	e.point_picker.item_selected.connect(e._select_point)
	e.remove_point_button=e._btn("Remove selected road point",inspector,e._remove_point)
	e.add_point_button=e._btn("Add road point",inspector,e._add_point)
	e.relocate_gate_button=e._btn("Move selected gate to road",inspector,e._begin_relocate_gate)
	e.relocate_gate_button.hide()
	e.split_road_button=e._btn("Split road here",inspector,e._split_road)
	e.split_road_button.tooltip_text="Choose a road endpoint to detach a junction, or an interior control point to split the road. Drag afterwards to create a gap."
	e.reconnect_road_button=e._btn("Reconnect endpoint",inspector,e._reconnect_road)
	e.reconnect_road_button.tooltip_text="Connect an endpoint to a compatible road end or any point along another road within 12 meters. Drag endpoints onto roads to make junctions; Alt bypasses snapping."
	e.connection_label=heading(inspector,"")
	e.connection_label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	e.inspector_marker_shape=e._options(inspector,"Marker symbol",["circle","square","diamond","triangle","cross"])
	for index in e.inspector_marker_shape.item_count:
		e.inspector_marker_shape.set_item_text(index,"Symbol: "+e.inspector_marker_shape.get_item_text(index))
	e.inspector_marker_shape.tooltip_text="Marker icon only. The actual interaction area is edited separately in this Inspector."
	e.inspector_marker_shape.item_selected.connect(e._change_marker_shape)
	e.group_transform_panel=column(inspector)
	heading(e.group_transform_panel,"RELATIVE GROUP TRANSFORM")
	e.group_angle=e._number(e.group_transform_panel,"Rotate °",-360,360,0)
	e.group_scale=e._number(e.group_transform_panel,"Size multiplier",.2,5,1);e.group_scale.step=.05
	e.group_move_x=e._number(e.group_transform_panel,"Move X m",-350,350,0)
	e.group_move_y=e._number(e.group_transform_panel,"Move Y m",-350,350,0)
	e._btn("Apply group transform",e.group_transform_panel,e._commit_group_transform)
	e.group_transform_panel.hide()
	e.absolute_transform_panel=column(inspector)
	heading(e.absolute_transform_panel,"ABSOLUTE GROUP TRANSFORM")
	e.absolute_transform_hint=Label.new()
	e.absolute_transform_hint.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	e.absolute_transform_panel.add_child(e.absolute_transform_hint)
	# Check only the properties to overwrite. Dimensions and axis multipliers
	# are mutually exclusive on the same axis.
	for field in [
		["rotation","Rotation °",-3600.0,3600.0,0.0,.1],
		["scale","Scale",.2,5.0,1.0,.05],
		["scaleX","X multiplier",.2,5.0,1.0,.05],
		["scaleY","Y multiplier",.2,5.0,1.0,.05],
		["width_m","Width m",.01,2500.0,10.0,.01],
		["depth_m","Depth m",.01,2500.0,10.0,.01]
	]:
		var line:=HBoxContainer.new()
		e.absolute_transform_panel.add_child(line)
		var toggle:=CheckBox.new()
		toggle.tooltip_text="Overwrite this property on every eligible selected asset."
		line.add_child(toggle)
		var spin: SpinBox=e._number(line,str(field[1]),float(field[2]),float(field[3]),float(field[4]))
		spin.step=float(field[5])
		spin.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		spin.editable=false
		e.absolute_transform_fields[str(field[0])]={"toggle":toggle,"spin":spin}
		toggle.toggled.connect(func(_enabled: bool)->void:e._refresh_absolute_fields())
	e.absolute_transform_apply=e._btn("Apply absolute values",e.absolute_transform_panel,e._commit_absolute_transform)
	e.absolute_transform_apply.disabled=true
	e.absolute_transform_panel.hide()
	e.edit_actions=HFlowContainer.new();inspector.add_child(e.edit_actions)
	e._btn("Duplicate  Ctrl+D",e.edit_actions,e._duplicate_selected)
	e._btn("Delete",e.edit_actions,e._delete_selected)
	heading(objects,"MAP OBJECTS")
	e.entity_search=LineEdit.new();e.entity_search.placeholder_text="Find road, region or object...";objects.add_child(e.entity_search)
	e.entity_search.text_changed.connect(func(_value: String)->void:e._refresh_entity_list(true))
	e.entity_list=ItemList.new();e.entity_list.custom_minimum_size=Vector2(0,150)
	e.entity_list.item_selected.connect(e._select_entity);objects.add_child(e.entity_list)
	var footer=e._panel(Vector2.ZERO,Vector2.ZERO);footer.name="BuilderStatus"
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_left=10;footer.offset_right=-10;footer.offset_top=-53;footer.offset_bottom=-8
	var foot:=column(footer);foot.add_theme_constant_override("separation",1)
	e.status=heading(foot,"");e.status.clip_text=true
	e.authoring_notice=heading(foot,"Draft edits stay local until Save to Game.");e.authoring_notice.clip_text=true
	e.authoring_notice.add_theme_color_override("font_color",e.ACCENT)
	e.minimap=Control.new();e.minimap.set_script(MiniMap);e.minimap.editor=e
	e.minimap.custom_minimum_size=Vector2(190,130);e.root_ui.add_child(e.minimap)
	e.event_guide.build(e)
	e.settings_tabs.tab_changed.connect(func(_index:int):e._update_active_tool_style())
	# Native font and popup sizing differ slightly on 4.4/4.6 after a resize.
	header.minimum_size_changed.connect(e._layout_workspace,CONNECT_DEFERRED)
	toolbar.minimum_size_changed.connect(e._layout_workspace,CONNECT_DEFERRED)
	e.canvas_bar.minimum_size_changed.connect(e._layout_workspace,CONNECT_DEFERRED)
	e.get_viewport().size_changed.connect(e._layout_workspace)
	resize(e)

static func resize(e) -> void:
	var size: Vector2=e.get_viewport().get_visible_rect().size
	# The inspector's Shrink | percentage | Expand row requires 310+ px
	# including panel margins. It must never be truncated by a 258px sidebar.
	var left:=244.0
	var right:=346.0
	if size.x<1150:
		left=208.0;right=330.0
	var canvas_width: float=maxf(1.0,size.x-left-right-40.0)
	var header:PanelContainer=e.root_ui.get_node("BuilderHeader")
	var tools:Control=e.root_ui.get_node("BuilderTools")
	var row:HFlowContainer=header.get_node("HeaderControls")
	# Keep the picker readable but don't let an arbitrarily long map name
	# or the viewport's spare width determine the panel's footprint.
	e.map_switcher.selector.custom_minimum_size.x=clampf(size.x*.24,150.0,320.0)
	var margins:Vector2=header.get_theme_stylebox("panel").get_minimum_size()
	var gap:float=float(row.get_theme_constant("h_separation"))
	var line_gap:float=float(row.get_theme_constant("v_separation"))
	var widths:Array[Vector2]=[]
	for child in row.get_children():
		if child is Control and child.visible:widths.append(child.get_combined_minimum_size())
	var natural_width:float=margins.x+maxf(0.0,(widths.size()-1)*gap)
	for extent in widths:natural_width+=extent.x
	var available_width:float=maxf(1.0,size.x-20.0)
	var header_width:float=minf(natural_width,available_width)
	var row_width:float=maxf(1.0,header_width-margins.x)
	var used:=0.0
	var line_height:=0.0
	var total_height:=0.0
	for extent in widths:
		if used>0.0 and used+gap+extent.x>row_width+.5:
			total_height+=line_height+line_gap;used=0.0;line_height=0.0
		used+=extent.x+(gap if used>0.0 else 0.0)
		line_height=maxf(line_height,extent.y)
	var header_height:float=maxf(margins.y+total_height+line_height,header.get_combined_minimum_size().y)
	header.position=Vector2(10,8);header.size=Vector2(header_width,header_height)
	var zoom_size:Vector2=e.canvas_bar.get_combined_minimum_size()
	e.canvas_bar.size=zoom_size
	var same_row:bool=header.size.x+zoom_size.x+10.0<=available_width
	var zoom_y:float=8.0+maxf(0.0,(header.size.y-zoom_size.y)*.5) if same_row else header.position.y+header.size.y+6.0
	e.canvas_bar.position=Vector2(maxf(10.0,size.x-10.0-zoom_size.x),zoom_y)
	var tool_top:float=maxf(header.position.y+header.size.y,e.canvas_bar.position.y+e.canvas_bar.size.y)+6.0
	var tool_height:float=maxf(57.0,tools.get_combined_minimum_size().y)
	tools.offset_top=tool_top;tools.offset_bottom=tool_top+tool_height
	var content_top:float=tool_top+tool_height+8.0
	var sidebar_height:float=maxf(1.0,size.y-content_top-61.0)
	e.settings_panel.position=Vector2(10,content_top);e.settings_panel.size=Vector2(left,sidebar_height)
	e.inspector_panel.position=Vector2(size.x-right-10,content_top);e.inspector_panel.size=Vector2(right,sidebar_height)
	e.canvas_rect=Rect2(Vector2(left+20,content_top),Vector2(canvas_width,maxf(1.0,size.y-content_top-61.0)))
	if is_instance_valid(e.event_guide.panel) and e.event_guide.panel.visible:
		var guide_height:=128.0 if size.x>=1150 else 140.0
		e.event_guide.panel.position=e.canvas_rect.position
		e.event_guide.panel.size=Vector2(canvas_width,guide_height)
		e.canvas_rect.position.y+=guide_height+5
		e.canvas_rect.size.y=maxf(1.0,e.canvas_rect.size.y-guide_height-5)
	e.minimap.position=e.canvas_rect.end-Vector2(200,140);e.minimap.size=Vector2(190,130)

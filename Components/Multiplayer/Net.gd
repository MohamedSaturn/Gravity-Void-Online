extends Node
## Networking layer for the Free-For-All mode (autoload "Net").
## Listen-server over ENet: one player hosts, others join through LAN discovery or
## the configured public directory using the server list or five-digit code.

signal players_changed
signal join_failed(reason: String)
signal connected_to_host
signal disconnected_from_host
signal all_peers_loaded
signal _relay_wait_completed(result: Dictionary)

const DEFAULT_PORT := 7777
const MAX_PLAYERS := FFAConfig.MAX_PLAYERS
const LOBBY_SCENE := "res://Components/Multiplayer/FFALobby.tscn"
const WORLD_SCENE := "res://Components/Multiplayer/FFAWorld.tscn"
## Where "leave" goes. The first path that exists is used; if none does, the project's main scene.
const MENU_SCENES := ["res://MainMenu.tscn", "res://Components/UI/MainMenu/MainMenu.tscn"]

const PALETTE: Array[Color] = [
	Color("#e07a7a"), Color("#6fb7e8"), Color("#8fd68f"), Color("#e8c76f"),
	Color("#b58be8"), Color("#e88bc4"), Color("#6fe8d6"), Color("#e8986f"),
]

## peer_id -> {"name": String, "color": int, "character": String}
var players: Dictionary = {}
var local_name := "Player"
var local_character := FFACharacters.DEFAULT
## Host-chosen match options (defaults come from FFAConfig).
var settings := {"rounds_to_win": FFAConfig.ROUNDS_TO_WIN, "round_time": FFAConfig.ROUND_TIME_LIMIT}
var in_match := false
var discovery: FFADiscovery
var server_code := ""      # 5 digits, shown to the host and advertised on the network
var host_port := 0
var upnp_port_mapped := false
var relay_room_id := ""
var _relay_peer: Object
var _loaded: Array[int] = []
var _server_world_ready := false

func _ready() -> void:
	discovery = FFADiscovery.new()
	discovery.name = "Discovery"
	add_child(discovery)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

func is_online() -> bool:
	return multiplayer.multiplayer_peer != null \
		and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer) \
		and multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED

## port = 0: pick a free port automatically (DEFAULT_PORT upwards), nothing to type.
## advertise = true: show the server in other players' server lists.
func host_game(port: int = 0, advertise: bool = false) -> Error:
	leave()
	var first := port if port > 0 else DEFAULT_PORT
	var last := first if port > 0 else DEFAULT_PORT + 19
	var err := ERR_CANT_CREATE
	var peer: ENetMultiplayerPeer
	for p in range(first, last + 1):
		peer = ENetMultiplayerPeer.new()
		err = peer.create_server(p, MAX_PLAYERS - 1)
		if err == OK:
			host_port = p
			break
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	players = {1: {"name": local_name, "color": 0, "character": local_character}}
	server_code = str(randi_range(10000, 99999))
	if advertise:
		discovery.start_advertising(_server_info)
	players_changed.emit()
	return OK

## Internet hosting through NodeTunnel. The HTTP directory only shares room IDs;
## all game packets travel through the relay.
func host_online_game() -> Error:
	var app_id := str(ProjectSettings.get_setting("gravity_void/nodetunnel_app_id", "")).strip_edges()
	if app_id.is_empty():
		return ERR_UNCONFIGURED
	leave()
	var peer: Object = ClassDB.instantiate("NodeTunnelPeer")
	if peer == null:
		return ERR_UNAVAILABLE
	_relay_peer = peer
	peer.connect("error", _on_relay_error)
	multiplayer.multiplayer_peer = peer
	var auth_result: Dictionary = await _wait_for_relay(peer, "authenticated", func() -> void:
		peer.call("connect_to_relay", "us-east.nodetunnel.io:8080", app_id)
	)
	if not bool(auth_result.get("ok", false)):
		leave()
		return ERR_CANT_CONNECT
	var room_result: Dictionary = await _wait_for_relay(peer, "room_connected", func() -> void:
		peer.call("host_room", true, "%s's game" % local_name)
	)
	if not bool(room_result.get("ok", false)):
		leave()
		return ERR_CANT_CREATE
	relay_room_id = str(room_result.get("value", ""))
	if relay_room_id.is_empty():
		leave()
		return ERR_CANT_CREATE
	players = {1: {"name": local_name, "color": 0, "character": local_character}}
	server_code = str(randi_range(10000, 99999))
	discovery.start_advertising(_server_info)
	players_changed.emit()
	return OK

func join_relay_room(room_id: String) -> Error:
	var app_id := str(ProjectSettings.get_setting("gravity_void/nodetunnel_app_id", "")).strip_edges()
	if app_id.is_empty():
		return ERR_UNCONFIGURED
	if room_id.is_empty():
		return ERR_INVALID_PARAMETER
	leave()
	var peer: Object = ClassDB.instantiate("NodeTunnelPeer")
	if peer == null:
		return ERR_UNAVAILABLE
	_relay_peer = peer
	peer.connect("error", _on_relay_error)
	multiplayer.multiplayer_peer = peer
	var auth_result: Dictionary = await _wait_for_relay(peer, "authenticated", func() -> void:
		peer.call("connect_to_relay", "us-east.nodetunnel.io:8080", app_id)
	)
	if not bool(auth_result.get("ok", false)):
		leave()
		return ERR_CANT_CONNECT
	var room_result: Dictionary = await _wait_for_relay(peer, "room_connected", func() -> void:
		peer.call("join_room", room_id)
	)
	if not bool(room_result.get("ok", false)):
		leave()
		return ERR_CANT_CONNECT
	var joined_id := str(room_result.get("value", ""))
	return OK if joined_id == room_id else ERR_CANT_CONNECT

func _wait_for_relay(peer: Object, event_name: String, action: Callable) -> Dictionary:
	var completed := false
	var event_callback := func(value: Variant = null) -> void:
		if completed:
			return
		completed = true
		_relay_wait_completed.emit({"ok": true, "value": value})
	var error_callback := func(message: String = "Relay error") -> void:
		if completed:
			return
		completed = true
		_relay_wait_completed.emit({"ok": false, "value": message})
	peer.connect(event_name, event_callback, CONNECT_ONE_SHOT)
	peer.connect("error", error_callback, CONNECT_ONE_SHOT)
	var timer := get_tree().create_timer(25.0)
	timer.timeout.connect(func() -> void:
		if completed:
			return
		completed = true
		_relay_wait_completed.emit({"ok": false, "value": "timeout"})
	)
	action.call()
	var result: Dictionary = await _relay_wait_completed
	if peer.is_connected(event_name, event_callback):
		peer.disconnect(event_name, event_callback)
	if peer.is_connected("error", error_callback):
		peer.disconnect("error", error_callback)
	return result

func _on_relay_error(message: String) -> void:
	join_failed.emit("Relay connection failed: %s" % message)

func _server_info() -> Dictionary:
	return {"name": "%s's game" % local_name, "code": server_code, "port": host_port,
		"relay_room_id": relay_room_id,
		"players": players.size(), "max": MAX_PLAYERS, "in_match": in_match}

func join_game(address: String, port: int = DEFAULT_PORT) -> Error:
	leave()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	return OK

func leave() -> void:
	if discovery != null:
		discovery.stop_advertising()
	upnp_port_mapped = false
	relay_room_id = ""
	_relay_peer = null
	server_code = ""
	host_port = 0
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	players.clear()
	in_match = false
	_loaded.clear()
	_server_world_ready = false


func get_player_color(peer_id: int) -> Color:
	var info: Dictionary = players.get(peer_id, {})
	return PALETTE[int(info.get("color", 0)) % PALETTE.size()]

func get_player_character(peer_id: int) -> String:
	var info: Dictionary = players.get(peer_id, {})
	var id := str(info.get("character", FFACharacters.DEFAULT))
	return id if FFACharacters.exists(id) else FFACharacters.DEFAULT

## Pick your character (lobby only). Everyone sees the choice.
func set_my_character(id: String) -> void:
	if not FFACharacters.exists(id):
		return
	local_character = id
	if not is_online() or in_match:
		return
	if multiplayer.is_server():
		players[1]["character"] = id
		_sync_players.rpc(players)
		players_changed.emit()
	else:
		_set_character.rpc_id(1, id)

@rpc("any_peer", "reliable")
func _set_character(id: String) -> void:
	if not multiplayer.is_server() or in_match or not FFACharacters.exists(id):
		return
	var sender := multiplayer.get_remote_sender_id()
	if not players.has(sender):
		return
	players[sender]["character"] = id
	_sync_players.rpc(players)
	players_changed.emit()

func get_player_name(peer_id: int) -> String:
	var info: Dictionary = players.get(peer_id, {})
	return str(info.get("name", "Player"))

# ----- connection events ---------------------------------------------------

func _on_peer_connected(_id: int) -> void:
	pass # clients register themselves once they are connected

func _on_connected_to_server() -> void:
	_register.rpc_id(1, local_name, local_character)
	connected_to_host.emit()

func _on_connection_failed() -> void:
	leave()
	join_failed.emit("Could not connect to the game relay. Check your internet connection and relay settings.")

func _on_server_disconnected() -> void:
	leave()
	disconnected_from_host.emit()
	go_to_main_menu()

func go_to_main_menu() -> void:
	for path in MENU_SCENES:
		if ResourceLoader.exists(path):
			get_tree().change_scene_to_file(path)
			return
	get_tree().change_scene_to_file(str(ProjectSettings.get_setting("application/run/main_scene")))

func _on_peer_disconnected(id: int) -> void:
	if not multiplayer.is_server():
		return
	players.erase(id)
	_loaded.erase(id)
	_sync_players.rpc(players)
	players_changed.emit()
	_check_all_loaded()

# ----- lobby ---------------------------------------------------------------

@rpc("any_peer", "reliable")
func _register(player_name: String, character: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if in_match:
		_rejected.rpc_id(id, "Match already in progress")
		multiplayer.multiplayer_peer.disconnect_peer(id)
		return
	if players.size() >= MAX_PLAYERS:
		_rejected.rpc_id(id, "Server is full")
		multiplayer.multiplayer_peer.disconnect_peer(id)
		return
	var used: Array = []
	for info in players.values():
		used.append(info["color"])
	var color_idx := 0
	while used.has(color_idx):
		color_idx += 1
	players[id] = {"name": player_name.strip_edges().left(16), "color": color_idx,
		"character": character if FFACharacters.exists(character) else FFACharacters.DEFAULT}
	_sync_players.rpc(players)
	players_changed.emit()

@rpc("authority", "reliable")
func _rejected(reason: String) -> void:
	join_failed.emit(reason)

@rpc("authority", "call_local", "reliable")
func _sync_players(data: Dictionary) -> void:
	players = data
	players_changed.emit()

# ----- match flow ----------------------------------------------------------

func start_match() -> void:
	if not multiplayer.is_server():
		return
	_loaded.clear()
	_server_world_ready = false
	in_match = true
	_load_world.rpc(settings)

@rpc("authority", "call_local", "reliable")
func _load_world(match_settings: Dictionary) -> void:
	settings = match_settings
	in_match = true
	get_tree().change_scene_to_file(WORLD_SCENE)

## Called by every peer's FFAWorld once its scene is ready.
func notify_world_ready() -> void:
	if multiplayer.is_server():
		_server_world_ready = true
		_check_all_loaded()
	else:
		_client_loaded.rpc_id(1)

@rpc("any_peer", "reliable")
func _client_loaded() -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if not _loaded.has(id):
		_loaded.append(id)
	_check_all_loaded()

func _check_all_loaded() -> void:
	if not multiplayer.is_server() or not _server_world_ready or not in_match:
		return
	for id in players.keys():
		if id != 1 and not _loaded.has(id):
			return
	all_peers_loaded.emit()

func return_to_lobby() -> void:
	if multiplayer.is_server():
		_go_lobby.rpc()

@rpc("authority", "call_local", "reliable")
func _go_lobby() -> void:
	in_match = false
	get_tree().change_scene_to_file(LOBBY_SCENE)

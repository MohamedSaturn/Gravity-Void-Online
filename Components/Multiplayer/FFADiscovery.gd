class_name FFADiscovery
extends Node
## LAN discovery plus an optional public directory for global server listings.

signal servers_changed
signal code_lookup_completed(code: String, server: Dictionary, error: String)

const PORT := 47424
const GAME_ID := "gravity-void-ffa"
const PROTOCOL := 1
const ANNOUNCE_EVERY := 1.0
const SERVER_TIMEOUT := 4.0
const DIRECTORY_REFRESH := 5.0
const DIRECTORY_HEARTBEAT := 5.0

## Combined local and public entries. Public entries never include their join code.
var servers: Dictionary = {}
var listen_error := OK

var _out := PacketPeerUDP.new()
var _in := PacketPeerUDP.new()
var _info_provider: Callable
var _advertising := false
var _listening := false
var _socket_listening := false
var _announce_left := 0.0
var _directory_url := ""
var _directory_list_left := 0.0
var _directory_heartbeat_left := 0.0
var _host_token := ""
var _host_code := ""
var _lookup_code := ""
var _list_busy := false
var _heartbeat_busy := false
var _lookup_busy := false
var _delete_busy := false
var _local_servers: Dictionary = {}
var _directory_servers: Dictionary = {}
var _list_request: HTTPRequest
var _heartbeat_request: HTTPRequest
var _lookup_request: HTTPRequest
var _delete_request: HTTPRequest

func _ready() -> void:
	_directory_url = str(ProjectSettings.get_setting("gravity_void/directory_url", "")).strip_edges().trim_suffix("/")
	_list_request = _make_http_request("PublicServerListRequest")
	_list_request.request_completed.connect(_on_directory_list_completed)
	_heartbeat_request = _make_http_request("PublicServerHeartbeat")
	_heartbeat_request.timeout = 65.0
	_heartbeat_request.request_completed.connect(_on_directory_heartbeat_completed)
	_lookup_request = _make_http_request("PublicCodeLookup")
	_lookup_request.timeout = 65.0
	_lookup_request.request_completed.connect(_on_directory_lookup_completed)
	_delete_request = _make_http_request("PublicServerRemove")
	_delete_request.request_completed.connect(_on_directory_delete_completed)

func _make_http_request(node_name: String) -> HTTPRequest:
	var request := HTTPRequest.new()
	request.name = node_name
	request.timeout = 4.0
	add_child(request)
	return request

func _directory_enabled() -> bool:
	return _directory_url.begins_with("https://") or _directory_url.begins_with("http://")

func _directory_endpoint(path: String) -> String:
	return _directory_url + path

func start_advertising(info_provider: Callable) -> void:
	_info_provider = info_provider
	_advertising = true
	_announce_left = 0.0
	_directory_heartbeat_left = 0.0
	_host_token = ""
	_host_code = ""
	_out.set_broadcast_enabled(true)

func stop_advertising() -> void:
	_advertising = false
	if _directory_enabled() and _host_code != "" and _host_token != "" and not _delete_busy:
		_delete_busy = _delete_request.request(
			_directory_endpoint("/api/servers/%s" % _host_code),
			["Authorization: Bearer %s" % _host_token],
			HTTPClient.METHOD_DELETE
		) == OK
	_host_token = ""
	_host_code = ""

func start_listening() -> void:
	if _listening:
		return
	servers.clear()
	_local_servers.clear()
	_directory_servers.clear()
	listen_error = _in.bind(PORT)
	_socket_listening = listen_error == OK
	_listening = true
	if not _socket_listening:
		push_warning("FFADiscovery: cannot listen on UDP port %d (error %d); public directory will still be checked" % [PORT, listen_error])
	_directory_list_left = 0.0
	_request_directory_list()

func stop_listening() -> void:
	if _socket_listening:
		_in.close()
	_socket_listening = false
	_listening = false
	_local_servers.clear()
	_directory_servers.clear()
	servers.clear()
	servers_changed.emit()

func find_by_code(code: String) -> Dictionary:
	for info in _local_servers.values():
		if str(info.get("code", "")) == code:
			return info
	return {}

func lookup_code(code: String) -> void:
	if not _directory_enabled():
		code_lookup_completed.emit(code, {}, "Global server directory is not configured")
		return
	if _lookup_busy:
		code_lookup_completed.emit(code, {}, "A code lookup is already in progress")
		return
	_lookup_code = code
	var body := JSON.stringify({"code": code})
	var err := _lookup_request.request(
		_directory_endpoint("/api/servers/lookup"),
		["Content-Type: application/json"],
		HTTPClient.METHOD_POST,
		body
	)
	if err != OK:
		_lookup_code = ""
		code_lookup_completed.emit(code, {}, "Could not contact the server directory")
	else:
		_lookup_busy = true

func _process(delta: float) -> void:
	if _advertising:
		_announce_left -= delta
		_directory_heartbeat_left -= delta
		if _announce_left <= 0.0:
			_announce_left = ANNOUNCE_EVERY
			_announce()
		if _directory_enabled() and _directory_heartbeat_left <= 0.0:
			_directory_heartbeat_left = DIRECTORY_HEARTBEAT
			_send_directory_heartbeat()
	if _listening:
		if _socket_listening:
			_poll()
		_directory_list_left -= delta
		if _directory_enabled() and _directory_list_left <= 0.0:
			_directory_list_left = DIRECTORY_REFRESH
			_request_directory_list()

func _announce() -> void:
	if not _info_provider.is_valid():
		return
	var info: Dictionary = _info_provider.call()
	info["g"] = GAME_ID
	info["v"] = PROTOCOL
	var data := JSON.stringify(info).to_utf8_buffer()
	for target in _broadcast_targets():
		_out.set_dest_address(target, PORT)
		_out.put_packet(data)

func _send_directory_heartbeat() -> void:
	if not _info_provider.is_valid() or _heartbeat_busy:
		return
	var info: Dictionary = _info_provider.call()
	_host_code = str(info.get("code", _host_code))
	var body := JSON.stringify({
		"code": _host_code,
		"token": _host_token,
		"name": str(info.get("name", "Server")),
		"relay_room_id": str(info.get("relay_room_id", "")),
		"players": int(info.get("players", 1)),
		"max": int(info.get("max", 8)),
		"in_match": bool(info.get("in_match", false)),
	})
	_heartbeat_busy = _heartbeat_request.request(
		_directory_endpoint("/api/servers/heartbeat"),
		["Content-Type: application/json"],
		HTTPClient.METHOD_POST,
		body
	) == OK

func _on_directory_heartbeat_completed(_result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_heartbeat_busy = false
	var response: Variant = JSON.parse_string(body.get_string_from_utf8())
	if response_code == 200 and response is Dictionary:
		_host_token = str(response.get("token", _host_token))
	elif response_code == 409:
		push_warning("FFADiscovery: the public directory reports that this server code is already in use")

func _request_directory_list() -> void:
	if not _directory_enabled() or _list_busy:
		return
	_list_busy = _list_request.request(_directory_endpoint("/api/servers")) == OK

func _on_directory_list_completed(_result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_list_busy = false
	if response_code != 200:
		return
	var response: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (response is Dictionary) or not (response.get("servers", []) is Array):
		return
	var now := Time.get_ticks_msec() / 1000.0
	_directory_servers.clear()
	for entry_value in response["servers"]:
		if not (entry_value is Dictionary):
			continue
		var entry: Dictionary = entry_value
		var room_id := str(entry.get("relay_room_id", ""))
		if room_id.is_empty():
			continue
		var key := "public:%s" % room_id
		_directory_servers[key] = {
			"relay_room_id": room_id,
			"name": str(entry.get("name", "Server")).left(48),
			"code": "",
			"players": int(entry.get("players", 0)),
			"max": int(entry.get("max", 8)),
			"in_match": bool(entry.get("in_match", false)),
			"seen": now,
		}
	_refresh_server_cache()

func _on_directory_lookup_completed(_result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_lookup_busy = false
	var code := _lookup_code
	_lookup_code = ""
	var response: Variant = JSON.parse_string(body.get_string_from_utf8())
	if response_code == 200 and response is Dictionary and response.get("server", null) is Dictionary:
		var server: Dictionary = response["server"]
		server["code"] = code
		code_lookup_completed.emit(code, server, "")
	else:
		code_lookup_completed.emit(code, {}, "No server with that code is online")

func _on_directory_delete_completed(_result: int, _response_code: int, _headers: PackedStringArray, _body: PackedByteArray) -> void:
	_delete_busy = false

func _broadcast_targets() -> Array[String]:
	var out: Array[String] = ["255.255.255.255"]
	for address in IP.get_local_addresses():
		if address.count(".") != 3 or address.begins_with("127.") or address.begins_with("169.254."):
			continue
		var target: String = address.rsplit(".", true, 1)[0] + ".255"
		if not out.has(target):
			out.append(target)
	return out

func _poll() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var changed := false
	while _in.get_available_packet_count() > 0:
		var data := _in.get_packet()
		var ip := _in.get_packet_ip()
		if _in.get_packet_error() != OK:
			continue
		var parsed: Variant = JSON.parse_string(data.get_string_from_utf8())
		if not (parsed is Dictionary):
			continue
		var info: Dictionary = parsed
		if info.get("g", "") != GAME_ID or int(info.get("v", 0)) != PROTOCOL:
			continue
		var port := int(info.get("port", 0))
		var room_id := str(info.get("relay_room_id", ""))
		if (port <= 0 or port > 65535) and room_id.is_empty():
			continue
		var entry := {
			"ip": ip,
			"port": port,
			"relay_room_id": room_id,
			"name": str(info.get("name", "Server")).left(48),
			"code": str(info.get("code", "")),
			"players": int(info.get("players", 0)),
			"max": int(info.get("max", 8)),
			"in_match": bool(info.get("in_match", false)),
			"seen": now,
		}
		var key := "lan:%s" % room_id if not room_id.is_empty() else "%s:%d" % [ip, port]
		var old: Dictionary = _local_servers.get(key, {})
		if old.is_empty() or old["name"] != entry["name"] or old["code"] != entry["code"] \
				or old["players"] != entry["players"] or old["in_match"] != entry["in_match"]:
			changed = true
		_local_servers[key] = entry
	for key in _local_servers.keys():
		if now - float(_local_servers[key]["seen"]) > SERVER_TIMEOUT:
			_local_servers.erase(key)
			changed = true
	if changed:
		_refresh_server_cache()

func _refresh_server_cache() -> void:
	servers.clear()
	for key in _directory_servers:
		servers[key] = _directory_servers[key]
	for key in _local_servers:
		servers[key] = _local_servers[key]
	servers_changed.emit()

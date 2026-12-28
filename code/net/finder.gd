class_name Finder
extends Node
## Finds matches on the same Wi-Fi or hotspot. The player looking asks everyone nearby,
## and any host answers. Only the host has to be let through Windows Firewall.

const PORT := 7778
const ASK := "BLACKBRIAR?"
const REPLY := "BLACKBRIAR!"

var found := {}                        # match key -> { address, code, name, players, mode, version, seen }
var describe: Callable                 # set by the host: returns what to tell people who ask
var _socket: PacketPeerUDP
var _hosting := false
var _wait := 0.0


func look() -> void:
	stop()
	_socket = PacketPeerUDP.new()
	_socket.set_broadcast_enabled(true)
	if _socket.bind(0) != OK:
		_socket = null
	_hosting = false
	_wait = 0.0


func answer() -> bool:
	stop()
	_socket = PacketPeerUDP.new()
	_hosting = true
	if _socket.bind(PORT) != OK:
		_socket = null
		return false
	return true


func stop() -> void:
	if _socket:
		_socket.close()
	_socket = null
	found.clear()


## This PC's own addresses on home networks.
static func my_addresses() -> PackedStringArray:
	var list := PackedStringArray()
	for a in IP.get_local_addresses():
		var p := a.split(".")
		if p.size() == 4 and (p[0] == "192" and p[1] == "168" or p[0] == "10" or p[0] == "172" and int(p[1]) >= 16 and int(p[1]) < 32):
			if not a.begins_with("192.168.56."):       # VirtualBox's make-believe network
				list.append(a)
	return list


func _process(dt: float) -> void:
	if _socket == null:
		return
	if not _hosting:
		_wait -= dt
		if _wait <= 0.0:
			_wait = 1.0
			_ask()
		for key: String in found.keys():
			if Time.get_ticks_msec() - found[key].seen > 4000:
				found.erase(key)
	while _socket and _socket.get_available_packet_count() > 0:
		var text := _socket.get_packet().get_string_from_utf8()
		var from := _socket.get_packet_ip()
		if _hosting:
			if text == ASK and describe.is_valid():
				_socket.set_dest_address(from, _socket.get_packet_port())
				_socket.put_packet((REPLY + JSON.stringify(describe.call())).to_utf8_buffer())
		elif text.begins_with(REPLY):
			var info: Variant = JSON.parse_string(text.substr(REPLY.length()))
			if info is Dictionary:
				var key := str(info.get("key", from)).left(20)
				found[key] = {"address": found[key].address if found.has(key) else from, "name": str(info.get("name", "?")).left(16), "players": int(info.get("players", 0)),
					"mode": str(info.get("mode", "")).left(24), "version": int(info.get("version", 0)), "code": Online.tidy(str(info.get("code", ""))), "waiting": bool(info.get("waiting", false)), "seen": Time.get_ticks_msec()}


func _ask() -> void:
	# Windows sends a general broadcast out of one network only, so ask on each of them
	var places := {"255.255.255.255": true, "127.0.0.1": true}
	for a in my_addresses():
		places[a.get_slice(".", 0) + "." + a.get_slice(".", 1) + "." + a.get_slice(".", 2) + ".255"] = true
	for place: String in places:
		_socket.set_dest_address(place, PORT)
		_socket.put_packet(ASK.to_utf8_buffer())

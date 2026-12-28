class_name Online
extends Node
## Play over the internet. A small service (folder "online") gives the host a short room code and introduces
## a friend who types it. After that the PCs talk straight to each other, or through a relay when a network
## blocks that. NetMatch gets an ordinary multiplayer peer and does not notice the difference.

signal opened(peer: MultiplayerPeer)   # the host has a code, or the guest was let into the room
signal failed(why: String)
signal closed_to_new                   # the code no longer works; those inside play on

const PATIENCE := 25.0                 # seconds two PCs may take to find a way to each other
const NO_SERVICE := "Could not reach the internet service. Check your internet connection."
const WHY := {
	"no-room": "No match has that code. Check the letters and numbers, and that your friend's match is still running.",
	"full": "Too many people are joining at once. Try again in a moment.",
	"busy": "Too many tries. Wait a minute, then try again.",
}

var code := ""                         # of the room this PC opened
var only_relay := false                # for tests: pretend every direct way is blocked
var _key := ""                         # proves that the room is ours after losing the line
var _hosting := false
var _socket: WebSocketPeer
var _peer: WebRTCMultiplayerPeer
var _lines := {}                       # id -> { line, time }
var _ping := 0.0
var _retry := 0.0


## Where the service lives. Empty until it has been put online.
static func place() -> String:
	var args := OS.get_cmdline_user_args()
	var at := args.find("--rooms")
	if at >= 0 and at + 1 < args.size():
		return args[at + 1]
	return str(ProjectSettings.get_setting("blackbriar/online/rooms", ""))


## Turns "hawk 4827" or "Hawk4827" into HAWK-4827, and anything that is not a code into nothing.
static func tidy(text: String) -> String:
	var shape := RegEx.create_from_string("^([A-Z]{3,6})[ _-]*([0-9]{4})$").search(text.strip_edges().to_upper())
	return "%s-%s" % [shape.get_string(1), shape.get_string(2)] if shape else ""


func open_room() -> String:
	return _call("/room/new", true)


func enter(room: String) -> String:
	return _call("/room/" + room, false)


func close() -> void:
	if _socket:
		_socket.close()
	for id: int in _lines:
		_lines[id].line.close()
	_lines.clear()
	_socket = null
	_peer = null
	code = ""
	_key = ""


func _call(path: String, hosting: bool) -> String:
	close()
	if place() == "":
		return "Playing over the internet is not switched on in this version yet"
	_hosting = hosting
	return "" if _dial(path) else NO_SERVICE


func _dial(path: String) -> bool:
	_socket = WebSocketPeer.new()
	_ping = 20.0
	return _socket.connect_to_url(place() + path) == OK


func _process(dt: float) -> void:
	for id: int in _lines.keys():
		var line: WebRTCPeerConnection = _lines[id].line
		_lines[id].time += dt
		if line.get_connection_state() == WebRTCPeerConnection.STATE_CONNECTED:
			_lines.erase(id)               # the match looks after it from here
			if not _hosting and _socket:   # and the guest needs no more help
				_socket.close()
				_socket = null
		elif line.get_connection_state() == WebRTCPeerConnection.STATE_FAILED or _lines[id].time > PATIENCE:
			_lines.erase(id)
			if _hosting:
				if _peer and _peer.has_peer(id):
					_peer.remove_peer(id)
			else:
				failed.emit("Found the match, but this network does not let the two PCs reach each other. Try another connection, such as a phone hotspot.")
				return
	if _socket == null:
		if code != "" and _hosting:
			_retry -= dt                   # the line was lost: come back to the same room
			if _retry <= 0.0:
				_retry = 5.0
				_dial("/room/%s?key=%s" % [code, _key])
		return
	_socket.poll()
	match _socket.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			_ping -= dt
			if _ping <= 0.0:
				_ping = 20.0
				_socket.send_text("ping")
			_read()
		WebSocketPeer.STATE_CLOSED:
			var why := _socket.get_close_reason()
			_socket = null
			_retry = 3.0
			if WHY.has(why) and (_peer == null or why == "no-room"):
				_hear({"error": why})
			elif _peer == null:
				failed.emit(NO_SERVICE)


func _read() -> void:
	while _socket and _socket.get_available_packet_count() > 0:
		var text := _socket.get_packet().get_string_from_utf8()
		if text == "pong":
			continue
		var letter: Variant = JSON.parse_string(text)
		if letter is Dictionary:
			_hear(letter)


func _hear(letter: Dictionary) -> void:
	if letter.has("error"):
		if _socket:
			_socket.close()
		_socket = null
		if _peer == null:
			failed.emit(WHY.get(str(letter.error), NO_SERVICE))
		elif str(letter.error) == "no-room":      # away for too long
			code = ""
			closed_to_new.emit()
	elif letter.has("code"):
		code = str(letter.code)
		_key = str(letter.key)
		if _peer == null:
			_peer = WebRTCMultiplayerPeer.new()
			_peer.create_server([MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED])
			opened.emit(_peer)
	elif letter.has("join") and _hosting and _peer:
		var line := _line(int(letter.join), letter.get("ice", []))
		if line:
			line.create_offer()
	elif letter.has("you") and not _hosting and _peer == null:
		_peer = WebRTCMultiplayerPeer.new()
		_peer.create_client(int(letter.you), [MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED, MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED])
		_line(1, letter.get("ice", []))
		opened.emit(_peer)
	elif letter.get("d") is Dictionary:
		var id := int(letter.get("from", 1))
		if not _lines.has(id):
			return
		var line: WebRTCPeerConnection = _lines[id].line
		var d: Dictionary = letter.d
		if d.has("sdp"):
			line.set_remote_description("answer" if _hosting else "offer", str(d.sdp))
		elif d.has("way"):
			line.add_ice_candidate(str(d.get("mid", "")), int(d.get("n", 0)), str(d.way))


## A new line to another PC. What it wants to tell that PC goes through the service.
func _line(id: int, ice: Array) -> WebRTCPeerConnection:
	var line := WebRTCPeerConnection.new()
	if line.initialize({"iceServers": ice}) != OK or _peer.add_peer(line, id) != OK:
		return null
	line.session_description_created.connect(func(type: String, sdp: String) -> void:
		if only_relay:                     # leave out any way that is written into the letter itself
			sdp = "\r\n".join(Array(sdp.split("\r\n")).filter(func(s: String) -> bool: return not s.begins_with("a=candidate") or " typ relay" in s))
		line.set_local_description(type, sdp)
		_tell(id, {"sdp": sdp}))
	line.ice_candidate_created.connect(func(mid: String, n: int, way: String) -> void:
		if not only_relay or " typ relay" in way:
			_tell(id, {"way": way, "mid": mid, "n": n}))
	_lines[id] = {"line": line, "time": 0.0}
	return line


func _tell(id: int, what: Dictionary) -> void:
	if _socket and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_socket.send_text(JSON.stringify({"to": id, "d": what} if _hosting else {"d": what}))

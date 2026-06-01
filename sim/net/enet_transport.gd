# ENetTransport — UDP networking for the lockstep layer via ENetMultiplayerPeer
# (Part 13). Host-relay topology: clients connect to the host (peer id 1) and
# all lockstep traffic flows through it.
#
# Packets are JSON-encoded Dictionaries sent reliably. The lockstep session
# sanitizes command payloads after the JSON round-trip (Replay.sanitize_command),
# so int/StringName fidelity is preserved end to end.

class_name ENetTransport
extends NetTransport

var peer: ENetMultiplayerPeer = null
var _connected: Array = []      # remote peer ids
var _is_server: bool = false


# Start hosting on the given UDP port. Returns OK or an ENet error code.
func host(port: int, max_clients: int = 7) -> int:
    peer = ENetMultiplayerPeer.new()
    var err: int = peer.create_server(port, max_clients)
    if err != OK:
        peer = null
        return err
    _is_server = true
    peer.peer_connected.connect(_on_peer_connected)
    peer.peer_disconnected.connect(_on_peer_disconnected)
    return OK


# Connect to a host. Returns OK or an ENet error code.
func join(address: String, port: int) -> int:
    peer = ENetMultiplayerPeer.new()
    var err: int = peer.create_client(address, port)
    if err != OK:
        peer = null
        return err
    _is_server = false
    peer.peer_connected.connect(_on_peer_connected)
    peer.peer_disconnected.connect(_on_peer_disconnected)
    return OK


func close() -> void:
    if peer != null:
        peer.close()
        peer = null
    _connected.clear()


func local_peer_id() -> int:
    if peer == null:
        return 0
    return peer.get_unique_id()


func is_host_side() -> bool:
    return _is_server


func peer_ids() -> Array:
    var out: Array = _connected.duplicate()
    out.sort()
    return out


func connection_ready() -> bool:
    if peer == null:
        return false
    if _is_server:
        return true
    return peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED \
        and not _connected.is_empty()


func send(to_peer: int, packet: Dictionary) -> void:
    if peer == null:
        return
    peer.set_transfer_mode(MultiplayerPeer.TRANSFER_MODE_RELIABLE)
    peer.set_target_peer(to_peer)
    peer.put_packet(JSON.stringify(packet).to_utf8_buffer())


func poll() -> Array:
    var out: Array = []
    if peer == null:
        return out
    peer.poll()
    while peer.get_available_packet_count() > 0:
        var from_id: int = peer.get_packet_peer()
        var bytes: PackedByteArray = peer.get_packet()
        var parsed = JSON.parse_string(bytes.get_string_from_utf8())
        if parsed is Dictionary:
            out.append({"from": from_id, "packet": parsed})
    return out


# ---- Internals -----------------------------------------------------------------

func _on_peer_connected(id: int) -> void:
    if not _connected.has(id):
        _connected.append(id)


func _on_peer_disconnected(id: int) -> void:
    _connected.erase(id)
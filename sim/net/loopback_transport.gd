# LoopbackTransport — in-process transport for lockstep tests (Part 13).
#
# create_network([1, 2, ...]) builds a hub of transports that deliver packets
# to each other's inboxes immediately (drained on the receiver's next poll()).
# Delivery order is deterministic FIFO, which keeps the lockstep tests
# reproducible.

class_name LoopbackTransport
extends NetTransport

var _id: int = 0
var _hub: Dictionary = {}      # peer_id -> LoopbackTransport (shared by reference)
var _inbox: Array = []


# Build a connected set of loopback transports. Returns peer_id -> transport.
static func create_network(ids: Array) -> Dictionary:
    var hub: Dictionary = {}
    for pid in ids:
        var t := LoopbackTransport.new()
        t._id = int(pid)
        t._hub = hub
        hub[int(pid)] = t
    return hub


func local_peer_id() -> int:
    return _id


func peer_ids() -> Array:
    var out: Array = []
    for pid in _hub.keys():
        if int(pid) != _id:
            out.append(int(pid))
    out.sort()
    return out


func send(to_peer: int, packet: Dictionary) -> void:
    var other: LoopbackTransport = _hub.get(to_peer)
    if other != null:
        other._inbox.append({"from": _id, "packet": packet.duplicate(true)})


func poll() -> Array:
    var out: Array = _inbox
    _inbox = []
    return out
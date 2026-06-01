# NetTransport — abstract message transport for the lockstep layer (Part 13).
#
# The LockstepSession is written purely against this interface, so the same
# session logic runs over the in-process LoopbackTransport (tests) and the
# ENetTransport (real networking). Packets are plain Dictionaries; transports
# are responsible for any wire encoding.
#
# Conventions:
#   * The host always has peer id HOST_PEER_ID (1) — this matches ENet, where
#     the server's unique id is 1.
#   * All sends are reliable and ordered per peer.

class_name NetTransport
extends RefCounted

const HOST_PEER_ID: int = 1


# This transport's own peer id.
func local_peer_id() -> int:
    return HOST_PEER_ID


# True when this transport is the hosting side.
func is_host_side() -> bool:
    return local_peer_id() == HOST_PEER_ID


# Remote peer ids currently connected (sorted, excludes self).
func peer_ids() -> Array:
    return []


# True once the transport is ready to exchange packets.
func connection_ready() -> bool:
    return true


# Send a packet to one peer (reliable, ordered).
func send(_to_peer: int, _packet: Dictionary) -> void:
    pass


# Send a packet to every connected remote peer.
func broadcast(packet: Dictionary) -> void:
    for p in peer_ids():
        send(int(p), packet)


# Drain received packets: [{ "from": int, "packet": Dictionary }] in arrival order.
func poll() -> Array:
    return []
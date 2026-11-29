"""Pure mappings from aioslsk objects to the JSON shapes read by
Audio/Soulseek/SoulseekClient.swift. Duck-typed so tests run without aioslsk.
"""

# Mirrors aioslsk.protocol.primitives.AttributeKey (Soulseek wire values).
ATTR_BITRATE = 0
ATTR_DURATION = 1
ATTR_VBR = 2
ATTR_SAMPLE_RATE = 4
ATTR_BIT_DEPTH = 5


def transfer_id(username, remote_path):
    """Stable key shared by Swift and Python for one download."""
    return f"{username}\n{remote_path}"


def basename(remote_path):
    """Soulseek paths use backslashes; peers on Unix may send slashes."""
    return remote_path.replace("\\", "/").rsplit("/", 1)[-1]


def file_dict(file_data):
    attrs = {a.key: a.value for a in (file_data.attributes or [])}
    ext = (file_data.extension or "").lower()
    if not ext and "." in basename(file_data.filename):
        ext = basename(file_data.filename).rsplit(".", 1)[-1].lower()
    return {
        "path": file_data.filename,
        "name": basename(file_data.filename),
        "size": file_data.filesize,
        "ext": ext,
        "bitrate": attrs.get(ATTR_BITRATE),
        "duration": attrs.get(ATTR_DURATION),
        "vbr": bool(attrs.get(ATTR_VBR)) if ATTR_VBR in attrs else None,
        "sample_rate": attrs.get(ATTR_SAMPLE_RATE),
        "bit_depth": attrs.get(ATTR_BIT_DEPTH),
    }


def result_dict(ticket, result):
    return {
        "event": "result",
        "ticket": ticket,
        "username": result.username,
        "free_slot": bool(result.has_free_slots),
        "speed": result.avg_speed,
        "queue": result.queue_size,
        "files": [file_dict(f) for f in result.shared_items],
    }


def transfer_dict(transfer, state, bytes_done, speed):
    return {
        "event": "transfer",
        "id": transfer_id(transfer.username, transfer.remote_path),
        "username": transfer.username,
        "path": transfer.remote_path,
        "name": basename(transfer.remote_path),
        "state": state.name.lower(),
        "bytes": bytes_done,
        "size": transfer.filesize,
        "speed": speed,
        "local_path": transfer.local_path,
        "reason": transfer.fail_reason or transfer.abort_reason,
        "remote_queued": bool(getattr(transfer, "remotely_queued", False)),
        "place": getattr(transfer, "place_in_queue", None),
    }


def queue_key(transfer):
    """What the UI shows for a waiting download; changes trigger a re-emit."""
    return (bool(getattr(transfer, "remotely_queued", False)),
            getattr(transfer, "place_in_queue", None))

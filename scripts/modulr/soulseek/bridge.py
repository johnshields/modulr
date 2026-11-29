"""Long-lived Soulseek session over aioslsk.

Protocol (one JSON object per line):
  stdin   {"cmd": "login", "username", "password", "download_dir", "share_dirs"?}
          {"cmd": "search", "query"}
          {"cmd": "download", "username", "path"}
          {"cmd": "abort", "id"}
          {"cmd": "retry", "id"}
          {"cmd": "set_download_dir", "path"}
          {"cmd": "set_shares", "paths"}
          {"cmd": "quit"}
  stdout  {"event": "state", "state": "connecting|online|offline", "message"}
          {"event": "search", "ticket", "query"}
          {"event": "result", ...}     see serialise.result_dict
          {"event": "transfer", ...}   see serialise.transfer_dict (downloads only)
          {"event": "shares", "folders", "files"}
          {"event": "error", "message"}

Sharing is opt-in: share_dirs / set_shares, scanned after each change.
aioslsk logging goes to stderr so stdout stays pure JSON.

aioslsk's progress events skip queue changes and it never asks peers for a
queue position, so a watcher re-emits queued downloads when either changes.
"""
import asyncio
import json
import logging
import os
import sys
import time

from .serialise import queue_key, result_dict, transfer_dict, transfer_id

# Local check for the remotely-queued flag; no network traffic.
QUEUE_WATCH_SECONDS = 5
# Place-in-queue requests go to the peer; clients poll in minutes, not seconds.
PLACE_REQUEST_SECONDS = 300


def emit(payload):
    sys.stdout.write(json.dumps(payload) + "\n")
    sys.stdout.flush()


def emit_state(state, message=""):
    emit({"event": "state", "state": state, "message": message})


def emit_error(message):
    emit({"event": "error", "message": message})


class Bridge:
    def __init__(self):
        self.client = None
        self._stopping = None
        self._queue_watch = None
        self._queue_seen = {}
        self._place_asked = {}

    async def run(self):
        while True:
            line = await asyncio.to_thread(sys.stdin.readline)
            if not line:
                break
            line = line.strip()
            if not line:
                continue
            try:
                msg = json.loads(line)
            except json.JSONDecodeError:
                emit_error(f"bad command: {line[:80]}")
                continue
            if msg.get("cmd") == "quit":
                break
            try:
                await self.handle(msg)
            except Exception as exc:  # surfaced to the UI, session stays up
                emit_error(f"{msg.get('cmd')}: {exc}")
        await self.shutdown()

    async def handle(self, msg):
        cmd = msg.get("cmd")
        if cmd == "login":
            await self.login(msg["username"], msg["password"], msg["download_dir"])
            if self.client is not None and msg.get("share_dirs"):
                await self.apply_shares(msg["share_dirs"])
            return
        if self.client is None:
            emit_error(f"{cmd}: not logged in")
            return
        if cmd == "search":
            request = await self.client.searches.search(msg["query"])
            emit({"event": "search", "ticket": request.ticket, "query": request.query})
        elif cmd == "download":
            transfer = await self.client.transfers.download(msg["username"], msg["path"])
            self.emit_transfer(transfer)
        elif cmd == "abort":
            transfer = self.find_transfer(msg["id"])
            if transfer is None:
                emit_error("abort: transfer not found")
            else:
                await self.client.transfers.abort(transfer)
                self.emit_transfer(transfer)
        elif cmd == "retry":
            transfer = self.find_transfer(msg["id"])
            if transfer is None:
                emit_error("retry: transfer not found")
            else:
                await self.client.transfers.queue(transfer)
                self.emit_transfer(transfer)
        elif cmd == "set_download_dir":
            self.client.settings.shares.download = msg["path"]
        elif cmd == "set_shares":
            await self.apply_shares(msg.get("paths") or [])
        else:
            emit_error(f"unknown command: {cmd}")

    async def login(self, username, password, download_dir):
        from aioslsk.client import SoulSeekClient
        from aioslsk.events import (
            ScanCompleteEvent,
            SearchResultEvent,
            SessionDestroyedEvent,
            TransferProgressEvent,
        )
        from aioslsk.exceptions import AuthenticationError
        from aioslsk.settings import CredentialsSettings, Settings, SharesSettings

        await self.shutdown()
        emit_state("connecting")
        settings = Settings(
            credentials=CredentialsSettings(username=username, password=password),
            shares=SharesSettings(scan_on_start=False, download=download_dir, directories=[]),
        )
        client = SoulSeekClient(settings)
        # EventBus holds weak refs: bound methods on self stay alive with the bridge.
        client.events.register(SearchResultEvent, self.on_result)
        client.events.register(TransferProgressEvent, self.on_progress)
        client.events.register(SessionDestroyedEvent, self.on_session_destroyed)
        client.events.register(ScanCompleteEvent, self.on_scan_complete)
        try:
            await client.start()
            await client.login()
        except AuthenticationError as exc:
            await client.stop()
            emit_state("offline", f"login failed: {exc.reason or 'rejected'}")
            return
        except Exception as exc:
            await client.stop()
            emit_state("offline", f"connection failed: {exc}")
            return
        self.client = client
        emit_state("online", username)
        self._queue_watch = asyncio.create_task(self.watch_queue())

    async def shutdown(self):
        if self.client is None:
            return
        client, self.client = self.client, None
        if self._queue_watch is not None:
            self._queue_watch.cancel()
            self._queue_watch = None
        self._queue_seen.clear()
        self._place_asked.clear()
        try:
            await client.stop()
        except Exception as exc:
            logging.getLogger(__name__).warning("stop failed: %s", exc)
        emit_state("offline")

    async def apply_shares(self, paths):
        """Make the shared set exactly `paths`, then rescan and report it."""
        shares = self.client.shares
        wanted = {os.path.normpath(os.path.abspath(p)) for p in paths}
        for d in list(shares.shared_directories):
            if d.absolute_path not in wanted:
                shares.remove_shared_directory(d)
        for p in wanted:
            if not shares.is_directory_shared(p):
                shares.add_shared_directory(p)
        if shares.shared_directories:
            await shares.scan()
        else:
            await shares.report_shares()
            emit({"event": "shares", "folders": 0, "files": 0})

    async def watch_queue(self):
        """Re-emit queued downloads when the remote flag or place changes,
        asking the peer for the place every PLACE_REQUEST_SECONDS."""
        from aioslsk.exceptions import NetworkError, RequestPlaceFailedError
        from aioslsk.transfer.state import TransferState
        while self.client is not None:
            await asyncio.sleep(QUEUE_WATCH_SECONDS)
            client = self.client
            if client is None:
                return
            now = time.monotonic()
            for t in list(client.transfers.transfers):
                if not t.is_download() or t.state.VALUE != TransferState.QUEUED:
                    continue
                key = transfer_id(t.username, t.remote_path)
                if t.remotely_queued and now - self._place_asked.get(key, 0) >= PLACE_REQUEST_SECONDS:
                    self._place_asked[key] = now
                    try:
                        await client.transfers.request_place_in_queue(t)
                    except (RequestPlaceFailedError, NetworkError) as exc:  # peer offline or slow; next cycle
                        logging.getLogger(__name__).info("place request failed: %s", exc)
                if self._queue_seen.get(key) != queue_key(t):
                    self._queue_seen[key] = queue_key(t)
                    self.emit_transfer(t)

    def find_transfer(self, key):
        for t in self.client.transfers.transfers:
            if transfer_id(t.username, t.remote_path) == key:
                return t
        return None

    def emit_transfer(self, transfer):
        state = transfer.state.VALUE
        emit(transfer_dict(transfer, state, transfer.bytes_transfered, transfer.get_speed()))

    async def on_result(self, event):
        emit(result_dict(event.query.ticket, event.result))

    async def on_progress(self, event):
        for transfer, _previous, current in event.updates:
            if transfer.is_upload():
                continue
            emit(transfer_dict(transfer, current.state, current.bytes_transfered, current.speed))

    async def on_scan_complete(self, event):
        emit({"event": "shares", "folders": event.folder_count, "files": event.file_count})

    async def on_session_destroyed(self, event):
        # Fires on server-side drops; own shutdown clears self.client first.
        if self.client is not None:
            self._stopping = asyncio.create_task(self.shutdown())


def run_session():
    logging.basicConfig(stream=sys.stderr, level=logging.WARNING)
    asyncio.run(Bridge().run())

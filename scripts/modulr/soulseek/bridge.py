"""Long-lived Soulseek session over aioslsk.

Protocol (one JSON object per line):
  stdin   {"cmd": "login", "username", "password", "download_dir"}
          {"cmd": "search", "query"}
          {"cmd": "download", "username", "path"}
          {"cmd": "abort", "id"}
          {"cmd": "set_download_dir", "path"}
          {"cmd": "quit"}
  stdout  {"event": "state", "state": "connecting|online|offline", "message"}
          {"event": "search", "ticket", "query"}
          {"event": "result", ...}     see serialise.result_dict
          {"event": "transfer", ...}   see serialise.transfer_dict
          {"event": "error", "message"}

Sharing is off: no shared directories and no share scan.
aioslsk logging goes to stderr so stdout stays pure JSON.
"""
import asyncio
import json
import logging
import sys

from .serialise import result_dict, transfer_dict, transfer_id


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
        elif cmd == "set_download_dir":
            self.client.settings.shares.download = msg["path"]
        else:
            emit_error(f"unknown command: {cmd}")

    async def login(self, username, password, download_dir):
        from aioslsk.client import SoulSeekClient
        from aioslsk.events import (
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

    async def shutdown(self):
        if self.client is None:
            return
        client, self.client = self.client, None
        try:
            await client.stop()
        except Exception as exc:
            logging.getLogger(__name__).warning("stop failed: %s", exc)
        emit_state("offline")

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
            emit(transfer_dict(transfer, current.state, current.bytes_transfered, current.speed))

    async def on_session_destroyed(self, event):
        # Fires on server-side drops; own shutdown clears self.client first.
        if self.client is not None:
            self._stopping = asyncio.create_task(self.shutdown())


def run_session():
    logging.basicConfig(stream=sys.stderr, level=logging.WARNING)
    asyncio.run(Bridge().run())

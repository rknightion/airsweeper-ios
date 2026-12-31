"""Run Swift against the viewer's own synthetic evening on a disposable database."""

import asyncio
import ipaddress
import json
import os
import socket
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.parse import urlsplit
from urllib.request import Request, urlopen

# just test-viewer runs this in the supplied viewer source tree.
sys.path.insert(0, str(Path.cwd()))

from airsweeper import listen_conversations
from airsweeper.viewer import migrate, refresh
from airsweeper.viewer.db import Database
from airsweeper.viewer.refresh import day
from cleaning_fixture import seed_cleanable_call, viewer_with_cleaner
from protected_viewer import protected
from tests.viewer import data
from tests.viewer.data import servers


async def index(dsn: str) -> None:
    database = Database(dsn, dsn)
    await database.open()
    try:
        async with asyncio.timeout(90):
            while not await refresh.refresh(database, 60):
                await asyncio.sleep(0.2)
            await day.regroup(database)
            while await day.publish(database):
                pass
    finally:
        await database.close()


def run(folder: Path, dsn: str) -> None:
    with servers.connect(dsn) as pg:
        data.fill(pg, folder, late=False)
        pg.execute("SET search_path=radio,public")
        with pg.transaction():
            listen_conversations.rebuild(pg, replica=True)
            reader = servers.reader(pg, dsn)
            for group in migrate.SCHEMAS:
                migrate.apply(pg, group)
            migrate._let_read(pg, servers.READER)
            if os.environ.get("AIRSWEEPER_ORDER_CONTRACT") == "1":
                import order_fixture

                order_fixture.seed(pg)
        audio = folder / "audio"
        audio.mkdir()
        # A generated tone with a real MP3 header exercises the same file route as the player.
        subprocess.run(
            ["ffmpeg", "-nostdin", "-loglevel", "error", "-f", "lavfi", "-i",
             "sine=frequency=440:duration=0.7", audio / "tone.mp3"],
            check=True, timeout=30,
        )
        for (name,) in pg.execute("SELECT mp3 FROM radio.call WHERE mp3 IS NOT NULL"):
            target = audio / Path(name).name
            if not target.exists():
                target.hardlink_to(audio / "tone.mp3")

    asyncio.run(index(dsn))
    roots = f"[viewer.roots.audio]\nprefix = '{data.AUDIO}'\nfolder = '{audio}'\n"
    with servers.viewer(folder, reader, roots, edit=dsn) as address:
        if not ipaddress.ip_address(urlsplit(address).hostname).is_loopback:
            raise ValueError("The test viewer must be local")
        # Only the fixture creates a rule. Bring in the late recording afterwards.
        draft = {"name": "Late arrivals", "when": "word", "word": "late"}
        for action in ("preview", "save"):
            request = Request(
                address + "api/v1/alerts/" + action, data=json.dumps(draft).encode(),
                headers={"Content-Type": "application/json", "Origin": address.rstrip("/")},
            )
            with urlopen(request, timeout=15) as response:
                if action == "preview":
                    draft["token"] = json.load(response)["token"]
    with servers.connect(dsn) as pg:
        data.fill(pg, folder, late=True)
        seed_cleanable_call(pg, folder, audio)
    asyncio.run(index(dsn))
    with (
        viewer_with_cleaner(folder, reader, roots, edit=dsn) as address,
        protected(folder, reader, roots) as auth,
    ):
        if not ipaddress.ip_address(urlsplit(address).hostname).is_loopback:
            raise ValueError("The test viewer must be local")
        # Complete the TCP handshake but never reply, so URLSession has to time out.
        with socket.create_server((urlsplit(address).hostname, 0)) as silent:
            stalled = urlsplit(address)._replace(
                netloc=f"{urlsplit(address).hostname}:{silent.getsockname()[1]}"
            ).geturl()
            subprocess.run(
                ["swift", "test", "--package-path", "Integration", "-Xswiftc", "-warnings-as-errors"],
                cwd=Path(__file__).resolve().parent.parent,
                env={
                    **os.environ,
                    **auth,
                    "AIRSWEEPER_TEST_VIEWER": address,
                    "AIRSWEEPER_SILENT": stalled,
                },
                timeout=180, check=True,
            )


if __name__ == "__main__":
    with TemporaryDirectory() as folder, servers.paradedb() as (_, dsn):
        run(Path(folder), dsn)

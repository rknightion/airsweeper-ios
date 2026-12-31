"""Enable the real cleaned-copy HTTP route with an invented model and a local fixture program."""

import hashlib
import subprocess
import sys
from collections.abc import Iterator
from contextlib import contextmanager
from datetime import UTC, datetime
from pathlib import Path
from unittest.mock import patch

from airsweeper import listen_enhance, listen_search, listen_store
from airsweeper.viewer import create_app
from tests.viewer.data import AUDIO, Recording
from tests.viewer.test_app import _serving, settings

_CLEANER = """\
import json
import subprocess
import sys
from pathlib import Path

for source, target in json.load(sys.stdin):
    subprocess.run(
        ["ffmpeg", "-nostdin", "-loglevel", "error", "-i", source, "-af", "volume=0.5", target],
        check=True, timeout=10,
    )
    Path(target).chmod(0o600)
"""


def seed_cleanable_call(pg, folder: Path, audio: Path) -> None:
    """Load the dedicated call required by CleanedCopyContract.swift."""
    start = datetime(2025, 10, 25, 22, tzinfo=UTC)
    call = Recording("cleaning-call", "EX-Cleaner", start, 451_237_500)
    name = "ex-cleaning.mp3"
    call.add("calls", "nfm", 15, seconds=3, status="audio", file=name)
    store = folder / "cleaning-call.db"
    with listen_store.run(store, {}) as (db, run):
        listen_store.insert(db, run, AUDIO, call.rows, call.source)
    listen_search.sync(pg, store)
    # Cleaned copies are keyed by source bytes. Do not share the evening's hard-linked tone.
    subprocess.run(
        [
            "ffmpeg",
            "-nostdin",
            "-loglevel",
            "error",
            "-f",
            "lavfi",
            "-i",
            "sine=frequency=733:duration=3",
            audio / name,
        ],
        check=True,
        timeout=30,
    )


@contextmanager
def viewer_with_cleaner(folder: Path, reader: str, roots: str, *, edit: str) -> Iterator[str]:
    """Replace the second evening viewer, after the first has migrated the disposable database."""
    program = folder / "fixture-cleaner"
    program.write_text(f"#!{sys.executable}\n" + _CLEANER)
    program.chmod(0o700)
    model = b"invented cleaner model"
    (folder / "fixture-model").write_bytes(model)
    (folder / "fixture-copies").mkdir(mode=0o700)
    edit_file = folder / "edit.dsn"
    edit_file.write_text(edit)
    edit_file.chmod(0o600)
    config = (
        "edit_dsn_file = 'edit.dsn'\ncopies = 'fixture-copies'\n"
        "cleaner = ['fixture-cleaner', 'fixture-model']\n" + roots
    )
    # Use the real model verification, with the size and digest of invented fixture bytes.
    with (
        patch.multiple(listen_enhance, SIZE=len(model), SHA256=hashlib.sha256(model).hexdigest()),
        _serving(create_app(settings(folder, config, reader))) as port,
    ):
        yield f"http://127.0.0.1:{port}/"

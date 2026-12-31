"""Enable the real cleaned-copy HTTP route with an invented model and a local fixture program."""

import hashlib
import sys
from collections.abc import Iterator
from contextlib import contextmanager
from pathlib import Path
from unittest.mock import patch

from airsweeper import listen_enhance
from airsweeper.viewer import create_app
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

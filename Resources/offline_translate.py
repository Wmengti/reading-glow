#!/usr/bin/env python3
"""Bootstrap and use Reading Glow's optional, local Argos Translate engine.

The app calls this script directly instead of running a shell command. It prints
one JSON object to stdout and keeps third-party installer output private so the
Swift side has a stable, small protocol to parse.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

ARGOS_VERSION = "argostranslate==1.11.0"
SOURCE_LANGUAGE = "en"
TARGET_LANGUAGE = "zh"


def emit(ok: bool, **values: object) -> None:
    print(json.dumps({"ok": ok, **values}, ensure_ascii=False), flush=True)


def venv_python(root: Path) -> Path:
    if os.name == "nt":
        return root / "venv" / "Scripts" / "python.exe"
    return root / "venv" / "bin" / "python"


def configure_argos_storage(root: Path) -> None:
    """Keep every Argos cache, settings file and model under Application Support."""
    os.environ["ARGOS_PACKAGES_DIR"] = str(root / "packages")
    os.environ["XDG_DATA_HOME"] = str(root / "data")
    os.environ["XDG_CONFIG_HOME"] = str(root / "config")
    os.environ["XDG_CACHE_HOME"] = str(root / "cache")


def run(command: list[str], *, step: str) -> str:
    completed = subprocess.run(command, capture_output=True, text=True)
    if completed.returncode == 0:
        return completed.stdout

    detail = (completed.stderr or completed.stdout).strip().splitlines()
    short_detail = detail[-1][:500] if detail else "没有返回详细错误"
    raise RuntimeError(f"{step}失败：{short_detail}")


def engine_is_ready(root: Path) -> bool:
    python = venv_python(root)
    if not python.is_file():
        return False

    check = (
        "import argostranslate.translate as t; "
        "t.get_translation_from_codes('en', 'zh'); "
        "print('ready')"
    )
    completed = subprocess.run([str(python), "-c", check], capture_output=True, text=True)
    return completed.returncode == 0 and completed.stdout.strip() == "ready"


def install(root: Path) -> None:
    root.mkdir(parents=True, exist_ok=True)
    python = venv_python(root)

    if not python.is_file():
        run([sys.executable, "-m", "venv", str(root / "venv")], step="创建 Python 环境")

    run(
        [
            str(python), "-m", "pip", "install",
            "--disable-pip-version-check", "--no-input", "--upgrade", ARGOS_VERSION,
        ],
        step="下载离线翻译运行组件",
    )

    if engine_is_ready(root):
        return

    install_model = r"""
import argostranslate.package

argostranslate.package.update_package_index()
packages = argostranslate.package.get_available_packages()
package = next(
    (
        item for item in packages
        if item.from_code == 'en' and item.to_code == 'zh'
    ),
    None,
)
if package is None:
    raise RuntimeError('没有在 Argos 上游索引中找到英语到简体中文的模型')
download_path = package.download()
argostranslate.package.install_from_path(download_path)
"""
    run([str(python), "-c", install_model], step="下载英译简中离线包")

    if not engine_is_ready(root):
        raise RuntimeError("离线包下载完成，但没有通过可用性检查")


def translate(root: Path, text: str) -> str:
    if not engine_is_ready(root):
        raise RuntimeError("离线英译简中包尚未安装")

    import argostranslate.translate

    translation = argostranslate.translate.get_translation_from_codes(
        SOURCE_LANGUAGE, TARGET_LANGUAGE
    ).translate(text)
    if not translation.strip():
        raise RuntimeError("离线翻译没有返回文字")
    return translation


def serve(root: Path) -> None:
    """Keep the model warm and translate one JSON request per input line."""
    if not engine_is_ready(root):
        raise RuntimeError("离线英译简中包尚未安装")

    import argostranslate.translate

    translator = argostranslate.translate.get_translation_from_codes(
        SOURCE_LANGUAGE, TARGET_LANGUAGE
    )
    for line in sys.stdin:
        try:
            request = json.loads(line)
            text = request.get("text")
            if not isinstance(text, str) or not text.strip():
                raise RuntimeError("没有收到待翻译的文字")
            translation = translator.translate(text)
            if not translation.strip():
                raise RuntimeError("离线翻译没有返回文字")
            emit(True, translation=translation)
        except Exception as error:
            emit(False, error=str(error)[:700])


def main() -> int:
    parser = argparse.ArgumentParser(add_help=False)
    parser.add_argument("--root", required=True)
    parser.add_argument("command", choices=("status", "install", "translate", "serve"))
    parser.add_argument("text", nargs="?")
    arguments = parser.parse_args()
    root = Path(arguments.root).expanduser().resolve()
    configure_argos_storage(root)

    try:
        if arguments.command == "status":
            emit(True, status="ready" if engine_is_ready(root) else "not_installed")
        elif arguments.command == "install":
            install(root)
            emit(True, status="ready")
        elif arguments.command == "serve":
            serve(root)
        else:
            if arguments.text is None:
                raise RuntimeError("没有收到待翻译的文字")
            emit(True, translation=translate(root, arguments.text))
        return 0
    except Exception as error:
        emit(False, error=str(error)[:700])
        # The Swift caller reads this JSON error. Returning zero keeps a
        # well-formed failure on stdout from being mistaken for a crash.
        return 0


if __name__ == "__main__":
    raise SystemExit(main())

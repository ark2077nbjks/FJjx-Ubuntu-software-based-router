#!/usr/bin/env python3
"""Publish a self-contained NetPanel package into release-test/."""
from pathlib import Path
import shutil
import subprocess
import xml.etree.ElementTree as ET


ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "Windowsfile" / "src" / "NetPanel.csproj"
RESCUE_SOURCE = ROOT / "Windowsfile" / "rescue"


def main():
    version = ET.parse(PROJECT).getroot().findtext(".//Version")
    if not version:
        raise SystemExit("Could not find the NetPanel project version.")

    output = ROOT / "release-test" / f"NetPanel-{version}"
    subprocess.run(
        [
            "dotnet",
            "publish",
            str(PROJECT),
            "--configuration",
            "Release",
            "--runtime",
            "win-x64",
            "--self-contained",
            "true",
            "-p:PublishSingleFile=true",
            "-p:IncludeNativeLibrariesForSelfExtract=true",
            "--output",
            str(output),
        ],
        cwd=ROOT,
        check=True,
    )

    executable = output / "NetPanel.exe"
    if not executable.is_file():
        raise SystemExit(f"dotnet publish did not create {executable}.")

    rescue_output = output / "rescue"
    rescue_output.mkdir(parents=True, exist_ok=True)
    for source_file in RESCUE_SOURCE.iterdir():
        if source_file.is_file():
            shutil.copy2(source_file, rescue_output / source_file.name)

    print(f"Package created at {output}")
    print("No data directory or user configuration was copied.")


if __name__ == "__main__":
    main()

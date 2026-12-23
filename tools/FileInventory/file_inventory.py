#!/usr/bin/env python3
"""Create CSV and JSON inventory reports for files in a directory tree."""

import argparse
import csv
import json
import os
import sys
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path


def inventory(source: Path):
    """Return summary and file records; inaccessible entries are reported."""
    records = []
    errors = []
    for root, dirs, filenames in os.walk(source, onerror=lambda exc: errors.append(str(exc))):
        # Do not follow directory symlinks, avoiding loops and scanning outside the tree.
        dirs[:] = [name for name in dirs if not (Path(root) / name).is_symlink()]
        for filename in filenames:
            path = Path(root) / filename
            try:
                if not path.is_file():
                    continue
                size = path.stat().st_size
                extension = path.suffix.lower() or "[no extension]"
                records.append({
                    "path": path.relative_to(source).as_posix(),
                    "extension": extension,
                    "size_bytes": size,
                })
            except OSError as exc:
                errors.append(f"{path}: {exc}")
    records.sort(key=lambda item: item["path"].casefold())
    counts = Counter(item["extension"] for item in records)
    sizes = Counter()
    for item in records:
        sizes[item["extension"]] += item["size_bytes"]
    return {
        "source": str(source.resolve()),
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "total_files": len(records),
        "total_size_bytes": sum(item["size_bytes"] for item in records),
        "by_extension": [
            {"extension": ext, "count": counts[ext], "size_bytes": sizes[ext]}
            for ext in sorted(counts)
        ],
        "files": records,
        "errors": errors,
    }


def write_reports(report, destination: Path):
    destination.mkdir(parents=True, exist_ok=True)
    json_path = destination / "inventory.json"
    csv_path = destination / "inventory.csv"
    with json_path.open("w", encoding="utf-8", newline="\n") as stream:
        json.dump(report, stream, ensure_ascii=False, indent=2)
        stream.write("\n")
    with csv_path.open("w", encoding="utf-8-sig", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=("path", "extension", "size_bytes"))
        writer.writeheader()
        writer.writerows(report["files"])
    return csv_path, json_path


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="Рекурсивная инвентаризация файлов с отчётами CSV и JSON."
    )
    parser.add_argument("source", type=Path, help="исходная папка")
    parser.add_argument("output", type=Path, help="папка для inventory.csv и inventory.json")
    args = parser.parse_args(argv)
    try:
        if not args.source.exists():
            parser.error(f"исходная папка не существует: {args.source}")
        if not args.source.is_dir():
            parser.error(f"исходный путь не является папкой: {args.source}")
        source = args.source.resolve()
        output = args.output.resolve()
        if output == source or source in output.parents:
            parser.error("папка отчётов не должна находиться внутри исходной папки")
        report = inventory(source)
        csv_path, json_path = write_reports(report, output)
    except (OSError, PermissionError) as exc:
        print(f"Ошибка файловой системы: {exc}", file=sys.stderr)
        return 2
    print(f"Файлов: {report['total_files']}; размер: {report['total_size_bytes']} байт")
    print(f"CSV: {csv_path}\nJSON: {json_path}")
    if report["errors"]:
        print(f"Не удалось прочитать объектов: {len(report['errors'])}; см. поле errors в JSON", file=sys.stderr)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

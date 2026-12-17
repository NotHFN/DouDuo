#!/usr/bin/env python3
"""Generate an AltStore / Feather / ESign / GBox compatible source.json from a built IPA."""
import argparse
import datetime as dt
import json
from pathlib import Path
import plistlib
import zipfile


def read_ipa_info(ipa_path: Path) -> dict:
    with zipfile.ZipFile(ipa_path) as zf:
        info_path = next(
            (n for n in zf.namelist() if n.endswith(".app/Info.plist") and n.count("/") == 2),
            None,
        )
        if not info_path:
            raise RuntimeError(f"Info.plist not found inside {ipa_path}")
        return plistlib.loads(zf.read(info_path))


def load_existing_versions(output_path: Path, bundle_id: str) -> list[dict]:
    if not output_path.is_file():
        return []
    try:
        data = json.loads(output_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return []
    for app in data.get("apps", []):
        if app.get("bundleIdentifier") == bundle_id and isinstance(app.get("versions"), list):
            return [v for v in app["versions"] if isinstance(v, dict)]
    return []


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ipa", type=Path, required=True, help="Path to unsigned .ipa file")
    parser.add_argument("--download-url", required=True, help="Direct HTTPS URL to the .ipa")
    parser.add_argument("--source-url", required=True, help="Direct HTTPS URL to source.json")
    parser.add_argument("--icon-url", required=True, help="Direct HTTPS URL to app-icon.png")
    parser.add_argument("--output", type=Path, required=True, help="Output source.json path")
    parser.add_argument("--date", default="", help="ISO 8601 UTC timestamp (default: now)")
    parser.add_argument("--notes", default="", help="Release description for this version")
    parser.add_argument("--developer", default="NotHFN", help="Developer / maintainer name")
    parser.add_argument("--max-versions", type=int, default=10, help="Max version entries to keep")
    args = parser.parse_args()

    ipa_path = args.ipa.resolve()
    info = read_ipa_info(ipa_path)
    size = ipa_path.stat().st_size

    name = info.get("CFBundleDisplayName") or info.get("CFBundleName") or "抖多+"
    bundle_id = info["CFBundleIdentifier"]
    version = str(info["CFBundleShortVersionString"])
    build_version = str(info.get("CFBundleVersion") or "1")
    min_os = str(info.get("MinimumOSVersion") or "26.0")
    date_str = args.date or dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    notes = args.notes.strip() or f"{name} {version} (build {build_version}) 未签名定制版。"

    new_entry = {
        "version": version,
        "buildVersion": build_version,
        "date": date_str,
        "localizedDescription": notes,
        "downloadURL": args.download_url,
        "size": size,
        "minOSVersion": min_os,
    }

    existing = load_existing_versions(args.output, bundle_id)
    deduped = [
        v for v in existing
        if not (str(v.get("version")) == version and str(v.get("buildVersion", "")) == build_version)
    ]
    versions = ([new_entry] + deduped)[: max(1, args.max_versions)]

    privacy = {
        k: v for k, v in info.items()
        if isinstance(k, str) and k.startswith("NS") and k.endswith("UsageDescription") and isinstance(v, str)
    }

    footer = "" if "未签名 IPA" in notes else "\n\n安装包为未签名 IPA，请使用个人证书自行签名安装。"
    source = {
        "name": f"{name} 自用源",
        "subtitle": f"{args.developer} 的 DouDuo 定制版未签名 IPA 源",
        "description": "基于 81199000/DouDuo（GPL-3.0）构建的自用定制版，安装包为未签名 IPA，需使用个人证书自行签名安装。",
        "identifier": f"{bundle_id}.source",
        "sourceURL": args.source_url,
        "iconURL": args.icon_url,
        "sourceicon": args.icon_url,
        "tintColor": "FE2C55",
        "featuredApps": [bundle_id],
        "apps": [
            {
                "name": name,
                "bundleIdentifier": bundle_id,
                "developerName": args.developer,
                "subtitle": "自用定制版抖音客户端（未签名 IPA）",
                "localizedDescription": (
                    "基于 81199000/DouDuo（GPL-3.0）构建的自用定制版，支持与官方版双开共存。\n\n"
                    f"最新版本说明（{version}）：\n{notes}{footer}"
                ),
                "iconURL": args.icon_url,
                "tintColor": "FE2C55",
                "category": "entertainment",
                "version": version,
                "buildVersion": build_version,
                "versionDate": date_str,
                "versionDescription": notes,
                "downloadURL": args.download_url,
                "size": size,
                "minOSVersion": min_os,
                "versions": versions,
                "appPermissions": {
                    "entitlements": [],
                    "privacy": privacy,
                },
            }
        ],
        "news": [],
    }

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(source, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()

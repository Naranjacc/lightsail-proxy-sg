#!/usr/bin/env python3
"""Render deploy bundle from templates/ + params.json.

Reads every template under templates/, substitutes @@VARIABLE@@ placeholders,
generates the identity (X25519 keypair, UUID, shortId, subscription token and
Hysteria passwords) on first run and reuses it on subsequent runs.  Outputs to
bundle/ with 0600 permissions.  The private key and all credentials never leave
the machine running this script.
"""
import ipaddress
import fcntl
import json
import os
import re
import secrets
import subprocess
import uuid
from pathlib import Path

REQUIRED = {
    "xray.json", "xray.service",
    "hysteria.json", "hysteria.service",
    "clash.yaml",
    "Caddyfile", "clash-subscription.service", "traffic-header.caddy",
    "meter.py", "lightsail-traffic.service", "lightsail-traffic.timer", "iam-policy.json",
    "macos-dns-guard.sh", "local.clash-dns-guard.plist", "macos-dns-rollback.sh",
}


def render(text, values):
    def replace(match):
        return str(values[match.group(1)])

    return re.sub(r"@@([A-Z0-9_]+)@@", replace, text)


def load_templates(base):
    templates_dir = base / "templates"
    templates = {}
    for name in REQUIRED:
        path = templates_dir / name
        if not path.is_file():
            raise ValueError(f"Missing template: {name}")
        templates[name] = path.read_text()
    return templates


def main():
    os.umask(0o077)
    base = Path(__file__).resolve().parent

    # Single generator per directory, so identity and bundle never interleave.
    lock = (base / ".render.lock").open("a")
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)

    params = json.loads((base / "params.json").read_text())

    ip = ipaddress.ip_address(params["SERVER_IPV4"])
    if ip.version != 4 or not ip.is_global:
        raise ValueError("SERVER_IPV4 must be the attached public static IPv4")
    ip6 = ipaddress.ip_address(params["SERVER_IPV6"])
    if ip6.version != 6 or not ip6.is_global:
        raise ValueError("SERVER_IPV6 must be the instance public IPv6")
    params["SERVER_IPV6"] = str(ip6)

    for key in ("REGION", "INSTANCE_NAME", "SNI"):
        if not re.fullmatch(r"[A-Za-z0-9.-]+", params[key]):
            raise ValueError(f"Invalid {key}")
    if type(params["QUOTA_BYTES"]) is not int or params["QUOTA_BYTES"] <= 0:
        raise ValueError("QUOTA_BYTES must be a positive integer")

    identity_path = base / "identity.json"
    if identity_path.exists():
        identity = json.loads(identity_path.read_text())
    else:
        lines = subprocess.check_output(["/usr/local/bin/xray", "x25519"], text=True).splitlines()
        keys = {k.replace(" ", "").lower(): v.strip()
                for line in lines if ":" in line for k, v in [line.split(":", 1)]}
        public = keys.get("password(publickey)") or keys.get("publickey")
        if not public or not keys.get("privatekey"):
            raise ValueError("Unrecognized Xray key output; inspect labels without printing keys")
        identity = {"PRIVATE_KEY": keys["privatekey"], "PUBLIC_KEY": public,
                    "UUID": str(uuid.uuid4()), "SHORT_ID": secrets.token_hex(8),
                    "SUB_TOKEN": secrets.token_urlsafe(32)}

    # Backfill-only: existing deployments keep every existing credential.
    for key in ("HY2_PASSWORD", "HY2_OBFS_PASSWORD"):
        if key not in identity:
            identity[key] = secrets.token_urlsafe(32)

    identity_tmp = identity_path.with_suffix(".tmp")
    identity_tmp.write_text(json.dumps(identity, indent=2))
    identity_tmp.chmod(0o600)
    os.replace(identity_tmp, identity_path)
    identity_path.chmod(0o600)

    values = {**params, **identity}
    templates = load_templates(base)

    bundle = base / "bundle"
    bundle.mkdir(mode=0o700, exist_ok=True)
    for name in sorted(REQUIRED):
        destination = bundle / name
        destination.write_text(render(templates[name], values) + "\n")
        destination.chmod(0o600)

    staging = (bundle / "Caddyfile").read_text().replace(
        "acme-v02.api.letsencrypt.org", "acme-staging-v02.api.letsencrypt.org")
    (bundle / "Caddyfile.staging").write_text(staging)

    (bundle / "subscription-url.txt").write_text(
        f'https://{params["SERVER_IPV4"]}:8443/{identity["SUB_TOKEN"]}/clash.yaml\n')

    print("Bundle generated; credentials and subscription URL were not printed.")


if __name__ == "__main__":
    main()

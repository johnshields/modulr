import json
import os
import subprocess
import sys
import time
from pathlib import Path
from urllib.parse import quote, urlsplit

ATTEMPTS = 4
STALL_SECONDS = 60
DEFAULT_RATE = "1400K"


def draft(tag):
    data = subprocess.check_output([
        "gh", "release", "view", tag, "--json", "isDraft,uploadUrl,assets,tagName",
    ])
    release = json.loads(data)
    if not release["isDraft"] or release["tagName"] != tag:
        raise SystemExit(f"{tag} is not the expected draft.")
    return release


def verified(release, dmg, sha):
    for asset in release["assets"]:
        if asset["name"] != dmg.name:
            continue
        if asset["state"] == "starter" and asset["size"] == 0:
            return False
        if (asset["state"] == "uploaded" and asset["size"] == dmg.stat().st_size
                and asset["digest"] == f"sha256:{sha}"):
            return True
        raise SystemExit(f"Cannot verify {dmg.name} on GitHub. Existing asset left intact.")
    return False


def transfer(release, dmg):
    url = release["uploadUrl"].split("{", 1)[0]
    if urlsplit(url).scheme != "https" or urlsplit(url).netloc != "uploads.github.com":
        raise SystemExit("Unexpected GitHub upload URL.")
    for asset in release["assets"]:
        if asset["name"] == dmg.name and asset["state"] == "starter" and asset["size"] == 0:
            subprocess.run(["gh", "api", "--method", "DELETE", asset["apiUrl"]], check=True)
    credential = subprocess.check_output(["gh", "auth", "token", "--hostname", "github.com"]).strip()
    result = subprocess.run([
        "curl", "-q", "--http1.1", "--limit-rate", os.getenv("MODULR_UPLOAD_RATE", DEFAULT_RATE),
        "--connect-timeout", "30", "--speed-limit", "1",
        "--speed-time", str(STALL_SECONDS), "--fail", "--output", "/dev/null",
        "--write-out", "%{http_code}", "--header", "@-", "--header", "Content-Type: application/octet-stream",
        "--request", "POST", "--upload-file", str(dmg), f"{url}?name={quote(dmg.name)}",
    ], check=False, input=b"Authorization: Bearer " + credential + b"\n", stdout=subprocess.PIPE)
    return result.stdout.decode()


def upload(tag, dmg, sha):
    for attempt in range(ATTEMPTS):
        if attempt:
            time.sleep(2 ** attempt)
        try:
            release = draft(tag)
            if verified(release, dmg, sha):
                print(f"Verified existing {dmg.name} on GitHub.")
                return
            print(f"Uploading {dmg.name} (attempt {attempt + 1}/{ATTEMPTS})", flush=True)
            status = transfer(release, dmg)
            if verified(draft(tag), dmg, sha):
                print(f"Verified {dmg.name} on GitHub.")
                return
            if status.startswith("4") and status not in ("408", "422", "429"):
                raise SystemExit(f"GitHub refused the upload (HTTP {status}). Draft retained.")
        except subprocess.CalledProcessError as error:
            print(f"GitHub CLI failed (exit {error.returncode}).", file=sys.stderr)
    raise SystemExit(f"Upload not verified. Run just release to resume {tag}.")


if __name__ == "__main__":
    upload(sys.argv[1], Path(sys.argv[2]), sys.argv[3])

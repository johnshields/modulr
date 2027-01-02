import json
import plistlib
import re
import sys
from html import escape
from pathlib import Path
from string import Template
from urllib.parse import urljoin, urlsplit

ROOT = Path(__file__).resolve().parents[1]
DISPLAY_FIELDS = ("name", "description", "shortDescription")


def load_config():
    config = json.loads((ROOT / "modulr.json").read_text())
    for field in DISPLAY_FIELDS:
        value = config.get(field)
        if not isinstance(value, str) or not value or value != value.strip() or len(value.splitlines()) != 1:
            sys.exit(f"Invalid {field} in modulr.json")
    if len(config["shortDescription"]) > 80:
        sys.exit("Homebrew descriptions cannot exceed 80 characters")
    urls = config["urls"]
    urls["siteName"] = urlsplit(urls["site"]).netloc
    repo = urlsplit(urls["repository"]).path.strip("/")
    urls["guidePreview"] = urls["guidePreview"].format(repository=repo)
    urls["releases"] = urljoin(urls["repository"].rstrip("/") + "/", urls["releases"])
    for name in ("releaseNotes", "feed"):
        urls[name] = urljoin(urls["releases"].rstrip("/") + "/", urls[name])
    for name in ("site", "repository", "releases", "releaseNotes", "coffee", "feed", "guidePreview", "markdownIt"):
        url = urlsplit(urls[name])
        if url.scheme != "https" or not url.hostname:
            sys.exit(f"Invalid URL for {name}")
    if not urls["guide"].startswith("#") or len(urls["guide"]) == 1:
        sys.exit("Expected a guide anchor")
    return config


def description_lines(config):
    return config["description"].replace(". ", ".\n", 1)


def app_metadata(config):
    urls = config["urls"]
    links = {key: urls[key] for key in ("repository", "coffee", "releaseNotes", "feed")}
    links["guide"] = urljoin(urls["site"], urls["guide"])
    return {
        "CFBundleName": config["name"],
        "CFBundleDisplayName": config["name"],
        "ModulrDescription": description_lines(config),
        "ModulrLinks": links,
        "SUFeedURL": links["feed"],
    }


def render_html(config, template):
    urls = config["urls"]
    fields = dict(urls, guideId=urls["guide"][1:], name=config["name"], description=config["description"])
    escaped = {key: escape(value) for key, value in fields.items()}
    escaped["descriptionLines"] = escape(description_lines(config)).replace("\n", "<br>")
    return Template(template).substitute(escaped)


def markdown(config, path, tag=None):
    content = path.read_text()
    intro, separator, rest = content.partition("\n\n")
    summary, gap, body = rest.partition("\n\n")
    if not intro.startswith("# ") or "\n" in intro or not gap or not summary:
        sys.exit(f"Expected a title and description in {path}")
    suffix = " User Guide" if path.name == "user-guide.md" else ""
    if path.name == "README.md":
        match = re.search(r"^Latest release: .*?/(v[0-9.]+)\)$", body, re.MULTILINE)
        if not match:
            sys.exit("Expected a release link in README.md")
        tag = tag or match[1]
        urls = config["urls"]
        release = f"Latest release: [{config['name']} {tag[1:]}]({urls['releaseNotes']}{tag})"
        body = body[:match.start()] + release + body[match.end():]
        body = re.sub(r"^git clone https://\S+\.git$", lambda _: f"git clone {urls['repository']}.git",
                      body, flags=re.MULTILINE)
        body = re.sub(r"^brew tap fromlost/modulr https://\S+$", lambda _: f"brew tap fromlost/modulr {urls['repository']}",
                      body, flags=re.MULTILINE)
    summary = description_lines(config).replace("\n", "\\\n")
    return f"# {config['name']}{suffix}{separator}{summary}{gap}{body}"


def cask(config, content):
    urls = config["urls"]
    fields = {
        "name": config["name"],
        "desc": config["shortDescription"],
        "homepage": urls["repository"],
        "url": urls["releases"],
    }
    for key, value in fields.items():
        literal = json.dumps(value, ensure_ascii=False).replace("#", r"\#")
        if key == "url":
            literal = literal[:-1] + '/download/v#{version}/Modulr-#{version}.dmg"'
        replacement = f"  {key} {literal}"
        content, count = re.subn(rf'^  {key} ".*"$', lambda _, line=replacement: line, content, flags=re.MULTILINE)
        if count != 1:
            sys.exit(f"Expected one {key} in the cask")
    return content


def generated_files(config, tag=None):
    readme = ROOT / "README.md"
    guide = ROOT / "assets/user-guide.md"
    formula = ROOT / "Casks/modulr.rb"
    return {
        readme: markdown(config, readme, tag),
        guide: markdown(config, guide),
        formula: cask(config, formula.read_text()),
    }


def main():
    config = load_config()
    target = sys.argv[1]
    if target == "app":
        path = Path(sys.argv[2])
        plist = plistlib.loads(path.read_bytes())
        plist.update(app_metadata(config))
        path.write_bytes(plistlib.dumps(plist, sort_keys=False))
    elif target == "html":
        sys.stdout.write(render_html(config, sys.stdin.read()))
    elif target == "public":
        print(json.dumps({key: config[key] for key in DISPLAY_FIELDS}))
    elif target == "guide":
        sys.stdout.write(markdown(config, ROOT / "assets/user-guide.md"))
    elif target == "check":
        generated_files(config, sys.argv[2])
        if config["urls"]["repository"].rstrip("/") != sys.argv[3].rstrip("/"):
            sys.exit("The repository URL in modulr.json does not match the release repository")
    elif target == "sync":
        tag = sys.argv[2] if len(sys.argv) > 2 else None
        for path, updated in generated_files(config, tag).items():
            if updated != path.read_text():
                path.write_text(updated)
    elif target in ("name", "description"):
        print(config[target])
    elif target == "releases":
        print(config["urls"]["releases"])
    else:
        sys.exit(f"Unknown config target: {target}")


if __name__ == "__main__":
    main()

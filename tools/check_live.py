#!/usr/bin/env python3
"""Checks the live links in the README's "Try it" section: each package is
enabled on the testnet, each page renders through the chain, each linked sheet
exists and shows no error values, and gnoweb serves it. Needs network; check_all.sh does not run it.

    python3 tools/check_live.py
"""
import base64
import json
import re
import sys
import urllib.parse
import urllib.request
from pathlib import Path

RPC = "https://rpc.onyx.testnets.gno.land:443"
ROOT = Path(__file__).resolve().parents[1]


def query(path, data):
    url = RPC + "/abci_query?" + urllib.parse.urlencode({"path": f'"{path}"', "data": "0x" + data.encode().hex()})
    with urllib.request.urlopen(url, timeout=30) as r:
        res = json.load(r)["result"]["response"]["ResponseBase"]
    if res.get("Error"):
        return None, (res.get("Log") or "error").splitlines()[0]
    return base64.b64decode(res.get("Data") or "").decode(), None


def main():
    text = (ROOT / "README.md").read_text()
    block = text.split("<!-- LIVE-LINKS -->")[1].split("<!-- /LIVE-LINKS -->")[0]
    urls = sorted(set(re.findall(r"https://[^\s)>\]]+", block)))
    errors = []
    if not urls:
        errors.append("the Try it section has no live links")
    for url in urls:
        parsed = urllib.parse.urlparse(url)
        pkg, _, page = parsed.path.lstrip("/").partition(":")
        pkgpath = "gno.land/" + pkg
        meta, err = query("vm/qpkgmeta_json", pkgpath)
        status = json.loads(meta)["status"] if meta else err
        if status != "live":
            errors.append(f"{pkgpath} is {status}")
            continue
        if pkg.startswith("r/"):
            body, err = query("vm/qrender", f"{pkgpath}:{page}")
            if err or not body.strip():
                errors.append(f"{url} does not render: {err}")
                continue
            if page:
                name = page.split("/")[0]
                found, _ = query("vm/qeval", f'{pkgpath}.Exists("{name}")')
                if found != "(true bool)":
                    errors.append(f"{url}: there is no sheet called {name}")
                    continue
                bad = sorted(set(re.findall(r"#[A-Z/0]+[!?]", body)))
                if bad:
                    errors.append(f"{url} shows errors: {' '.join(bad)}")
                    continue
        try:
            # gnoweb refuses Python's default user agent.
            req = urllib.request.Request(url, headers={"User-Agent": "cellar-check-live"})
            with urllib.request.urlopen(req, timeout=30) as r:
                code = r.status
        except urllib.error.HTTPError as e:
            code = e.code
        if code != 200:
            errors.append(f"{url} answers {code}")
            continue
        print(f"ok    {url}")
    for e in errors:
        print(f"FAIL  {e}")
    sys.exit(1 if errors else 0)


if __name__ == "__main__":
    main()

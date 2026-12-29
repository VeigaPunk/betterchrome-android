#!/usr/bin/env bash
# Refreshes the block list that ships in the app: StevenBlack's list without names that another name covers, deflated.
# Usage: tools/refresh-hosts.sh   (then commit App/Resources/hosts.z)
set -euo pipefail
cd "$(dirname "$0")/.."
list=$(mktemp); trap 'rm -f "$list"' EXIT
curl -fsSLo "$list" https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts
python3 -I - "$list" App/Resources/hosts.z <<'PY'
import sys, zlib
date, hosts = "unknown", set()
for line in open(sys.argv[1], encoding="utf-8"):
    if line.startswith("# Date: "): date = line[8:].strip()
    words = line.split("#")[0].split()
    if len(words) == 2 and words[0] == "0.0.0.0" and "." in words[1][1:] and any(c.isalpha() for c in words[1]): hosts.add(words[1].lower())
kept = sorted(h for h in hosts if not any(".".join(h.split(".")[i:]) in hosts for i in range(1, h.count("."))))
z = zlib.compressobj(9, zlib.DEFLATED, -15)
open(sys.argv[2], "wb").write(z.compress(f"# Date: {date}\n# Hosts: {len(hosts)}\n{chr(10).join(kept)}\n".encode()) + z.flush())
print(f"{len(hosts)} hosts, {len(kept)} rules, list dated {date}")
PY

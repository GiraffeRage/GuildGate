#!/usr/bin/env bash
# Upload one built zip to CurseForge.
#
# Kept out of the workflow YAML because embedding a script inside a
# YAML block makes quoting and indentation easy to get wrong.
#
# Usage: upload-curseforge.sh <version>
# Reads CF_API_TOKEN and CF_PROJECT_ID from the environment.
set -euo pipefail

ver="${1:?usage: upload-curseforge.sh <version>}"
zip="GuildGate-$ver.zip"
: "${CF_API_TOKEN:?CF_API_TOKEN is not set}"
: "${CF_PROJECT_ID:?CF_PROJECT_ID is not set}"

[ -f "$zip" ] || { echo "::error::$zip not found"; exit 1; }

api="https://wow.curseforge.com/api"

# CurseForge keys uploads to its own game-version ids, which change
# as it adds builds, so look the id up by name instead of pinning a
# number that quietly goes stale.
versions=$(curl -sS -f -H "X-Api-Token: $CF_API_TOKEN" \
  "$api/game/versions") || {
    echo "::warning::could not reach the CurseForge API; skipping upload"
    exit 0
  }

gv=$(printf '%s' "$versions" | python3 -c '
import json, sys
try:
    vs = json.load(sys.stdin)
except Exception:
    sys.exit(0)
# 3.3.5 exactly where offered, else the newest 3.3.x.
exact = [v for v in vs if str(v.get("name", "")).startswith("3.3.5")]
near  = [v for v in vs if str(v.get("name", "")).startswith("3.3")]
pick  = exact or near
if pick:
    print(pick[0]["id"])
')

if [ -z "$gv" ]; then
  echo "::warning::CurseForge offers no 3.3.x game version; skipping upload."
  echo "The GitHub release is published regardless."
  exit 0
fi
echo "Using CurseForge game version id $gv"

# The changelog is the tag's own message, so the notes you write
# once reach both GitHub and CurseForge.
body=$(git tag -l --format='%(contents)' "v$ver")
[ -n "$body" ] || body="GuildGate $ver"

meta=$(VER="$ver" GV="$gv" BODY="$body" python3 -c '
import json, os
print(json.dumps({
    "changelog": os.environ["BODY"],
    "changelogType": "markdown",
    "displayName": "GuildGate " + os.environ["VER"],
    "gameVersions": [int(os.environ["GV"])],
    "releaseType": "release",
}))')

# --form-string, not -F, so nothing in the changelog is read as a
# filename or a directive.
out=$(curl -sS -f -X POST \
  -H "X-Api-Token: $CF_API_TOKEN" \
  --form-string "metadata=$meta" \
  -F "file=@$zip" \
  "$api/projects/$CF_PROJECT_ID/upload-file") || {
    echo "::error::the CurseForge upload failed."
    echo "A project awaiting moderator approval cannot accept files yet."
    exit 1
  }
echo "Uploaded: $out"

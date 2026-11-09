#!/usr/bin/env bash
#
# Import the sample vehicle-insurance datasets (clients + policies) into a running
# Alfresco Dataset Service. Schemas are created first, then the instances that
# reference them. Safe to re-run: existing documents are updated (PUT) rather than
# duplicated.
#
# Usage:
#   ./import.sh                                  # defaults below
#   BASE=http://host:8080/alfresco/s/alfresco/datasets ./import.sh
#   DSS_USER=admin DSS_PASS=admin ./import.sh
#
# Note: credentials use DSS_USER/DSS_PASS, not USER/PASS — the shell always sets
# $USER to your OS login name, which would override a USER default and cause 401s.
#
set -euo pipefail

BASE="${BASE:-http://localhost:8080/alfresco/s/alfresco/datasets}"
DSS_USER="${DSS_USER:-admin}"
DSS_PASS="${DSS_PASS:-admin}"

# Resolve this script's directory so it works from anywhere.
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

command -v python3 >/dev/null 2>&1 || { echo "python3 is required" >&2; exit 1; }

# post_json <url> <json-string>  — returns the HTTP status code on stdout.
post_json() {
  curl -s -o /dev/null -w '%{http_code}' -u "$DSS_USER:$DSS_PASS" \
    -H 'Content-Type: application/json' -X POST "$1" -d "$2"
}
put_json() {
  curl -s -o /dev/null -w '%{http_code}' -u "$DSS_USER:$DSS_PASS" \
    -H 'Content-Type: application/json' -X PUT "$1" -d "$2"
}

# exists <datasetName> — 0 if the document is already present.
exists() {
  local code
  code=$(curl -s -o /dev/null -w '%{http_code}' -u "$DSS_USER:$DSS_PASS" \
    "$BASE/$(python3 -c 'import sys,urllib.parse;print(urllib.parse.quote(sys.argv[1]))' "$1")")
  [ "$code" = "200" ]
}

# import_schema <baseName>  (creates/updates <baseName>_schema.json from <baseName>_schema.json)
import_schema() {
  local name="$1" file="$DIR/$1_schema.json" code
  [ -f "$file" ] || { echo "missing $file" >&2; exit 1; }
  local body
  body=$(python3 -c 'import json,sys;print(json.dumps({"name":sys.argv[1],"data":json.load(open(sys.argv[2]))}))' "$name" "$file")
  if exists "${name}_schema.json"; then
    code=$(put_json "$BASE/${name}_schema.json" "$body")
    echo "schema  ${name}_schema.json  (update -> HTTP $code)"
  else
    code=$(post_json "$BASE" "$body")
    echo "schema  ${name}_schema.json  (create -> HTTP $code)"
  fi
}

# import_instance <name>  (creates/updates <name> from <name>.json {schema,records})
import_instance() {
  local name="$1" file="$DIR/$1.json" code
  [ -f "$file" ] || { echo "missing $file" >&2; exit 1; }
  if exists "$name"; then
    # Update: content lives under "data".
    local body
    body=$(python3 -c 'import json,sys;print(json.dumps({"name":sys.argv[1],"data":json.load(open(sys.argv[2]))}))' "$name" "$file")
    code=$(put_json "$BASE/$name" "$body")
    echo "dataset $name  (update -> HTTP $code)"
  else
    # Create: schema + records are merged into the top-level body.
    local body
    body=$(python3 -c 'import json,sys;d=json.load(open(sys.argv[2]));print(json.dumps({"name":sys.argv[1],**d}))' "$name" "$file")
    code=$(post_json "$BASE" "$body")
    echo "dataset $name  (create -> HTTP $code)"
  fi
}

echo "Importing sample datasets into $BASE"

# 1) Schemas first (instance creation validates the referenced schema exists).
import_schema clients
import_schema policies

# 2) Instances.
import_instance clients
import_instance policies

echo "Done. Try: curl -u $DSS_USER:$DSS_PASS \"$BASE/policies/records?clientId=1001\""

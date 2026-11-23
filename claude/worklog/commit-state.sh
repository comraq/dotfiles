#!/usr/bin/env bash
set -euo pipefail
python3 - "$@" <<'PY'
import datetime as dt, json, os, pathlib, sys, tempfile
if len(sys.argv)!=2:
    raise SystemExit('ValueError: usage: commit-state.sh <until>')
until=dt.datetime.fromisoformat(sys.argv[1].replace('Z','+00:00'))
if until.tzinfo is None:
    raise SystemExit('ValueError: until must include a UTC offset')
path=pathlib.Path.home()/'.claude/worklog/state.json'
path.parent.mkdir(parents=True,exist_ok=True)
fd,name=tempfile.mkstemp(dir=path.parent,prefix='.state-')
try:
    with os.fdopen(fd,'w') as f:
        json.dump({'last_until':until.isoformat(),'updated_at':dt.datetime.now().astimezone().isoformat()},f,indent=2)
        f.write('\n'); f.flush(); os.fsync(f.fileno())
    os.replace(name,path)
finally:
    if os.path.exists(name): os.unlink(name)
PY

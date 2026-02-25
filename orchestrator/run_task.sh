#!/usr/bin/env bash
set -euo pipefail
if [ "$#" -lt 2 ]; then
  echo "usage: run_task.sh <agent> <task_dir> [run-params-json]"
  exit 2
fi
AGENT="$1"
TASK_DIR="$2"
PARAMS="${3:-{}}"
TASK_ID=$(python3 - <<'PY'
import uuid,sys,json
print(str(uuid.uuid4()))
PY
)
echo "Using TASK_ID=$TASK_ID"
REQ() {
  ACTION="$1"
  PAYLOAD=$(cat <<JSON
{"schema_version":"1.0","task_id":"$TASK_ID","step_id":"s1","agent":"$AGENT","action":"$ACTION","timestamp":"$(date -u +%Y-%m-%dT%H:%M:%SZ)","context":{"task_dir":"$TASK_DIR","input_files":[],"parameters":$PARAMS}}
JSON
)
  echo "$PAYLOAD" | python3 - <<'PY'
import sys,json,socket
req=json.load(sys.stdin)
s=socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect("/srv/engineering/agents/active/%s/agent.sock" % req["agent"])
s.sendall(json.dumps(req).encode())
print(json.loads(s.recv(512*1024).decode()))
s.close()
PY
}

# ensure task dir exists and is owned by agent-firmware
sudo mkdir -p "$TASK_DIR"
sudo chown agent-firmware:agents "$TASK_DIR"
sudo chmod 0750 "$TASK_DIR"

REQ prepare
REQ run
REQ collect

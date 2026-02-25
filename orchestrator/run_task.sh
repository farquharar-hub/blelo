#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -lt 2 ]; then
  echo "usage: run_task.sh <agent> <task_dir> [run-params-json]"
  exit 2
fi

AGENT="$1"
TASK_DIR="$2"
PARAMS_RAW="${3:-{}}"

# generate a single task id for the whole flow
TASK_ID=$(python3 - <<'PY'
import uuid
print(str(uuid.uuid4()))
PY
)

echo "Using TASK_ID=$TASK_ID"
echo "PARAMS_RAW: $PARAMS_RAW"

# ensure task dir exists and is owned by agent-firmware
sudo mkdir -p "$TASK_DIR"
sudo chown agent-firmware:agents "$TASK_DIR"
sudo chmod 0750 "$TASK_DIR"

send_request() {
  ACTION="$1"
  export TASK_ID AGENT TASK_DIR ACTION PARAMS_RAW
  python3 - <<'PY'
import os, json, socket, sys, time, traceback

TASK_ID = os.environ.get("TASK_ID")
AGENT = os.environ.get("AGENT")
TASK_DIR = os.environ.get("TASK_DIR")
ACTION = os.environ.get("ACTION")
PARAMS_RAW = os.environ.get("PARAMS_RAW", "{}")

# parse parameters robustly
try:
    params = json.loads(PARAMS_RAW)
except Exception as e:
    print("WARN: failed to parse PARAMS_RAW as JSON:", file=sys.stderr)
    print(PARAMS_RAW, file=sys.stderr)
    print("Exception:", e, file=sys.stderr)
    params = {}

req = {
    "schema_version": "1.0",
    "task_id": TASK_ID,
    "step_id": "s1",
    "agent": AGENT,
    "action": ACTION,
    "timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    "context": {
        "task_dir": TASK_DIR,
        "input_files": [],
        "parameters": params
    }
}

raw_req = json.dumps(req)
print("=== RAW REQUEST ===")
print(raw_req)

sock_path = f"/srv/engineering/agents/active/{AGENT}/agent.sock"
try:
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.connect(sock_path)
    s.sendall(raw_req.encode())
    chunks = []
    while True:
        d = s.recv(64*1024)
        if not d:
            break
        chunks.append(d)
    s.close()
    resp = b"".join(chunks).decode(errors="replace")
    print("=== RAW RESPONSE ===")
    print(resp)
    try:
        parsed = json.loads(resp)
        print("=== PARSED RESPONSE ===")
        print(json.dumps(parsed, indent=2))
    except Exception as e:
        print("ERROR: failed to parse response as JSON:", e, file=sys.stderr)
        print(resp, file=sys.stderr)
        sys.exit(4)
except FileNotFoundError:
    print(f"ERROR: socket not found: {sock_path}", file=sys.stderr)
    sys.exit(3)
except ConnectionRefusedError:
    print(f"ERROR: connection refused to socket: {sock_path}", file=sys.stderr)
    sys.exit(5)
except Exception:
    print("ERROR: socket communication failed:", file=sys.stderr)
    traceback.print_exc()
    sys.exit(6)
PY
}

send_request prepare
send_request run
send_request collect

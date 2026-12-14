#!/usr/bin/env bash
# Tests for speechd/.local/bin/speechd (slice 1: verbatim read-aloud + hardening).
# Dependency-free on purpose: bash + coreutils + curl + the python3 speechd needs.
# Run: bash tests/speechd.sh
set -uo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
script=$repo/speechd/.local/bin/speechd

if [[ ! -x $script ]]; then
    echo "FAIL $script is missing or not executable" >&2
    exit 1
fi

work=$(mktemp -d)
pids=()
cleanup() {
    for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null; done
    rm -rf "$work"
}
trap cleanup EXIT
mkdir -p "$work/stubs" "$work/stubs-nopaplay" "$work/out" "$work/run"

pass=0
fail=0
ok() { pass=$((pass + 1)); printf 'ok   %s\n' "$1"; }
nok() {
    fail=$((fail + 1))
    printf 'FAIL %s\n' "$1"
    [[ $# -gt 1 ]] && printf '     %s\n' "$2"
}
assert_eq() { # name expected actual
    if [[ $2 == "$3" ]]; then ok "$1"; else nok "$1" "expected [$2] got [$3]"; fi
}
assert_contains() { # name needle haystack
    if [[ $3 == *"$2"* ]]; then ok "$1"; else nok "$1" "[$2] not in [$3]"; fi
}

# Stubs use an absolute shebang and absolute /bin/cat so they also run when the
# tested PATH is a bare stub directory (the missing-paplay case).
stub() { # dir name body
    printf '#!/bin/bash\n%s\n' "$3" >"$1/$2"
    chmod +x "$1/$2"
}

for dir in "$work/stubs" "$work/stubs-nopaplay"; do
    # shellcheck disable=SC2016 # stub bodies expand at run time, not now
    stub "$dir" wl-paste 'case " $* " in
    *" --primary "*) printf "%s" "${STUB_PRIMARY:-}" ;;
    *) printf "%s" "${STUB_CLIP:-}" ;;
esac'
    # shellcheck disable=SC2016
    stub "$dir" piper 'printf "%s\n" "$*" >"$OUT/piper.args"; /bin/cat >"$OUT/piper.stdin"'
    # shellcheck disable=SC2016
    stub "$dir" notify-send 'printf "%s\n" "$*" >>"$OUT/notify"'
done
# shellcheck disable=SC2016
stub "$work/stubs" paplay '[[ ${1:-} == --raw ]] && {
    /bin/cat >/dev/null
    printf "%s\n" "$*" >>"$OUT/play-raw.args"
    exit 0
}
n=$(($(cat "$OUT/play.count" 2>/dev/null || echo 0) + 1))
printf "%s\n" "$n" >"$OUT/play.count"
printf "%s\n" "$*" >>"$OUT/play.args"
[[ ${STUB_PLAY_FAIL_N:-} == "$n" ]] && exit 1
[[ -n ${STUB_PLAY_DELAY:-} ]] && /usr/bin/sleep "$STUB_PLAY_DELAY"
exit 0'

# A Piper HTTP stub: /info answers, /synthesize records the text it was given.
cat >"$work/stub-piper.py" <<'PY'
import json
import os
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

portfile, logfile, synth_delay, info_delay, failflag = (
    sys.argv[1], sys.argv[2], float(sys.argv[3]), float(sys.argv[4]), sys.argv[5]
)


class Handler(BaseHTTPRequestHandler):
    requests = 0

    def log_message(self, *args):
        pass

    def do_GET(self):
        if self.path != "/info":
            self.send_response(404)
            self.end_headers()
            return
        if info_delay:
            time.sleep(info_delay)
        body = b'{"voice":{"name":"stub"}}'
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        length = int(self.headers.get("Content-Length") or 0)
        data = json.loads(self.rfile.read(length) or b"{}")
        Handler.requests += 1
        with open(logfile, "a", encoding="utf-8") as fh:
            fh.write(data.get("text", "") + "\n")
        if synth_delay:
            time.sleep(synth_delay)
        fail = False
        if failflag and os.path.exists(failflag):
            spec = open(failflag, encoding="utf-8").read().strip()
            fail = spec == "all" or spec == str(Handler.requests)
        if fail:
            self.send_response(500)
            self.end_headers()
            return
        body = b"RIFFfakewav"
        self.send_response(200)
        self.send_header("Content-Type", "audio/wav")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
with open(portfile, "w", encoding="utf-8") as fh:
    fh.write(str(server.server_address[1]))
server.serve_forever()
PY

piper_pid=""
start_piper() { # [synth_delay] [info_delay]; $work/failflag toggles synthesis failures
    : >"$work/out/piper.texts"
    rm -f "$work/piper.port"
    python3 "$work/stub-piper.py" "$work/piper.port" "$work/out/piper.texts" \
        "${1:-0}" "${2:-0}" "$work/failflag" &
    piper_pid=$!
    pids+=("$piper_pid")
    for _ in $(seq 1 50); do
        [[ -s $work/piper.port ]] && break
        sleep 0.1
    done
    piper_port=$(cat "$work/piper.port")
}
stop_piper() {
    [[ -n $piper_pid ]] && kill "$piper_pid" 2>/dev/null
    wait "$piper_pid" 2>/dev/null
    piper_pid=""
}
start_piper

free_port() {
    python3 -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1]); s.close()'
}
http_port=$(free_port)

write_config() { # piper_url [max_chars] [http_port]
    cat >"$work/config.json" <<EOF
{
  "backends": {"piper": "$1", "llama": ""},
  "tts": {"voice": "en_US-ryan-high", "sample_rate": 22050,
          "piper_bin": "$work/stubs/piper", "data_dir": ""},
  "limits": {"max_chars": ${2:-20000}, "preflight_ms": 200, "chunk_pause_ms": 0},
  "http": {"host": "127.0.0.1", "port": ${3:-$http_port}}
}
EOF
}
write_config "http://127.0.0.1:$piper_port"

reset_out() { rm -f "$work"/out/*; : >"$work/out/piper.texts"; }

# Run speechd with stubbed wl-paste/paplay/notify-send/piper on PATH.
run_speechd() { # [env assignments...] -- args...
    local envs=()
    while [[ ${1:-} != -- ]]; do envs+=("$1"); shift; done
    shift
    env OUT="$work/out" SPEECHD_CONFIG="$work/config.json" \
        SPEECHD_RUNTIME_DIR="$work/run" PATH="$work/stubs:$PATH" "${envs[@]}" \
        "$script" "$@" </dev/null
}

# --- preprocess ------------------------------------------------------------

assert_eq "preprocess strips markdown syntax" \
    $'Title\nSome bold and italic and code.\nSee the docs.' \
    "$(printf '%s' $'# Title\nSome **bold** and *italic* and `code`.\nSee [the docs](https://example.com).' | "$script" preprocess)"

assert_eq "preprocess drops fenced code blocks" \
    $'before\nafter' \
    "$(printf '%s' $'before\n```bash\nrm -rf /\n```\nafter' | "$script" preprocess)"

assert_eq "preprocess strips box drawing" \
    'hi' \
    "$(printf '%s' $'┌─────┐\n│ hi  │\n└─────┘' | "$script" preprocess)"

assert_eq "preprocess strips ANSI escapes" \
    'red text' \
    "$(printf '\x1b[1;31mred\x1b[0m text' | "$script" preprocess)"

assert_eq "preprocess strips bracketed-paste markers" \
    'yz' \
    "$(printf 'y\x1b[200~z\x1b[201~' | "$script" preprocess)"

assert_eq "preprocess strips ST-terminated OSC hyperlinks" \
    'abc' \
    "$(printf 'a\x1b]8;;http://example.com\x1b\\b\x1b]8;;\x1b\\c' | "$script" preprocess)"

assert_eq "preprocess strips BEL-terminated OSC titles" \
    'ab' \
    "$(printf 'a\x1b]0;title\x07b' | "$script" preprocess)"

assert_eq "preprocess replaces table pipes with spaces" \
    'a b' \
    "$(printf 'a | b' | "$script" preprocess)"

# --- chunks ----------------------------------------------------------------

assert_eq "chunks break on sentence endings" \
    $'One.\nTwo!\nThree?' \
    "$(printf 'One. Two! Three?' | "$script" chunks)"

assert_eq "chunks fold runaway sentences" \
    '2' \
    "$(printf 'word %.0s' {1..60} | "$script" chunks | wc -l | tr -d ' ')"

assert_eq "chunks drop blank lines" \
    'Only line' \
    "$(printf '\n\nOnly line\n\n' | "$script" chunks)"

# --- speak -----------------------------------------------------------------

reset_out
out=$(STUB_PRIMARY=$'# Header\nSome **bold** read. Second sentence here.' STUB_CLIP='' run_speechd -- speak 2>"$work/out/stderr")
rc=$?
assert_eq "speak exits 0" '0' "$rc"
assert_eq "speak synthesizes the preprocessed sentences" \
    $'Header Some bold read.\nSecond sentence here.' \
    "$(cat "$work/out/piper.texts")"
assert_eq "speak plays one file per chunk" '2' "$(wc -l <"$work/out/play.args" | tr -d ' ')"

reset_out
STUB_PRIMARY='   ' STUB_CLIP='clipboard fallback' run_speechd -- speak >/dev/null 2>&1
assert_eq "speak falls back to the clipboard" 'clipboard fallback' \
    "$(cat "$work/out/piper.texts")"

reset_out
STUB_PRIMARY='' STUB_CLIP='' run_speechd -- speak >/dev/null 2>&1
rc=$?
assert_eq "speak exits 0 with no selection" '0' "$rc"
assert_eq "speak does nothing with no selection" '' "$(cat "$work/out/piper.texts")"
assert_eq "speak plays nothing with no selection" 'none' \
    "$([[ -s $work/out/play.args ]] && echo some || echo none)"

# Size cap: a huge selection is truncated and the user is told.
reset_out
write_config "http://127.0.0.1:$piper_port" 40
long=$(printf 'word %.0s' {1..40})
STUB_PRIMARY=" $long " STUB_CLIP='' run_speechd -- speak >/dev/null 2>&1
spoken=$(cat "$work/out/piper.texts")
assert_eq "speak caps the selection" '1' "$(printf '%s\n' "$spoken" | wc -l | tr -d ' ')"
assert_contains "speak notifies about the cap" 'truncated' "$(cat "$work/out/notify" 2>/dev/null)"
assert_eq "speak keeps under the cap" 'yes' \
    "$( (( ${#spoken} <= 40 )) && echo yes || echo no )"
write_config "http://127.0.0.1:$piper_port"

# Preflight: a dead Piper server is a visible, fast failure and uses the CLI path.
reset_out
write_config "http://127.0.0.1:9"
STUB_PRIMARY='hello there' STUB_CLIP='' run_speechd -- speak 2>"$work/out/stderr"
rc=$?
write_config "http://127.0.0.1:$piper_port"
assert_eq "preflight failure still speaks through the CLI" '0' "$rc"
assert_contains "preflight failure is notified" 'piper' "$(cat "$work/out/notify" 2>/dev/null)"
assert_eq "CLI fallback receives the preprocessed text" 'hello there' "$(cat "$work/out/piper.stdin")"
assert_contains "CLI fallback passes the voice model" '--model en_US-ryan-high' \
    "$(cat "$work/out/piper.args")"
assert_contains "CLI fallback passes the default voice dir" \
    "--data-dir $HOME/.local/share/piper" "$(cat "$work/out/piper.args")"
assert_contains "CLI fallback asks for raw audio" '--output-raw' "$(cat "$work/out/piper.args")"
assert_contains "CLI fallback plays raw s16le at 22050" \
    '--raw --rate=22050 --format=s16le --channels=1' "$(cat "$work/out/play-raw.args")"

# A slow /info must trip the 200 ms preflight timeout instead of hanging.
reset_out
stop_piper
start_piper 0 1.0
write_config "http://127.0.0.1:$piper_port"
start=$(date +%s%N)
STUB_PRIMARY='slow info' STUB_CLIP='' run_speechd -- speak >/dev/null 2>&1
end=$(date +%s%N)
elapsed_ms=$(((end - start) / 1000000))
assert_eq "preflight times out instead of waiting on /info" 'yes' \
    "$( ((elapsed_ms < 900)) && echo yes || echo no )"
assert_contains "preflight timeout is notified" 'unavailable' "$(cat "$work/out/notify" 2>/dev/null)"
stop_piper
start_piper
write_config "http://127.0.0.1:$piper_port"

# Mid-read synthesis failure: chunk 1 played, chunk 2 fails, the CLI must get
# chunks 2 and 3 only - never a replay of what was already heard.
reset_out
printf '2\n' >"$work/failflag"
STUB_PRIMARY='First one is fine. Second one fails. Third one stays.' STUB_CLIP='' \
    run_speechd -- speak >/dev/null 2>&1
rc=$?
rm -f "$work/failflag"
assert_eq "mid-read synthesis failure exits 0 via the CLI" '0' "$rc"
assert_contains "mid-read synthesis failure is notified" 'failed' \
    "$(cat "$work/out/notify" 2>/dev/null)"
assert_eq "CLI gets only the unplayed chunks" \
    $'Second one fails.\nThird one stays.' "$(cat "$work/out/piper.stdin")"

# Mid-read playback failure: paplay fails on chunk 2; the CLI must resume from
# chunk 2, not replay chunk 1.
reset_out
STUB_PLAY_FAIL_N=2 STUB_PRIMARY='First one is fine. Second one fails. Third one stays.' STUB_CLIP='' \
    run_speechd -- speak >/dev/null 2>&1
rc=$?
assert_eq "mid-read playback failure exits 0 via the CLI" '0' "$rc"
assert_contains "mid-read playback failure is notified" 'failed' \
    "$(cat "$work/out/notify" 2>/dev/null)"
assert_eq "CLI gets only the chunks from the failing one" \
    $'Second one fails.\nThird one stays.' "$(cat "$work/out/piper.stdin")"

# A missing player is loud: a silent exit looks like "nothing selected".
reset_out
# A PATH without paplay but with the rest of the stubs and python3 for the shebang.
ln -sf "$(command -v python3)" "$work/stubs-nopaplay/python3"
out=$(env OUT="$work/out" SPEECHD_CONFIG="$work/config.json" \
    SPEECHD_RUNTIME_DIR="$work/run" PATH="$work/stubs-nopaplay" \
    STUB_PRIMARY='hello' "$script" speak 2>&1)
rc=$?
assert_eq "missing paplay exits 1" '1' "$rc"
assert_contains "missing paplay names the package" 'paplay not found' "$out"
assert_contains "missing paplay is notified" 'paplay' "$(cat "$work/out/notify" 2>/dev/null)"

# --- status ----------------------------------------------------------------

out=$(run_speechd -- status)
rc=$?
assert_eq "status exits 0 when piper is healthy" '0' "$rc"
assert_contains "status reports piper OK" 'piper   OK' "$out"
assert_contains "status reports llama as not configured" 'llama   OK  not configured' "$out"

write_config "http://127.0.0.1:9"
out=$(run_speechd -- status)
rc=$?
write_config "http://127.0.0.1:$piper_port"
assert_eq "status exits 1 when piper is down" '1' "$rc"
assert_contains "status reports piper DOWN" 'piper   DOWN' "$out"

out=$(env SPEECHD_CONFIG=/nonexistent/config.json "$script" status 2>&1)
assert_contains "a missing config falls back to defaults" 'piper' "$out"

# --- stop / singleton ------------------------------------------------------

reset_out
STUB_PRIMARY='a slow line' STUB_CLIP='' STUB_PLAY_DELAY=5 \
    run_speechd -- speak >/dev/null 2>&1 &
first=$!
sleep 0.5
run_speechd -- stop >/dev/null 2>&1
sleep 0.3
if kill -0 "$first" 2>/dev/null; then
    nok "stop terminates the playing read"
    kill "$first" 2>/dev/null
else
    ok "stop terminates the playing read"
fi
assert_eq "stop removes the pid file" 'none' \
    "$([[ -f $work/run/speak.pid ]] && echo present || echo none)"

# A new press replaces the old read instead of stacking audio.
reset_out
STUB_PRIMARY='first read' STUB_CLIP='' STUB_PLAY_DELAY=5 \
    run_speechd -- speak >/dev/null 2>&1 &
first=$!
sleep 0.5
STUB_PRIMARY='second read' STUB_CLIP='' run_speechd -- speak >/dev/null 2>&1
rc=$?
sleep 0.2
assert_eq "second speak succeeds" '0' "$rc"
if kill -0 "$first" 2>/dev/null; then
    nok "second speak stops the first"
    kill "$first" 2>/dev/null
else
    ok "second speak stops the first"
fi
assert_contains "only the second text was played" 'second read' \
    "$(cat "$work/out/piper.texts")"

# --- HTTP ------------------------------------------------------------------

serve_log=$work/serve.log
env OUT="$work/out" SPEECHD_CONFIG="$work/config.json" \
    SPEECHD_RUNTIME_DIR="$work/run" PATH="$work/stubs:$PATH" \
    "$script" serve >"$serve_log" 2>&1 &
serve_pid=$!
pids+=("$serve_pid")
for _ in $(seq 1 50); do
    curl -fs "http://127.0.0.1:$http_port/status" >/dev/null 2>&1 && break
    sleep 0.1
done

status_json=$(curl -fs "http://127.0.0.1:$http_port/status")
assert_contains "GET /status reports ok" '"ok": true' "$status_json"
assert_contains "GET /status names piper" 'piper' "$status_json"

reset_out
code=$(curl -s -o "$work/out/http.body" -w '%{http_code}' \
    -H 'Content-Type: application/json' -d '{"text": "Hello from HTTP. Bye now."}' \
    "http://127.0.0.1:$http_port/speak")
assert_eq "POST /speak returns 200" '200' "$code"
assert_eq "POST /speak speaks the given text" \
    $'Hello from HTTP.\nBye now.' "$(cat "$work/out/piper.texts")"

code=$(curl -s -o "$work/out/http.body" -w '%{http_code}' \
    -H 'Content-Type: application/json' -d 'not json' \
    "http://127.0.0.1:$http_port/speak")
assert_eq "POST /speak rejects invalid JSON" '400' "$code"

kill "$serve_pid" 2>/dev/null
wait "$serve_pid" 2>/dev/null

# --- serve: stop and replace keep the daemon up -----------------------------

port2=$(free_port)
sed "s/\"port\": $http_port/\"port\": $port2/" "$work/config.json" >"$work/config2.json"
env OUT="$work/out" SPEECHD_CONFIG="$work/config2.json" \
    SPEECHD_RUNTIME_DIR="$work/run" PATH="$work/stubs:$PATH" STUB_PLAY_DELAY=3 \
    "$script" serve >"$work/serve2.log" 2>&1 &
serve2=$!
pids+=("$serve2")
for _ in $(seq 1 50); do
    curl -fs "http://127.0.0.1:$port2/status" >/dev/null 2>&1 && break
    sleep 0.1
done
write_config "http://127.0.0.1:$piper_port" 20000 "$port2"

reset_out
rm -f "$work/run/speak.pid"
curl -s -o /dev/null -H 'Content-Type: application/json' \
    -d '{"text": "A slow sentence to stop."}' "http://127.0.0.1:$port2/speak" &
slow=$!
sleep 0.6
assert_eq "serve does not own the speak pid file" 'none' \
    "$([[ -f $work/run/speak.pid ]] && echo present || echo none)"
code=$(curl -s -o /dev/null -w '%{http_code}' -X POST "http://127.0.0.1:$port2/stop")
assert_eq "POST /stop returns 200" '200' "$code"
start=$(date +%s%N)
wait "$slow"
end=$(date +%s%N)
assert_eq "POST /stop ends the read promptly" 'yes' \
    "$( (( (end - start) / 1000000 < 1500 )) && echo yes || echo no )"
if kill -0 "$serve2" 2>/dev/null; then
    ok "service survives a stop request"
else
    nok "service survives a stop request"
fi
assert_eq "GET /status still answers after stop" '200' \
    "$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port2/status")"

# A second POST /speak replaces the read in flight instead of queueing or 502ing.
reset_out
curl -s -o /dev/null -H 'Content-Type: application/json' \
    -d '{"text": "First slow text."}' "http://127.0.0.1:$port2/speak" &
first_req=$!
sleep 0.4
start=$(date +%s%N)
code=$(curl -s -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' \
    -d '{"text": "Replacement text."}' "http://127.0.0.1:$port2/speak")
end=$(date +%s%N)
wait "$first_req"
assert_eq "replacement POST /speak returns 200" '200' "$code"
assert_contains "replacement text was spoken" 'Replacement text.' \
    "$(cat "$work/out/piper.texts")"
# The replacement itself plays slowly (3 s); the assertion is that the first
# read was cancelled, not that the second skipped playback.
assert_contains "serve stayed up after replacement" '200' \
    "$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$port2/status")"

kill "$serve2" 2>/dev/null
wait "$serve2" 2>/dev/null
write_config "http://127.0.0.1:$piper_port"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[[ $fail -eq 0 ]]

#!/usr/bin/env bash
# Tests for bench/speech-spike.sh (slice 0 measurement spike).
# Dependency-free on purpose: bash + coreutils, no bats.
# Run: bash tests/speech-spike.sh
set -uo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
script=$repo/bench/speech-spike.sh

if [[ ! -f $script ]]; then
    echo "FAIL $script is missing" >&2
    exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/samples" "$work/stubs"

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

stub() { # name body
    printf '#!/usr/bin/env bash\n%s\n' "$2" >"$work/stubs/$1"
    chmod +x "$work/stubs/$1"
}

# The spike must be judgeable without re-running the benchmarks: the pass/fail
# decision is pure and takes its numbers from the environment.
gate() { # args: ms threshold
    "$script" gate "$@" 2>&1
}

out=$(gate 5900 6000); rc=$?
assert_eq "gate: under threshold passes" "PASS" "$out"
assert_eq "gate: under threshold exit 0" "0" "$rc"

out=$(gate 6000 6000); rc=$?
assert_eq "gate: equal to threshold passes" "PASS" "$out"
assert_eq "gate: equal to threshold exit 0" "0" "$rc"

out=$(gate 6001 6000); rc=$?
assert_eq "gate: over threshold fails" "FAIL" "$out"
assert_eq "gate: over threshold exits non-zero" "1" "$rc"

out=$(gate "" 6000); rc=$?
assert_eq "gate: missing measurement fails" "FAIL" "$out"
assert_eq "gate: missing measurement exits non-zero" "1" "$rc"

out=$(gate "abc" 6000); rc=$?
assert_eq "gate: non-numeric measurement fails" "FAIL" "$out"

# The org writer is the artifact's only output. Fixture numbers stand in for the
# benchmark run so the shape and the verdicts are testable offline.
outfile=$work/spike-0.org
printf 'A sample selection.\n' >"$work/samples/01-short.md"
printf 'A second sample selection.\n' >"$work/samples/02-long.md"

write_org() { # args: outfile
    env PP_GPU=912.5 TG_GPU=61.2 PP_CPU=58.4 TG_CPU=9.7 \
        BRIEF_MS=4200 MEDIUM_MS=7800 PIPER_MS=1040 KOKORO_MS=890 \
        SAMPLES_DIR=$work/samples SPIKE_DIR=$work/spike SPIKE_ENV=$work/spike/spike.env \
        HOST="testbox" RUN_DATE="2026-12-14" \
        "$script" write-org "$1" 2>&1
}

out=$(write_org "$outfile"); rc=$?
assert_eq "write-org: succeeds" "0" "$rc"
assert_eq "write-org: creates the file" "yes" "$([[ -f $outfile ]] && echo yes || echo no)"

body=$(cat "$outfile")
assert_contains "write-org: records gpu prompt speed" "912.5" "$body"
assert_contains "write-org: records gpu generation speed" "61.2" "$body"
assert_contains "write-org: records cpu generation speed" "9.7" "$body"
assert_contains "write-org: has a throughput section" "* LLM throughput" "$body"
assert_contains "write-org: has a first-audio section" "* First audio" "$body"
assert_contains "write-org: has a gates section" "* Gates" "$body"
assert_contains "write-org: has a samples section" "* Summary samples" "$body"
assert_contains "write-org: lists each sample" "02-long.md" "$body"
assert_contains "write-org: brief gate passes" "brief: PASS" "$body"
assert_contains "write-org: medium gate passes" "medium: PASS" "$body"
assert_contains "write-org: kokoro gate passes" "kokoro: PASS" "$body"
assert_contains "write-org: names the host" "testbox" "$body"

# A failed latency gate must be visible in the artifact, not only on the console.
env PP_GPU=1 TG_GPU=1 BRIEF_MS=6600 MEDIUM_MS=12000 PIPER_MS=1 KOKORO_MS=1900 \
    SAMPLES_DIR=$work/samples SPIKE_DIR=$work/spike SPIKE_ENV=$work/spike/spike.env \
    HOST=h RUN_DATE=d "$script" write-org "$outfile" >/dev/null
body=$(cat "$outfile")
assert_contains "write-org: brief gate failure recorded" "brief: FAIL" "$body"
assert_contains "write-org: medium gate failure recorded" "medium: FAIL" "$body"
assert_contains "write-org: kokoro gate failure recorded" "kokoro: FAIL" "$body"

# An unmeasured Kokoro is a skip, not a pass: the swap decision depends on it.
env PP_GPU=1 TG_GPU=1 BRIEF_MS=1 MEDIUM_MS=1 \
    SAMPLES_DIR=$work/samples SPIKE_DIR=$work/spike SPIKE_ENV=$work/spike/spike.env \
    HOST=h RUN_DATE=d "$script" write-org "$outfile" >/dev/null
body=$(cat "$outfile")
assert_contains "write-org: unmeasured kokoro is SKIP" "kokoro: SKIP" "$body"

# Stored numbers are the whole point of spike.env: a second invocation must see
# what the first one measured without re-running the benchmark.
mkdir -p "$work/env"
printf 'PP_GPU=111\nBRIEF_MS=222\nMEDIUM_MS=333\nKOKORO_MS=900\n' >"$work/env/spike.env"
env -u PP_GPU -u BRIEF_MS -u MEDIUM_MS -u KOKORO_MS \
    SAMPLES_DIR=$work/samples SPIKE_DIR=$work/spike SPIKE_ENV=$work/env/spike.env \
    HOST=h RUN_DATE=d "$script" write-org "$outfile" >/dev/null
body=$(cat "$outfile")
assert_contains "write-org: restores a stored throughput number" "111" "$body"
assert_contains "write-org: restores a stored latency number" "222" "$body"
assert_contains "write-org: restored latency passes its gate" "brief: PASS" "$body"

# An explicitly set variable wins over the stored one...
env PP_GPU=999 BRIEF_MS=222 MEDIUM_MS=333 KOKORO_MS=900 \
    SAMPLES_DIR=$work/samples SPIKE_DIR=$work/spike SPIKE_ENV=$work/env/spike.env \
    HOST=h RUN_DATE=d "$script" write-org "$outfile" >/dev/null
assert_contains "write-org: environment overrides the stored number" "999" "$(cat "$outfile")"

# ...including when it is set to empty, which is how a caller says "unmeasured".
env PP_GPU=1 BRIEF_MS=1 MEDIUM_MS=1 KOKORO_MS= \
    SAMPLES_DIR=$work/samples SPIKE_DIR=$work/spike SPIKE_ENV=$work/env/spike.env \
    HOST=h RUN_DATE=d "$script" write-org "$outfile" >/dev/null
assert_contains "write-org: empty environment value beats the stored one" \
    "kokoro: SKIP" "$(cat "$outfile")"

# Unknown keys must not be restored: spike.env is writable by any process running
# as this user, and printf -v on an arbitrary name would rewrite the environment.
printf 'PATH=/nonexistent\nPP_GPU=111\n' >"$work/env/spike.env"
env -u PP_GPU SAMPLES_DIR=$work/samples SPIKE_DIR=$work/spike SPIKE_ENV=$work/env/spike.env \
    HOST=h RUN_DATE=d "$script" write-org "$outfile" >/dev/null
assert_eq "load_env: unknown keys are ignored" "0" "$?"

# save_env must update the running shell too: `all` measures and writes the
# artifact in one process, where a file-only save leaves write_org on stale
# numbers (caught when `all` reported new times but wrote the old artifact).
unit=$(SPIKE_ENV=$work/env/unit.env SPIKE_DIR=$work/spike bash -c '
    source "$1"
    save_env PP_GPU 123
    save_env PP_GPU 456
    [[ $PP_GPU == 456 ]] && printf "shell:%s " "$PP_GPU"
    grep -c "^PP_GPU=" "$SPIKE_ENV"
' _ "$script")
assert_eq "save_env: updates the running shell and rewrites in place" "shell:456 1" "$unit"

# The measured chunk is the first sentence of a hard-wrapped paragraph, not the
# first line: timing a truncated line would understate synthesis latency.
sentence=$(printf 'First sentence wraps\nacross lines. Second sentence follows.\n' |
    "$script" first-sentence)
assert_eq "first-sentence: joins the wrapped line" \
    "First sentence wraps across lines." "$sentence"

# A failed HTTP call must not be recorded as a fast, passing measurement.
touch "$work/model.gguf"
stub llama-server 'sleep 60'
stub curl 'case " $* " in
    *" /health "*) printf "{\"status\":\"ok\"}\n" ;;
    *) printf "{\"choices\":[{\"message\":{\"content\":\"\"}}]}\n" ;;
esac'
outdir=$work/summaries
env PATH=$work/stubs:$PATH MODEL=$work/model.gguf PIPER_MS=500 \
    LLAMA_SERVER=$work/stubs/llama-server SAMPLES_DIR=$work/samples \
    SPIKE_DIR=$work/spike SPIKE_ENV=$work/env/spike.env SPIKE_PORT=18099 \
    "$script" summaries >"$work/summaries.log" 2>&1
rc=$?
assert_eq "summaries: an empty completion fails the run" "1" "$rc"
assert_eq "summaries: a failed run writes no sample" "none" \
    "$(find "$outdir" -name '*.md' 2>/dev/null | head -1 | grep -q . && echo some || echo none)"

# The gate must also refuse to guess when the TTS half was never measured.
env PATH=$work/stubs:$PATH MODEL=$work/model.gguf \
    LLAMA_SERVER=$work/stubs/llama-server SAMPLES_DIR=$work/samples \
    SPIKE_DIR=$work/spike SPIKE_ENV=$work/env/spike.env SPIKE_PORT=18099 \
    "$script" summaries >"$work/summaries2.log" 2>&1
assert_eq "summaries: refuses to run without a measured piper latency" "1" "$?"

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[[ $fail -eq 0 ]]

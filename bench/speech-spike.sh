#!/usr/bin/env bash
# Slice 0 measurement spike: how fast this machine summarises and speaks.
#
# Decides two gates before any production code is written:
#   brief/medium first-audio  -> whether the summarization tier is usable on a hotkey
#   Kokoro vs Piper           -> whether the TTS backend is worth swapping
#
# Subcommands:
#   llm        llama-bench prompt/generation speed on the iGPU and the CPU
#   tts        first-audio latency of a single sentence, Piper and (optional) Kokoro
#   summaries  wall time and output of the brief/medium prompts on bench/samples/
#   write-org  emit spike-0.org from the numbers gathered so far
#   gate       compare one measurement against a threshold: gate <ms> <threshold>
#   first-sentence  print the first sentence of stdin (the chunk the gate times)
#   all        llm, tts, summaries, write-org
#
# Numbers persist in $SPIKE_ENV between subcommands; environment variables
# override what is stored there. Kokoro is optional: set KOKORO_CMD to a command
# that reads text on stdin and writes a wav path, or leave it unset and the
# artifact records the swap as SKIP.
set -uo pipefail

repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)

LLAMA_DIR=${LLAMA_DIR:-$HOME/.local/share/llama.cpp/releases/llama-b13267}
LLAMA_BENCH=${LLAMA_BENCH:-$LLAMA_DIR/llama-bench}
LLAMA_SERVER=${LLAMA_SERVER:-$LLAMA_DIR/llama-server}
MODEL=${MODEL:-$HOME/.local/share/models/gemma-4-E2B/gemma-4-E2B_q4_0-it.gguf}
PIPER_URL=${PIPER_URL:-http://127.0.0.1:5000}
PIPER_VOICE=${PIPER_VOICE:-en_US-ryan-high}
KOKORO_CMD=${KOKORO_CMD:-}
SPIKE_PORT=${SPIKE_PORT:-8089}
BRIEF_MAX_MS=${BRIEF_MAX_MS:-6000}
MEDIUM_MAX_MS=${MEDIUM_MAX_MS:-10000}
KOKORO_MAX_MS=${KOKORO_MAX_MS:-1500}
SPIKE_DIR=${SPIKE_DIR:-$repo/.agents/artifacts/read-aloud-summarization-and-speech}
SPIKE_ENV=${SPIKE_ENV:-$SPIKE_DIR/spike.env}
SAMPLES_DIR=${SAMPLES_DIR:-$repo/bench/samples}

usage() {
    sed -n '2,19p' "${BASH_SOURCE[0]}" | sed -E 's/^# ?//'
}

# Numbers gathered by one subcommand are needed by another (and by write-org),
# so they go to a file that the environment can override.
save_env() { # key value
    local key=$1 value=$2
    mkdir -p "$(dirname "$SPIKE_ENV")"
    touch "$SPIKE_ENV"
    if grep -q "^$key=" "$SPIKE_ENV"; then
        sed -i "s|^$key=.*|$key=$value|" "$SPIKE_ENV"
    else
        printf '%s=%s\n' "$key" "$value" >>"$SPIKE_ENV"
    fi
    # Also set it here: `all` measures and writes the artifact in one process,
    # where a file-only save would leave write_org reading stale numbers.
    printf -v "$key" '%s' "$value"
}

# Only known keys are restored: the file is writable by anything running as this
# user, and `printf -v` on an arbitrary key would rewrite e.g. PATH.
SPIKE_KEYS="PP_GPU TG_GPU PP_CPU TG_CPU PIPER_MS KOKORO_MS BRIEF_MS MEDIUM_MS"

load_env() {
    [[ -f $SPIKE_ENV ]] || return 0
    local key value known
    while IFS='=' read -r key value; do
        [[ -n $key ]] || continue
        known=0
        for k in $SPIKE_KEYS; do [[ $k == "$key" ]] && known=1 && break; done
        ((known)) || continue
        # An explicitly set variable wins, including one set to empty, which is
        # how a caller asks for "no measurement" instead of the stored value.
        [[ -v $key ]] || printf -v "$key" '%s' "$value"
    done <"$SPIKE_ENV"
}

# Pure decision so the artifact can be judged without re-running the benchmark.
gate() {
    local ms=${1:-} threshold=${2:-}
    if [[ ! $ms =~ ^[0-9]+$ || ! $threshold =~ ^[0-9]+$ ]]; then
        printf 'FAIL\n'
        return 1
    fi
    if ((ms <= threshold)); then
        printf 'PASS\n'
        return 0
    fi
    printf 'FAIL\n'
    return 1
}

need() { # path description
    if [[ ! -x $1 ]]; then
        printf 'speech-spike: %s not found at %s\n' "$2" "$1" >&2
        return 1
    fi
}

bench_llm() {
    need "$LLAMA_BENCH" "llama-bench" || return 1
    [[ -f $MODEL ]] || {
        printf 'speech-spike: model not found at %s\n' "$MODEL" >&2
        return 1
    }

    local ngl json pp tg
    for ngl in 99 0; do
        json=$("$LLAMA_BENCH" -m "$MODEL" -ngl "$ngl" -p 512 -n 128 -r 3 -o json 2>/dev/null)
        if [[ -z $json ]]; then
            printf 'speech-spike: llama-bench produced no output for ngl=%s\n' "$ngl" >&2
            return 1
        fi
        pp=$(jq -r '[.[] | select(.n_gen == 0) | .avg_ts][0] // empty' <<<"$json")
        tg=$(jq -r '[.[] | select(.n_prompt == 0) | .avg_ts][0] // empty' <<<"$json")
        # deferred: assumes a combined -p/-n run reports separate prompt and
        # generation rows, as b13267 does. A build that emits one combined row
        # fails loudly here; pass separate -p-only and -n-only runs instead.
        if [[ -z $pp || -z $tg ]]; then
            printf 'speech-spike: could not parse llama-bench output for ngl=%s\n' "$ngl" >&2
            return 1
        fi
        if ((ngl > 0)); then
            save_env PP_GPU "$(printf '%.1f' "$pp")"
            save_env TG_GPU "$(printf '%.1f' "$tg")"
        else
            save_env PP_CPU "$(printf '%.1f' "$pp")"
            save_env TG_CPU "$(printf '%.1f' "$tg")"
        fi
        printf 'ngl=%s pp512=%.1f t/s tg128=%.1f t/s\n' "$ngl" "$pp" "$tg"
    done
}

# The hotkey budget is set by the first sentence, not by the whole selection:
# playback starts as soon as that chunk exists. Samples are hard-wrapped, so the
# paragraph is unwrapped first — a single line would understate synthesis time.
first_sentence() {
    # deferred: splits on .!? only, so "e.g." or "3.5" truncate a sentence early.
    # Good enough to time synthesis; widen the pattern if a sample misbehaves.
    awk 'BEGIN { RS = ""; ORS = "\n" } { gsub(/\n[ \t]*/, " "); print }' |
        sed -E 's/([.!?])[[:space:]]+/\1\n/g' | sed -n '1p'
}

synth_piper_once() { # text -> seconds on stdout
    local text=$1 wav
    wav=$(mktemp)
    curl -fs --max-time 120 -o "$wav" -w '%{time_total}\n' \
        -H 'Content-Type: application/json' \
        --data-binary "$(jq -cn --arg t "$text" --arg v "$PIPER_VOICE" '{text: $t, voice: $v}')" \
        "$PIPER_URL/synthesize"
    local rc=$?
    rm -f "$wav"
    return $rc
}

bench_tts() {
    local sample text total=0 i secs ms
    sample=$(find "$SAMPLES_DIR" -name '*.md' | sort | head -1)
    [[ -f $sample ]] || {
        printf 'speech-spike: no sample in %s\n' "$SAMPLES_DIR" >&2
        return 1
    }
    text=$(first_sentence <"$sample")

    for i in 1 2 3; do
        secs=$(synth_piper_once "$text") || {
            printf 'speech-spike: Piper unreachable at %s\n' "$PIPER_URL" >&2
            return 1
        }
        total=$(awk -v a="$total" -v b="$secs" 'BEGIN { printf "%.6f", a + b }')
    done
    ms=$(awk -v s="$total" 'BEGIN { printf "%d", (s / 3) * 1000 }')
    save_env PIPER_MS "$ms"
    printf 'piper first sentence: %s ms\n' "$ms"

    if [[ -z $KOKORO_CMD ]]; then
        # Clear any earlier measurement: with no command this run, Kokoro is
        # unmeasured and the swap must read SKIP, not a stale number.
        save_env KOKORO_MS ""
        printf 'kokoro: not configured (KOKORO_CMD unset) — swap will be SKIP\n'
        return 0
    fi
    total=0
    for i in 1 2 3; do
        secs=$(printf '%s\n' "$text" | $KOKORO_CMD) || {
            printf 'speech-spike: KOKORO_CMD failed\n' >&2
            return 1
        }
        [[ $secs =~ ^[0-9]+(\.[0-9]+)?$ ]] || {
            printf 'speech-spike: KOKORO_CMD printed %q, expected seconds\n' "$secs" >&2
            return 1
        }
        total=$(awk -v a="$total" -v b="$secs" 'BEGIN { printf "%.6f", a + b }')
    done
    ms=$(awk -v s="$total" 'BEGIN { printf "%d", (s / 3) * 1000 }')
    save_env KOKORO_MS "$ms"
    printf 'kokoro first sentence: %s ms\n' "$ms"
}

MEDIUM_PROMPT='Summarize the text below for someone who will hear it read aloud. Keep its structure: retain headings and bullet points when present. Target about one third of the original length, emphasising decisions, facts and action items. Use the same language as the text. Output only the summary, with no preamble.'
BRIEF_PROMPT='Summarize the text below in two or three sentences, one paragraph. Give only the gist. Use the same language as the text. Output only the summary, with no preamble.'

wait_health() { # url, attempts
    local url=$1 tries=${2:-120} i
    for ((i = 0; i < tries; i++)); do
        curl -fs --max-time 1 "$url/health" >/dev/null 2>&1 && return 0
        sleep 0.5
    done
    return 1
}

summarize_once() { # sample prompt max_tokens -> "<ms>\n<text>"
    local sample=$1 prompt=$2 max_tokens=$3 body start end text
    body=$(jq -cn --arg model "local" --arg system "$prompt" \
        --rawfile input "$sample" --argjson max "$max_tokens" '{
            messages: [
                {role: "system", content: $system},
                {role: "user", content: $input}
            ],
            temperature: 0.2,
            max_tokens: $max
        }')
    start=$(date +%s%N)
    # An HTTP error or an empty completion must fail the sample: a discarded exit
    # code would otherwise record a near-zero wall time as a fast, passing gate.
    text=$(curl -fs --max-time 180 -H 'Content-Type: application/json' --data-binary "$body" \
        "http://127.0.0.1:$SPIKE_PORT/v1/chat/completions" |
        jq -r '.choices[0].message.content // empty') || return 1
    end=$(date +%s%N)
    [[ -n $text ]] || return 1
    ((end > start)) || return 1
    printf '%d\n%s\n' "$(((end - start) / 1000000))" "$text"
}

bench_summaries() {
    need "$LLAMA_SERVER" "llama-server" || return 1
    [[ -f $MODEL ]] || {
        printf 'speech-spike: model not found at %s\n' "$MODEL" >&2
        return 1
    }
    local log outdir brief_total=0 medium_total=0 brief_n=0 medium_n=0
    local sample name result ms text chars piper_ms=${PIPER_MS:-}
    # The gate is "summary + first TTS sentence"; without the TTS number the sum
    # would under-measure and read as a pass.
    [[ $piper_ms =~ ^[0-9]+$ ]] || {
        printf 'speech-spike: PIPER_MS is not measured — run `tts` first\n' >&2
        return 1
    }
    log=$(mktemp)
    outdir=$SPIKE_DIR/summaries
    mkdir -p "$outdir"

    "$LLAMA_SERVER" -m "$MODEL" -ngl 99 -c 8192 -fa on -np 1 --reasoning off \
        --host 127.0.0.1 --port "$SPIKE_PORT" >"$log" 2>&1 &
    local server=$!
    # shellcheck disable=SC2064 # expand now; the local is gone at RETURN time.
    # EXIT too: a signal during wait_health would otherwise leak the server, and
    # the next run's wait_health would answer from the leaked one.
    trap "kill ${server} 2>/dev/null" RETURN EXIT

    if ! wait_health "http://127.0.0.1:$SPIKE_PORT"; then
        printf 'speech-spike: llama-server did not become healthy; log:\n' >&2
        tail -20 "$log" >&2
        return 1
    fi

    for sample in "$SAMPLES_DIR"/*.md; do
        [[ -f $sample ]] || continue
        name=$(basename "$sample" .md)
        chars=$(wc -c <"$sample")
        # Written to a temp file and moved on success: a failed run must not
        # leave a heading-only sample in the artifact.
        tmp=$outdir/.$name.md
        printf '## %s (%s chars)\n\n' "$name" "$chars" >"$tmp"

        result=$(summarize_once "$sample" "$BRIEF_PROMPT" 200) || {
            rm -f "$tmp"
            printf '%s: brief summary failed\n' "$name" >&2
            continue
        }
        ms=${result%%$'\n'*}
        text=${result#*$'\n'}
        brief_total=$((brief_total + ms))
        brief_n=$((brief_n + 1))
        printf '### brief — %s ms\n\n%s\n\n' "$ms" "$text" >>"$tmp"

        result=$(summarize_once "$sample" "$MEDIUM_PROMPT" 600) || {
            rm -f "$tmp"
            printf '%s: medium summary failed\n' "$name" >&2
            continue
        }
        ms=${result%%$'\n'*}
        text=${result#*$'\n'}
        medium_total=$((medium_total + ms))
        medium_n=$((medium_n + 1))
        printf '### medium — %s ms\n\n%s\n\n' "$ms" "$text" >>"$tmp"
        mv "$tmp" "$outdir/$name.md"
        printf '%s: brief/medium measured\n' "$name"
    done

    kill "$server" 2>/dev/null
    wait "$server" 2>/dev/null

    ((brief_n > 0)) || {
        printf 'speech-spike: no summary produced\n' >&2
        return 1
    }
    # First audio = summary wall time plus synthesising its first sentence.
    save_env BRIEF_MS "$((brief_total / brief_n + piper_ms))"
    save_env MEDIUM_MS "$((medium_total / medium_n + piper_ms))"
    printf 'brief: %s ms, medium: %s ms (summary + first-sentence TTS)\n' \
        "$((brief_total / brief_n + piper_ms))" "$((medium_total / medium_n + piper_ms))"
}

write_org() { # outfile
    local out=${1:?usage: write-org <outfile>}
    local host=${HOST:-$(hostname)}
    local run_date=${RUN_DATE:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}
    local brief medium kokoro verdict_brief verdict_medium verdict_kokoro
    verdict_brief=$(gate "${BRIEF_MS:-}" "$BRIEF_MAX_MS")
    verdict_medium=$(gate "${MEDIUM_MS:-}" "$MEDIUM_MAX_MS")
    if [[ -z ${KOKORO_MS:-} ]]; then
        verdict_kokoro=SKIP
    else
        verdict_kokoro=$(gate "$KOKORO_MS" "$KOKORO_MAX_MS")
    fi

    {
        printf '#+TITLE: Slice 0 measurement spike\n'
        printf '#+CREATED: %s\n\n' "$run_date"
        printf '* Environment\n\n'
        printf -- '- host: =%s=\n' "$host"
        printf -- '- runner: =bench/speech-spike.sh=\n'
        printf -- '- llama.cpp: =%s=\n' "$(basename "$LLAMA_DIR")"
        printf -- '- model: =%s=\n\n' "$(basename "$MODEL")"

        printf '* LLM throughput\n\n'
        printf '| Backend | Prompt pp512 (t/s) | Generation tg128 (t/s) |\n'
        printf '|---------+--------------------+------------------------|\n'
        printf '| Vulkan iGPU (-ngl 99) | %s | %s |\n' "${PP_GPU:-?}" "${TG_GPU:-?}"
        printf '| CPU (-ngl 0) | %s | %s |\n\n' "${PP_CPU:-?}" "${TG_CPU:-?}"

        printf '* First audio\n\n'
        printf '| Path | Measured (ms) | Threshold (ms) | Gate |\n'
        printf '|------+---------------+----------------+------|\n'
        printf '| brief summary + first TTS sentence | %s | %s | %s |\n' \
            "${BRIEF_MS:-?}" "$BRIEF_MAX_MS" "$verdict_brief"
        printf '| medium summary + first TTS sentence | %s | %s | %s |\n' \
            "${MEDIUM_MS:-?}" "$MEDIUM_MAX_MS" "$verdict_medium"
        printf '| Piper, one sentence | %s | - | - |\n' "${PIPER_MS:-?}"
        printf '| Kokoro, one sentence | %s | %s | %s |\n\n' \
            "${KOKORO_MS:-not measured}" "$KOKORO_MAX_MS" "$verdict_kokoro"

        printf '* Gates\n\n'
        printf -- '- brief: %s\n' "$verdict_brief"
        printf -- '- medium: %s\n' "$verdict_medium"
        printf -- '- kokoro: %s\n\n' "$verdict_kokoro"

        printf '* Summary samples\n\n'
        local dir=${SAMPLES_DIR:-$repo/bench/samples} f
        local found=0
        for f in "$SPIKE_DIR"/summaries/*.md; do
            [[ -f $f ]] || continue
            found=1
            printf '** =%s=\n\n' "$(basename "$f")"
            sed 's/^/  /' "$f"
            printf '\n'
        done
        if ((found == 0)); then
            for f in "$dir"/*.md; do
                [[ -f $f ]] || continue
                printf -- '- =%s= (not summarised yet)\n' "$(basename "$f")"
            done
            printf '\n'
        fi

        printf '* Verdict\n\n'
        if [[ $verdict_brief == PASS && $verdict_medium == PASS ]]; then
            printf 'Latency gates pass: the summarization tier is usable on the hotkey.\n'
        else
            printf 'Latency gates FAIL: do not start slice 2 on this hardware; report instead.\n'
        fi
        case $verdict_kokoro in
            PASS) printf 'Kokoro beats the 1.5 s bar: slice 4 swaps the TTS backend.\n' ;;
            FAIL) printf 'Kokoro misses the 1.5 s bar: keep Piper.\n' ;;
            SKIP) printf 'Kokoro unmeasured: keep Piper, slice 4 is SKIPPED.\n' ;;
        esac
    } >"$out.tmp" && mv "$out.tmp" "$out"
    printf 'wrote %s\n' "$out"
}

main() {
    local cmd=${1:-}
    [[ $# -gt 0 ]] && shift

    case $cmd in
        llm) bench_llm ;;
        tts) load_env && bench_tts ;;
        summaries) load_env && bench_summaries ;;
        write-org) load_env && write_org "${1:-$SPIKE_DIR/spike-0.org}" ;;
        first-sentence) first_sentence ;;
        gate) gate "$@" ;;
        all)
            load_env
            bench_llm || exit 1
            bench_tts || exit 1
            bench_summaries || exit 1
            write_org "$SPIKE_DIR/spike-0.org" || exit 1
            ;;
        -h | --help | '') usage ;;
        *)
            usage >&2
            exit 2
            ;;
    esac
}

# Sourcing (tests) must not run the CLI.
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    main "$@"
fi

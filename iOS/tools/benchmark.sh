#!/usr/bin/env bash
# Runs one offline benchmark in an iPhone simulator that already has a Debug build installed and its terms accepted.
#   iOS/tools/benchmark.sh <simulator-udid> <scenario> [result-file]
# Scenarios: scroll, media-scroll, files-scroll, live-scroll, open, unread, friends, navigation, reconnect
# "live-scroll" is "scroll" with 125 messages arriving each second. Every run uses made-up data and never contacts Discord.
set -euo pipefail
device=$1 scenario=$2 output=${3:-/dev/stdout}
bundle=dev.sakuracord.SakuraCordPad
flags=() timeout=60 file=
case $scenario in
    scroll) flags=(--offline-chat-performance-autoscroll) ;;
    media-scroll) flags=(--offline-chat-media-performance-autoscroll) ;;
    files-scroll) flags=(--offline-chat-files-performance-autoscroll) ;;
    live-scroll) flags=(--offline-chat-performance-live-autoscroll) ;;
    open) flags=(--offline-chat-files-performance-open) ;;
    unread) flags=(--offline-unread-churn) file=sakuracord-unread-benchmark.json ;;
    friends) flags=(--offline-friends-performance) file=sakuracord-friends-benchmark.json ;;
    navigation) flags=(--offline --offline-long-server-list --offline-navigation-churn) timeout=120 ;;
    reconnect) flags=(--offline --offline-long-server-list --offline-reconnect-churn) ;;
    *) echo "unknown scenario: $scenario" >&2; exit 2 ;;
esac
result=$(xcrun simctl get_app_container "$device" "$bundle" data)/tmp/${file:-benchmark-result}
rm -f "$result"
SIMCTL_CHILD_SAKURACORD_PERFORMANCE_RESULT_PATH=$result \
    xcrun simctl launch --terminate-running-process "$device" "$bundle" "${flags[@]}" >&2
for ((second = 0; second < timeout; second++)); do
    # The launch moves an earlier run's files away, so only this run can have written it.
    [[ -s $result ]] && { sleep 1; cat "$result" > "$output"; exit 0; }
    sleep 1
done
echo "$scenario wrote no result in ${timeout}s" >&2
exit 1

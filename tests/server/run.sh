#!/bin/bash
# Checks on a real dedicated server that events appear exactly once and complete: far away, over a restart,
# after coming back, and after a crash between saving the map and saving the event list.
# Usage: TEST_SESSION=<name> tests/server/run.sh [scenario...]
# Needs pz-dev, a tool that makes temporary test servers; it is not part of this repository.
# Each scenario has a server and a world of its own, deleted at the end. All scenarios by default.
# JOBS=<number> runs that many at once. SEED=<text> makes the same world again. LOG_DIR=<folder> keeps the logs.
# If pz-dev works on another computer, set TMPDIR to a folder that both have at the same path.
set -u
SESSION=${TEST_SESSION:?set it to the name that pz-dev shows as the user of the servers}
if [ $# -ne 1 ]; then
    [ $# -eq 0 ] && set -- restart crash clean group home stray scenes keys fences fires neighbors
    printf '%s\n' "$@" | xargs -P "${JOBS:-1}" -I {} "$0" {} && exit 0
    exit 1
fi
SCENARIO=$1
case $SCENARIO in restart | crash | clean | group | home | stray | scenes | keys | fences | fires | neighbors) ;; *) echo "unknown scenario: $SCENARIO"; exit 1 ;; esac
say() { echo "[$SCENARIO] ok: $*"; }
HERE=$(realpath "$(dirname "$0")"); ROOT=$(realpath "$HERE/../..")
SERVER=$SESSION-$SCENARIO
WORK=$(mktemp -d); IS_CREATED=; FOLLOWER=
LOG=$WORK/server.log
AREA="10900 10030"
finish() {
    [ -n "$FOLLOWER" ] && save_log
    [ -n "$IS_CREATED" ] && { end kill > /dev/null; pz delete -y "$SERVER" > /dev/null || echo "[$SCENARIO] $SERVER was not deleted"; }
    [ -n "${LOG_DIR:-}" ] && mkdir -p "$LOG_DIR/$SCENARIO" && cp "$WORK"/log.* "$LOG_DIR/$SCENARIO/"
    rm -rf "$WORK"
}
trap finish EXIT
fail() { echo "[$SCENARIO] FAIL: $*"; grep -E "\[(Check|OpenSupplies)" "$LOG" | tail -25 | cut -c1-250; exit 1; }

# pz <command> [arguments...]
pz() { local command=$1; shift; pz-dev "$command" --as "$SESSION" "$@" < /dev/null; }
# end stop|kill
end() {
    pz "$1" "$SERVER" > "$WORK/end" 2>&1 || { cat "$WORK/end"; echo "[$SCENARIO] FAIL: $1 did not work"; return 1; }
    [ -z "$FOLLOWER" ] || { kill "$FOLLOWER"; wait "$FOLLOWER"; FOLLOWER=; } 2> /dev/null
}

mkdir -p "$WORK/classes"
cp -r "$HERE/OpenSuppliesCheck" "$WORK/"
echo "return \"$SCENARIO\"" > "$WORK/OpenSuppliesCheck/42/media/lua/server/OpenSuppliesCheckScenario.lua"
javac --release 21 -d "$WORK/classes" "$HERE/AreaLoader.java" || exit 1

save_log() { cp "$LOG" "$WORK/log.$RUN" 2>/dev/null; }
pz-dev create server "$SERVER" steam=off memory=4g ini.PauseEmpty=false ini.SaveWorldEveryMinutes=0 ${SEED:+"ini.Seed=$SEED"} \
    < /dev/null > /dev/null || { echo "[$SCENARIO] FAIL: server not created"; exit 1; }
IS_CREATED=1
pz-dev lock "$SERVER" "$SESSION" < /dev/null > /dev/null
for mod in "$ROOT/Contents/mods/OpenSupplies" "$ROOT/tests/OpenSuppliesTest" "$WORK/OpenSuppliesCheck"; do
    pz-dev mods install "$mod" -i "$SERVER" --as "$SESSION" < /dev/null > /dev/null \
        || { echo "[$SCENARIO] FAIL: mod not installed: $mod"; exit 1; }
done
# start <number>
start() {
    RUN=$1
    pz start "$SERVER" --classpath "$WORK/classes" --main AreaLoader -D area.file="$WORK/area" > "$WORK/start" 2>&1 \
        || { tail -5 "$WORK/start"; echo "[$SCENARIO] FAIL: server not started"; exit 1; }
    # Each start begins a new log.
    pz-dev log -n 1000000 -f "$SERVER" < /dev/null > "$LOG" 2>&1 &
    FOLLOWER=$!
}
# Waits for a line that appears after the current end of the log.
wait_for() {
    local from=${2:-1}
    for _ in $(seq 320); do
        tail -n +"$from" "$LOG" | grep -q -- "$1" && return
        sleep 0.5
    done
    fail "timeout waiting for: $1"
}
mark() { echo $(($(wc -l < "$LOG") + 1)); }
load() { echo "$AREA" > "$WORK/area"; }
unload() { rm -f "$WORK/area"; }
stop() { save_log; end stop || exit 1; }
crash() { save_log; end kill || exit 1; }
save() { local m; m=$(mark); pz send "$SERVER" save > /dev/null; wait_for "World saved" "$m"; }

PLACED="Check\] loaded crates=1 items=4 pending=0"
unload; start 1
wait_for "Check\] unloaded pending=1"; say "started far away, waits"
for zone in FarmLand Nav TownZone; do
    wait_for "Check\] places $zone"
    grep -q "places $zone found=50 wrong=0" "$LOG" || fail "wrong places in $zone"
done
say "places found in fields, on roads and in towns"
case $SCENARIO in
restart)
    stop; start 2
    wait_for "Check\] unloaded pending=1"; say "still waiting after a restart"
    load; wait_for "$PLACED"; say "placed once with its items"
    m=$(mark); unload; wait_for "Check\] unloaded" "$m"
    m=$(mark); load; wait_for "$PLACED" "$m"; say "the same after coming back"
    stop; start 3
    wait_for "$PLACED"; say "the same after another restart" ;;
crash)
    save
    load; wait_for "$PLACED"; say "placed once with its items"
    m=$(mark); unload; wait_for "Check\] unloaded" "$m"
    sleep 3; crash; unload; start 2
    wait_for "Check\] unloaded pending=1"; say "the crash lost the record but not the crate"
    load; wait_for "was already placed"; wait_for "$PLACED"; say "not placed a second time" ;;
clean)
    load; wait_for "Check\] loaded crates=2 items=2 pending=0"; say "two crates placed"
    wait_for "touched one crate"
    wait_for "onCleaned for Bob, removed: 1"; wait_for "Check\] loaded crates=1 items=0 pending=0"
    say "the untouched crate disappeared, the touched one stayed"
    for stage in Started Placed Cleaned; do
        wait_for "on$stage for Bob"; wait_for "signal $stage OpenSuppliesTest.ShortLived"
    done
    say "callbacks and signals called for every stage" ;;
group)
    load; wait_for "placed, containers: 0, vehicles: 2, zombies: 6"; say "two vehicles and six zombies placed"
    wait_for "group survivors=4 crew=2"
    wait_for "vehicle Base.Van engine=.* axes=2"; wait_for "vehicle Base.CarNormalSmashedFront"
    say "the van has its items, the other car is smashed"
    m=$(mark); unload; wait_for "Check\] unloaded" "$m"
    m=$(mark); load; wait_for "matching keys=" "$m"
    grep -q "matching keys=1" "$LOG" || fail "wrong number of keys"
    say "after unloading, exactly one of the group had the key of the van" ;;
home)
    load; wait_for "Check\] minute 1 home far=6 .* free far=6"
    wait_for "Check\] minute .* home far=0 .* free far=6"; say "the group was called back, the free one was not" ;;
fires)
    printf '%s\n' "10900 10030" "10870 10000" "10870 10060" "10930 10000" "10930 10060" "10900 10000" "10900 10060" "10870 10030" "10930 10030" > "$WORK/area"
    wait_for "Check\] fires placed=3"; wait_for "Check\] fires minute=3 burning=3 others=0\\."; say "three fires burn"
    wait_for "Check\] fires .* burning=1 others=0\\."; say "two went out first"
    wait_for "Check\] fires minute=16 burning=0 others=0\\."; say "all went out, nothing else burns"
    grep -E "Check\] dangerous squares=[1-9]" "$LOG" | head -3 | grep . && fail "who walks there catches fire"; say "nobody can catch fire" ;;
neighbors)
    wait_for "Check\] player nearest=6[0-9] started=false\."; say "nothing starts beside a player"
    wait_for "Check\] neighbor started=true refused=true\."
    load; wait_for "Check\] neighbor cancelled"; wait_for "Check\] safehouse inside=true outside=false\."
    wait_for "$PLACED"; say "cancelled beside a new safehouse, except at an exact position" ;;
scenes | keys | fences)
    printf '%s\n' "10900 10030" "10870 10000" "10870 10060" "10930 10000" "10930 10060" "10900 10000" "10900 10060" "10870 10030" "10930 10030" > "$WORK/area"
    wait_for "Check\] $SCENARIO rounds="
    grep "$SCENARIO rounds=" "$LOG" | sed "s/.*\[Check\]/[$SCENARIO]/"
    if [ "$SCENARIO" = fences ]; then
        grep -q "fences .*N=true.* W=true" "$LOG" || fail "the test has no fences"
        grep -q "fences rounds=.* placed=[1-9][0-9]* unknown=0 across=0 onLamp=0\\." "$LOG" || fail "a vehicle stands on a fence or a lamp post"
        say "no vehicle stands on a fence or a lamp post"
        save_log; echo "[fences] PASS"; exit 0
    fi
    if [ "$SCENARIO" = keys ]; then
        grep -q "keys rounds=.* wrong=0" "$LOG" || fail "a key is not where it should be"
        say "every key is where the event says"
        save_log; echo "[keys] PASS"; exit 0
    fi
    grep -q "missing=0 turned=0 moved=0 other=0" "$LOG" || fail "scenes are not as described"
    say "vehicles stand as described, in all directions" ;;
stray)
    load; wait_for "Check\] stray rounds="
    grep "stray rounds=" "$LOG" | sed 's/.*\[Check\]/[stray]/'
    grep -q "stray rounds=.* bad=0 useless=0 " "$LOG" || fail "keys of the game are left, or the group had not exactly one"
    say "among other zombies, only the key of the group is left" ;;
esac
save_log
if grep -hE "\[OpenSupplies\].*(failed|skipped|unknown)|attempted|lua:[0-9]+" "$WORK"/log.* | grep -i opensupplies | grep -v "missing_01_1"; then fail "errors in the log"; fi
echo "[$SCENARIO] PASS"

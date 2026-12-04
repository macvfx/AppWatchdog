#!/bin/bash
# app-watchdog — keeps background Mac apps running and warns when their work goes stale.
#
# Run every few minutes by a per-user LaunchAgent (see install.sh). Each pass:
#   1. reopens every configured app that is not running (unless paused);
#   2. checks each configured freshness source (newest log file, or a date in the
#      app's preferences) and posts a notification when it stays older than its limit.
#
# Usage:
#   app-watchdog.sh [check]          one pass (what the agent runs)
#   app-watchdog.sh --dry-run        one pass, reports what it would do, changes nothing
#   app-watchdog.sh status           prints every check and its current state
#   app-watchdog.sh pause  <bundle id|all>   stop reopening/alerting (e.g. you quit on purpose)
#   app-watchdog.sh resume <bundle id|all>   (all also clears apps paused one by one)
#
# Config: tab-separated lines in watchdog.conf, # starts a comment.
#   app   <bundle id>  <label>  [app path]
#   log   <bundle id>  <label>  <directory>  <file glob>  <max age, minutes>
#   pref  <bundle id>  <label>  <defaults domain>  <date key>  <max age, minutes>
# A leading ~ in <directory> or [app path] means your home folder.
# Give [app path] (e.g. /Applications/Foo.app) when test builds of the same app exist:
# without it `open -b` reopens whichever copy Launch Services picks, which can be a
# Debug build in DerivedData. With it, the app is reopened from that path, and a copy
# running from anywhere else counts as running (so a test build is not doubled up).
#
# Bash 3.2 (the macOS /bin/bash): no associative arrays, no ${var,,}.

set -u
PATH=/usr/bin:/bin:/usr/sbin:/sbin

BASE="${APP_WATCHDOG_HOME:-$HOME/Library/Application Support/AppWatchdog}"
CONF="${APP_WATCHDOG_CONF:-$BASE/watchdog.conf}"
STATE="$BASE/state"
LOG="${APP_WATCHDOG_LOG:-$HOME/Library/Logs/AppWatchdog.log}"

ALERT_REPEAT_SECONDS=$((6 * 3600))   # re-notify about the same stale item at most this often
STALE_GRACE_SECONDS=$((15 * 60))     # must stay stale this long first (covers catch-up after wake)

DRY_RUN=0
STATUS=0
NOW=$(date +%s)

mkdir -p "$STATE/paused" "$STATE/stale" "$(dirname "$LOG")"

log() {
    printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG"
    [ "$STATUS" = 1 ] || [ "$DRY_RUN" = 1 ] && printf '%s\n' "$*"
    return 0
}

say() { printf '%s\n' "$*"; }

notify() {
    local title="$1" message="$2"
    if [ "$DRY_RUN" = 1 ] || [ "$STATUS" = 1 ]; then
        say "  (would notify) $title: $message"
        return
    fi
    # Escape for AppleScript string literals.
    title=${title//\\/\\\\}; title=${title//\"/\\\"}
    message=${message//\\/\\\\}; message=${message//\"/\\\"}
    osascript -e "display notification \"$message\" with title \"$title\"" >/dev/null 2>&1
}

trim_log() {
    [ -f "$LOG" ] || return
    local size
    size=$(stat -f %z "$LOG" 2>/dev/null || echo 0)
    if [ "$size" -gt 1048576 ]; then
        tail -n 4000 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
    fi
}

is_paused() {   # $1 bundle id
    [ -e "$STATE/paused/all" ] || [ -e "$STATE/paused/$1" ]
}

is_running() {  # $1 bundle id
    [ -n "$(lsappinfo find "bundleid=$1" 2>/dev/null)" ]
}

human_age() {   # $1 seconds
    local s=$1
    if [ "$s" -ge 86400 ]; then printf '%dd %dh' $((s / 86400)) $((s % 86400 / 3600))
    elif [ "$s" -ge 3600 ]; then printf '%dh %dm' $((s / 3600)) $((s % 3600 / 60))
    else printf '%dm' $((s / 60)); fi
}

state_key() {   # a file name for one check
    printf '%s' "$1" | tr -c 'A-Za-z0-9._-' '_'
}

check_app() {   # $1 bundle id, $2 label, $3 optional app path
    local id="$1" label="$2" path="${3:-}"
    case "$path" in "~"/*) path="$HOME${path#\~}" ;; esac
    if is_running "$id"; then
        [ "$STATUS" = 1 ] && say "  running   $label ($id)"
        return
    fi
    if is_paused "$id"; then
        [ "$STATUS" = 1 ] && say "  paused    $label ($id) is not running; not reopening"
        return
    fi
    if [ "$STATUS" = 1 ]; then
        say "  STOPPED   $label ($id); the next pass will reopen it"
        return
    fi
    if [ "$DRY_RUN" = 1 ]; then
        say "  would reopen $label ($id)"
        return
    fi
    local how=(-b "$id")
    if [ -n "$path" ]; then
        if [ -d "$path" ]; then how=("$path")
        else log "app path $path not found for $label; reopening by bundle id"; fi
    fi
    if open -g "${how[@]}" >/dev/null 2>&1; then
        log "reopened $label ($id): it was not running"
        notify "App Watchdog" "$label was not running and has been reopened."
    else
        log "FAILED to reopen $label ($id): is it installed?"
        notify "App Watchdog" "$label is not running and could not be reopened."
    fi
}

newest_log_epoch() {    # $1 directory, $2 glob -> epoch of newest match, or empty
    local dir="$1" glob="$2" newest="" f m
    case "$dir" in "~"|"~/"*) dir="$HOME${dir#\~}" ;; esac
    [ -d "$dir" ] || return
    shopt -s nullglob
    for f in "$dir"/$glob; do
        m=$(stat -f %m "$f" 2>/dev/null) || continue
        if [ -z "$newest" ] || [ "$m" -gt "$newest" ]; then newest=$m; fi
    done
    shopt -u nullglob
    printf '%s' "$newest"
}

pref_epoch() {          # $1 domain, $2 key -> epoch of a date stored in defaults, or empty
    local value
    value=$(defaults read "$1" "$2" 2>/dev/null) || return
    date -j -f '%Y-%m-%d %H:%M:%S %z' "$value" +%s 2>/dev/null
}

check_fresh() {         # $1 bundle id, $2 label, $3 epoch (may be empty), $4 max minutes, $5 source
    local id="$1" label="$2" epoch="$3" max=$(( $4 * 60 )) source="$5"
    local key file age first last
    key=$(state_key "$id-$label")
    file="$STATE/stale/$key"

    if is_paused "$id"; then
        [ "$STATUS" = 1 ] && say "  paused    $label"
        return
    fi

    if [ -z "$epoch" ]; then
        age=-1
    else
        age=$((NOW - epoch))
    fi

    if [ "$age" -ge 0 ] && [ "$age" -le "$max" ]; then
        if [ -e "$file" ] && [ "$STATUS" = 0 ] && [ "$DRY_RUN" = 0 ]; then
            log "fresh again: $label (last $(human_age "$age") ago)"
            rm -f "$file"
        fi
        [ "$STATUS" = 1 ] && say "  fresh     $label: last $(human_age "$age") ago (limit $(human_age "$max"))"
        return
    fi

    local what
    if [ "$age" -lt 0 ]; then what="no record found in $source"
    else what="last activity $(human_age "$age") ago (limit $(human_age "$max"))"; fi

    if [ "$STATUS" = 1 ]; then say "  STALE     $label: $what"; return; fi
    if [ "$DRY_RUN" = 1 ]; then say "  stale: $label: $what"; return; fi

    # state file lines: first-seen-stale epoch, last-alert epoch
    first=$NOW; last=0
    if [ -f "$file" ]; then
        first=$(sed -n 1p "$file"); last=$(sed -n 2p "$file")
        first=${first:-$NOW}; last=${last:-0}
    else
        log "stale: $label: $what"
    fi

    if [ $((NOW - first)) -ge "$STALE_GRACE_SECONDS" ] && [ $((NOW - last)) -ge "$ALERT_REPEAT_SECONDS" ]; then
        log "ALERT: $label: $what"
        notify "Backup overdue: $label" "$what"
        last=$NOW
    fi
    printf '%s\n%s\n' "$first" "$last" > "$file"
}

run_checks() {
    if [ ! -f "$CONF" ]; then
        log "no config at $CONF; nothing to check"
        return 1
    fi
    [ -e "$STATE/paused/all" ] && [ "$STATUS" = 1 ] && say "  ALL CHECKS PAUSED (resume with: $0 resume all)"

    local kind id label a b c
    # Apps first, so a reopened app has a whole pass before its freshness is judged again.
    while IFS=$'\t' read -r kind id label a b c; do
        case "$kind" in app) check_app "$id" "$label" "$a" ;; esac
    done < <(grep -v '^[[:space:]]*#' "$CONF" | grep -v '^[[:space:]]*$')

    while IFS=$'\t' read -r kind id label a b c; do
        case "$kind" in
            app) ;;
            log)  check_fresh "$id" "$label" "$(newest_log_epoch "$a" "$b")" "$c" "$a" ;;
            pref) check_fresh "$id" "$label" "$(pref_epoch "$a" "$b")" "$c" "$a $b" ;;
            *)    log "config: unknown line type '$kind'" ;;
        esac
    done < <(grep -v '^[[:space:]]*#' "$CONF" | grep -v '^[[:space:]]*$')
    return 0
}

case "${1:-check}" in
    check)     trim_log; run_checks ;;
    --dry-run) DRY_RUN=1; say "Dry run, config $CONF"; run_checks ;;
    status)    STATUS=1; say "App Watchdog status, config $CONF"; run_checks ;;
    pause)
        [ -n "${2:-}" ] || { say "usage: $0 pause <bundle id|all>"; exit 2; }
        touch "$STATE/paused/$2"; log "paused $2"; say "Paused $2. Resume with: $0 resume $2" ;;
    resume)
        [ -n "${2:-}" ] || { say "usage: $0 resume <bundle id|all>"; exit 2; }
        # "all" clears every pause, including apps paused one by one.
        if [ "$2" = all ]; then rm -f "$STATE/paused/"*; else rm -f "$STATE/paused/$2"; fi
        log "resumed $2"; say "Resumed $2." ;;
    *) say "usage: $0 [check|--dry-run|status|pause <id|all>|resume <id|all>]"; exit 2 ;;
esac

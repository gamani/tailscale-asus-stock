#!/bin/sh
# ts.sh - run Tailscale next to the stock ASUS firmware, in userspace mode.
# It never touches kernel modules, the firewall, nvram or the boot sequence.
# A reboot of the router stops it.
#
#   sh ts.sh test [seconds]   start, then stop automatically (default: 3600 s)
#   sh ts.sh start            start with no time limit
#   sh ts.sh status
#   sh ts.sh stop
#
# Settings live in ts.conf, next to this script (see ts.conf.example).

D=$(cd "$(dirname "$0")" && pwd)
R=/tmp/tsrun                      # runtime files, in RAM
S="$R/tailscaled.sock"

[ -f "$D/ts.conf" ] || { echo "ERROR: $D/ts.conf is missing (copy ts.conf.example)"; exit 1; }
. "$D/ts.conf"
: "${TS_HOSTNAME:=asus-router}"
: "${TS_PORT:=41641}"
: "${TS_GOMEMLIMIT:=60MiB}"
: "${MIN_START_KB:=130000}"
: "${MIN_RUN_KB:=60000}"

umask 077
trap '' HUP                       # survive the end of the SSH session

available() { awk '/^MemAvailable/{a=$2} /^MemFree/{f=$2} END{print a?a:f}' /proc/meminfo; }
alive() { [ -f $R/pid ] && kill -0 "$(cat $R/pid)" 2>/dev/null; }

shutdown_ts() {
  [ -f $R/guard ] && [ "$1" != guard ] && kill "$(cat $R/guard)" 2>/dev/null
  alive && kill "$(cat $R/pid)" 2>/dev/null; sleep 2
  alive && kill -9 "$(cat $R/pid)" 2>/dev/null
  rm -f $R/pid $R/guard $R/tailscaled $R/tailscale
}

guard() {                         # watches free memory, test duration and log size
  t=0
  while alive; do
    sleep 5; t=$((t+5)); m=$(available)
    if [ "$m" -lt "$MIN_RUN_KB" ]; then echo "STOPPED: low memory ($m kB)" >> $R/log; shutdown_ts guard; return; fi
    if [ "$1" -gt 0 ] && [ $t -ge "$1" ]; then echo "STOPPED: end of test" >> $R/log; shutdown_ts guard; return; fi
    [ "$(wc -c < $R/log)" -gt 1000000 ] && : > $R/log
  done
}

start_ts() {
  alive && { echo "already running"; return 0; }
  m=$(available)
  [ "$m" -lt "$MIN_START_KB" ] && { echo "REFUSED: $m kB available, $MIN_START_KB needed"; return 1; }

  # First run: wait for the login link to be used. Later runs: give up after a minute.
  if [ -s "$D/state" ]; then timeout=60s; else timeout=0s; fi

  mkdir -p $R && chmod 700 $R
  gunzip -c "$D/ts.gz" > $R/tailscaled || { echo "ERROR: cannot unpack ts.gz"; rm -f $R/tailscaled; return 1; }
  chmod 700 $R/tailscaled; ln -sf tailscaled $R/tailscale
  $R/tailscale version >/dev/null 2>&1 || { echo "ERROR: this binary does not run here"; $R/tailscale version; rm -f $R/tailscaled; return 1; }

  ( export TS_NO_LOGS_NO_SUPPORT=1 GOMEMLIMIT="$TS_GOMEMLIMIT" GOGC=50 HOME=$R
    exec $R/tailscaled --tun=userspace-networking --state="$D/state" --socket=$S --statedir=$R --port="$TS_PORT" ) </dev/null >$R/log 2>&1 &
  echo $! > $R/pid
  echo 1000 > /proc/$(cat $R/pid)/oom_score_adj 2>/dev/null   # first to go if memory runs out
  ( exec </dev/null >/dev/null 2>&1; guard "$1" ) &          # subshell: does not keep the SSH session open
  echo $! > $R/guard
  sleep 5
  alive || { echo "ERROR: tailscaled stopped at startup"; tail -5 $R/log; return 1; }

  # shellcheck disable=SC2086
  $R/tailscale --socket=$S up --timeout=$timeout --hostname="$TS_HOSTNAME" \
    --accept-dns=false --accept-routes=false \
    --advertise-routes="$TS_ROUTES" --advertise-tags="$TS_TAGS" $TS_EXTRA_ARGS
  status_ts
}

status_ts() {
  alive || { echo "STOPPED"; tail -2 $R/log 2>/dev/null; return 1; }
  echo "RUNNING, $(awk '/VmRSS/{print $2}' /proc/$(cat $R/pid)/status) kB used, $(available) kB available"
  $R/tailscale --socket=$S ip -4 2>/dev/null
}

case "$1" in
  test) start_ts "${2:-3600}" ;;
  start) start_ts 0 ;;
  stop) shutdown_ts; echo "stopped" ;;
  status) status_ts ;;
  *) echo "usage: sh ts.sh test [seconds] | start | status | stop"; exit 2 ;;
esac

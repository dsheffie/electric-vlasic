#!/bin/sh
# es40_vnc.sh -- the X/VNC server es40_arm --display draws on (Kodiak's kodiak_vnc.sh, after henry's
# newport_vnc.sh; :1 is IRIX's desktop, :2 Newport, :3 Kodiak).
#
#   es40_arm (axfb) --Xlib, unix socket--> Xtightvnc :4 <--VNC 5904-- viewer
#
# X is local only (-nolisten tcp + a per-run MIT-MAGIC-COOKIE); VNC uses the
# board's VNC password file (make one with vncpasswd).  Run as root on the board.
#
# Usage:  ./es40_vnc.sh start | stop | status
#   then: XAUTHORITY=/home/root/.es40vnc.auth es40_arm ... --fb --display :4
set -u
DISP=4
VNCPORT=$((5900 + DISP))
GEOM=1024x768                       # axfb's largest mode
DEPTH=24                            # x_display.cc needs a 24-bit RGB888 visual
AUTHF=/home/root/.es40vnc.auth
PIDF=/var/run/es40vnc.pid
LOGF=/var/log/es40vnc.log
PASSF=/home/root/.vnc/passwd

log() { echo "[es40_vnc] $*"; }

running() {
	[ -f "$PIDF" ] && kill -0 "$(cat $PIDF)" 2>/dev/null \
		&& [ "$(readlink /proc/$(cat $PIDF)/exe)" = "$(command -v Xtightvnc)" ]
}

start() {
	if running; then
		log "already running (pid $(cat $PIDF))"
		return 0
	fi
	[ -f "$PASSF" ] || { log "FATAL: no VNC password file $PASSF (run vncpasswd)"; return 1; }
	cookie=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
	rm -f "$AUTHF"; touch "$AUTHF"; chmod 600 "$AUTHF"
	xauth -f "$AUTHF" add ":$DISP" MIT-MAGIC-COOKIE-1 "$cookie"
	log "starting Xtightvnc :$DISP ($GEOM x$DEPTH), VNC on 0.0.0.0:$VNCPORT"
	Xtightvnc ":$DISP" -desktop "ES40" -geometry "$GEOM" -depth "$DEPTH" \
		-nolisten tcp -auth "$AUTHF" -rfbauth "$PASSF" -rfbport "$VNCPORT" -alwaysshared \
		> "$LOGF" 2>&1 &
	echo $! > "$PIDF"
	i=0
	while [ $i -lt 20 ]; do
		DISPLAY=":$DISP" XAUTHORITY="$AUTHF" xdpyinfo > /dev/null 2>&1 && break
		sleep 0.5; i=$((i + 1))
	done
	if ! DISPLAY=":$DISP" XAUTHORITY="$AUTHF" xdpyinfo > /dev/null 2>&1; then
		log "FATAL: X server not answering"
		tail -5 "$LOGF"
		return 1
	fi
	log "up (pid $(cat $PIDF)); run es40_arm with XAUTHORITY=$AUTHF --fb --display :$DISP"
}

stop() {
	if running; then
		p=$(cat "$PIDF")
		kill "$p"
		log "stopped Xtightvnc pid $p"
	else
		log "not running"
	fi
	rm -f "$PIDF"
}

status() {
	if running; then
		log "running pid $(cat $PIDF); VNC fpga.local:$VNCPORT, display :$DISP"
	else
		log "not running"
	fi
}

case "${1:-}" in
	start) start ;;
	stop) stop ;;
	status) status ;;
	*) echo "usage: $0 start|stop|status"; exit 1 ;;
esac

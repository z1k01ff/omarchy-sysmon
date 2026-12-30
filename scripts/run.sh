#!/bin/sh
# Runs a reading on this machine, or on another one over ssh:
#   run.sh watch <seconds> [host]   one JSON line every <seconds>, until stopped
#   run.sh programs - [host]        the hungriest programs, once
# Nothing is installed on the other machine: the scripts travel over ssh's stdin.
what=$1 every=$2 host=$3
cd "$(dirname "$0")" || exit 1

# Only a connection: no prompts, and none of the forwards the host is set up with.
over_ssh() {
  ssh -T -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=10 -o ServerAliveCountMax=2 \
    -o ClearAllForwardings=yes -o ForwardAgent=no -o ForwardX11=no -o PermitLocalCommand=no \
    -o RemoteCommand=none -- "$host" sh -s 2>/dev/null
}

case $what in
watch)
  if [ -z "$host" ]; then
    GPU_MEM=$(cat gpu-mem.sh) EVERY=$every exec sh probe.sh
  fi
  {
    echo "GPU_MEM=\$(cat <<'SYSMON_EOF'"
    cat gpu-mem.sh
    echo SYSMON_EOF
    echo ")"
    echo "EVERY=$every"
    cat probe.sh
  } | over_ssh | stdbuf -oL fold -b -w 16384 # a line without an end can't fill the shell's memory
  ;;
programs)
  if [ -z "$host" ]; then
    sh top.sh; sh gpu-mem.sh
  else
    cat top.sh gpu-mem.sh | over_ssh
  fi | head -c 16384
  ;;
esac

# Prints this machine's load as one JSON line every $EVERY seconds.
# Plain POSIX sh and awk: it also runs on the machines watched over ssh.
[ -r /proc/stat ] || exit 1
export LC_ALL=C GPU_MEM

chassis=$(hostnamectl chassis 2>/dev/null)
if [ -z "$chassis" ]; then
  for b in /sys/class/power_supply/BAT*; do [ -e "$b" ] && chassis=laptop; done
fi

cpu_temp=
for h in /sys/class/hwmon/hwmon*; do
  case $(cat "$h/name" 2>/dev/null) in
    k10temp | zenpower | coretemp | cpu_thermal) cpu_temp=$h/temp1_input; break ;;
  esac
done

disk=$(lsblk -dno KNAME "$(findmnt -nvo SOURCE / 2>/dev/null)" 2>/dev/null)

# The card with the most memory of its own: the processor's graphics may be there too.
card= vram=0
for d in /sys/class/drm/card*/device; do
  size=$(cat "$d/mem_info_vram_total" 2>/dev/null) || continue
  [ "$size" -gt "$vram" ] && vram=$size card=$d
done
gpu_temp=
for t in "$card"/hwmon/hwmon*/temp1_input; do [ -r "$t" ] && gpu_temp=$t && break; done

# NVIDIA has no such files. Asking a sleeping laptop card would wake it, so don't.
gpu=none
if [ -n "$card" ]; then gpu=amd
elif [ -e /dev/dri/renderD128 ]; then gpu=shared; fi
if [ "$vram" -lt 2147483648 ] && command -v nvidia-smi >/dev/null 2>&1; then gpu=nvidia; fi
NVIDIA='cat /sys/bus/pci/drivers/nvidia/*/power/runtime_status 2>/dev/null | grep -q suspended ||
  timeout 5 nvidia-smi --query-gpu=memory.used,memory.total,utilization.gpu,temperature.gpu --format=csv,noheader,nounits 2>/dev/null'
export NVIDIA

exec awk -v every="$EVERY" -v chassis="$chassis" -v cpu_temp="$cpu_temp" -v disk="$disk" \
  -v gpu="$gpu" -v card="$card" -v vram="$vram" -v gpu_temp="$gpu_temp" '
  function first(file,   line) {
    if (file == "" || (getline line < file) < 0) line = ""
    if (file != "") close(file)
    return line
  }
  # Works for the total and for each core: load is what changed since last time.
  function cpu(   line, f, i, total, idle, pct) {
    cores = ""
    while ((getline line < "/proc/stat") > 0 && line ~ /^cpu/) {
      split(line, f, " ")
      total = 0
      for (i = 2; i <= 9; i++) total += f[i]    # guest time is already inside user time
      idle = f[5] + f[6]
      pct = total > was_total[f[1]] ? 100 * (1 - (idle - was_idle[f[1]]) / (total - was_total[f[1]])) : 0
      pct = pct < 0 ? 0 : pct > 100 ? 100 : pct
      was_total[f[1]] = total; was_idle[f[1]] = idle
      if (f[1] == "cpu") all = pct
      else cores = cores (cores == "" ? "" : ",") sprintf("%.0f", pct)
    }
    close("/proc/stat")
    return all
  }
  function memory(   line, f) {
    while ((getline line < "/proc/meminfo") > 0) { split(line, f, " "); m[f[1]] = f[2] }
    close("/proc/meminfo")
    cache = m["Cached:"] + m["Buffers:"] + m["SReclaimable:"] - m["Shmem:"]
    return sprintf("{\"total\":%.0f,\"used\":%.0f,\"cache\":%.0f,\"swapTotal\":%.0f,\"swapUsed\":%.0f}",
      m["MemTotal:"], m["MemTotal:"] - m["MemAvailable:"], cache > 0 ? cache : 0, m["SwapTotal:"], m["SwapTotal:"] - m["SwapFree:"])
  }
  function storage(   line, f, now, gone, busy, rd, wr, cmd) {
    now = first("/proc/uptime") + 0
    while (disk != "" && (getline line < "/proc/diskstats") > 0) {
      split(line, f, " ")
      if (f[3] != disk) continue
      gone = now - was_time
      if (was_time && gone > 0) {
        busy = (f[13] - was_busy) / gone / 10; rd = (f[6] - was_read) * 512 / gone; wr = (f[10] - was_write) * 512 / gone
      }
      was_busy = f[13]; was_read = f[6]; was_write = f[10]; was_time = now
    }
    close("/proc/diskstats")
    if (now >= next_space) {
      cmd = "df -Pk / 2>/dev/null"
      while ((cmd | getline line) > 0) split(line, space, " ")
      close(cmd)
      next_space = now + 60
    }
    return sprintf("{\"total\":%.0f,\"used\":%.0f,\"free\":%.0f,\"busy\":%.0f,\"read\":%.0f,\"write\":%.0f}",
      space[2] * 1024, space[3] * 1024, space[4] * 1024, busy > 100 ? 100 : busy, rd, wr)
  }
  function graphics(   line, f, cmd, now, used, total, load, temp) {
    if (gpu == "none") return "null"
    if (gpu == "amd")
      return sprintf("{\"own\":true,\"used\":%.0f,\"total\":%.0f,\"load\":%.0f,\"temp\":%.0f}",
        first(card "/mem_info_vram_used"), vram, first(card "/gpu_busy_percent"), first(gpu_temp) / 1000)
    # The rest has to be asked with a command, so less often.
    now = first("/proc/uptime") + 0
    if (now < next_gpu) return last_gpu
    last_gpu = "null"
    if (gpu == "nvidia") {
      next_gpu = now + 10
      cmd = "sh -c \"$NVIDIA\""
      while ((cmd | getline line) > 0) {
        split(line, f, /, */)
        used += f[1]; total += f[2]
        if (f[3] + 0 > load) load = f[3] + 0
        if (f[4] + 0 > temp) temp = f[4] + 0
      }
      close(cmd)
      if (total > 0) last_gpu = sprintf("{\"own\":true,\"used\":%.0f,\"total\":%.0f,\"load\":%.0f,\"temp\":%.0f}", used * 1048576, total * 1048576, load, temp)
    } else {
      next_gpu = now + 30
      cmd = "sh -c \"$GPU_MEM\""
      while ((cmd | getline line) > 0) used += line + 0
      close(cmd)
      if (used > 0) last_gpu = sprintf("{\"own\":false,\"used\":%.0f,\"total\":%.0f,\"load\":0,\"temp\":0}", used * 1024, m["MemTotal:"] * 1024)
    }
    return last_gpu
  }
  BEGIN {
    gsub(/[^a-z]/, "", chassis)
    cpu(); storage()
    system("sleep 1")
    do {
      pct = cpu(); mem = memory(); split(first("/proc/loadavg"), load, " ")
      printf "{\"cpu\":%.0f,\"cores\":[%s],\"load\":[%.2f,%.2f,%.2f],\"temp\":%.0f,\"mem\":%s,\"disk\":%s,\"gpu\":%s,\"chassis\":\"%s\"}\n", \
        pct, cores, load[1], load[2], load[3], first(cpu_temp) / 1000, mem, storage(), graphics(), chassis
      fflush()
    } while (system("sleep " every) == 0)
  }'

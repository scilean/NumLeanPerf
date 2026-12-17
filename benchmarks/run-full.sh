#!/usr/bin/env bash
# The full benchmark suite, from the build to a checked result that the viewer shows:
#
#   benchmarks/run-full.sh                 # an idle machine on mains power; about 70 min on an i7-1280P
#   benchmarks/run-full.sh --core 4        # another performance core for the tiers on one thread
#   benchmarks/run-full.sh --smoke         # 10 min: the smallest sizes, untuned, results in .lake/smoke-results
#   benchmarks/run-full.sh --force         # measure although the machine is busy or on battery: results in
#                                          # .lake/forced-results, nothing to submit
#
# In this order:
#   1. build `blasbench` and the two tuners (before the wait, so that the build does not disturb them);
#   2. wait until the machine is quiet (load average <= MAX_LOAD, default 1.5, for at most 15 min);
#      MAX_OTHERS (default 1) is the number of CPUs other processes may keep busy while the host tuner measures
#      the schedules of several threads (NumLean's NUMLEAN_TUNE_MAX_OTHERS); raise it to 1.5 on a machine with a
#      steady background of about one CPU, the value is in the log;
#   3. `benchmarks/run.py --core N`: the host tuner, the OpenCL tuner, the rebuild with the new tables, 60 s of
#      rest, then every kernel, layout, precision, tier and size. Threads and pinning are set there for each tier:
#      one thread pinned to core N, the tiers `-mt` unpinned on the performance cores;
#   4. `benchmarks/check_results.py --require-tuned` on the new file.
# The result is benchmarks/results/<machine>/<time>.json with its tuning tables; the log is .lake/run-full-<time>.log.
set -euo pipefail
cd "$(dirname "$0")/.."

core=3 smoke=0 force=0
while [ $# -gt 0 ]; do
  case "$1" in
    --core)
      [[ ${2:-} =~ ^[0-9]+$ ]] || { echo "run-full.sh: --core needs the number of one core" >&2; exit 2; }
      core=$2; shift 2 ;;
    --smoke) smoke=1; shift ;;
    --force) force=1; shift ;;
    -h|--help) sed -n '2,/^set /{/^set /d;s/^# \{0,1\}//;p}' "$0"; exit 0 ;;
    *) echo "run-full.sh: unknown argument $1 (see --help)" >&2; exit 2 ;;
  esac
done
die() { echo "run-full.sh: $*" >&2; exit 1; }

# no suspend while it runs (a laptop suspends when nobody types, or when its lid is closed)
inhibit=
if [ -z "${RUN_FULL_INHIBITED:-}" ] && command -v systemd-inhibit >/dev/null; then
  for what in idle:sleep:handle-lid-switch idle:sleep; do
    systemd-inhibit --what=$what true </dev/null 2>/dev/null && { inhibit=$what; break; }
  done
fi
if [ -n "$inhibit" ]; then
  args=(--core "$core")
  [ $smoke = 1 ] && args+=(--smoke)
  [ $force = 1 ] && args+=(--force)
  RUN_FULL_INHIBITED=1 exec systemd-inhibit --what="$inhibit" --who=run-full.sh --why="benchmark" \
    bash benchmarks/run-full.sh "${args[@]}"
fi

mkdir -p .lake
log=.lake/run-full-$(date +%Y%m%dT%H%M%S).log
exec > >(tee "$log") 2>&1

# settings of the caller that would change what is measured or built; the choice of the device stays
for v in BLASBENCH $(compgen -e NUMLEAN_ || true) $(compgen -e OPENBLAS_ || true) $(compgen -e OMP_ || true); do
  [ "$v" = NUMLEAN_OPENCL_DEVICE ] || unset "$v"
done

# the core: one that exists, and on a hybrid CPU a performance core
taskset -c "$core" true 2>/dev/null || die "core $core does not exist or may not be used"
if [ -r /sys/devices/cpu_core/cpus ]; then
  perf=$(cat /sys/devices/cpu_core/cpus)
  python3 - "$core" "$perf" <<'PY' || die "core $core is not a performance core (these are $perf): choose one with --core"
import sys
core, ranges = int(sys.argv[1]), [r.split("-") for r in sys.argv[2].split(",")]
sys.exit(0 if any(int(r[0]) <= core <= int(r[-1]) for r in ranges) else 1)
PY
fi

on_battery() {
  local s
  for s in /sys/class/power_supply/A*/online; do
    [ -r "$s" ] && [ "$(cat "$s")" = 0 ] && return 0
  done
  return 1
}
if on_battery; then
  [ $force = 1 ] || [ $smoke = 1 ] || die "the machine runs on battery (--force to run anyway)"
  echo "WARNING: on battery"
fi

echo "== 1. build"
# with the default tables (NUMLEAN_TUNING is unset above), as `lake exe` of the tuners in step 3 asks for them: with
# other tables it would rebuild NumLean first, and the host tuner would find its own build's load and refuse
lake build --no-build Mathlib >/dev/null 2>&1 ||
  die "Mathlib is not built here: run 'lake exe cache get' first (and look at 'lake build --no-build Mathlib')"
lake build blasbench numleanTune tuneOpenCL

if [ $smoke = 1 ]; then
  echo "== 2. smoke run (untuned, nothing to submit)"
  rm -rf .lake/smoke-results
  python3 benchmarks/run.py --no-build --no-tune --quick --core "$core" --out-dir "$PWD/.lake/smoke-results"
  python3 benchmarks/check_results.py .lake/smoke-results
  exit 0
fi

echo "== 2. wait for a quiet machine"
max=${MAX_LOAD:-1.5}
out_dir=$PWD/benchmarks/results
quiet() { awk -v m="$max" '{ exit !($1 <= m) }' /proc/loadavg; }
if [ $force = 1 ]; then
  out_dir=$PWD/.lake/forced-results
  export NUMLEAN_TUNE_MAX_LOAD=1000 NUMLEAN_TUNE_MAX_OTHERS=1000
else
  export NUMLEAN_TUNE_MAX_OTHERS=${MAX_OTHERS:-1}
  for _ in $(seq 90); do
    quiet && break
    echo "load $(cut -d' ' -f1-3 /proc/loadavg), waiting for $max"
    sleep 10
  done
  quiet || { ps -eo pcpu,pid,comm --sort=-pcpu | head -8; die "the machine stays busy: stop the programs above, or --force"; }
fi

echo "== 3. tune, rebuild, measure (load $(cut -d' ' -f1-3 /proc/loadavg), core $core, others ${NUMLEAN_TUNE_MAX_OTHERS:-}, $(date '+%F %T'))"
python3 -u benchmarks/run.py --no-build --core "$core" --settle 60 --out-dir "$out_dir"
sleep 1  # tee writes the log
out=$(sed -n 's/^wrote //p' "$log" | tail -1)
[ -f "$out" ] || die "no result file"

echo "== 4. check (load $(cut -d' ' -f1-3 /proc/loadavg), $(date '+%F %T'))"
python3 benchmarks/check_results.py --require-tuned "$out"
grep 'SKIPPED' "$log" | grep -v '(unavailable)' || true
echo "result: $out"
if [ $force = 1 ]; then
  echo "forced run, the machine was not required to be quiet: do not submit it or copy it to benchmarks/results"
  exit 0
fi
if on_battery; then echo "WARNING: on battery now: the mains failed during the run, do not submit"; fi
echo "look:   python3 -m http.server -d benchmarks 8000   # http://localhost:8000/site/"
echo "submit: git add benchmarks/results && git commit"

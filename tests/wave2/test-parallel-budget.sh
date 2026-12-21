#!/usr/bin/env bash
# usage: bash tests/wave2/test-parallel-budget.sh [project-tests/e2e/parallel-budget.js]
#
# Fixture for the parallel browser budget (page sweep, N contexts on one app). Each guard has its
# own case; the mutation list at the bottom of the commit that added this proves each one fails
# when its guard is removed. Golden input: fixtures/parallel-budget/meminfo.linux.txt is a verbatim
# /proc/meminfo capture and runtime-licence-trial.txt is a verbatim LicenseService block from a
# real `mxcli run --local` runtime log (Mendix 11 trial runtime, 6 named sessions). The "licensed"
# and "restart" inputs are those captures with the documented edit applied (a licensed block is
# not capturable on a trial runtime); the macOS vm_stat/sysctl text is hand-written from the
# documented format and is NOT a capture (marked below).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SUT="${1:-$HERE/../../project-tests/e2e/parallel-budget.js}"
command -v node >/dev/null 2>&1 || { echo "SKIP: node not installed"; exit 0; }
[ -f "$SUT" ] || { echo "SKIP: subject not found at $SUT"; exit 0; }
FX="$HERE/fixtures/parallel-budget"
pass=0; fail=0
ok() { pass=$((pass+1)); echo "  ok   $1"; }
no() { fail=$((fail+1)); echo "  FAIL $1 -- $2"; }
# js <expr>: evaluate with M = the module, MEM = real meminfo text, LOG = real licence block; prints the value
js() { SUT="$SUT" FX="$FX" node -e '
const fs=require("fs"); const M=require(process.env.SUT);
const MEM=fs.readFileSync(process.env.FX+"/meminfo.linux.txt","utf8");
const LOG=fs.readFileSync(process.env.FX+"/runtime-licence-trial.txt","utf8");
const P=(o)=>Object.assign({ok:true,platform:"linux",cores:8,availMB:16000,swapUsedMB:0,load1:0.5},o||{});
const TRIAL={kind:"trial",cap:6}, LIC={kind:"licensed"};
const D=(o)=>M.decide(Object.assign({probes:P(),licence:LIC,sessionsInUse:0,env:{}},o||{}));
const out=(x)=>console.log(typeof x==="string"?x:JSON.stringify(x));
'"$1" 2>&1; }
eq() { local got; got="$(js "$2")"; if [ "$got" = "$3" ]; then ok "$1"; else no "$1" "got [$got] want [$3]"; fi; }
has() { local got; got="$(js "$2")"; if [[ "$got" == *"$3"* ]]; then ok "$1"; else no "$1" "got [$got] want substring [$3]"; fi; }

echo "== golden input =="
want_avail=$(( $(awk '/^MemAvailable:/{print $2}' "$FX/meminfo.linux.txt") / 1024 ))
eq "real /proc/meminfo: MemAvailable parsed ($want_avail MB)" 'out(M.parseMeminfo(MEM).availMB)' "$want_avail"
want_swap=$(( ( $(awk '/^SwapTotal:/{print $2}' "$FX/meminfo.linux.txt") - $(awk '/^SwapFree:/{print $2}' "$FX/meminfo.linux.txt") ) / 1024 ))
eq "real /proc/meminfo: swap used parsed ($want_swap MB)" 'out(M.parseMeminfo(MEM).swapUsedMB)' "$want_swap"
eq "real trial licence block -> trial, cap 6" 'const l=M.parseLicence(LOG); out(l.kind+":"+l.cap)' "trial:6"
eq "licensed (capture, restrictions false, trial warning removed)" 'out(M.parseLicence(LOG.replace("restrictions: true","restrictions: false").split("\n").filter(l=>!/trial license/.test(l)).join("\n")).kind)' "licensed"
eq "restart appends a block: the LAST block wins" 'const lic=LOG.replace("restrictions: true","restrictions: false").split("\n").filter(l=>!/trial license/.test(l)).join("\n"); out(M.parseLicence(LOG+"\n"+lic).kind)' "licensed"
eq "no LicenseService line -> unknown" 'out(M.parseLicence("2026 INFO - Core: started").kind)' "unknown"
eq "trial block with no limit line -> unknown" 'out(M.parseLicence(LOG.replace(/- user limitations.*\n?/,"")).kind)' "unknown"

echo "== budget =="
eq "healthy 4-core box, licensed -> cores-1 = 3" 'out(D({probes:P({cores:4})}).n)' "3"
eq "healthy 16-core box -> hard cap 8" 'out(D({probes:P({cores:16})}).n)' "8"
eq "RAM tight (1000 MB free, 500/context) -> 2" 'out(D({probes:P({availMB:1000}),perContextMB:500}).n)' "2"
eq "RAM tight uses the MEASURED per-context size" 'out(D({probes:P({availMB:3000}),perContextMB:1000}).n)' "3"
eq "no measurement -> default estimate is used" 'out(D({probes:P({availMB:1000})}).n===1+Math.floor(0.75*1000/M.DEFAULT_PER_CONTEXT_MB))' "true"
eq "load high (> 1.5 x cores) -> 1" 'out(D({probes:P({cores:4,load1:6.5})}).n)' "1"
eq "load at the limit (6.0 on 4 cores) is still allowed" 'out(D({probes:P({cores:4,load1:6.0})}).n)' "3"
eq "swap in use -> 1" 'out(D({probes:P({swapUsedMB:900})}).n)' "1"
eq "a few MB of idle swap is tolerated" 'out(D({probes:P({swapUsedMB:10})}).n)' "7"
eq "trial, 5 sessions in use -> no seat left -> 1" 'out(D({licence:TRIAL,sessionsInUse:5}).n)' "1"
eq "trial, shared sign-in, 1 in use -> RAM/cores decide (7)" 'out(D({licence:TRIAL,sessionsInUse:1}).n)' "7"
eq "trial, one sign-in PER context, 1 in use -> 6-1-1 = 4" 'out(D({licence:TRIAL,sessionsInUse:1,sessionsPerContext:1}).n)' "4"
eq "trial, sessions in use unreadable -> 1" 'out(D({licence:TRIAL,sessionsInUse:NaN}).n)' "1"
eq "licensed, per-context sign-in -> no session cap" 'out(D({sessionsPerContext:1,sessionsInUse:50}).n)' "7"
eq "licence unknown -> 1" 'out(D({licence:{kind:"unknown",note:"x"}}).n)' "1"
eq "probe failure -> 1, with the probe's own note as the reason" 'const d=D({probes:{ok:false,note:"boom"}}); out(d.n+":"+/boom/.test(d.reason))' "1:true"
eq "probe returns NaN -> 1" 'out(D({probes:P({availMB:NaN})}).n)' "1"
eq "MXTK_MAX_PARALLEL=2 caps" 'out(D({env:{MXTK_MAX_PARALLEL:"2"}}).n)' "2"
eq "MXTK_MAX_PARALLEL=1 forces serial" 'out(D({env:{MXTK_MAX_PARALLEL:"1"}}).n)' "1"
eq "MXTK_MAX_PARALLEL cannot RAISE past the box" 'out(D({probes:P({cores:2}),env:{MXTK_MAX_PARALLEL:"8"}}).n)' "1"
eq "MXTK_MAX_PARALLEL=abc -> 1" 'out(D({env:{MXTK_MAX_PARALLEL:"abc"}}).n)' "1"
eq "never more contexts than work items" 'out(D({items:3}).n)' "3"
eq "one work item -> 1, said so" 'const d=D({items:1}); out(d.n+":"+/one work item/.test(d.reason))' "1:true"
has "reason line names the limiter" 'out(D({probes:P({cores:4})}).reason)' "cores-1 = 3"

echo "== per-context re-check =="
eq "re-check ok on a healthy box" 'out(M.canStartMore(P(),500).ok)' "true"
eq "re-check refuses when RAM went tight" 'out(M.canStartMore(P({availMB:600}),500).ok)' "false"
eq "re-check refuses when load rose" 'out(M.canStartMore(P({cores:4,load1:7}),500).ok)' "false"
eq "re-check refuses when swap started" 'out(M.canStartMore(P({swapUsedMB:500}),500).ok)' "false"
eq "re-check refuses on a failed probe" 'out(M.canStartMore({ok:false},500).ok)' "false"

echo "== platforms =="
eq "Windows / Git Bash: no probe -> serial with a note" 'const p=M.readProbes({platform:"win32"}); out(p.ok+":"+/win32/.test(p.note)+":"+D({probes:p}).n)' "false:true:1"
eq "Linux probe reads the real capture" 'const p=M.readProbes({platform:"linux",meminfo:MEM,cores:4,load1:0.1}); out(p.ok&&p.availMB>0)' "true"
eq "Linux probe on garbage meminfo -> not ok, no throw" 'out(M.readProbes({platform:"linux",meminfo:"nonsense"}).ok)' "false"
# cgroup v2 text is hand-written from the kernel's documented format (no cgroup files on the capture host)
eq "cgroup cpu.max quota 200000/100000 -> 2 cores" 'const p=M.readProbes({platform:"linux",meminfo:MEM,cores:16,load1:0,cpuMax:"200000 100000\n",memMax:"max\n"}); out(p.cores)' "2"
eq "cgroup cpu.max 'max' -> host cores" 'out(M.readProbes({platform:"linux",meminfo:MEM,cores:16,load1:0,cpuMax:"max 100000\n",memMax:"max\n"}).cores)' "16"
eq "cgroup memory.max 1 GiB, 0.4 GiB used -> 614 MB avail" 'out(M.readProbes({platform:"linux",meminfo:MEM,cores:4,load1:0,cpuMax:null,memMax:"1073741824\n",memCurrent:"429496729\n"}).availMB)' "614"
eq "cgroup memory limit above host free is ignored" 'const h=M.parseMeminfo(MEM).availMB; out(M.readProbes({platform:"linux",meminfo:MEM,cores:4,load1:0,cpuMax:null,memMax:"999999999999\n",memCurrent:"0"}).availMB===h)' "true"
# hand-written from the documented vm_stat / sysctl format, NOT a capture: unverified on a real Mac
VM='Mach Virtual Memory Statistics: (page size of 16384 bytes)\nPages free:                               10000.\nPages inactive:                           30000.\nPages speculative:                         2000.\n'
eq "macOS vm_stat/sysctl parse (hand-written input, unverified on a Mac)" "const run=(c)=>c==='vm_stat'?'$VM':'vm.swapusage: total = 2048.00M  used = 0.00M  free = 2048.00M  (encrypted)'; const p=M.readProbes({platform:'darwin',cores:8,load1:1,run}); out(p.ok+':'+p.availMB+':'+p.swapUsedMB)" "true:656:0"

echo "== CLI end to end =="
got="$(MXTK_PARALLEL_PROBE_JSON="{\"platform\":\"linux\",\"meminfo\":$(node -e 'process.stdout.write(JSON.stringify(require("fs").readFileSync(process.argv[1],"utf8")))' "$FX/meminfo.linux.txt"),\"cores\":4,\"load1\":0.1}" node "$SUT" --items 20 --runtime-log "$FX/runtime-licence-trial.txt" --sessions-in-use 1 2>&1)"
if [[ "$got" == "parallel: N=3 ("* ]]; then ok "CLI: real meminfo + real trial log -> N=3 ($got)"; else no "CLI line" "$got"; fi
got="$(MXTK_PARALLEL_PROBE_JSON='{"platform":"win32"}' node "$SUT" --items 20 2>&1)"
if [[ "$got" == "parallel: N=1 ("* ]]; then ok "CLI: no probe -> N=1 on one printed line"; else no "CLI win32" "$got"; fi

echo "SCORE: $pass/$((pass+fail))"
[ "$fail" -eq 0 ]

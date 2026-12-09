#!/usr/bin/env bash
# Run circuito_tb on memory sets with GHDL and print PASS/FAIL per set.
#   ./run_sets.sh                 the course memories and every set in mems/
#   ./run_sets.sh edge tie        only these sets ("course" = the course memories)
# For a set, sim_sources.txt is pointed at mems/<set>/ during the run and restored at the end.
set -uo pipefail
cd "$(dirname "$0")"

SETS=("$@")
if (( ${#SETS[@]} == 0 )); then
    SETS=(course)
    for d in mems/*/; do
        SETS+=("$(basename "$d")")
    done
fi

cp sim_sources.txt build_sim_sources.bak
trap 'mv build_sim_sources.bak sim_sources.txt' EXIT

pass=0
fail=0
for set_name in "${SETS[@]}"; do
    cp build_sim_sources.bak sim_sources.txt
    if [[ "$set_name" != course ]]; then
        if [[ ! -d "mems/$set_name" ]]; then
            echo "no set mems/$set_name (run python3 scripts/gen_extreme.py)" >&2
            exit 1
        fi
        printf 'mems/%s/sim/*.vhd\nmems/%s/WMem1.vhd\nsrc/*.vhd\nsim/circuito_tb.vhd\n' \
            "$set_name" "$set_name" > sim_sources.txt
    fi
    if out="$(./sim.sh circuito_tb 300us --no-wave 2>&1)" && grep -q "circuito_tb PASSED" <<< "$out"; then
        printf 'PASS  %-8s %s\n' "$set_name" "$(grep -o 'latency [0-9]* cycles' <<< "$out")"
        pass=$((pass + 1))
    else
        printf 'FAIL  %-8s\n' "$set_name"
        grep -E "error|failure" <<< "$out" | head -5 | sed 's/^/      /'
        fail=$((fail + 1))
    fi
done
echo "----"
echo "$pass passed, $fail failed"
(( fail == 0 ))

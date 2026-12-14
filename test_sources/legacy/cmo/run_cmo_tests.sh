#!/bin/bash
# Runs all CMO + vector tests over several memory and cache timings.
#
#   test_sources/legacy/cmo/run_cmo_tests.sh [model folder] [GCC prefix]
#
# A run passes if the simulation ends correctly, the memory matches vref and
# the cache requests match the .cmo file (operation, offset from vdata_start).
# Each test ends with a short wait loop so that the last requests can finish.

here=$(cd "$(dirname "$0")" && pwd)
legacy=$here/..
model=$(realpath "${1:-$here/../../../build_model/build}")/verilated_model
gcc=${2:-$HOME/Desktop/vicuna2_benchmarking/toolchain/GCC/multilib/bin/riscv32-unknown-elf}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

symbol() { readelf -s t.elf | awk -v s="$1" '$8 == s {print $2}'; }

[ -x "$model" ] || { echo "Model not found: $model"; exit 1; }
cd "$work" || exit 1
failed=0
for src in "$here"/*.S; do
    name=$(basename "$src" .S)
    "$gcc"-gcc -march=rv32im_zve32x_zicsr_zvl128b_zicbop_zicbom_zicboz -mabi=ilp32 \
        -nostartfiles -nostdlib -Wl,--no-warn-rwx-segments -T"$legacy/bsp/link.ld" \
        "$src" "$legacy/bsp/spill_cache.S" "$legacy/bsp/crt0.S" -o t.elf || exit 1
    "$gcc"-objcopy -O binary t.elf t.bin
    srec_cat t.bin -binary -offset 0 -byte-swap 4 -o t.vmem -vmem
    echo "t.vmem ref $(symbol vref_start) $(symbol vref_end) res $(symbol vdata_start) $(symbol vdata_end) " > prog.txt

    pass=0; fail=0; first=""
    for mem in 1 2 3 5 10; do for rsp in 1 4 20; do for stall in 0 1 7; do
        rm -f ref res log
        CMO_LOG=log CMO_LATENCY=$rsp CMO_STALL=$stall timeout 60 \
            "$model" prog.txt 1 32 4194304 $mem 1 "$name" 128 1 > out.txt 2>&1
        rc=$?
        why=""
        [ $rc = 0 ]                              || why="$why simulation"
        { [ -s ref ] && cmp -s ref res; }        || why="$why memory"
        cmp -s log "$here/$name.cmo"             || why="$why requests"
        if [ -z "$why" ]; then pass=$((pass + 1)); else
            fail=$((fail + 1))
            [ -n "$first" ] || first="(first: memory latency $mem, response $rsp, stall $stall, wrong:$why)"
        fi
    done; done; done
    echo "$name: $pass passed, $fail failed $first"
    [ $fail = 0 ] || failed=1
done
exit $failed

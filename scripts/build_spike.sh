#!/usr/bin/env bash
set -e
source "$(dirname "$0")/env.sh"
cd "$EDA_ROOT"
mkdir -p spike_src && cd spike_src
if [ ! -d riscv-isa-sim ]; then
  curl -L -sS -o isa.zip https://github.com/riscv-software-src/riscv-isa-sim/archive/refs/heads/master.zip
  unzip -q isa.zip && mv riscv-isa-sim-master riscv-isa-sim && rm isa.zip
fi
cd riscv-isa-sim && mkdir -p build && cd build
../configure --prefix="$SPIKE_HOME" 2>&1 | tail -n 15
make -j10 2>&1 | tail -n 15
make install 2>&1 | tail -n 3
"$SPIKE_HOME/bin/spike" --help 2>&1 | head -n 3 || true
echo SPIKE_BUILD_END

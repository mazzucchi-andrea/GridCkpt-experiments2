#!/bin/bash

# SPDX-FileCopyrightText: 2026 Andrea Mazzucchi <andrea.mazzucchi@tutamail.com>
# SPDX-FileCopyrightText: 2026 Francesco Quaglia <francesco.quaglia@uniroma2.it>
#
# SPDX-License-Identifier: GPL-3.0-or-later

run_kick() {
  echo "Running kick experiments..."

  cd InstrumentationCost
  taskset -c 0 ./kick_instr_cost.sh
  cd ..

  cd MemoryBoundness
  taskset -c 0 ./kick_mem_bound.sh
  cd ..

  cd PARSIR
  ./kick_phold.sh
  ./kick_pcs.sh
  cd ..
}

run_instr_cost() {
  echo "Running instr_cost experiments..."
  cd InstrumentationCost
  taskset -c 0 ./instr_cost_exp.sh aligned 1
  rm -rf instr_cost_aligned_1Byte
  mkdir -p instr_cost_aligned_1Byte
  cp -r plots/* instr_cost_aligned_1Byte/
  taskset -c 0 ./instr_cost_exp.sh aligned 8
  rm -rf instr_cost_aligned_8Byte
  mkdir -p instr_cost_aligned_8Byte
  cp -r plots/* instr_cost_aligned_8Byte/
  taskset -c 0 ./instr_cost_exp.sh unaligned 1
  rm -rf instr_cost_unaligned_1Byte
  mkdir -p instr_cost_unaligned_1Byte
  cp -r plots/* instr_cost_unaligned_1Byte/
  taskset -c 0 ./instr_cost_exp.sh unaligned 8
  rm -rf instr_cost_unaligned_8Byte
  mkdir -p instr_cost_unaligned_8Byte
  cp -r plots/* instr_cost_unaligned_8Byte/
  cd ..
  mkdir -p figures
  cp -r InstrumentationCost/instr_cost_aligned_1Byte figures/
  cp -r InstrumentationCost/instr_cost_aligned_8Byte figures/
  cp -r InstrumentationCost/instr_cost_unaligned_1Byte figures/
  cp -r InstrumentationCost/instr_cost_unaligned_8Byte figures/
}

run_mem_bound() {
  echo "Running mem_bound experiments..."
  cd MemoryBoundness
  taskset -c 0 ./mem_bound.sh
  cd ..
  mkdir -p figures
}

run_phold() {
  echo "Running PHOLD experiments..."
  cd PARSIR
  ./phold.sh
  ./figures.sh phold
  cd ..
  mkdir -p figures
}

run_pcs() {
  echo "Running PCS experiments..."
  cd PARSIR
  ./pcs.sh
  ./figures.sh pcs
  cd ..
  mkdir -p figures
}

# --- Figures ---

run_figures() {
  mkdir -p figures
  ./figures.sh
  cd ..
  mv PARSIR/plots/phold/fig6.png figures/fig6.png
  mv PARSIR/plots/pcs/fig7.png figures/fig7.png
}

# --- Remove Artifacts ---

run_clean() {
  echo "Removing all plots and figures produced..."
  rm -rf ./figures

  cd InstrumentationCost
  rm -rf ./plots
  cd MVM_CHUNK
  make clean
  cd ../MVM_GRID_CKPT_OLD
  make clean
  cd ../MVM_GRID_CKPT
  make clean

  cd ../..

  cd MemoryBoundness
  rm -rf ./plots
  cd MVM_CHUNK
  make clean
  cd ../MVM_GRID_CKPT
  make clean

  cd ../..

  cd PARSIR
  rm -rf ./plots
  cd build
  make clean
}

# --- Main ---

if [ $# -eq 0 ]; then
  echo "No argument provided. Running ALL tests..."
  run_instr_cost
  run_mem_bound
  run_phold
  run_pcs
else
  for arg in "$@"
  do
    case "$arg" in
      kick)
        run_kick
      ;;
      mem_bound)
        run_mem_bound
      ;;
      instr_cost)
        run_instr_cost
      ;;
      phold)
        run_phold
      ;;
      pcs)
        run_pcs
      ;;
      figures)
        run_figures
      ;;
      clean)
        run_clean
      ;;
      *)
        echo "Unknown test: $arg"
        echo "Valid options: kick, instr_cost, phold, pcs, figures, clean"
        exit 1
      ;;
    esac
  done
fi

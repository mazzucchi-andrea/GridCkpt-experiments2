set datafile separator comma
set datafile missing "NaN"
set terminal png size 1200,800 font 'Arial,26' noenhanced
set key inside right top
set grid

COL_CKPT            = 1
COL_THREADS         = 2
COL_SPEC_WINDOW     = 3
COL_OBJECTS         = 4
COL_M               = 5
COL_P               = 6
COL_TPUT            = 7
COL_TPUT_DELTA      = 8
COL_RB_SPEC         = 9
COL_RB_SPEC_DELTA   = 10

ckpt_types  = "grid_ckpt grid_ckpt_old chunk_ckpt full_ckpt"

set style data yerrorlines

set style line 1 lw 2 pt 4 ps 3.0  # grid_ckpt
set style line 2 lw 2 pt 6 ps 3.0  # grid_ckpt_old
set style line 3 lw 2 pt 7 ps 3.0  # chunk_ckpt
set style line 4 lw 2 pt 8 ps 3.0  # full_ckpt

set xlabel "Threads"


# ---------- Throughput ----------
set title sprintf("Phold (M = %s, Speculative Window = %s, P_SHIFT = %s)", ARG1, ARG2, ARG3)
set ylabel "Throughput (events/s)"
set output sprintf("plots/phold/throughput_m_%s_spec_window_%s_p_shift_%s_obj1024.png", ARG1, ARG2, ARG3)

plot for [i=1:words(ckpt_types)] 'phold_plot_data.csv' using \
    ((strcol(COL_CKPT) eq word(ckpt_types,i) && column(COL_P) == ARG3) ? column(COL_THREADS)    : 1/0): \
    ((strcol(COL_CKPT) eq word(ckpt_types,i) && column(COL_P) == ARG3) ? column(COL_TPUT)       : 1/0): \
    ((strcol(COL_CKPT) eq word(ckpt_types,i) && column(COL_P) == ARG3) ? column(COL_TPUT_DELTA) : 1/0) \
    with yerrorlines ls i title word(ckpt_types,i)

unset output

# ---------- Rollbacks ----------
set title sprintf("Phold (M = %s, Speculative Window = %s, P_SHIFT = %s)", ARG1, ARG2, ARG3)
set ylabel "Rollbacks per Speculation Window"
set output sprintf("plots/phold/rollbacks_m_%s_spec_window_%s_p_shift_%s_obj1024.png", ARG1, ARG2, ARG3)

plot for [i=1:words(ckpt_types)] 'phold_plot_data.csv' using \
    ((strcol(COL_CKPT) eq word(ckpt_types,i) && column(COL_P) == ARG3) ? column(COL_THREADS)       : 1/0): \
    ((strcol(COL_CKPT) eq word(ckpt_types,i) && column(COL_P) == ARG3) ? column(COL_RB_SPEC)       : 1/0): \
    ((strcol(COL_CKPT) eq word(ckpt_types,i) && column(COL_P) == ARG3) ? column(COL_RB_SPEC_DELTA) : 1/0) \
    with yerrorlines ls i title word(ckpt_types,i)

unset output
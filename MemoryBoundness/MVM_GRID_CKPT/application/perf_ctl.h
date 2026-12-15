#ifndef PERF_CTL_H
#define PERF_CTL_H

/*
 * In-process counters via perf_event_open(2). Works on old kernels/perf
 * (e.g. 4.15). Usage in prog.c:
 *
 *     PERF_ENABLE();
 *     test_checkpoint(...);
 *     PERF_DISABLE();      // prints one CSV line per event on stderr
 *
 * Events come from the PERF_EVENTS env var (set by benchmark). If it is
 * missing, everything is a no-op, so prog still runs standalone.
 * All events are in one group, so they are scheduled/counted together.
 * Counting is user-mode only.
 */

#define _GNU_SOURCE
#include <errno.h>
#include <linux/perf_event.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/syscall.h>
#include <unistd.h>

#define PERF_CTL_MAX 16

struct perf_ctl_def {
    const char* name;
    uint32_t type;
    uint64_t config;
};

/* Raw config = (umask << 8) | event.
 * Values below are for Intel Haswell/Broadwell/Skylake-family cores:
 *   resource_stalls.sb               : event 0xA2, umask 0x08
 *   ld_blocks.store_forward          : event 0x03, umask 0x02
 *   ld_blocks_partial.address_alias  : event 0x07, umask 0x01
 * Check them for your CPU (perf list --details / Intel SDM / `perf stat -vv`
 * shows the raw config perf uses) and adjust if needed. */
static const struct perf_ctl_def perf_ctl_table[] = {
    {"cycles:u", PERF_TYPE_HARDWARE, PERF_COUNT_HW_CPU_CYCLES},
    {"instructions:u", PERF_TYPE_HARDWARE, PERF_COUNT_HW_INSTRUCTIONS},
    {"resource_stalls.sb:u", PERF_TYPE_RAW, 0x08A2},
    {"ld_blocks.store_forward:u", PERF_TYPE_RAW, 0x0203},
    {"ld_blocks_partial.address_alias:u", PERF_TYPE_RAW, 0x0107},
};

static char perf_ctl_names[PERF_CTL_MAX][128];
static int perf_ctl_fds[PERF_CTL_MAX];
static int perf_ctl_n = 0;
static int perf_ctl_opened = 0;

/* The "# ..." line is a diagnostic: benchmark ignores it (no commas), but it
 * shows up when you run prog by hand. */
static inline void perf_ctl_fail(const char* name, const char* why) {
    fprintf(stderr, "# %s: %s\n", name, why);
    fprintf(stderr, "<not supported>,,%s,0,100.00\n", name);
}

static inline void perf_ctl_open(void) {
    if (perf_ctl_opened) {
        return;
    }
    perf_ctl_opened = 1;

    const char* env = getenv("PERF_EVENTS");
    if (!env) {
        return;
    }
    char buf[1024];
    strncpy(buf, env, sizeof(buf) - 1);
    buf[sizeof(buf) - 1] = '\0';

    int leader = -1;
    for (char* tok = strtok(buf, ","); tok && perf_ctl_n < PERF_CTL_MAX;
         tok = strtok(NULL, ",")) {
        const struct perf_ctl_def* def = NULL;
        for (size_t i = 0; i < sizeof(perf_ctl_table) / sizeof(*perf_ctl_table);
             i++) {
            if (strcmp(perf_ctl_table[i].name, tok) == 0) {
                def = &perf_ctl_table[i];
            }
        }
        if (!def) {
            perf_ctl_fail(tok, "unknown event name (not in perf_ctl_table)");
            continue;
        }
        struct perf_event_attr attr;
        memset(&attr, 0, sizeof(attr));
        attr.size = sizeof(attr);
        attr.type = def->type;
        attr.config = def->config;
        attr.read_format = PERF_FORMAT_TOTAL_TIME_ENABLED |
                           PERF_FORMAT_TOTAL_TIME_RUNNING;
        attr.disabled = (leader == -1); /* only the leader starts disabled */
        attr.exclude_kernel = 1;
        attr.exclude_hv = 1;

        int fd = (int)syscall(__NR_perf_event_open, &attr, 0, -1, leader, 0);
        if (fd < 0) {
            char why[160];
            snprintf(why, sizeof(why), "perf_event_open failed: %s (errno %d)",
                     strerror(errno), errno);
            perf_ctl_fail(tok, why);
            continue;
        }
        if (leader == -1) {
            leader = fd;
        }
        strncpy(perf_ctl_names[perf_ctl_n], tok, 127);
        perf_ctl_fds[perf_ctl_n++] = fd;
    }
}

static inline void perf_ctl_enable(void) {
    perf_ctl_open();
    if (perf_ctl_n == 0) {
        return;
    }
    ioctl(perf_ctl_fds[0], PERF_EVENT_IOC_RESET, PERF_IOC_FLAG_GROUP);
    ioctl(perf_ctl_fds[0], PERF_EVENT_IOC_ENABLE, PERF_IOC_FLAG_GROUP);
}

static inline void perf_ctl_disable(void) {
    if (perf_ctl_n == 0) {
        return;
    }
    ioctl(perf_ctl_fds[0], PERF_EVENT_IOC_DISABLE, PERF_IOC_FLAG_GROUP);
    for (int i = 0; i < perf_ctl_n; i++) {
        uint64_t d[3] = {0, 0, 0}; /* value, time_enabled, time_running */
        if (read(perf_ctl_fds[i], d, sizeof(d)) == sizeof(d) &&
            d[1] > 0 && d[2] == d[1]) {
            fprintf(stderr, "%llu,,%s,0,100.00\n", (unsigned long long)d[0],
                    perf_ctl_names[i]);
        } else {
            /* read failed, or the event was not on the PMU for the whole
             * window (multiplexed / not schedulable): discard the run. */
            char why[160];
            snprintf(why, sizeof(why),
                     "not counting the whole window (enabled=%llu running=%llu"
                     " ns): group not schedulable on the PMU",
                     (unsigned long long)d[1], (unsigned long long)d[2]);
            perf_ctl_fail(perf_ctl_names[i], why);
        }
        close(perf_ctl_fds[i]);
    }
    perf_ctl_n = 0;
}

#define PERF_ENABLE() perf_ctl_enable()
#define PERF_DISABLE() perf_ctl_disable()

#endif
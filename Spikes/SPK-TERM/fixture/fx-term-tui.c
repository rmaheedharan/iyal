/*
 * FX-TERM-TUI (spike version, M0-11f / TD-010 / SPK-TERM-01).
 * A small deterministic terminal program for PTY and emulator tests. Plain C, no dependencies,
 * builds with clang on macOS and gcc on Linux:  cc -O2 -o fx-term-tui fx-term-tui.c
 *
 * Modes (one per run):
 *   report             print tty facts: TTY, SID, PGID, TPGID, CTTY (can open /dev/tty), CWD, SIZE, FDS, ENV checks
 *   size               print "SIZE <rows> <cols>" now and again after every SIGWINCH; exits on 'q' or after
 *                      --idle-ms without a signal (default 3000)
 *   tui                alternate screen, draws a frame with the size, redraws on SIGWINCH, prints each key as hex
 *                      in the status line, 'q' leaves the alternate screen and exits 0
 *   checksum           raw mode; reads input until the byte 0x04 (EOT) and prints "SUM <count> <fnv1a64-hex>"
 *   flood <bytes>      writes <bytes> of the fixed pattern (see pattern_byte) to stdout, then exits 0
 *   wait-signal        cooked mode with ISIG; prints READY and waits; exits by the signal the tty sends (Ctrl-C, ...)
 *   grandchildren <n>  forks <n> children that sleep (same process group), prints their pids, then sleeps
 *   edit <file> <text> rewrites <file> in place (truncate, short pause, write): an external writer for AC-TERM-013
 *
 * The output is line based and starts each fact with a fixed tag, so a harness can parse it from raw PTY bytes.
 */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/select.h>
#include <sys/time.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>

static volatile sig_atomic_t g_winch = 0;
static struct termios g_saved;
static int g_raw = 0;

static void on_winch(int sig) { (void)sig; g_winch = 1; }

static void get_size(int *rows, int *cols) {
    struct winsize ws;
    memset(&ws, 0, sizeof ws);
    if (ioctl(STDIN_FILENO, TIOCGWINSZ, &ws) == 0) { *rows = ws.ws_row; *cols = ws.ws_col; }
    else { *rows = -1; *cols = -1; }
}

static void raw_on(void) {
    struct termios t;
    if (tcgetattr(STDIN_FILENO, &g_saved) != 0) return;
    t = g_saved;
    t.c_iflag &= ~(unsigned)(BRKINT | ICRNL | INPCK | ISTRIP | IXON);
    t.c_oflag &= ~(unsigned)(OPOST);
    t.c_cflag |= CS8;
    t.c_lflag &= ~(unsigned)(ECHO | ICANON | IEXTEN | ISIG);
    t.c_cc[VMIN] = 1;
    t.c_cc[VTIME] = 0;
    if (tcsetattr(STDIN_FILENO, TCSAFLUSH, &t) == 0) g_raw = 1;
}

static void raw_off(void) {
    if (g_raw) tcsetattr(STDIN_FILENO, TCSAFLUSH, &g_saved);
    g_raw = 0;
}

static long now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (long)ts.tv_sec * 1000L + ts.tv_nsec / 1000000L;
}

/* Waits up to ms for stdin to be readable. Returns 1 readable, 0 timeout, -1 interrupted. */
static int wait_input(long ms) {
    fd_set r;
    struct timeval tv;
    FD_ZERO(&r);
    FD_SET(STDIN_FILENO, &r);
    tv.tv_sec = ms / 1000;
    tv.tv_usec = (ms % 1000) * 1000;
    int n = select(STDIN_FILENO + 1, &r, NULL, NULL, &tv);
    if (n < 0) return errno == EINTR ? -1 : 0;
    return n > 0;
}

/* Byte i of the flood pattern: printable lines of 64 bytes ending in \n, content depends on the line number. */
unsigned char pattern_byte(uint64_t i) {
    uint64_t col = i % 64;
    if (col == 63) return '\n';
    uint64_t line = i / 64;
    return (unsigned char)('!' + (unsigned)((line * 7 + col) % 94));
}

static int mode_report(void) {
    int rows, cols;
    get_size(&rows, &cols);
    const char *tty = ttyname(STDIN_FILENO);
    int fd = open("/dev/tty", O_RDWR | O_NOCTTY);
    int ctty = fd >= 0;
    if (fd >= 0) close(fd);
    char cwd[4096];
    if (!getcwd(cwd, sizeof cwd)) snprintf(cwd, sizeof cwd, "(error %d)", errno);
    printf("TTY %s\r\n", tty ? tty : "(none)");
    printf("PID %d SID %d PGID %d TPGID %d\r\n", (int)getpid(), (int)getsid(0), (int)getpgrp(),
           (int)tcgetpgrp(STDIN_FILENO));
    printf("CTTY %s\r\n", ctty ? "yes" : "no");
    printf("CWD %s\r\n", cwd);
    printf("SIZE %d %d\r\n", rows, cols);
    /* Open descriptors other than 0, 1, 2 (inherited fd leak check). */
    printf("FDS");
    int extra = 0;
    for (int i = 3; i < 256; i++) {
        if (fcntl(i, F_GETFD) != -1) { printf(" %d", i); extra++; }
    }
    printf(" (extra %d)\r\n", extra);
    /* Signal state the child got from its parent: an ignored SIGPIPE or a blocked mask would leak into user tools. */
    struct sigaction sa;
    sigset_t blocked;
    sigemptyset(&blocked);
    sigprocmask(SIG_BLOCK, NULL, &blocked);
    int nblocked = 0;
    for (int s = 1; s < 32; s++) if (sigismember(&blocked, s) == 1) nblocked++;
    sigaction(SIGPIPE, NULL, &sa);
    int pipe_ign = sa.sa_handler == SIG_IGN;
    sigaction(SIGINT, NULL, &sa);
    int int_ign = sa.sa_handler == SIG_IGN;
    printf("SIG PIPE=%s INT=%s BLOCKED=%d\r\n", pipe_ign ? "ignored" : "default", int_ign ? "ignored" : "default",
           nblocked);
    const char *canary = getenv("IYAL_SPIKE_CANARY");
    printf("ENV TERM=%s CANARY=%s\r\n", getenv("TERM") ? getenv("TERM") : "(unset)", canary ? "PRESENT" : "absent");
    fflush(stdout);
    return 0;
}

static int mode_size(long idle_ms) {
    signal(SIGWINCH, on_winch);
    raw_on();
    int rows, cols;
    get_size(&rows, &cols);
    printf("SIZE %d %d\r\n", rows, cols);
    fflush(stdout);
    long last = now_ms();
    for (;;) {
        if (g_winch) {
            g_winch = 0;
            get_size(&rows, &cols);
            printf("SIZE %d %d\r\n", rows, cols);
            fflush(stdout);
            last = now_ms();
        }
        if (now_ms() - last > idle_ms) break;
        int r = wait_input(50);
        if (r > 0) {
            unsigned char c;
            if (read(STDIN_FILENO, &c, 1) == 1 && c == 'q') break;
        }
    }
    raw_off();
    printf("DONE\r\n");
    fflush(stdout);
    return 0;
}

static void draw(const char *status) {
    int rows, cols;
    get_size(&rows, &cols);
    printf("\x1b[H\x1b[2J");
    for (int r = 1; r <= rows; r++) {
        printf("\x1b[%d;1H", r);
        for (int c = 1; c <= cols; c++) {
            int edge_r = (r == 1 || r == rows), edge_c = (c == 1 || c == cols);
            putchar(edge_r && edge_c ? '+' : edge_r ? '-' : edge_c ? '|' : ' ');
        }
    }
    printf("\x1b[2;3HFX-TERM-TUI %dx%d", rows, cols);
    printf("\x1b[3;3H\x1b[1mbold\x1b[0m \x1b[4munder\x1b[0m \x1b[7mrev\x1b[0m \x1b[38;5;208m256\x1b[0m "
           "\x1b[38;2;10;200;30mtrue\x1b[0m \xe0\xae\x87\xe0\xae\xaf\xe0\xae\xb2\xe0\xaf\x8d \xe4\xb8\xad");
    printf("\x1b[4;3HKEY %s", status);
    printf("\x1b[%d;%dH", rows > 5 ? 5 : 1, 3);
    fflush(stdout);
}

static int mode_tui(void) {
    signal(SIGWINCH, on_winch);
    raw_on();
    printf("\x1b[?1049h\x1b[?2004h");
    char status[256] = "-";
    draw(status);
    for (;;) {
        if (g_winch) { g_winch = 0; draw(status); }
        int r = wait_input(100);
        if (r <= 0) continue;
        unsigned char buf[64];
        ssize_t n = read(STDIN_FILENO, buf, sizeof buf);
        if (n <= 0) break;
        if (n == 1 && buf[0] == 'q') break;
        size_t off = 0;
        for (ssize_t i = 0; i < n && off + 4 < sizeof status; i++) off += (size_t)snprintf(status + off, sizeof status - off, "%02x", buf[i]);
        draw(status);
    }
    printf("\x1b[?2004l\x1b[?1049l");
    raw_off();
    printf("TUI-EXIT\r\n");
    fflush(stdout);
    return 0;
}

static int mode_checksum(void) {
    raw_on();
    printf("READY\r\n");
    fflush(stdout);
    uint64_t h = 1469598103934665603ULL, count = 0;
    unsigned char buf[4096];
    for (;;) {
        ssize_t n = read(STDIN_FILENO, buf, sizeof buf);
        if (n <= 0) break;
        int done = 0;
        for (ssize_t i = 0; i < n; i++) {
            if (buf[i] == 0x04) { done = 1; break; }
            h ^= buf[i];
            h *= 1099511628211ULL;
            count++;
        }
        if (done) break;
    }
    raw_off();
    printf("SUM %llu %016llx\r\n", (unsigned long long)count, (unsigned long long)h);
    fflush(stdout);
    return 0;
}

static int mode_flood(uint64_t total) {
    raw_on(); /* no OPOST: bytes reach the master unchanged */
    unsigned char buf[65536];
    uint64_t i = 0;
    while (i < total) {
        size_t n = 0;
        while (n < sizeof buf && i < total) buf[n++] = pattern_byte(i++);
        size_t w = 0;
        while (w < n) {
            ssize_t k = write(STDOUT_FILENO, buf + w, n - w);
            if (k < 0) { if (errno == EINTR) continue; return 3; }
            w += (size_t)k;
        }
    }
    tcdrain(STDOUT_FILENO);
    raw_off();
    return 0;
}

__attribute__((noreturn)) static int mode_wait_signal(void) {
    printf("READY\r\n");
    fflush(stdout);
    for (;;) pause();
}

__attribute__((noreturn)) static int mode_grandchildren(int n) {
    printf("KIDS");
    for (int i = 0; i < n; i++) {
        pid_t p = fork();
        if (p == 0) { for (;;) pause(); }
        if (p > 0) printf(" %d", (int)p);
    }
    printf("\r\n");
    fflush(stdout);
    for (;;) pause();
}

static int mode_edit(const char *path, const char *text) {
    int fd = open(path, O_WRONLY | O_TRUNC);
    if (fd < 0) { printf("EDIT-ERROR %d\r\n", errno); return 4; }
    usleep(50000); /* leaves a short window with an empty file, as some editors do */
    size_t len = strlen(text);
    if (write(fd, text, len) != (ssize_t)len) { close(fd); return 5; }
    close(fd);
    printf("EDIT-DONE\r\n");
    fflush(stdout);
    return 0;
}

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "usage: fx-term-tui <mode> [args]\n"); return 2; }
    const char *m = argv[1];
    if (!strcmp(m, "report")) return mode_report();
    if (!strcmp(m, "size")) return mode_size(argc > 2 ? atol(argv[2]) : 3000);
    if (!strcmp(m, "tui")) return mode_tui();
    if (!strcmp(m, "checksum")) return mode_checksum();
    if (!strcmp(m, "flood") && argc > 2) return mode_flood(strtoull(argv[2], NULL, 10));
    if (!strcmp(m, "wait-signal")) return mode_wait_signal();
    if (!strcmp(m, "grandchildren") && argc > 2) return mode_grandchildren(atoi(argv[2]));
    if (!strcmp(m, "edit") && argc > 3) return mode_edit(argv[2], argv[3]);
    fprintf(stderr, "unknown mode %s\n", m);
    return 2;
}

/*
 * SPK-TERM-02 probe: libghostty-vt on IYAL's own PTY (spike only, not product code).
 *
 * The PTY side copies the SPK-TERM-01 design (PR #63): openpty, posix_spawn with POSIX_SPAWN_SETSID and
 * POSIX_SPAWN_CLOEXEC_DEFAULT, pty-exec-helper for the controlling terminal, environment from an allow-list.
 * libghostty-vt only receives bytes (ghostty_terminal_vt_write) and gives bytes back (write_pty callback and the
 * key encoder). It never opens a PTY or starts a process.
 *
 *   usage: ghostty-probe <pty-exec-helper> <fx-term-tui> <scratch dir>
 *
 * Output: one line per check, "CHECK <id> PASS|FAIL|INFO <detail>", then "SUMMARY pass=<n> fail=<n>".
 * Exit 0 only if fail == 0.
 */
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <spawn.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#if defined(__APPLE__)
#include <util.h>
#else
#include <pty.h>
#endif

#include <ghostty/vt.h>

extern char **environ;

static int g_pass = 0, g_fail = 0;
static const char *g_helper, *g_fixture, *g_scratch;

static void check(const char *id, bool ok, const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    printf("CHECK %s %s ", id, ok ? "PASS" : "FAIL");
    vprintf(fmt, ap);
    printf("\n");
    va_end(ap);
    fflush(stdout);
    if (ok) g_pass++; else g_fail++;
}

static void info(const char *id, const char *fmt, ...) {
    va_list ap;
    va_start(ap, fmt);
    printf("CHECK %s INFO ", id);
    vprintf(fmt, ap);
    printf("\n");
    va_end(ap);
    fflush(stdout);
}

static double now_s(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec + (double)ts.tv_nsec / 1e9;
}

/* ---------- PTY side (same shape as SPK-TERM-01) ---------- */

typedef struct {
    int master;
    pid_t pid;
} Session;

static void set_size(int fd, uint16_t rows, uint16_t cols) {
    struct winsize ws = {.ws_row = rows, .ws_col = cols, .ws_xpixel = (unsigned short)(cols * 8), .ws_ypixel = (unsigned short)(rows * 16)};
    (void)ioctl(fd, TIOCSWINSZ, &ws);
}

/* argv[0] is the real executable path; argv0 is what the program sees as argv[0]. */
static bool spawn(Session *s, const char *path, const char *const *args, uint16_t rows, uint16_t cols) {
    int master = -1, slave = -1;
    if (openpty(&master, &slave, NULL, NULL, NULL) != 0) return false;
    set_size(slave, rows, cols); /* macOS loses a size set only on the master before the slave opens (SPK-TERM-01) */
    set_size(master, rows, cols);

    char *argv[16];
    int n = 0;
    argv[n++] = (char *)g_helper;
    argv[n++] = (char *)path;
    for (int i = 0; args[i] && n < 15; i++) argv[n++] = (char *)args[i];
    argv[n] = NULL;

    char *envp[] = {"TERM=xterm-256color", "LANG=en_US.UTF-8", "LC_ALL=en_US.UTF-8", "PATH=/usr/bin:/bin:/usr/sbin:/sbin",
                    "HOME=/tmp", "PS1=READY%# ", NULL};

    posix_spawn_file_actions_t fa;
    posix_spawn_file_actions_init(&fa);
    posix_spawn_file_actions_adddup2(&fa, slave, 0);
    posix_spawn_file_actions_adddup2(&fa, slave, 1);
    posix_spawn_file_actions_adddup2(&fa, slave, 2);
    posix_spawnattr_t at;
    posix_spawnattr_init(&at);
    short flags = POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK;
#if defined(POSIX_SPAWN_CLOEXEC_DEFAULT)
    flags |= POSIX_SPAWN_CLOEXEC_DEFAULT;
#endif
    posix_spawnattr_setflags(&at, flags);
    sigset_t all, none;
    sigfillset(&all);
    sigemptyset(&none);
    posix_spawnattr_setsigdefault(&at, &all);
    posix_spawnattr_setsigmask(&at, &none);
    int rc = posix_spawn(&s->pid, g_helper, &fa, &at, argv, envp);
    posix_spawn_file_actions_destroy(&fa);
    posix_spawnattr_destroy(&at);
    close(slave);
    if (rc != 0) { close(master); return false; }
    fcntl(master, F_SETFL, fcntl(master, F_GETFL) | O_NONBLOCK);
    s->master = master;
    return true;
}

static void finish(Session *s) {
    if (s->master >= 0) close(s->master); /* SIGHUP to the session, as in SPK-TERM-01 */
    s->master = -1;
    int st = 0;
    for (int i = 0; i < 50; i++) {
        if (waitpid(s->pid, &st, WNOHANG) == s->pid) return;
        usleep(20000);
    }
    kill(s->pid, SIGKILL);
    waitpid(s->pid, &st, 0);
}

static void write_all(int fd, const uint8_t *p, size_t n) {
    while (n > 0) {
        ssize_t k = write(fd, p, n);
        if (k < 0) {
            if (errno == EINTR || errno == EAGAIN) { usleep(1000); continue; }
            return;
        }
        p += k;
        n -= (size_t)k;
    }
}

/* ---------- libghostty-vt side ---------- */

static void on_write_pty(GhosttyTerminal t, void *ud, const uint8_t *data, size_t len) {
    (void)t;
    int fd = *(int *)ud;
    if (fd >= 0) write_all(fd, data, len); /* replies to queries (DSR, DA, ...) go back to the program */
}

static GhosttyTerminal new_terminal(uint16_t cols, uint16_t rows, int *fdslot) {
    GhosttyTerminal t = NULL;
    if (ghostty_terminal_new(NULL, &t, cols, rows) != GHOSTTY_SUCCESS) return NULL;
    if (fdslot) {
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_USERDATA, fdslot);
        ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_WRITE_PTY, (const void *)on_write_pty);
    }
    return t;
}

/* Plain text of the whole screen (what a VoiceOver text view would be built from). Caller frees with free(). */
static char *screen_text(GhosttyTerminal t) {
    GhosttyFormatter f = NULL;
    if (ghostty_formatter_terminal_new(NULL, &f, t) != GHOSTTY_SUCCESS) return strdup("");
    GhosttyFormatterFormat emit = GHOSTTY_FORMATTER_FORMAT_PLAIN;
    ghostty_formatter_set(f, GHOSTTY_FORMATTER_OPT_EMIT, &emit);
    uint8_t *buf = NULL;
    size_t len = 0;
    char *out;
    if (ghostty_formatter_format_alloc(f, NULL, &buf, &len) == GHOSTTY_SUCCESS && buf) {
        out = malloc(len + 1);
        memcpy(out, buf, len);
        out[len] = 0;
        ghostty_free(NULL, buf, len);
    } else {
        out = strdup("");
    }
    ghostty_formatter_free(f);
    return out;
}

static bool screen_has(GhosttyTerminal t, const char *needle) {
    char *s = screen_text(t);
    bool ok = strstr(s, needle) != NULL;
    free(s);
    return ok;
}

/* Read from the PTY into the terminal until `needle` is on screen or the time is up. */
static bool pump(GhosttyTerminal t, int fd, int timeout_ms, const char *needle) {
    double end = now_s() + timeout_ms / 1000.0;
    uint8_t buf[65536];
    if (needle && screen_has(t, needle)) return true;
    while (now_s() < end) {
        struct pollfd p = {.fd = fd, .events = POLLIN};
        int r = poll(&p, 1, 50);
        if (r > 0) {
            ssize_t n = read(fd, buf, sizeof buf);
            if (n > 0) {
                ghostty_terminal_vt_write(t, buf, (size_t)n);
                if (needle && screen_has(t, needle)) return true;
            } else if (n == 0 || (n < 0 && errno != EAGAIN && errno != EINTR)) {
                break; /* EIO: the child side is closed */
            }
        }
    }
    return needle ? screen_has(t, needle) : true;
}

/* Text of one row of the active area, base codepoints only (enough for ASCII frame checks). */
static void row_text(GhosttyTerminal t, uint16_t y, char *out, size_t cap) {
    uint16_t cols = 0;
    ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_COLS, &cols);
    size_t o = 0;
    for (uint16_t x = 0; x < cols && o + 5 < cap; x++) {
        GhosttyGridRef ref = {0};
        GhosttyPoint pt = {.tag = GHOSTTY_POINT_TAG_ACTIVE, .value = {.coordinate = {.x = x, .y = y}}};
        if (ghostty_terminal_grid_ref(t, pt, &ref) != GHOSTTY_SUCCESS) break;
        GhosttyCell cell;
        if (ghostty_grid_ref_cell(&ref, &cell) != GHOSTTY_SUCCESS) break;
        bool has = false;
        ghostty_cell_get(cell, GHOSTTY_CELL_DATA_HAS_TEXT, &has);
        uint32_t cp = ' ';
        if (has) ghostty_cell_get(cell, GHOSTTY_CELL_DATA_CODEPOINT, &cp);
        out[o++] = (cp < 0x80) ? (char)cp : '?';
    }
    out[o] = 0;
}

static GhosttyTerminalScreen active_screen(GhosttyTerminal t) {
    GhosttyTerminalScreen s = GHOSTTY_TERMINAL_SCREEN_PRIMARY;
    ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_ACTIVE_SCREEN, &s);
    return s;
}

static bool mode_on(GhosttyTerminal t, GhosttyMode m) {
    GhosttyTerminalModeConfig c = {.mode = m, .value = false};
    if (ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_MODE, &c) != GHOSTTY_SUCCESS) return false;
    return c.value;
}

/* Both sides of a resize: our PTY size (TIOCSWINSZ, SIGWINCH to the program) and the emulator grid. */
static void resize_both(GhosttyTerminal t, int fd, uint16_t rows, uint16_t cols) {
    ghostty_terminal_resize(t, cols, rows, 8, 16);
    set_size(fd, rows, cols);
}

/* Encode one key with the encoder synced to the terminal modes and send it to the PTY. */
static size_t send_key(GhosttyTerminal t, int fd, GhosttyKey key, GhosttyMods mods, uint32_t unshifted, const char *utf8,
                       char *hexout, size_t hexcap) {
    GhosttyKeyEncoder enc = NULL;
    GhosttyKeyEvent ev = NULL;
    ghostty_key_encoder_new(NULL, &enc);
    ghostty_key_encoder_set_from_terminal(enc, t);
    ghostty_key_event_new(NULL, &ev);
    ghostty_key_event_set_action(ev, GHOSTTY_KEY_ACTION_PRESS);
    ghostty_key_event_set_key(ev, key);
    ghostty_key_event_set_mods(ev, mods);
    if (unshifted) ghostty_key_event_set_unshifted_codepoint(ev, unshifted);
    if (utf8) {
        GhosttyString s = {.ptr = (const uint8_t *)utf8, .len = strlen(utf8)};
        ghostty_key_event_set_utf8(ev, s);
    }
    uint8_t buf[64];
    size_t w = 0;
    GhosttyResult r = ghostty_key_encoder_encode(enc, ev, buf, sizeof buf, &w);
    if (r != GHOSTTY_SUCCESS) w = 0;
    size_t o = 0;
    for (size_t i = 0; i < w && o + 3 < hexcap; i++) o += (size_t)snprintf(hexout + o, hexcap - o, "%02x", buf[i]);
    hexout[o] = 0;
    if (w) write_all(fd, buf, w);
    ghostty_key_event_free(ev);
    ghostty_key_encoder_free(enc);
    return w;
}

/* ---------- checks ---------- */

static void check_version(void) {
    const char *v = ghostty_version();
    info("G-VERSION", "runtime=%s headers=%d.%d.%d", v ? v : "?", GHOSTTY_VT_VERSION_MAJOR, GHOSTTY_VT_VERSION_MINOR,
         GHOSTTY_VT_VERSION_PATCH);
    check("G-VERSION-MATCH", v && strncmp(v, "1.", 2) == 0, "runtime major version is 1 (ABI-stable line)");
}

/* Tamil, CJK and emoji widths: the cell count the emulator gives each cluster (the renderer must follow it). */
static void check_widths(void) {
    static const struct { const char *name, *utf8; } cases[] = {
        {"tamil-iyal", "\xe0\xae\x87\xe0\xae\xaf\xe0\xae\xb2\xe0\xaf\x8d"},                 /* இயல் */
        {"tamil-ki", "\xe0\xae\x95\xe0\xae\xbf"},                                         /* கி */
        {"tamil-kssa", "\xe0\xae\x95\xe0\xaf\x8d\xe0\xae\xb7"},                           /* க்ஷ */
        {"tamil-sri", "\xe0\xae\xb8\xe0\xaf\x8d\xe0\xae\xb0\xe0\xaf\x80"},               /* ஸ்ரீ */
        {"cjk-zhong", "\xe4\xb8\xad"},                                                    /* 中 */
        {"emoji-vs16", "\xe2\x9d\xa4\xef\xb8\x8f"},                                       /* ❤️ */
    };
    for (int mode2027 = 0; mode2027 <= 1; mode2027++) {
        for (size_t i = 0; i < sizeof cases / sizeof cases[0]; i++) {
            GhosttyTerminal t = new_terminal(40, 3, NULL);
            if (mode2027) {
                const char *on = "\x1b[?2027h";
                ghostty_terminal_vt_write(t, (const uint8_t *)on, strlen(on));
            }
            ghostty_terminal_vt_write(t, (const uint8_t *)cases[i].utf8, strlen(cases[i].utf8));
            uint16_t x = 0;
            ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_CURSOR_X, &x);
            /* The library's own width function, as an IME preedit overlay would use it. */
            uint32_t cps[16];
            size_t ncp = 0;
            const unsigned char *p = (const unsigned char *)cases[i].utf8;
            while (*p && ncp < 16) {
                uint32_t c;
                if (*p < 0x80) c = *p++;
                else if ((*p >> 5) == 6) { c = ((p[0] & 0x1fu) << 6) | (p[1] & 0x3fu); p += 2; }
                else if ((*p >> 4) == 14) { c = ((p[0] & 0x0fu) << 12) | ((p[1] & 0x3fu) << 6) | (p[2] & 0x3fu); p += 3; }
                else { c = ((p[0] & 0x07u) << 18) | ((p[1] & 0x3fu) << 12) | ((p[2] & 0x3fu) << 6) | (p[3] & 0x3fu); p += 4; }
                cps[ncp++] = c;
            }
            size_t total = 0;
            for (size_t k = 0; k < ncp;) {
                uint8_t w = 0;
                size_t used = ghostty_unicode_grapheme_width(cps + k, ncp - k, &w);
                if (used == 0) break;
                k += used;
                total += w;
            }
            char id[64];
            snprintf(id, sizeof id, "G-WIDTH-%s-2027%s", cases[i].name, mode2027 ? "on" : "off");
            if (mode2027) {
                check(id, x == total, "cells=%u grapheme_width_api=%zu codepoints=%zu", x, total, ncp);
            } else {
                info(id, "cells=%u (legacy per-codepoint widths) codepoints=%zu", x, ncp);
            }
            ghostty_terminal_free(t);
        }
    }
}

static void check_tui(void) {
    Session s = {.master = -1};
    int fdslot = -1;
    const char *args[] = {"fx-term-tui", "tui", NULL};
    if (!spawn(&s, g_fixture, args, 24, 80)) { check("G-TUI-SPAWN", false, "spawn failed errno=%d", errno); return; }
    fdslot = s.master;
    GhosttyTerminal t = new_terminal(80, 24, &fdslot);
    bool drawn = pump(t, s.master, 5000, "FX-TERM-TUI 24x80");
    check("G-TUI-DRAW", drawn, "fixture frame drawn at 24x80 on our PTY");
    check("G-TUI-ALTSCREEN", active_screen(t) == GHOSTTY_TERMINAL_SCREEN_ALTERNATE, "alternate screen active (1049)");
    check("G-TUI-BRACKETED-PASTE", mode_on(t, GHOSTTY_MODE_BRACKETED_PASTE), "mode 2004 tracked");
    char row[512];
    row_text(t, 0, row, sizeof row);
    bool top = strlen(row) == 80 && row[0] == '+' && row[79] == '+';
    row_text(t, 23, row, sizeof row);
    bool bottom = strlen(row) == 80 && row[0] == '+' && row[79] == '+';
    check("G-TUI-FRAME", top && bottom, "corners at (0,0),(79,0),(0,23),(79,23)");
    row_text(t, 2, row, sizeof row);
    check("G-TUI-TAMIL-ROW-BORDER", strlen(row) == 80 && row[79] == '|', "right border stays in column 80 on the row with Tamil+CJK: [%s]", row);

    /* Keys: expected bytes for xterm-style encoding with the modes this fixture sets (no DECCKM, no kitty). */
    static const struct { const char *name; GhosttyKey key; GhosttyMods mods; uint32_t unshifted; const char *utf8; const char *hex; } keys[] = {
        {"up", GHOSTTY_KEY_ARROW_UP, 0, 0, NULL, "1b5b41"},
        {"esc", GHOSTTY_KEY_ESCAPE, 0, 0, NULL, "1b"},
        {"ctrl-c", GHOSTTY_KEY_C, GHOSTTY_MODS_CTRL, 'c', NULL, "03"},
        {"f1", GHOSTTY_KEY_F1, 0, 0, NULL, "1b4f50"},
        {"tab", GHOSTTY_KEY_TAB, 0, 0, NULL, "09"},
        {"enter", GHOSTTY_KEY_ENTER, 0, 0, NULL, "0d"},
        {"tamil-text", GHOSTTY_KEY_UNIDENTIFIED, 0, 0, "\xe0\xae\x87", "e0ae87"},
    };
    for (size_t i = 0; i < sizeof keys / sizeof keys[0]; i++) {
        char hex[160], want[200], id[64];
        size_t w = send_key(t, s.master, keys[i].key, keys[i].mods, keys[i].unshifted, keys[i].utf8, hex, sizeof hex);
        /* Trailing space: the status row is padded with spaces, so "KEY 1b " cannot match the older "KEY 1b5b41". Without it
           the Esc check could pass on the previous screen, and Esc and Ctrl-C then reached the fixture in one read. */
        snprintf(want, sizeof want, "KEY %s ", keys[i].hex);
        bool seen = w > 0 && pump(t, s.master, 2000, want);
        snprintf(id, sizeof id, "G-KEY-%s", keys[i].name);
        check(id, seen && strcmp(hex, keys[i].hex) == 0, "encoded=%s expected=%s fixture-saw=%s", hex, keys[i].hex, seen ? "yes" : "no");
    }

    /* Resize: both sides; the program redraws for the new size. */
    resize_both(t, s.master, 30, 100);
    bool r1 = pump(t, s.master, 3000, "FX-TERM-TUI 30x100");
    row_text(t, 29, row, sizeof row);
    check("G-RESIZE-ONE", r1 && strlen(row) == 100 && row[99] == '+', "30x100 redraw, bottom-right corner present");
    double t0 = now_s();
    for (int i = 0; i < 100; i++) {
        resize_both(t, s.master, (uint16_t)(10 + i % 30), (uint16_t)(40 + i % 60));
        pump(t, s.master, 2, NULL);
    }
    resize_both(t, s.master, 20, 60);
    bool r2 = pump(t, s.master, 3000, "FX-TERM-TUI 20x60");
    row_text(t, 19, row, sizeof row);
    uint16_t cols = 0, rows = 0;
    ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_COLS, &cols);
    ghostty_terminal_get(t, GHOSTTY_TERMINAL_DATA_ROWS, &rows);
    check("G-RESIZE-STORM", r2 && cols == 60 && rows == 20 && strlen(row) == 60 && row[59] == '+',
          "100 resizes then 20x60: grid %ux%u, final frame correct, %.0f ms", cols, rows, (now_s() - t0) * 1000);

    /* Render state: everything a native renderer needs for one frame. */
    GhosttyRenderState rs = NULL;
    ghostty_render_state_new(NULL, &rs);
    double u0 = now_s();
    GhosttyResult ur = ghostty_render_state_update(rs, t);
    double u1 = now_s();
    GhosttyRenderStateRowIterator it = NULL;
    ghostty_render_state_row_iterator_new(NULL, &it);
    ghostty_render_state_get(rs, GHOSTTY_RENDER_STATE_DATA_ROW_ITERATOR, &it);
    int nrows = 0, ncells = 0;
    while (ghostty_render_state_row_iterator_next(it)) {
        GhosttyRenderStateRowCells cells = NULL;
        ghostty_render_state_row_cells_new(NULL, &cells);
        ghostty_render_state_row_get(it, GHOSTTY_RENDER_STATE_ROW_DATA_CELLS, &cells);
        while (ghostty_render_state_row_cells_next(cells)) ncells++;
        ghostty_render_state_row_cells_free(cells);
        nrows++;
    }
    ghostty_render_state_row_iterator_free(it);
    ghostty_render_state_free(rs);
    check("G-RENDER-STATE", ur == GHOSTTY_SUCCESS && nrows == 20 && ncells == 20 * 60,
          "rows=%d cells=%d update=%.3f ms", nrows, ncells, (u1 - u0) * 1000);

    /* Leave the TUI: primary screen comes back, text is readable for VoiceOver. */
    write_all(s.master, (const uint8_t *)"q", 1);
    bool ex = pump(t, s.master, 3000, "TUI-EXIT");
    check("G-TUI-EXIT", ex && active_screen(t) == GHOSTTY_TERMINAL_SCREEN_PRIMARY, "primary screen restored");
    char *txt = screen_text(t);
    check("G-A11Y-TEXT", strstr(txt, "TUI-EXIT") != NULL, "plain text of screen available (%zu bytes)", strlen(txt));
    free(txt);
    ghostty_terminal_free(t);
    finish(&s);
}

static void check_zsh_tamil(void) {
    Session s = {.master = -1};
    int fdslot = -1;
    const char *args[] = {"-zsh", "-f", "-i", NULL};
    if (!spawn(&s, "/bin/zsh", args, 24, 80)) { check("G-ZSH-SPAWN", false, "spawn failed"); return; }
    fdslot = s.master;
    GhosttyTerminal t = new_terminal(80, 24, &fdslot);
    bool prompt = pump(t, s.master, 8000, "READY");
    check("G-ZSH-PROMPT", prompt, "interactive zsh prompt drawn (input sent only after the first prompt)");
    const char *cmd = "echo \"OUT:\xe0\xae\x87\xe0\xae\xaf\xe0\xae\xb2\xe0\xaf\x8d:END\"\r";
    write_all(s.master, (const uint8_t *)cmd, strlen(cmd));
    bool out = pump(t, s.master, 5000, "OUT:\xe0\xae\x87\xe0\xae\xaf\xe0\xae\xb2\xe0\xaf\x8d:END");
    check("G-ZSH-TAMIL-ROUNDTRIP", out, "Tamil typed into zsh comes back as the same text on screen");
    const char *dsr = "printf '\\033[6n'; read -rs -t 2 -d R REPLY; echo \"DSR:${REPLY#*\\[}\"\r";
    write_all(s.master, (const uint8_t *)dsr, strlen(dsr));
    bool d = pump(t, s.master, 5000, "DSR:");
    check("G-QUERY-REPLY", d && !screen_has(t, "DSR:\n"), "cursor position query answered through write_pty callback");
    write_all(s.master, (const uint8_t *)"exit\r", 5);
    pump(t, s.master, 1000, NULL);
    ghostty_terminal_free(t);
    finish(&s);
}

static void check_less(void) {
    char path[1024];
    snprintf(path, sizeof path, "%s/lines.txt", g_scratch);
    FILE *f = fopen(path, "w");
    if (!f) { check("G-LESS", false, "scratch file"); return; }
    for (int i = 1; i <= 300; i++) fprintf(f, "line %03d \xe0\xae\x87\xe0\xae\xaf\xe0\xae\xb2\xe0\xaf\x8d\n", i);
    fclose(f);
    Session s = {.master = -1};
    int fdslot = -1;
    const char *args[] = {"less", path, NULL};
    if (!spawn(&s, "/usr/bin/less", args, 24, 80)) { check("G-LESS-SPAWN", false, "spawn failed"); return; }
    fdslot = s.master;
    GhosttyTerminal t = new_terminal(80, 24, &fdslot);
    bool first = pump(t, s.master, 5000, "line 001");
    check("G-LESS-OPEN", first && active_screen(t) == GHOSTTY_TERMINAL_SCREEN_ALTERNATE, "less draws on the alternate screen");
    char hex[64];
    send_key(t, s.master, GHOSTTY_KEY_SPACE, 0, ' ', " ", hex, sizeof hex);
    bool paged = pump(t, s.master, 3000, "line 030");
    check("G-LESS-PAGE", paged, "Space pages down");
    send_key(t, s.master, GHOSTTY_KEY_Q, 0, 'q', "q", hex, sizeof hex);
    pump(t, s.master, 2000, NULL);
    check("G-LESS-QUIT", active_screen(t) == GHOSTTY_TERMINAL_SCREEN_PRIMARY, "q leaves less, primary screen back");
    ghostty_terminal_free(t);
    finish(&s);
}

static void check_flood(void) {
    const uint64_t bytes = 64ull << 20;
    char nbuf[32];
    snprintf(nbuf, sizeof nbuf, "%llu", (unsigned long long)bytes);
    Session s = {.master = -1};
    int fdslot = -1;
    const char *args[] = {"fx-term-tui", "flood", nbuf, NULL};
    if (!spawn(&s, g_fixture, args, 24, 80)) { check("G-FLOOD-SPAWN", false, "spawn failed"); return; }
    fdslot = s.master;
    GhosttyTerminal t = new_terminal(80, 24, &fdslot);
    size_t lim = 10u << 20;
    ghostty_terminal_set(t, GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES, &lim);
    uint8_t buf[65536];
    uint64_t got = 0;
    double t0 = now_s(), parse = 0;
    while (now_s() - t0 < 60) {
        struct pollfd p = {.fd = s.master, .events = POLLIN};
        if (poll(&p, 1, 200) <= 0) { if (got >= bytes) break; continue; }
        ssize_t n = read(s.master, buf, sizeof buf);
        if (n > 0) {
            double a = now_s();
            ghostty_terminal_vt_write(t, buf, (size_t)n);
            parse += now_s() - a;
            got += (uint64_t)n;
        } else if (n == 0 || (errno != EAGAIN && errno != EINTR)) {
            break;
        }
    }
    double el = now_s() - t0;
    check("G-FLOOD", got == bytes, "%llu MiB through PTY+emulator in %.2f s = %.1f MiB/s end to end; emulator alone %.1f MiB/s; scrollback limit 10 MiB set",
          (unsigned long long)(got >> 20), el, (double)got / 1048576.0 / el, parse > 0 ? (double)got / 1048576.0 / parse : 0.0);
    ghostty_terminal_free(t);
    finish(&s);
}

/* Emulator throughput on typical coloured text (no PTY), for comparison with the PTY numbers of SPK-TERM-01. */
static void check_parse_speed(void) {
    const size_t total = 64u << 20;
    const char *line = "\x1b[1;34mdrwxr-xr-x\x1b[0m  12 user  staff   384 Dec 20 09:00 \x1b[32mSources\x1b[0m \xe0\xae\x87\xe0\xae\xaf\xe0\xae\xb2\xe0\xaf\x8d\r\n";
    size_t ll = strlen(line);
    uint8_t *buf = malloc(1u << 20);
    size_t bl = 0;
    while (bl + ll < (1u << 20)) { memcpy(buf + bl, line, ll); bl += ll; }
    GhosttyTerminal t = new_terminal(120, 40, NULL);
    double t0 = now_s();
    size_t done = 0;
    while (done < total) { ghostty_terminal_vt_write(t, buf, bl); done += bl; }
    double el = now_s() - t0;
    info("G-PARSE-SPEED", "%.1f MiB/s on coloured ls-style text with Tamil (120x40, default scrollback)", (double)done / 1048576.0 / el);
    ghostty_terminal_free(t);
    free(buf);
}

int main(int argc, char **argv) {
    if (argc < 4) { fprintf(stderr, "usage: ghostty-probe <pty-exec-helper> <fx-term-tui> <scratch dir>\n"); return 2; }
    g_helper = argv[1];
    g_fixture = argv[2];
    g_scratch = argv[3];
    signal(SIGPIPE, SIG_IGN);
    check_version();
    check_widths();
    check_tui();
    check_zsh_tamil();
    check_less();
    check_flood();
    check_parse_speed();
    printf("SUMMARY pass=%d fail=%d\n", g_pass, g_fail);
    return g_fail == 0 ? 0 : 1;
}

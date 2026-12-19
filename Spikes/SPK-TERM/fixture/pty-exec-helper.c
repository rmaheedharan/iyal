/*
 * pty-exec-helper (spike, M0-11f / TD-010 / SPK-TERM-01).
 * posix_spawn with POSIX_SPAWN_SETSID makes the child a session leader, but on macOS it does not give it a
 * controlling terminal (measured: TPGID -1, no Ctrl-C, no SIGWINCH, no job control). This helper is the M0-04
 * fallback: it is the program posix_spawn starts. It runs in its own process (no fork-in-a-threaded-process issue),
 * makes stdin (the PTY slave) its controlling terminal, puts itself in the foreground, then execs the real program.
 *   usage: pty-exec-helper <executable path> <argv0> [args...]
 * Exit 126 if TIOCSCTTY fails, 127 if exec fails (both print one line to stderr, which is the PTY).
 */
#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <termios.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc < 3) { fprintf(stderr, "pty-exec-helper: usage: pty-exec-helper <path> <argv0> [args...]\n"); return 2; }
    if (getsid(0) != getpid()) (void)setsid(); /* posix_spawn normally did this already */
    if (ioctl(STDIN_FILENO, TIOCSCTTY, 0) != 0) {
        fprintf(stderr, "pty-exec-helper: TIOCSCTTY failed: %s\n", strerror(errno));
        return 126;
    }
    (void)tcsetpgrp(STDIN_FILENO, getpgrp());
    execv(argv[1], argv + 2);
    fprintf(stderr, "pty-exec-helper: exec %s failed: %s\n", argv[1], strerror(errno));
    return 127;
}

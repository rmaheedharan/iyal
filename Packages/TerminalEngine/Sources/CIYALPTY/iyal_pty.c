// CORE-T2 PTY start. See include/iyal_pty.h for why this part is C.
#if !defined(__APPLE__)
#define _GNU_SOURCE
#endif
#include "iyal_pty.h"

#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>
#if defined(__APPLE__)
#include <libproc.h>
#include <sys/proc_info.h>
#include <util.h>
#else
#include <pty.h>
#endif

typedef struct {
    int stage;
    int err;
} child_report;

/* Child side only: async-signal-safe calls (write, _exit). */
static void child_report_write(int fd, int stage, int err) {
    child_report r = {stage, err};
    const char *p = (const char *)&r;
    size_t left = sizeof r;
    while (left > 0) {
        ssize_t k = write(fd, p, left);
        if (k < 0) {
            if (errno == EINTR) continue;
            return;
        }
        p += k;
        left -= (size_t)k;
    }
}

static void child_fail(int fd, int stage) {
    child_report_write(fd, stage, errno);
    _exit(127);
}

static void set_cloexec(int fd) {
    int flags = fcntl(fd, F_GETFD);
    if (flags >= 0) (void)fcntl(fd, F_SETFD, flags | FD_CLOEXEC);
}

iyal_pty_spawn_result iyal_pty_spawn(const char *path, char *const argv[], char *const envp[], const char *cwd,
                                     uint16_t rows, uint16_t cols) {
    iyal_pty_spawn_result out = {-1, -1, 0, 0, 0, 0};
    int master = -1, slave = -1;
    struct winsize ws;
    memset(&ws, 0, sizeof ws);
    ws.ws_row = rows;
    ws.ws_col = cols;
    if (openpty(&master, &slave, NULL, NULL, &ws) != 0) {
        out.fatal_stage = IYAL_PTY_STAGE_OPENPTY;
        out.fatal_errno = errno;
        return out;
    }
    set_cloexec(master);
    set_cloexec(slave);
    /* macOS loses a size set only on the master before the slave is open (SPK-TERM-01): set it on both. */
    (void)ioctl(slave, TIOCSWINSZ, &ws);
    (void)ioctl(master, TIOCSWINSZ, &ws);
    /* UTF-8 aware line editing (erase removes a whole UTF-8 character in canonical mode). */
    struct termios t;
    if (tcgetattr(slave, &t) == 0) {
#if defined(IUTF8)
        t.c_iflag |= IUTF8;
#endif
        (void)tcsetattr(slave, TCSANOW, &t);
    }

    int pipefd[2];
    if (pipe(pipefd) != 0) {
        out.fatal_stage = IYAL_PTY_STAGE_PIPE;
        out.fatal_errno = errno;
        close(master);
        close(slave);
        return out;
    }
    set_cloexec(pipefd[0]);
    set_cloexec(pipefd[1]);

    /* Highest descriptor number to close in the child, read before fork (getrlimit is not async-signal-safe). */
    int max_fd = 256;
    struct rlimit rl;
    if (getrlimit(RLIMIT_NOFILE, &rl) == 0) {
        max_fd = (rl.rlim_cur == RLIM_INFINITY || rl.rlim_cur > 65536) ? 65536 : (int)rl.rlim_cur;
    }

    /* Block every signal across fork, so the child runs no app signal handler before it resets them. */
    sigset_t all, old;
    sigfillset(&all);
    pthread_sigmask(SIG_SETMASK, &all, &old);

    pid_t pid = fork();
    if (pid == 0) {
        /* ---- child: async-signal-safe calls only, until execve ---- */
        int report = pipefd[1];
        for (int sig = 1; sig < NSIG; sig++) {
            struct sigaction sa;
            memset(&sa, 0, sizeof sa);
            sa.sa_handler = SIG_DFL;
            (void)sigaction(sig, &sa, NULL); /* fails for SIGKILL/SIGSTOP; that is fine */
        }
        if (setsid() < 0) child_fail(report, IYAL_PTY_STAGE_SETSID);
        if (ioctl(slave, TIOCSCTTY, 0) != 0) child_report_write(report, IYAL_PTY_STAGE_CTTY, errno);
        if (dup2(slave, 0) < 0 || dup2(slave, 1) < 0 || dup2(slave, 2) < 0) child_fail(report, IYAL_PTY_STAGE_DUP);
        (void)tcsetpgrp(0, getpid());
        /* Close every other descriptor (the app's files, sockets, the master), except the report pipe, which is
           close-on-exec and so closes itself at execve. */
        for (int fd = 3; fd < max_fd; fd++) {
            if (fd != report) (void)close(fd);
        }
        if (cwd && chdir(cwd) != 0) child_fail(report, IYAL_PTY_STAGE_CHDIR);
        sigset_t none;
        sigemptyset(&none);
        (void)sigprocmask(SIG_SETMASK, &none, NULL);
        execve(path, argv, envp);
        child_fail(report, IYAL_PTY_STAGE_EXEC);
    }

    int fork_errno = errno;
    pthread_sigmask(SIG_SETMASK, &old, NULL);
    close(slave);
    close(pipefd[1]);
    if (pid < 0) {
        close(pipefd[0]);
        close(master);
        out.fatal_stage = IYAL_PTY_STAGE_FORK;
        out.fatal_errno = fork_errno;
        return out;
    }

    /* Read child reports until EOF (execve closed the pipe) or a fatal report. */
    for (;;) {
        child_report r;
        ssize_t n = read(pipefd[0], &r, sizeof r);
        if (n < 0 && errno == EINTR) continue;
        if (n != (ssize_t)sizeof r) break; /* EOF: exec succeeded */
        if (r.stage >= IYAL_PTY_STAGE_FATAL) {
            out.fatal_stage = r.stage;
            out.fatal_errno = r.err;
            break;
        }
        out.warning_stage = r.stage;
        out.warning_errno = r.err;
    }
    close(pipefd[0]);

    if (out.fatal_stage != 0) {
        int st = 0;
        while (waitpid(pid, &st, 0) < 0 && errno == EINTR) {}
        close(master);
        return out;
    }
    int fl = fcntl(master, F_GETFL);
    if (fl >= 0) (void)fcntl(master, F_SETFL, fl | O_NONBLOCK);
    out.master = master;
    out.pid = pid;
    return out;
}

int iyal_pty_set_size(int master, uint16_t rows, uint16_t cols) {
    struct winsize ws;
    memset(&ws, 0, sizeof ws);
    ws.ws_row = rows;
    ws.ws_col = cols;
    return ioctl(master, TIOCSWINSZ, &ws) == 0 ? 0 : errno;
}

pid_t iyal_pty_foreground_pgrp(int master) { return tcgetpgrp(master); }

int iyal_pty_process_name(pid_t pid, char *buf, int cap) {
    if (cap <= 0) return 0;
    buf[0] = 0;
#if defined(__APPLE__)
    int n = proc_name(pid, buf, (uint32_t)cap);
    return n > 0 ? n : 0;
#else
    char p[64];
    snprintf(p, sizeof p, "/proc/%d/comm", (int)pid);
    int fd = open(p, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return 0;
    ssize_t n = read(fd, buf, (size_t)cap - 1);
    close(fd);
    if (n <= 0) return 0;
    if (buf[n - 1] == '\n') n--;
    buf[n] = 0;
    return (int)n;
#endif
}

int iyal_pty_process_cwd(pid_t pid, char *buf, int cap) {
    if (cap <= 0) return 0;
    buf[0] = 0;
#if defined(__APPLE__)
    struct proc_vnodepathinfo info;
    int n = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, sizeof info);
    if (n != (int)sizeof info) return 0;
    size_t len = strnlen(info.pvi_cdir.vip_path, sizeof info.pvi_cdir.vip_path);
    if (len == 0 || len >= (size_t)cap) return 0;
    memcpy(buf, info.pvi_cdir.vip_path, len);
    buf[len] = 0;
    return (int)len;
#else
    char p[64];
    snprintf(p, sizeof p, "/proc/%d/cwd", (int)pid);
    ssize_t n = readlink(p, buf, (size_t)cap - 1);
    if (n <= 0) return 0;
    buf[n] = 0;
    return (int)n;
#endif
}

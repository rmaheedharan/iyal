// CORE-T2 PTY start (FR-TERM-001..003, AC-TERM-001). Small C part of the terminal PTY service.
// Why C: the code between fork() and execve() must only make async-signal-safe system calls. Swift code there
// could take a lock or allocate, which is unsafe in a child of a multi-threaded process.
// SPK-TERM-01 (PR #63) used posix_spawn plus a separate pty-exec-helper executable for the controlling terminal.
// The app has no helper target, so the same steps (setsid, TIOCSCTTY, dup2, close every other descriptor,
// default signals, empty mask, chdir, execve) run here in the forked child instead.
#ifndef IYAL_PTY_H
#define IYAL_PTY_H

#include <stdint.h>
#include <sys/types.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Child start stages written to the error pipe. A stage below IYAL_PTY_STAGE_FATAL is only a warning.
enum {
    IYAL_PTY_STAGE_NONE = 0,
    IYAL_PTY_STAGE_CTTY = 1,      ///< warning: TIOCSCTTY failed (for example in the App Sandbox); the shell still runs
    IYAL_PTY_STAGE_FATAL = 10,
    IYAL_PTY_STAGE_SETSID = 10,
    IYAL_PTY_STAGE_DUP = 11,
    IYAL_PTY_STAGE_CHDIR = 12,    ///< the working folder is missing or not allowed (UXC-TERM-01 S07)
    IYAL_PTY_STAGE_EXEC = 13,     ///< execve failed: shell not found, not executable or not allowed (S06)
    IYAL_PTY_STAGE_OPENPTY = 20,  ///< parent side: openpty failed
    IYAL_PTY_STAGE_PIPE = 21,     ///< parent side: error pipe failed
    IYAL_PTY_STAGE_FORK = 22,     ///< parent side: fork failed
};

typedef struct {
    int master;            ///< PTY master (close-on-exec, non-blocking), or -1
    pid_t pid;             ///< child pid, or -1
    int fatal_stage;       ///< 0 when the program started, else one of the fatal stages
    int fatal_errno;       ///< errno for fatal_stage
    int warning_stage;     ///< IYAL_PTY_STAGE_CTTY or 0
    int warning_errno;
} iyal_pty_spawn_result;

/// Opens a PTY of rows x cols, forks, and runs `path` with `argv` and `envp` (both NULL-terminated, built by the
/// caller before the call) in `cwd`, with the slave as stdin/stdout/stderr and controlling terminal.
/// Blocks only until the child has exec'd or failed (a close-on-exec pipe tells which).
/// On a fatal child error the child is reaped here and pid is -1.
iyal_pty_spawn_result iyal_pty_spawn(const char *path, char *const argv[], char *const envp[], const char *cwd,
                                     uint16_t rows, uint16_t cols);

/// Sets the window size on the master (the kernel sends SIGWINCH to the foreground group). 0 or errno.
int iyal_pty_set_size(int master, uint16_t rows, uint16_t cols);

/// Foreground process group of the terminal, or -1.
pid_t iyal_pty_foreground_pgrp(int master);

/// Short name of a process (proc_name on macOS, /proc/<pid>/comm on Linux) into buf. Returns length or 0.
int iyal_pty_process_name(pid_t pid, char *buf, int cap);

/// Current working folder of a process into buf (proc_pidinfo on macOS, /proc/<pid>/cwd on Linux). Length or 0.
int iyal_pty_process_cwd(pid_t pid, char *buf, int cap);

/// The descriptor number (exclusive) up to which the child closes descriptors: the soft limit (at most 65536, 256
/// if it is unknown), raised to cover the highest open descriptor plus 64 spare. Pure, so a test can check it
/// without opening 65536 descriptors.
int iyal_pty_close_bound(int have_limit, int unlimited, unsigned long long soft_limit, int highest);

#ifdef __cplusplus
}
#endif

#endif

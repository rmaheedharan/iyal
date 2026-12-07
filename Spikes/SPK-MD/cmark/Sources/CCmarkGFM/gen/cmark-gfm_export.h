/* IYAL-authored replacement for the CMake-generated export header (not upstream). */
#ifndef CMARK_GFM_EXPORT_H
#define CMARK_GFM_EXPORT_H
/* Hidden: upstream cmark_* symbols must not be exported from the final product (one cmark per process; see
   VENDOR.md "One cmark per process"). Only the iyal_cmark_* shim functions are visible to Swift. */
#define CMARK_GFM_EXPORT __attribute__((visibility("hidden")))
#define CMARK_GFM_NO_EXPORT __attribute__((visibility("hidden")))
/* Upstream declares most internal functions without an export macro. Every upstream translation unit includes this
   header through cmark-gfm.h, so the pragma makes all later definitions hidden too (SwiftPM here forbids -fvisibility
   flags: no unsafeFlags). The iyal_cmark_* shim marks its API visible explicitly. */
/* The C library headers must be seen BEFORE the pragma, or libc functions would be declared hidden and fail to link. */
#include <assert.h>
#include <ctype.h>
#include <limits.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#pragma GCC visibility push(hidden)
#endif

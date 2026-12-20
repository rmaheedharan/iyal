// Thin C shim over upstream cmark-gfm. Swift sees only this header.
#ifndef IYAL_CMARK_H
#define IYAL_CMARK_H
#include <stddef.h>
#include <stdint.h>

#define IYAL_CMARK_API __attribute__((visibility("default")))

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    const char *type;      // static string owned by cmark (e.g. "paragraph", "table")
    int32_t start_line;    // 1-based
    int32_t start_column;  // 1-based, byte column
    int32_t end_line;
    int32_t end_column;
    int32_t depth;         // document = 0
    int64_t literal_offset; // inline text/code nodes (include_inlines only): offset into the literals pool, else -1
    int32_t literal_length; // length in bytes of that literal (cmark's decoded text; NUL already replaced by U+FFFD)
} iyal_cmark_node;

// Status codes.
enum {
    IYAL_CMARK_OK = 0,
    IYAL_CMARK_INPUT_TOO_LARGE = 1,
    IYAL_CMARK_TOO_DEEP = 2,
    // 3 is reserved: a pre-parse node budget was proposed and rejected by the owner (PARSER-MEM-001).
    IYAL_CMARK_INTERNAL = 4,
};

// Hard limits, enforced by the shim.
#define IYAL_CMARK_MAX_INPUT_BYTES 2097152
#define IYAL_CMARK_MAX_DEPTH 128

// Registers the GFM core extensions exactly once, under a mutex. Safe from any thread.
IYAL_CMARK_API void iyal_cmark_ensure_registered(void);

// Parses `len` bytes of UTF-8 once and returns every node in document order (block nodes; inline
// nodes only when `include_inlines` is nonzero) in a buffer allocated by the shim. The caller must
// release it with iyal_cmark_free_nodes (also valid for NULL). `*count` is the number of nodes,
// `*max_depth` the deepest node depth. `*literals` (free with iyal_cmark_free_literals) holds the copied
// literals of inline text and code nodes when include_inlines is nonzero (NULL otherwise). On any status other than IYAL_CMARK_OK, `*out` is NULL.
// (Earlier spike versions took a caller buffer and re-parsed when it was too small, which doubled
// the time of node-dense inputs; measured on Linux, see REPORT in SPK-MD-05.)
IYAL_CMARK_API int iyal_cmark_parse(const char *utf8, size_t len, int include_inlines,
                     iyal_cmark_node **out, size_t *count, int32_t *max_depth,
                     char **literals, size_t *literals_len);
IYAL_CMARK_API void iyal_cmark_free_nodes(iyal_cmark_node *nodes);
IYAL_CMARK_API void iyal_cmark_free_literals(char *literals);

#ifdef __cplusplus
}
#endif
#endif

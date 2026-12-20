#include "iyal_cmark.h"
#include <pthread.h>
#include <stdlib.h>
#include <string.h>
#include "cmark-gfm.h"
#include "cmark-gfm-extension_api.h"
#include "cmark-gfm-core-extensions.h"

static pthread_mutex_t g_reg_lock = PTHREAD_MUTEX_INITIALIZER;
// Upstream keeps global mutable tables (SPECIAL_CHARS/SKIP_CHARS in inlines.c) that parser
// attach/finish/free change. Two parsers with extensions at once corrupt each other (measured:
// strikethrough and autolink inline nodes randomly missing). All parses are serialized.
static pthread_mutex_t g_parse_lock = PTHREAD_MUTEX_INITIALIZER;
static int g_registered = 0;

void iyal_cmark_ensure_registered(void) {
    pthread_mutex_lock(&g_reg_lock);
    if (!g_registered) {
        cmark_gfm_core_extensions_ensure_registered();
        g_registered = 1;
    }
    pthread_mutex_unlock(&g_reg_lock);
}

// Mirrors upstream iterator.c S_is_leaf (leaf nodes produce only an ENTER event).
static int is_leaf(cmark_node *n) {
    switch (cmark_node_get_type(n)) {
    case CMARK_NODE_HTML_BLOCK: case CMARK_NODE_THEMATIC_BREAK: case CMARK_NODE_CODE_BLOCK:
    case CMARK_NODE_TEXT: case CMARK_NODE_SOFTBREAK: case CMARK_NODE_LINEBREAK:
    case CMARK_NODE_CODE: case CMARK_NODE_HTML_INLINE:
        return 1;
    default:
        return 0;
    }
}

// Upstream cmark_node_get_type_string returns "<unknown>" for footnote nodes; name them here.
static const char *type_name(cmark_node *n) {
    switch (cmark_node_get_type(n)) {
    case CMARK_NODE_FOOTNOTE_DEFINITION: return "footnote_definition";
    case CMARK_NODE_FOOTNOTE_REFERENCE: return "footnote_reference";
    default: return cmark_node_get_type_string(n);
    }
}

static const char *const kExtensions[] = {"table", "strikethrough", "autolink", "tasklist"};

// There is deliberately NO pre-parse depth or node-count early-out (SPK-MD-05 reviews: Vignesh 3, Yazhini 5;
// owner decision PARSER-MEM-001: no node or memory limit, always use the full parser). The only guards are the
// 2 MiB input cap and the post-parse depth check, which sees the real depth of the real tree.

void iyal_cmark_free_nodes(iyal_cmark_node *nodes) { free(nodes); }
void iyal_cmark_free_literals(char *literals) { free(literals); }

int iyal_cmark_parse(const char *utf8, size_t len, int include_inlines,
                     iyal_cmark_node **out_nodes, size_t *count, int32_t *max_depth,
                     char **out_literals, size_t *literals_len) {
    *out_nodes = NULL;
    *count = 0;
    *max_depth = 0;
    *out_literals = NULL;
    *literals_len = 0;
    if (len > IYAL_CMARK_MAX_INPUT_BYTES) return IYAL_CMARK_INPUT_TOO_LARGE;
    iyal_cmark_ensure_registered();

    pthread_mutex_lock(&g_parse_lock);
    cmark_parser *parser = cmark_parser_new(CMARK_OPT_FOOTNOTES | CMARK_OPT_SOURCEPOS);
    if (!parser) { pthread_mutex_unlock(&g_parse_lock); return IYAL_CMARK_INTERNAL; }
    for (size_t i = 0; i < sizeof(kExtensions) / sizeof(kExtensions[0]); i++) {
        cmark_syntax_extension *ext = cmark_find_syntax_extension(kExtensions[i]);
        if (!ext || !cmark_parser_attach_syntax_extension(parser, ext)) {
            cmark_parser_free(parser);
            pthread_mutex_unlock(&g_parse_lock);
            return IYAL_CMARK_INTERNAL;
        }
    }
    cmark_parser_feed(parser, utf8, len);
    cmark_node *doc = cmark_parser_finish(parser);
    cmark_parser_free(parser);
    pthread_mutex_unlock(&g_parse_lock);
    /* Lock scope (M1-17 review V-N1, Y-3): only the parser calls above (new, attach, feed, finish, free) touch
     * upstream global tables, so only they run under g_parse_lock. The walk below and cmark_node_free(doc) use
     * this document's own nodes and the extensions' per-node data only. Any new call that reads or writes global
     * state (registry, extension lists, an extension with its own globals) must go inside the lock. */
    if (!doc) return IYAL_CMARK_INTERNAL;

    int status = IYAL_CMARK_OK;
    size_t capacity = 64;
    iyal_cmark_node *out = malloc(capacity * sizeof(iyal_cmark_node));
    if (!out) { cmark_node_free(doc); return IYAL_CMARK_INTERNAL; }
    char *pool = NULL;
    size_t pool_len = 0, pool_cap = 0;
    cmark_iter *iter = cmark_iter_new(doc);
    int32_t depth = 0;
    cmark_event_type ev;
    while ((ev = cmark_iter_next(iter)) != CMARK_EVENT_DONE) {
        cmark_node *n = cmark_iter_get_node(iter);
        if (ev == CMARK_EVENT_EXIT) { depth--; continue; }
        int inl = (cmark_node_get_type(n) & CMARK_NODE_TYPE_MASK) == CMARK_NODE_TYPE_INLINE;
        if (inl && !include_inlines) {
            // Skip this inline node and its children. Leaf nodes have no EXIT event;
            // containers get their EXIT consumed by the reset, so depth is unchanged.
            if (!is_leaf(n)) cmark_iter_reset(iter, n, CMARK_EVENT_EXIT);
            continue;
        }
        if (depth > *max_depth) *max_depth = depth;
        if (*count == capacity) {
            size_t ncap = capacity * 2;
            iyal_cmark_node *grown = (ncap > capacity && ncap <= SIZE_MAX / sizeof(iyal_cmark_node)) ? realloc(out, ncap * sizeof(iyal_cmark_node)) : NULL;
            if (!grown) { status = IYAL_CMARK_INTERNAL; break; }
            out = grown; capacity = ncap;
        }
        {
            iyal_cmark_node *o = &out[*count];
            o->type = type_name(n);
            o->start_line = cmark_node_get_start_line(n);
            o->start_column = cmark_node_get_start_column(n);
            o->end_line = cmark_node_get_end_line(n);
            o->end_column = cmark_node_get_end_column(n);
            o->depth = depth;
            o->literal_offset = -1;
            o->literal_length = 0;
            // Literals of inline text and code nodes (for the mapper content check). Copied: the tree is freed below.
            cmark_node_type t = cmark_node_get_type(n);
            if (inl && (t == CMARK_NODE_TEXT || t == CMARK_NODE_CODE)) {
                const char *lit = cmark_node_get_literal(n);
                size_t ll = lit ? strlen(lit) : 0;
                if (ll > (size_t)INT32_MAX || pool_len > (size_t)INT64_MAX - ll) { status = IYAL_CMARK_INTERNAL; break; }
                if (pool_len + ll > pool_cap) {
                    size_t ncp = pool_cap ? pool_cap : 4096;
                    while (ncp < pool_len + ll) { if (ncp > SIZE_MAX / 2) { ncp = 0; break; } ncp *= 2; }
                    char *g = ncp ? realloc(pool, ncp) : NULL;
                    if (!g) { status = IYAL_CMARK_INTERNAL; break; }
                    pool = g; pool_cap = ncp;
                }
                if (ll) memcpy(pool + pool_len, lit, ll);
                o->literal_offset = (int64_t)pool_len;
                o->literal_length = (int32_t)ll;
                pool_len += ll;
            }
        }
        (*count)++;
        if (!is_leaf(n)) depth++;
    }
    cmark_iter_free(iter);
    cmark_node_free(doc);
    if (status == IYAL_CMARK_OK && *max_depth > IYAL_CMARK_MAX_DEPTH) status = IYAL_CMARK_TOO_DEEP;
    if (status != IYAL_CMARK_OK) { free(out); free(pool); *count = 0; return status; }
    *out_nodes = out;
    *out_literals = pool;
    *literals_len = pool_len;
    return status;
}

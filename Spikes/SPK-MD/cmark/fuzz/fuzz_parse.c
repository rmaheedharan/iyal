// libFuzzer target for the cmark shim (SPK-MD-05, Yazhini 2). Spike only. No Swift, so it builds with plain clang:
//   fuzz/build-and-run.sh  (see the script; ASan + UBSan with -fno-sanitize-recover)
// The first input byte selects include_inlines (low bit); the rest is the Markdown. Checks the shim's output contract
// on every successful parse, so a sanitizer-silent logic error (bad literal range, depth) also stops the fuzzer.
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>
#include "iyal_cmark.h"

int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
    if (size == 0) return 0;
    int inl = data[0] & 1;
    iyal_cmark_node *nodes = NULL;
    char *lits = NULL;
    size_t count = 0, litlen = 0;
    int32_t maxd = 0;
    int st = iyal_cmark_parse((const char *)data + 1, size - 1, inl, &nodes, &count, &maxd, &lits, &litlen);
    if (st == IYAL_CMARK_OK) {
        if (count == 0 || nodes == NULL || maxd > IYAL_CMARK_MAX_DEPTH) abort();
        for (size_t i = 0; i < count; i++) {
            const iyal_cmark_node *n = &nodes[i];
            if (n->type == NULL || n->depth < 0 || n->depth > IYAL_CMARK_MAX_DEPTH) abort();
            if (n->literal_offset >= 0) {
                if (!inl || n->literal_length < 0 || (uint64_t)n->literal_offset + (uint64_t)n->literal_length > litlen) abort();
            }
        }
        if (!inl && lits != NULL && litlen != 0) abort();
    } else if (nodes != NULL || lits != NULL || count != 0) {
        abort();   // on any non-OK status all outputs must be empty
    }
    iyal_cmark_free_nodes(nodes);
    iyal_cmark_free_literals(lits);
    return 0;
}

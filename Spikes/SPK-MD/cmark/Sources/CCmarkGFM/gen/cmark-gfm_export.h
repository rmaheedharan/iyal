/* IYAL-authored replacement for the CMake-generated export header (not upstream). */
#ifndef CMARK_GFM_EXPORT_H
#define CMARK_GFM_EXPORT_H
#define CMARK_GFM_EXPORT __attribute__((visibility("default")))
#define CMARK_GFM_NO_EXPORT __attribute__((visibility("hidden")))
#endif

#ifndef CHROMA_BRIDGE_H
#define CHROMA_BRIDGE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct ChromaCompileResult {
    char *msl;            // MSL source, NULL on error
    char *vertex_name;    // vertex entry point name in the MSL
    char *fragment_name;  // fragment entry point name in the MSL
    char *state_name;     // the state pass' fragment entry point, NULL without "state"
    char *error;          // error message, NULL on success
    char *vertex_msl;     // SPIRV-Cross only: the vertex function's own source (else NULL, it is in msl)
    char *state_msl;      // SPIRV-Cross only: the state function's own source
    uint32_t error_line;  // 1-based line in the user's source, 0 unknown
    uint32_t error_column;
} ChromaCompileResult;

// Compiles a Chroma shader (the user's WGSL) to MSL. Free with chroma_compile_free.
// `config` is NULL or lines of "param|id|kind" (kind: float, toggle, choice, color; in manifest order: they
// become the fields of `params`), "lib|name[@version]" and "use|state".
ChromaCompileResult *chroma_compile(const char *source, const char *config);
void chroma_compile_free(ChromaCompileResult *result);

// What a shader's source asks for: lines of "use|name" and "lib|name". Free with chroma_string_free.
char *chroma_infer(const char *source);

// Layout of the `frame` uniform: "size N\n" then "name offset\n" per member.
// Free with chroma_string_free.
char *chroma_frame_layout(void);
char *chroma_bar_frame_layout(void);
void chroma_string_free(char *s);

#ifdef __cplusplus
}
#endif

#endif

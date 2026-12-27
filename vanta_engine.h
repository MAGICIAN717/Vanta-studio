#pragma once
#include <stdint.h>
#ifdef _WIN32
#define VS_API __declspec(dllexport)
#else
#define VS_API __attribute__((visibility("default")))
#endif
#ifdef __cplusplus
extern "C" {
#endif
/* Result codes */
enum { VS_OK = 0, VS_BAD_ARGUMENT = 1, VS_IO_ERROR = 2, VS_INTERNAL = 3 };
VS_API uint32_t vs_abi_version(void);
/* Writes a new project file. Strings are UTF-8. Overwrites an existing file. */
VS_API int32_t vs_project_create(const char* path, const char* name,
                                 int32_t width, int32_t height,
                                 int32_t fps_num, int32_t fps_den);
#ifdef __cplusplus
}
#endif

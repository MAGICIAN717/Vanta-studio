#include "vanta_engine.h"
#include <cstdio>
#include <filesystem>
#include <fstream>
#include <string>

namespace fs = std::filesystem;

static std::string escape(const char* s) {
  std::string out;
  for (; *s; ++s) {
    const unsigned char c = static_cast<unsigned char>(*s);
    if (c == '"' || c == '\\') { out += '\\'; out += static_cast<char>(c); }
    else if (c < 0x20) { char b[8]; std::snprintf(b, sizeof b, "\\u%04x", c); out += b; }
    else out += static_cast<char>(c);
  }
  return out;
}

static fs::path utf8Path(const char* s) {
  return fs::path(std::u8string(reinterpret_cast<const char8_t*>(s)));
}

uint32_t vs_abi_version(void) { return 1; }

int32_t vs_project_create(const char* path, const char* name, int32_t w,
                          int32_t h, int32_t num, int32_t den) {
  if (!path || !*path || !name || w < 16 || h < 16 || w > 8192 || h > 8192 ||
      num <= 0 || den <= 0)
    return VS_BAD_ARGUMENT;
  try {  // exceptions must never cross the C boundary
    const fs::path target = utf8Path(path);
    fs::path temp = target;
    temp += ".tmp";
    {
      std::ofstream f(temp, std::ios::binary | std::ios::trunc);
      f << "{\n  \"format\": \"vanta-project\",\n  \"version\": 1,\n"
        << "  \"name\": \"" << escape(name) << "\",\n"
        << "  \"width\": " << std::to_string(w) << ",\n"
        << "  \"height\": " << std::to_string(h) << ",\n"
        << "  \"fps\": [" << std::to_string(num) << ", " << std::to_string(den) << "],\n"
        << "  \"assets\": [],\n  \"compositions\": []\n}\n";
      f.close();
      if (!f) return VS_IO_ERROR;
    }
    std::error_code ec;
    fs::rename(temp, target, ec);  // old file survives if the write failed
    if (ec) { fs::remove(temp, ec); return VS_IO_ERROR; }
    return VS_OK;
  } catch (...) {
    return VS_INTERNAL;
  }
}

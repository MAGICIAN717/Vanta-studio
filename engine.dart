@DefaultAsset('package:vanta_studio/vanta_engine.dart')
library;

import 'dart:ffi';
import 'package:ffi/ffi.dart';

@Native<Uint32 Function()>(symbol: 'vs_abi_version')
external int abiVersion();

@Native<Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Int32, Int32, Int32, Int32)>(
    symbol: 'vs_project_create')
external int _create(Pointer<Utf8> path, Pointer<Utf8> name, int w, int h,
    int fpsNum, int fpsDen);

/// Returns 0 on success; see the codes in vanta_engine.h.
int createProject(String path, String name,
        {required int width, required int height, int fps = 30}) =>
    using((arena) => _create(path.toNativeUtf8(allocator: arena),
        name.toNativeUtf8(allocator: arena), width, height, fps, 1));

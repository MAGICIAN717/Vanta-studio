import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    await CBuilder.library(
      name: 'vanta_engine',
      assetName: 'vanta_engine.dart',
      sources: ['src/vanta_engine.cpp'],
      includes: ['src'],
      language: Language.cpp,
      std: 'c++20',
    ).run(input: input, output: output);
  });
}

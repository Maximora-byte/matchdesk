import 'dart:io';

import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/utils/multi_window_manager.dart';
import 'package:flutter_test/flutter_test.dart';

class _Binding extends Fake implements RustdeskImpl {
  _Binding(this.name);

  final String name;

  @override
  String mainGetAppNameSync({dynamic hint}) => name;

  @override
  bool isCustomClient({dynamic hint}) => name != 'RustDesk';
}

void main() {
  test('Windows main and session windows show MatchDesk', () {
    platformFFI.setBindingForTesting(_Binding('RustDesk'));

    expect(getWindowName(overrideType: WindowType.Main), 'MatchDesk');
    expect(
      getWindowName(overrideType: WindowType.RemoteDesktop),
      'Remote Desktop - MatchDesk',
    );
    expect(
      getWindowName(overrideType: WindowType.FileTransfer),
      'File Transfer - MatchDesk',
    );
  }, skip: !Platform.isWindows);

  test('window titles keep the configured custom client name', () {
    platformFFI.setBindingForTesting(_Binding('Custom Support'));

    expect(getWindowName(overrideType: WindowType.Main), 'Custom Support');
    expect(
      getWindowName(overrideType: WindowType.RemoteDesktop),
      'Remote Desktop - Custom Support',
    );
  });

  test('the default title on other platforms keeps its existing name', () {
    platformFFI.setBindingForTesting(_Binding('RustDesk'));

    expect(getWindowName(overrideType: WindowType.Main), 'RustDesk');
  }, skip: Platform.isWindows);
}

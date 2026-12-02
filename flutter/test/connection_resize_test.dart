import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/peers_view.dart';
import 'package:flutter_hbb/desktop/pages/connection_page.dart';
import 'package:flutter_hbb/generated_bridge.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

class _Binding extends Fake implements RustdeskImpl {
  @override
  dynamic noSuchMethod(Invocation call) {
    switch (call.memberName) {
      case #translate:
        return call.namedArguments[#name];
      case #isOutgoingOnly:
        return true;
      case #isDisableAb:
      case #isDisableAccount:
      case #isDisableGroupPanel:
      case #mainIsOptionFixed:
        return false;
      case #getLocalFlutterOption:
      case #mainGetBuildinOption:
      case #mainGetLocalOption:
        return '';
      case #mainIsUsingPublicServer:
      case #optionSynced:
        return Future.value(false);
      case #mainGetOption:
      case #mainGetTemporaryPassword:
      case #mainGetLastRemoteId:
        return Future.value('');
      case #mainGetConnectStatus:
        return Future.value('{"status_num":1,"video_conn_count":0}');
      case #mainLoadRecentPeers:
      case #queryOnlines:
      case #setLocalFlutterOption:
        return Future<void>.value();
    }
    return super.noSuchMethod(call);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    platformFFI.setBindingForTesting(_Binding());
    await initGlobalFFI();
  });

  testWidgets('resizing keeps device search focused and both panes reachable',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(920, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: gFFI.peerTabModel,
      child: GetMaterialApp(
          theme: MyTheme.lightTheme,
          home: const Scaffold(body: ConnectionPage())),
    ));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.search_rounded));
    await tester.pump();
    final search = find.byWidgetPredicate(
        (w) => w is TextField && w.controller == peerSearchTextController);
    await tester.enterText(search, 'Studio');
    peerSearchTextController.selection =
        const TextSelection.collapsed(offset: 3);
    for (final width in [520.0, 920.0]) {
      tester.view.physicalSize = Size(width, 640);
      await tester.pump();
      expect(search, findsOneWidget);
      expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
      expect(peerSearchText.value, 'Studio');
      expect(peerSearchTextController.selection.baseOffset, 3);
    }

    tester.platformDispatcher.textScaleFactorTestValue = 2;
    tester.view.physicalSize = const Size(520, 220);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(search.hitTestable(), findsOneWidget);
    final connect = find.widgetWithText(FilledButton, 'Connect');
    await tester.ensureVisible(connect);
    await tester.pump();
    expect(connect.hitTestable(), findsOneWidget);
    expect(search.hitTestable(), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pump();
    expect(peerSearchText.value, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 8));
  });
}

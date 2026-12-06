import 'dart:ui' show SemanticsAction, SemanticsFlag;

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/matchdesk_tokens.dart';
import 'package:flutter_hbb/mobile/widgets/device_workspace/device_header.dart';
import 'package:flutter_hbb/mobile/widgets/device_workspace/mode_action_bar.dart';
import 'package:flutter_hbb/mobile/widgets/device_workspace/status_chip.dart';
import 'package:flutter_test/flutter_test.dart';

final _desktop = find.byKey(const Key('md-mode-desktop'));
final _stream = find.byKey(const Key('md-mode-stream'));
final _files = find.byKey(const Key('md-mode-files'));

Future<void> _pump(
  WidgetTester tester, {
  Size size = const Size(1024, 768),
  double textScale = 1,
  bool streamEnabled = true,
  bool chinese = false,
  VoidCallback? onDesktop,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  await tester.pumpWidget(MaterialApp(
    theme: MyTheme.lightTheme,
    home: MediaQuery(
      data: MediaQueryData.fromView(tester.view)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(MdSpace.lg),
          child: Column(
            children: [
              DeviceHeader(
                title: chinese ? '用于开发和串流的 Windows 电脑' : 'Studio PC',
                subtitle: '123 456 789',
                platformIcon: Icons.desktop_windows_outlined,
                chips: [
                  StatusChip(
                    label: chinese ? '串流尚未配置' : 'Stream not set up',
                    tone: StatusTone.warning,
                  ),
                ],
                trailing: [
                  IconButton(
                    onPressed: () {},
                    tooltip: 'Settings',
                    icon: const Icon(Icons.tune),
                  ),
                  IconButton(
                    onPressed: () {},
                    tooltip: 'More actions',
                    icon: const Icon(Icons.more_horiz),
                  ),
                ],
              ),
              ModeActionBar(
                preferred: MdMode.stream,
                actions: [
                  ModeAction(
                    mode: MdMode.desktop,
                    title: chinese ? '远程桌面' : 'Remote desktop',
                    subtitle:
                        chinese ? '完整控制以及共享剪贴板' : 'Full control and clipboard',
                    onPressed: onDesktop ?? () {},
                  ),
                  ModeAction(
                    mode: MdMode.stream,
                    title: chinese ? '串流' : 'Stream',
                    subtitle:
                        chinese ? '低延迟和游戏手柄支持' : 'Low latency and gamepad',
                    onPressed: streamEnabled ? () {} : null,
                    disabledReason:
                        streamEnabled ? null : 'Streaming requires a host',
                  ),
                  ModeAction(
                    mode: MdMode.files,
                    title: chinese ? '文件传输' : 'Files',
                    subtitle: chinese ? '发送和接收文件' : 'Send and receive',
                    onPressed: () {},
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  ));
}

Finder _within(Finder tile, Type widget) =>
    find.descendant(of: tile, matching: find.byType(widget));

void main() {
  testWidgets('platform glyph stays legible over its layered tile',
      (tester) async {
    for (final theme in [MyTheme.lightTheme, MyTheme.darkTheme]) {
      const platform = Icons.desktop_windows_outlined;
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: const Scaffold(
          body: DeviceHeader(
            title: 'Studio PC',
            subtitle: 'Windows',
            platformIcon: platform,
          ),
        ),
      ));
      await tester.pumpAndSettle();

      final glyph = find.byIcon(platform);
      final tile = tester.widget<Container>(find.ancestor(
        of: glyph,
        matching: find.byWidgetPredicate((widget) =>
            widget is Container && widget.decoration is BoxDecoration),
      ));
      final decoration = tile.decoration! as BoxDecoration;
      expect(decoration.gradient, isA<LinearGradient>());
      expect(decoration.border, isNotNull);
      final foreground = tester.widget<Icon>(glyph).color!.computeLuminance();
      for (final color in decoration.gradient!.colors) {
        final background = color.computeLuminance();
        final ratio = (foreground > background)
            ? (foreground + 0.05) / (background + 0.05)
            : (background + 0.05) / (foreground + 0.05);
        expect(ratio, greaterThanOrEqualTo(4.5));
      }
    }
  });

  testWidgets('online status text meets AA contrast over its tinted surface',
      (tester) async {
    final theme = MyTheme.lightTheme;
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: Scaffold(
        backgroundColor: theme.colorScheme.surface,
        body: const StatusChip(label: 'Online', tone: StatusTone.success),
      ),
    ));

    final label = find.text('Online');
    final shell = tester.widget<Container>(find.ancestor(
      of: label,
      matching: find.byWidgetPredicate((widget) =>
          widget is Container && widget.decoration is ShapeDecoration),
    ));
    final tint = (shell.decoration! as ShapeDecoration).color!;
    final background = Color.alphaBlend(tint, theme.colorScheme.surface);
    final foreground = tester.widget<Text>(label).style!.color!;
    final contrast = (background.computeLuminance() + 0.05) /
        (foreground.computeLuminance() + 0.05);

    expect(tint, MdModeColors.light.success.withOpacity(0.12));
    expect(contrast, greaterThanOrEqualTo(4.5));
  });

  testWidgets('preferred tile uses the mode fill color', (tester) async {
    await _pump(tester);

    expect(tester.widget<Material>(_within(_stream, Material)).color,
        MdModeColors.light.stream);
    expect(tester.widget<Material>(_within(_desktop, Material)).color,
        MdModeColors.light.desktopContainer);
  });

  testWidgets('disabled tile exposes its reason and never activates',
      (tester) async {
    var desktopTaps = 0;
    await _pump(tester, streamEnabled: false, onDesktop: () => desktopTaps++);

    final reason = find.text('Streaming requires a host');
    expect(reason, findsOneWidget);
    expect(tester.getSemantics(reason).hasFlag(SemanticsFlag.isLiveRegion),
        isTrue);
    final stream = tester.getSemantics(_stream);
    expect(stream.label, 'Stream, Low latency and gamepad');
    expect(stream.hasFlag(SemanticsFlag.isButton), isTrue);
    expect(stream.hasFlag(SemanticsFlag.hasEnabledState), isTrue);
    expect(stream.hasFlag(SemanticsFlag.isEnabled), isFalse);
    expect(stream.getSemanticsData().hasAction(SemanticsAction.tap), isFalse);
    expect(tester.widget<InkWell>(_within(_stream, InkWell)).onTap, isNull);
    expect(
        tester
            .getSemantics(_desktop)
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isTrue);
    await tester.tap(_desktop);
    expect(desktopTaps, 1);
  });

  testWidgets('stacks on a narrow phone with Chinese copy at 2x text',
      (tester) async {
    await _pump(tester,
        size: const Size(375, 812), textScale: 2, chinese: true);

    expect(tester.takeException(), isNull);
    expect(tester.getTopLeft(_stream).dy,
        greaterThan(tester.getTopLeft(_desktop).dy));
    expect(tester.getTopLeft(_files).dy,
        greaterThan(tester.getTopLeft(_stream).dy));
  });

  testWidgets('lays out equal-width tiles in input order on tablets',
      (tester) async {
    await _pump(tester);

    final desktop = tester.getTopLeft(_desktop);
    final stream = tester.getTopLeft(_stream);
    final files = tester.getTopLeft(_files);
    expect([stream.dy, files.dy], everyElement(desktop.dy));
    expect(stream.dx, greaterThan(desktop.dx));
    expect(files.dx, greaterThan(stream.dx));
    final width = tester.getSize(_desktop).width;
    expect(tester.getSize(_stream).width, closeTo(width, 0.001));
    expect(tester.getSize(_files).width, closeTo(width, 0.001));
  });

  testWidgets('tiles provide 44 by 44 minimum hit targets', (tester) async {
    await _pump(tester, size: const Size(375, 812));

    for (final tile in [_desktop, _stream, _files]) {
      final size = tester.getSize(_within(tile, InkWell));
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(76));
    }
  });
}

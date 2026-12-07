import 'package:flutter/material.dart';

/// The text client for the remote desktop's explicitly requested keyboard.
class IPadRemoteKeyboard extends StatefulWidget {
  const IPadRemoteKeyboard({
    super.key,
    required this.editorKey,
    required this.controller,
    required this.focusNode,
  });

  final GlobalKey<EditableTextState> editorKey;
  final TextEditingController controller;
  final FocusNode focusNode;

  @override
  State<IPadRemoteKeyboard> createState() => _IPadRemoteKeyboardState();
}

class _IPadRemoteKeyboardState extends State<IPadRemoteKeyboard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.editorKey.currentState?.requestKeyboard();
    });
  }

  @override
  Widget build(BuildContext context) {
    // Keep a real caret rectangle for the IME without creating a pointer
    // target or exposing the remote keyboard buffer to accessibility.
    return ExcludeSemantics(
      child: IgnorePointer(
        child: SizedBox(
          width: 1,
          height: 1,
          child: EditableText(
            key: widget.editorKey,
            controller: widget.controller,
            focusNode: widget.focusNode,
            scribbleEnabled: false,
            autocorrect: false,
            enableInteractiveSelection: false,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            keyboardAppearance: Theme.of(context).brightness,
            maxLines: null,
            showCursor: false,
            style: const TextStyle(color: Colors.transparent),
            cursorColor: Colors.transparent,
            backgroundCursorColor: Colors.transparent,
          ),
        ),
      ),
    );
  }
}

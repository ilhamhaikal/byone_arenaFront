import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/app_theme.dart';

/// Satu pilihan pada dialog ramah remote TV.
class TvChoiceOption<T> {
  final T value;
  final String label;
  final bool primary;
  const TvChoiceOption({
    required this.value,
    required this.label,
    this.primary = false,
  });
}

/// Dialog pilihan yang bisa dinavigasi dengan tombol remote (D-pad + OK).
///
/// Flutter AlertDialog biasa tidak selalu memindahkan fokus dengan D-pad di
/// Android TV, jadi dialog ini menangani arrow/OK secara eksplisit.
Future<T?> showTvChoiceDialog<T>(
  BuildContext context, {
  required String title,
  required String message,
  required List<TvChoiceOption<T>> options,
  int initialIndex = 0,
  IconData icon = Icons.info_outline_rounded,
  bool dismissible = true,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _TvChoiceDialog<T>(
      title: title,
      message: message,
      options: options,
      initialIndex: initialIndex.clamp(0, options.length - 1),
      icon: icon,
      dismissible: dismissible,
    ),
  );
}

class _TvChoiceDialog<T> extends StatefulWidget {
  final String title;
  final String message;
  final List<TvChoiceOption<T>> options;
  final int initialIndex;
  final IconData icon;
  final bool dismissible;

  const _TvChoiceDialog({
    required this.title,
    required this.message,
    required this.options,
    required this.initialIndex,
    required this.icon,
    required this.dismissible,
  });

  @override
  State<_TvChoiceDialog<T>> createState() => _TvChoiceDialogState<T>();
}

class _TvChoiceDialogState<T> extends State<_TvChoiceDialog<T>> {
  late int _selected = widget.initialIndex;
  final FocusNode _focus = FocusNode(debugLabel: 'tv-choice-dialog');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final count = widget.options.length;
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowUp) {
      setState(() => _selected = (_selected - 1 + count) % count);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowDown) {
      setState(() => _selected = (_selected + 1) % count);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.gameButtonA) {
      Navigator.of(context).pop(widget.options[_selected].value);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape || key == LogicalKeyboardKey.goBack) {
      if (widget.dismissible) {
        Navigator.of(context).pop();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Dialog(
        backgroundColor: kSurface,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(widget.icon, color: kPrimaryBlue, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.title,
                        style: const TextStyle(
                          color: kTextPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  widget.message,
                  style: const TextStyle(
                      color: kTextSecondary, fontSize: 13, height: 1.4),
                ),
                const SizedBox(height: 16),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < widget.options.length; i++)
                      _buildButton(i),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Gunakan tombol arah remote untuk memilih, OK untuk konfirmasi.',
                  style: TextStyle(color: kTextSecondary, fontSize: 10),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildButton(int index) {
    final option = widget.options[index];
    final selected = index == _selected;
    void onPressed() => Navigator.of(context).pop(option.value);
    if (option.primary) {
      return ElevatedButton(
        autofocus: false,
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor:
              selected ? kPrimaryBlue : kPrimaryBlue.withAlpha(150),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
                color: selected ? Colors.white : Colors.transparent, width: 2),
          ),
        ),
        child: Text(option.label,
            style: const TextStyle(fontWeight: FontWeight.w700)),
      );
    }
    return OutlinedButton(
      autofocus: false,
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: selected ? kPrimaryBlue : kTextPrimary,
        side:
            BorderSide(color: selected ? kPrimaryBlue : kBorderColor, width: 2),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: Text(option.label),
    );
  }
}

import 'package:flutter/material.dart';

import 'package:pick_up_recipe/src/themes/app_theme.dart';
import 'package:pick_up_recipe/src/themes/app_tokens.dart';

class PackFormField extends StatelessWidget {
  const PackFormField({
    super.key,
    required this.label,
    required this.controller,
    required this.highlightWhenEmpty,
    required this.builder,
  });

  final String label;
  final TextEditingController controller;
  final bool highlightWhenEmpty;
  final Widget Function(InputBorder? enabledBorder) builder;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final highlighted = highlightWhenEmpty && value.text.trim().isEmpty;
        final border = highlighted
            ? Theme.of(context).inputDecorationTheme.focusedBorder
            : null;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: context.texts.labelSmall?.copyWith(
                color: highlighted ? context.colors.primary : null,
              ),
            ),
            const SizedBox(height: AppSpacing.s1),
            builder(border),
          ],
        );
      },
    );
  }
}

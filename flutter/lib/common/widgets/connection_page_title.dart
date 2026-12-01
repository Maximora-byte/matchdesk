import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';

import '../../common.dart';

Widget getConnectionPageTitle(BuildContext context, bool isWeb) {
  return Row(
    children: [
      Flexible(
        child: AutoSizeText(
          translate('Control Remote Desktop'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                height: 1.2,
                fontWeight: FontWeight.w700,
              ),
        ),
      ),
      const SizedBox(width: 6),
      Tooltip(
        waitDuration: const Duration(milliseconds: 300),
        message: translate(isWeb ? 'web_id_input_tip' : 'id_input_tip'),
        child: Icon(
          Icons.help_outline_outlined,
          size: 16,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ],
  );
}

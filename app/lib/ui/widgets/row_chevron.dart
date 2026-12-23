import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';

/// The › at the end of a row that opens a page, as small and quiet as the one of iOS lists (Apple Music, Settings):
/// the third colour a little see-through, which still keeps 3:1 on every ground of the app (plain, the grouped grey,
/// a sheet) in both themes.
class RowChevron extends StatelessWidget {
  const RowChevron({super.key});

  @override
  Widget build(BuildContext context) => Icon(
    CupertinoIcons.chevron_right,
    size: 17,
    color: context.palette.textTertiary.withValues(alpha: 0.8),
  );
}

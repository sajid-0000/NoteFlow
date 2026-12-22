import 'package:flutter/widgets.dart';

/// Tablet layout starts at 600dp on the shortest side. That covers 8-inch
/// tablets (about 600dp) up to 13-inch tablets, in both orientations, and keeps
/// big phones in landscape on the phone layout.
bool isTablet(BuildContext context) =>
    MediaQuery.sizeOf(context).shortestSide >= 600;

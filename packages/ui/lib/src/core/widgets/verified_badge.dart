import 'package:bootstrap_icons/bootstrap_icons.dart';
import 'package:flutter/material.dart';

/// Whether a corporate account earns the verified badge: it must be a
/// corporate account AND its verification must be confirmed. A pending or
/// rejected account (is_verified false or unknown) never shows it.
bool showsCorporateVerifiedBadge({
  required bool isCorporate,
  required bool? isVerified,
}) =>
    isCorporate && isVerified == true;

/// The tick shown next to a verified account's name. One widget, so the badge
/// looks the same on the profile, in member lists and in search results.
class VerifiedBadge extends StatelessWidget {
  const VerifiedBadge({super.key, this.size = 18});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Verified account',
      child: Tooltip(
        message: 'Verified',
        child: Icon(
          BootstrapIcons.patch_check_fill,
          size: size,
          color: Colors.blue,
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// The pig × FCL lockup: boot loader, loading screen and login page.
///
/// lockup.svg is your lockup_red.svg "flattened": the original nests one
/// <svg> inside another, which browsers draw fine but flutter_svg doesn't
/// fully support. Same shapes and colours, just in plain groups.
class BrandLockup extends StatelessWidget {
  const BrandLockup({super.key, this.width = 260});

  final double width;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      'assets/brand/lockup.svg',
      width: width,
      // The file is 1030.8 × 300, so the height follows from the width.
      height: width * 300 / 1030.8,
      semanticsLabel: "Piggery Evaluator × Farmer's Choice",
    );
  }
}

/// The FCL arch on its own, top-left of the sidebar, in the spot where RE
/// shows the Choice Meats logo.
class FclLogo extends StatelessWidget {
  const FclLogo({super.key, this.width = 58});

  final double width;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      'assets/brand/fcl_logo.svg',
      width: width,
      // viewBox is 1975 × 1179.
      height: width * 1179 / 1975,
      semanticsLabel: "Farmer's Choice",
    );
  }
}
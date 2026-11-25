import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:itoju_mobile/core/colors/colors.dart';

/// The round-cornered back arrow at the top of a page.
///
/// It is hidden when there is nowhere to go back to (the first screens of
/// onboarding start a fresh stack): popping the only page leaves a black screen.
class CustomBackButton extends StatelessWidget {
  final VoidCallback? onTap;
  const CustomBackButton({Key? key, this.onTap}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    if (onTap == null && !Navigator.of(context).canPop()) {
      return const SizedBox.shrink();
    }
    return Semantics(
      button: true,
      label: 'Back',
      child: InkWell(
        onTap: onTap ?? () => Navigator.maybePop(context),
        child: Container(
          // At least a 48dp target, whatever the screen size.
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          height: 40.h < 48 ? 48 : 40.h,
          width: 40.w < 48 ? 48 : 40.w,
          margin: EdgeInsets.all(7.w),
          decoration: BoxDecoration(
              border: Border.all(color: AppColors.alt_border_grey),
              borderRadius: BorderRadius.circular(4)),
          child: const Center(
            child: Icon(
              Icons.arrow_back_ios_new,
              size: 18,
              color: AppColors.primaryColorPurple,
            ),
          ),
        ),
      ),
    );
  }
}

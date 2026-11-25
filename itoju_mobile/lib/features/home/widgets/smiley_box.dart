import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:itoju_mobile/core/colors/colors.dart';

/// What each mood face means, in the same order as the faces (best to worst).
const List<String> kMoodLabels = [
  'Very happy',
  'Happy',
  'Okay',
  'Low',
  'Very low',
];

class SmileyBox extends StatelessWidget {
  const SmileyBox(
      {super.key,
      required this.emotes,
      required this.onTap,
      required this.isTapped});
  final String emotes;
  final Function onTap;
  final bool isTapped;
  @override
  Widget build(BuildContext context) {
    final index = const ['😃', '🙂', '😑', '🙁', '😢'].indexOf(emotes);
    return Semantics(
      button: true,
      selected: isTapped,
      label: 'Mood: ${index >= 0 ? kMoodLabels[index] : emotes}',
      child: InkWell(
        onTap: () {
          onTap();
        },
        child: ExcludeSemantics(
            child: AnimatedContainer(
          duration: const Duration(milliseconds: 500),
          padding: EdgeInsets.symmetric(horizontal: 13.w, vertical: 5.h),
          decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10.r),
              color: isTapped ? AppColors.primaryColorPurple : null,
              border: Border.all(color: Colors.grey, width: .5)),
          child: Text(
            emotes,
            style: TextStyle(fontSize: 30.sp),
          ),
        )),
      ),
    );
  }
}

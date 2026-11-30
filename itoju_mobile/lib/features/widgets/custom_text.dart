import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

class CustomText extends StatelessWidget {
  final String? text;
  /// A screen-scaled size, e.g. `14.sp`. Left out, it is 27.sp.
  final double? fontSize;
  final FontWeight fontWeight;
  final FontStyle fontStyle;
  final Color? color;
  final TextAlign textAlign;
  final TextOverflow overflow;
  final TextDecoration? decoration;
  final int? maxline;
  const CustomText(this.text,
      {Key? key,
      this.fontSize,
      this.fontWeight = FontWeight.normal,
      this.fontStyle = FontStyle.normal,
      this.color = Colors.white,
      this.textAlign = TextAlign.start,
      this.overflow = TextOverflow.ellipsis,
      this.decoration,
      this.maxline})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Text(text!,
        textAlign: textAlign,
        overflow: overflow,
        maxLines: maxline,
        style: TextStyle(
            // Already scaled by the caller (.sp): scaling it again here made text
            // tiny on small phones and huge on big ones.
            fontSize: fontSize ?? 27.sp,
            fontWeight: fontWeight,
            fontStyle: fontStyle,
            color: color,
            decoration: decoration)

        // GoogleFonts.montserrat(
        //   fontSize: fontSize.h,
        //   fontWeight: fontWeight,
        //   fontStyle: fontStyle,
        //   color: color,
        //   decoration: decoration,
        // ),
        );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:itoju_mobile/core/colors/colors.dart';
import 'package:itoju_mobile/features/home/notifer/metrics_status_notifier.dart';
import 'package:itoju_mobile/features/home/metric_registry.dart';
import 'package:itoju_mobile/features/landing/landing_page.dart';
import 'package:itoju_mobile/features/widgets/constants.dart';
import 'package:itoju_mobile/features/widgets/custom_text.dart';
import 'package:itoju_mobile/features/widgets/utills.dart';

class SyptomsBox extends ConsumerStatefulWidget {
  const SyptomsBox(
      {super.key,
      required this.metric,
      required this.onTap,
      required this.intialDate});
  final String metric;
  final Function onTap;
  final DateTime intialDate;

  @override
  ConsumerState<SyptomsBox> createState() => _SyptomsBoxState();
}

class _SyptomsBoxState extends ConsumerState<SyptomsBox> {
  String image = '';
  Color color = const Color(0xffE4E6E7);
  Widget? screen;

  @override
  Widget build(BuildContext context) {
    final def = kMetricDefs[widget.metric];
    image = def?.icon ?? '';

    Color getStatusColor() {
      Color color;

      switch (widget.metric) {
        case 'Food Diary':
          color =
              ref.watch(metricsStatusProvider).metricStatusModel?.food == true
                  ? const Color(0xffFFF8E5)
                  : const Color(0xffE4E6E7);

        case 'Symptoms':
          color =
              ref.watch(metricsStatusProvider).metricStatusModel?.symptoms ==
                      true
                  ? const Color(0xffEDF7F8)
                  : const Color(0xffE4E6E7);

        case 'Sleep':
          color =
              ref.watch(metricsStatusProvider).metricStatusModel?.sleep == true
                  ? const Color(0xffF5EFF5)
                  : const Color(0xffE4E6E7);

        case 'Bowel Movements':
          color =
              ref.watch(metricsStatusProvider).metricStatusModel?.bowel == true
                  ? const Color(0xffEDF7F8)
                  : const Color(0xffE4E6E7);

        case 'Medications':
          color =
              ref.watch(metricsStatusProvider).metricStatusModel?.medication ==
                      true
                  ? const Color(0xffFFF8E5)
                  : const Color(0xffE4E6E7);

        case 'Menstruation and Ovulation':
          color = const Color(0xffFFEAE6);

        case 'Urination':
          color =
              ref.watch(metricsStatusProvider).metricStatusModel?.urine == true
                  ? const Color(0xffFFEAE6)
                  : const Color(0xffE4E6E7);

        case 'Exercise':
          color =
              ref.watch(metricsStatusProvider).metricStatusModel?.exercise ==
                      true
                  ? const Color(0xffEBF9EE)
                  : const Color(0xffE4E6E7);
        case 'Blood Pressure':
          color = ref.watch(metricsStatusProvider).metricStatusModel?.bp == true
              ? const Color(0xffFFEAE6)
              : const Color(0xffE4E6E7);
        default:
          color = const Color(0xffE4E6E7);
          {}
      }

      return color;
    }

    screen = def?.pageFor?.call(widget.intialDate) ?? Container();

    // The tile's tint shows what is logged, but colour alone is not enough: say
    // it in words too (and to screen readers).
    final loaded = ref.watch(metricsStatusProvider).status == Loader.loaded;
    final logged = loaded &&
        widget.metric != 'Menstruation and Ovulation' &&
        getStatusColor() != const Color(0xffE4E6E7);

    return Semantics(
      button: true,
      label: widget.metric == 'Menstruation and Ovulation'
          ? widget.metric
          : '${widget.metric}, ${logged ? 'logged' : 'not logged yet'}',
      child: InkWell(
        onTap: () {
          if (widget.metric == 'Menstruation and Ovulation') {
            //TODO: here
            ref.read(routeStateProvider).jumpToTab(3);
            return;
          }
          Navigator.push(context, MaterialPageRoute(
            builder: (context) {
              return screen!;
            },
          ));
          widget.onTap();
        },
        // The words are on the Semantics above; hide the pieces so they are not
        // read twice, but keep the InkWell's tap action.
        child: ExcludeSemantics(
            child: Container(
          padding: EdgeInsets.all(10.w),
          decoration: BoxDecoration(
            color: ref.watch(metricsStatusProvider).status == Loader.loaded
                ? getStatusColor()
                : const Color(0xffE4E6E7),
            borderRadius: BorderRadius.circular(15.r),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.max,
            children: [
              Container(
                width: 40.w,
                height: 35.h,
                padding: EdgeInsets.symmetric(horizontal: 8.w),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5.r),
                  color: AppColors.splash_underlay,
                ),
                child: Center(
                  child: SvgPicture.asset(
                    'asset/svg/$image.svg',
                    width: 20.w,
                    height: 20.w,
                  ),
                ),
              ),
              10.ph,
              CustomText(
                widget.metric,
                maxline: 2,
                color: const Color(0xff737B7D),
                fontSize: 13.sp,
                fontWeight: FontWeight.w700,
              ),
              const Spacer(),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (logged)
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.check_circle,
                          size: 16.r, color: const Color(0xff2A9341)),
                      4.pw,
                      Text('Logged',
                          style: TextStyle(
                              fontSize: 12.sp,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xff1F7A33))),
                    ])
                  else
                    const SizedBox.shrink(),
                  Container(
                    padding: EdgeInsets.all(5.w),
                    decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(5.r)),
                    child: Icon(
                      Icons.arrow_forward_ios_rounded,
                      size: 15.r,
                    ),
                  )
                ],
              ),
              10.ph
            ],
          ),
        )),
      ),
    );
  }
}

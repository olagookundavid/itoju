import 'package:itoju_mobile/features/widgets/date_pick_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:intl/intl.dart';
import 'package:itoju_mobile/core/colors/colors.dart';
import 'package:itoju_mobile/data/amounts.dart';
import 'package:itoju_mobile/data/medication_suggestions.dart';
import 'package:itoju_mobile/data/repositories/medication_repository.dart';
import 'package:itoju_mobile/features/dashboard/widgets/add_button.dart';
import 'package:itoju_mobile/features/metrics/notifiers/medication_notifier.dart';
import 'package:itoju_mobile/features/metrics/pages/medication_reminders.dart';
import 'package:itoju_mobile/features/metrics/widgets/medication_list.dart';
import 'package:itoju_mobile/features/widgets/app_loader.dart';
import 'package:itoju_mobile/features/widgets/back_button.dart';
import 'package:itoju_mobile/features/widgets/constants.dart';
import 'package:itoju_mobile/features/widgets/custom_button.dart';
import 'package:itoju_mobile/features/widgets/custom_text.dart';
import 'package:itoju_mobile/features/widgets/custom_text_field.dart';
import 'package:itoju_mobile/features/widgets/dates.dart';
import 'package:itoju_mobile/features/widgets/error_con.dart';
import 'package:itoju_mobile/features/widgets/top_note.dart';
import 'package:itoju_mobile/features/widgets/utills.dart';
import 'package:itoju_mobile/services/flush_bar_service.dart';

class MedicationMovement extends ConsumerStatefulWidget {
  const MedicationMovement(this.intialDate, {super.key});
  final DateTime intialDate;
  @override
  ConsumerState<ConsumerStatefulWidget> createState() =>
      _MedicationMovementState();
}

class _MedicationMovementState extends ConsumerState<MedicationMovement> {
  @override
  void initState() {
    isCreateVisible = true;
    selectedDate = widget.intialDate;
    SchedulerBinding.instance.addPostFrameCallback((timeStamp) {
      ref
          .read(medicationProvider.notifier)
          .getMedicationList(DateFormat('yyyy-MM-dd').format(selectedDate!));
      _loadSuggestions();
    });
    super.initState();
  }

  /// This person's past medications and reminders, offered under the name box
  /// so a regular medicine is one tap instead of retyping it every day.
  List<MedicationModel> _suggestions = const [];

  Future<void> _loadSuggestions() async {
    try {
      final s = await ref.read(medicationRepositoryProvider).suggestions();
      if (mounted) setState(() => _suggestions = s);
    } catch (_) {
      // Suggestions are a convenience; typing still works without them.
    }
  }

  /// Fills the form from a suggestion: name plus the dose, unit and quantity
  /// last used, all still editable before Done.
  void _useSuggestion(MedicationModel m) {
    setState(() {
      textCtrl.text = m.name.trim();
      if (m.dosage > 0) doseCtrl.text = formatAmount(m.dosage);
      if (dropdownItems.contains(m.metric)) metric = m.metric;
      if (m.quantity > 0) quantiyCtrl.text = formatAmount(m.quantity);
    });
  }

  Widget _suggestionChips() {
    final shown = filterMedSuggestions(_suggestions, textCtrl.text);
    if (shown.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(bottom: 8.h),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final m in shown)
              ActionChip(
                avatar: const Icon(Icons.history,
                    size: 16, color: AppColors.primaryColorPurple),
                label: Text(medSuggestionLabel(m)),
                onPressed: () => _useSuggestion(m),
              ),
          ],
        ),
      ),
    );
  }

  List<String> dropdownItems = ['mg', 'mcl', 'tsp'];
  String metric = 'mg';
  bool isCreateVisible = true;

  /// When the dose was taken. Starts as now; the person can change it, which
  /// matters when logging a day in the past.
  DateTime takenAt = DateTime.now();
  DateTime? selectedDate;
  bool isExtraNight = false;

  final TextEditingController textCtrl = TextEditingController();
  final TextEditingController doseCtrl = TextEditingController();
  final TextEditingController quantiyCtrl = TextEditingController();
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(medicationProvider);
    bool ifToday = (selectedDate == null ||
        ((selectedDate?.day == DateTime.now().day) &&
            (selectedDate?.month == DateTime.now().month)));
    return Scaffold(
      body: SafeArea(
          child: Padding(
        padding: EdgeInsets.all(10.w),
        child: SingleChildScrollView(
          child: Column(
            children: [
              SizedBox(
                height: 120.h,
                child: Column(
                  children: [
                    Row(
                      children: [
                        const CustomBackButton(),
                        const TopNote(
                          text: 'Have you had any medication today?',
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'Medication reminders',
                          icon: const Icon(Icons.notifications_active_outlined,
                              color: AppColors.primaryColorPurple),
                          onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const MedicationRemindersPage())),
                        ),
                      ],
                    ),
                    5.ph,
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        CustomText(
                          '${ifToday ? 'Today' : ''} ${DateFormat('EEE').format(selectedDate!)} ${(selectedDate)!.day} ${ifToday ? '' : DateFormat.MMM().format(selectedDate!)}',
                          color: AppColors.primaryColorPurple,
                          fontSize: 20.sp,
                          fontWeight: FontWeight.w600,
                        ),
                        CurvedButton(
                          width: 120.w,
                          height: 35.h,
                          text: 'Change',
                          onPressed: () {
                            showDatePicker(
                              context: context,
                              initialDate: selectedDate ?? DateTime.now(),
                              firstDate:
                                  DateTime.now().subtract(const Duration(days: 90)),
                              lastDate: DateTime.now(),
                            ).then((value) {
                              setState(() {});
                              if (value != null) {
                                selectedDate = value;
                              }
                              SchedulerBinding.instance
                                  .addPostFrameCallback((timeStamp) {
                                ref
                                    .read(medicationProvider.notifier)
                                    .getMedicationList(DateFormat('yyyy-MM-dd')
                                        .format(selectedDate!));
                              });
                            });
                          },
                        )
                      ],
                    ),
                    10.ph,
                  ],
                ),
              ),
              state.status == Loader.loading
                  ? const AppLoader()
                  : state.status == Loader.error
                      ? ErrorCon(
                          func: () {
                            SchedulerBinding.instance
                                .addPostFrameCallback((timeStamp) {
                              ref
                                  .read(medicationProvider.notifier)
                                  .getMedicationList(DateFormat('yyyy-MM-dd')
                                      .format(selectedDate!));
                            });
                          },
                        )
                      : Column(
                          children: [
                            state.medicationModels!.isEmpty
                                ? Visibility(
                                    visible: isCreateVisible,
                                    child: Column(
                                      children: [
                                        25.ph,
                                        Image.asset(
                                            'asset/png/no_medication.png'),
                                        10.ph
                                      ],
                                    ),
                                  )
                                : ListView.builder(
                                    physics: const NeverScrollableScrollPhysics(),
                                    itemCount: state.medicationModels!.length,
                                    shrinkWrap: true,
                                    itemBuilder: (context, index) {
                                      final medicationMetric = ref
                                          .watch(medicationProvider)
                                          .medicationModels![index];

                                      // Keyed by record (see Sleep).
                                      return MedicationList(
                                          key: ValueKey(medicationMetric.id),
                                          medicationModel: medicationMetric,
                                          date: DateFormat('yyyy-MM-dd')
                                              .format(selectedDate!));
                                    },
                                  ),
                            15.ph,
                            Visibility(
                              visible: isCreateVisible,
                              replacement: Container(
                                padding: EdgeInsets.symmetric(
                                    vertical: 7.h, horizontal: 10.w),
                                decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10.r),
                                    color: const Color(0xffEEEDF8),
                                    border:
                                        Border.all(color: const Color(0xffEEEDF8))),
                                width: double.infinity,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    7.ph,
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        CustomText(
                                          'Name of Medication',
                                          fontSize: 12.sp,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.primaryColorPurple,
                                        ),
                                        IconButton(
                                            onPressed: () {
                                              setState(() {
                                                isCreateVisible =
                                                    !isCreateVisible;
                                              });
                                            },
                                            icon: const Icon(
                                              Icons.cancel_outlined,
                                              color:
                                                  AppColors.primaryColorPurple,
                                            ))
                                      ],
                                    ),
                                    CustomTextField(
                                        filled: true,
                                        controller: textCtrl,
                                        onChanged: (_) => setState(() {})),
                                    _suggestionChips(),
                                    15.ph,
                                    CustomText(
                                      'Single Dosage',
                                      fontSize: 12.sp,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.primaryColorPurple,
                                    ),
                                    7.ph,
                                    Row(
                                      children: [
                                        Expanded(
                                            child: CustomTextField(
                                          filled: true,
                                          controller: doseCtrl,
                                          inputType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                        )),
                                        10.pw,
                                        DropdownExample(
                                          onChanged: (val) {
                                            metric = val!;
                                            setState(() {});
                                          },
                                          items: dropdownItems,
                                          hint: const Text(''),
                                          width: 70.w,
                                          value: metric,
                                        )
                                      ],
                                    ),
                                    15.ph,
                                    CustomText(
                                      'Quantity taken',
                                      fontSize: 12.sp,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.primaryColorPurple,
                                    ),
                                    7.ph,
                                    CustomTextField(
                                      filled: true,
                                      controller: quantiyCtrl,
                                      inputType: const TextInputType
                                          .numberWithOptions(decimal: true),
                                    ),
                                    15.ph,
                                    CustomText(
                                      'Time taken',
                                      fontSize: 12.sp,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.primaryColorPurple,
                                    ),
                                    7.ph,
                                    InkWell(
                                      key: const Key('medTimeTaken'),
                                      onTap: () async {
                                        final picked = await showOnlyTimePicker(
                                            context: context, initialDate: takenAt);
                                        if (picked == null) return; // cancelled
                                        setState(() => takenAt = picked);
                                      },
                                      child: WhiteContainer(
                                          text: DateFormatter.formatTime(
                                              takenAt.toString())),
                                    ),
                                    10.ph,
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        CurvedButton(
                                          text: 'Done',
                                          loading: ref
                                                  .watch(medicationProvider)
                                                  .postStatus ==
                                              Loader.loading,
                                          onPressed: () async {
                                            if (textCtrl.text.trim().isEmpty) {
                                              getAlert('Enter the name of the medication');
                                              return;
                                            }
                                            if (doseCtrl.text.trim().isEmpty ||
                                                quantiyCtrl.text.trim().isEmpty) {
                                              getAlert('Enter the dose and the quantity');
                                              return;
                                            }
                                            final dose =
                                                parseAmount(doseCtrl.text);
                                            final qty =
                                                parseAmount(quantiyCtrl.text);
                                            if (dose == null || qty == null) {
                                              getAlert(
                                                  'Enter the dose and quantity as numbers, e.g. 2.5');
                                              return;
                                            }
                                            final response = await ref
                                                .read(
                                                    medicationProvider.notifier)
                                                .createMedicationMetric(
                                                    DateFormat('yyyy-MM-dd')
                                                        .format(selectedDate!),
                                                    MedicationModel(
                                                        id: null,
                                                        time: DateFormatter
                                                            .formatTime(
                                                                takenAt.toString()),
                                                        metric: metric,
                                                        name: textCtrl.text,
                                                        dosage: dose,
                                                        quantity: qty));

                                            if (response
                                                .successMessage.isNotEmpty) {
                                              getAlert(response.successMessage,
                                                  isWarning: false);
                                              isCreateVisible = true;
                                              textCtrl.clear();
                                              doseCtrl.clear();
                                              quantiyCtrl.clear();
                                              takenAt = DateTime.now();
                                              _loadSuggestions();

                                              SchedulerBinding.instance
                                                  .addPostFrameCallback(
                                                      (timeStamp) async {
                                                ref
                                                    .read(medicationProvider
                                                        .notifier)
                                                    .getMedicationList(
                                                        DateFormat('yyyy-MM-dd')
                                                            .format(
                                                                selectedDate!));
                                              });
                                            } else if (response
                                                .responseMessage!.isNotEmpty) {
                                              getAlert(
                                                  response.responseMessage!);
                                            } else {
                                              getAlert(response.errorMessage);
                                            }
                                          },
                                          width: 150.w,
                                          height: 45.h,
                                        ),
                                      ],
                                    ),
                                    10.ph,
                                  ],
                                ),
                              ),
                              child: InkWell(
                                  onTap: () async {
                                    isCreateVisible = false;
                                    setState(() {});
                                  },
                                  child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        const AddButton(),
                                        7.pw,
                                        CustomText(
                                          'Add Medication record',
                                          fontSize: 15.sp,
                                          fontWeight: FontWeight.w500,
                                          color: AppColors.primaryColorPurple,
                                        )
                                      ])),
                            ),
                            10.ph,
                          ],
                        ),
            ],
          ),
        ),
      )),
    );
  }
}

class DropdownExample extends StatefulWidget {
  final List<String> items;
  final Widget hint;
  final double width;
  final Function(String?)? onChanged;
  final String? Function(String?)? validator;
  final String? value;

  const DropdownExample(
      {super.key,
      required this.items,
      this.width = 170,
      required this.hint,
      this.onChanged,
      this.validator,
      required this.value});

  @override
  DropdownExampleState createState() => DropdownExampleState();
}

class DropdownExampleState extends State<DropdownExample> {
  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 50.h,
      width: widget.width.w,
      padding: EdgeInsets.only(left: 7.w),
      decoration: BoxDecoration(
          color: AppColors.primaryColorPurple.withOpacity(0.1),
          borderRadius: BorderRadius.circular(8.r),
          border: Border.all(color: Colors.black12)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          elevation: 2,
          borderRadius: BorderRadius.circular(10.r),
          value: widget.value,
          hint: widget.hint,
          icon: Icon(
            Icons.arrow_drop_down_rounded,
            size: 30.r,
            color: AppColors.primaryColorPurple,
          ),
          style: TextStyle(
              color: AppColors.primaryColorPurple,
              fontSize: 18.sp,
              fontWeight: FontWeight.w600),
          onChanged: widget.onChanged,
          items: widget.items.map<DropdownMenuItem<String>>((String value) {
            return DropdownMenuItem<String>(
              value: value,
              child: SizedBox(
                child: Text(value),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

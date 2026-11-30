import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:itoju_mobile/core/app_info.dart';
import 'package:itoju_mobile/core/colors/colors.dart';
import 'package:itoju_mobile/features/profile/widgets/resources_webview.dart';

/// Settings > About: the app version, and the legal and support links that
/// exist. A row for something not set up yet (see app_info.dart) is left out
/// rather than shown dead.
class AboutSection extends StatelessWidget {
  const AboutSection({
    super.key,
    required this.onTerms,
    this.privacyUrl = kPrivacyPolicyUrl,
    this.supportEmail = kSupportEmail,
  });

  /// Opens the terms (the app shows them in a dialog).
  final VoidCallback onTerms;
  final String privacyUrl;
  final String supportEmail;

  Widget _row(BuildContext context,
      {Key? key, required IconData icon, required String text, String? trailing, VoidCallback? onTap}) {
    return InkWell(
      key: key,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 12.h),
        child: Row(children: [
          Icon(icon, size: 20.r, color: AppColors.primaryColorPurple),
          SizedBox(width: 12.w),
          Expanded(
            child: Text(text,
                style: TextStyle(
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w500,
                    color: AppColors.primaryColorPurple)),
          ),
          if (trailing != null)
            Text(trailing, style: TextStyle(fontSize: 13.sp, color: AppColors.hintGrey)),
          if (onTap != null && trailing == null)
            Icon(Icons.chevron_right, size: 20.r, color: AppColors.hintGrey),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(bottom: 4.h),
          child: Text('About',
              style: TextStyle(
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w600,
                  color: AppColors.primaryColorPurple)),
        ),
        _row(context,
            key: const Key('aboutVersion'),
            icon: Icons.info_outline,
            text: 'Version',
            trailing: '$kAppVersion ($kAppBuild)'),
        _row(context,
            key: const Key('aboutTerms'),
            icon: Icons.description_outlined,
            text: 'Terms and conditions',
            onTap: onTerms),
        if (privacyUrl.isNotEmpty)
          _row(context,
              key: const Key('aboutPrivacy'),
              icon: Icons.privacy_tip_outlined,
              text: 'Privacy policy',
              onTap: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => ResourceWebView(url: privacyUrl)))),
        if (supportEmail.isNotEmpty)
          _row(context,
              key: const Key('aboutSupport'),
              icon: Icons.mail_outline,
              text: 'Contact support',
              trailing: supportEmail,
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: supportEmail));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Copied $supportEmail')));
                }
              }),
      ],
    );
  }
}

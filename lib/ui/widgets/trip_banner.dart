import 'package:flutter/material.dart';
import '../../core/theme/app_color.dart';
import '../../core/theme/app_typography.dart';
import '../../services/engine/evidence_review_service.dart';
import '../screens/home/widgets/trip_landscape.dart';

const tripInk = AppColor.ink;
const tripMint = AppColor.brandTint;
const tripCanvas = AppColor.canvas;

AppBar tripBar(String title) => AppBar(
    backgroundColor: tripCanvas,
    surfaceTintColor: Colors.transparent,
    centerTitle: true,
    elevation: 0,
    leading: const BackButton(color: tripInk),
    title: Text(title, style: AppType.titleSmall));

class TripSaveBar extends StatelessWidget {
  const TripSaveBar({super.key, required this.onSave});
  final VoidCallback? onSave;
  @override
  Widget build(BuildContext context) => SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: AppColor.brand,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(54),
              shape: const StadiumBorder()),
          onPressed: onSave,
          icon: const Icon(Icons.check_rounded),
          label: const Text('Save trip')));
}

class TripBanner extends StatelessWidget {
  const TripBanner({super.key, required this.label, required this.child});
  final String label;
  final Widget child;
  @override
  Widget build(BuildContext context) => ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: ColoredBox(
          color: tripMint,
          child: Stack(children: [
            const Positioned.fill(
                child: RepaintBoundary(
                    child: CustomPaint(painter: TripLandscape()))),
            Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 16, 82),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(label,
                          style: AppType.bodyStrong.copyWith(color: tripInk)),
                      const SizedBox(height: 4),
                      Padding(
                          padding: const EdgeInsets.only(right: 82),
                          child: child),
                    ]))
          ])));
}

class TripDraftBanner extends StatelessWidget {
  const TripDraftBanner(
      {super.key,
      required this.distance,
      required this.method,
      required this.onChanged});
  final TextEditingController distance;
  final String method;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) => TripBanner(
      label: method,
      child: TextField(
          controller: distance,
          onChanged: onChanged,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: AppType.metricHero.copyWith(color: tripInk),
          cursorColor: tripInk,
          decoration: InputDecoration(
              labelText: 'Trip distance',
              floatingLabelBehavior: FloatingLabelBehavior.always,
              labelStyle: AppType.section.copyWith(color: tripInk),
              hintText: '0.0',
              hintStyle: AppType.metricHero.copyWith(color: AppColor.inkSubtle),
              suffix: const Text('km', style: AppType.metricSmall),
              filled: false,
              contentPadding: EdgeInsets.zero,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: const UnderlineInputBorder(
                  borderSide: BorderSide(color: tripInk)))));
}

class TripPanel extends StatelessWidget {
  const TripPanel({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children)));
}

class TripRouteFields extends StatelessWidget {
  const TripRouteFields(
      {super.key,
      required this.origin,
      required this.destination,
      this.logbook = false,
      this.personal = false});
  final TextEditingController origin, destination;
  final bool logbook, personal;
  @override
  Widget build(BuildContext context) => TripPanel(children: [
        for (final end in [false, true]) ...[
          if (end) const Divider(height: 1, indent: 40, color: tripCanvas),
          Row(children: [
            Icon(
                end
                    ? Icons.location_on_rounded
                    : Icons.radio_button_checked_rounded,
                size: 21,
                color: end ? AppColor.brand : AppColor.positive),
            const SizedBox(width: 14),
            Expanded(
                child: TextField(
                    controller: end ? destination : origin,
                    style: AppType.bodyStrong,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                        labelText: end
                            ? (personal ? 'To (optional)' : 'To')
                            : (logbook ? 'From (optional)' : 'From'),
                        hintText: end
                            ? 'Destination suburb or address'
                            : 'Starting suburb or depot',
                        labelStyle: AppType.secondary,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 10))))
          ])
        ]
      ]);
}

class TripChecks extends StatelessWidget {
  const TripChecks({super.key, required this.missing});
  final List<String> missing;
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color:
              missing.isEmpty ? AppColor.positiveTint : AppColor.attentionTint,
          borderRadius: BorderRadius.circular(18)),
      child: Row(children: [
        Icon(
            missing.isEmpty
                ? Icons.fact_check_outlined
                : Icons.info_outline_rounded,
            color:
                missing.isEmpty ? AppColor.positiveInk : AppColor.attentionInk),
        const SizedBox(width: 10),
        Expanded(
            child: Text(
                missing.isEmpty
                    ? 'Trip details entered. Check against your records.'
                    : 'Check ${missing.join(" · ")}',
                style: AppType.secondary.copyWith(color: tripInk)))
      ]));
}

class DraftChecks extends StatelessWidget {
  const DraftChecks(
      {super.key,
      required this.distance,
      required this.origin,
      required this.destination,
      required this.purpose,
      required this.dateConfirmed,
      this.personal = false,
      this.logbook = false});
  final TextEditingController distance, origin, destination, purpose;
  final bool dateConfirmed, logbook;
  final bool? personal;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([distance, origin, destination, purpose]),
      builder: (context, _) {
        final km = double.tryParse(distance.text.trim()) ?? 0;
        return TripChecks(missing: [
          if (!dateConfirmed) 'date',
          if (!km.isFinite || km <= 0) 'distance',
          if (personal == null) 'trip use',
          if (!logbook && origin.text.trim().isEmpty) 'start',
          if (personal != true && destination.text.trim().isEmpty)
            'destination',
          if (personal == false &&
              !EvidenceReviewService.hasMeaningfulBusinessPurpose(purpose.text))
            'work purpose',
        ]);
      });
}

import 'package:flutter/material.dart';
import '../../../../data/models/vehicle.dart';
import '../../../../services/vehicle/vehicle_classification_engine.dart';

double? parseDesignedPayload(String text) {
  final value = double.tryParse(text.trim());
  return VehicleClassificationEngine.validPayload(value) ? value : null;
}

int? parseSeatCount(String text) {
  final value = int.tryParse(text.trim());
  return VehicleClassificationEngine.validSeating(value) ? value : null;
}

/// Designed capability, not actual carried load, towing, or body artwork.
class VehicleCapacityFields extends StatelessWidget {
  const VehicleCapacityFields({
    super.key,
    required this.payload,
    required this.seats,
    required this.onChanged,
  });
  final TextEditingController payload, seats;
  final VoidCallback onChanged;
  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('vehicle-designed-payload'),
            controller: payload,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              labelText: 'Designed payload (kg)',
              helperText: 'Check vehicle specifications, not towing capacity.',
            ),
            onChanged: (_) => onChanged(),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('vehicle-seat-count'),
            controller: seats,
            keyboardType: TextInputType.number,
            decoration:
                const InputDecoration(labelText: 'Seats including driver'),
            onChanged: (_) => onChanged(),
          ),
        ],
      );
}

Future<({double? payload, int? seats})?> showVehicleCapacityDialog(
        BuildContext context, Vehicle vehicle) =>
    showDialog<({double? payload, int? seats})>(
      context: context,
      builder: (_) => _VehicleCapacityDialog(vehicle: vehicle),
    );

class _VehicleCapacityDialog extends StatefulWidget {
  const _VehicleCapacityDialog({required this.vehicle});
  final Vehicle vehicle;
  @override
  State<_VehicleCapacityDialog> createState() => _VehicleCapacityDialogState();
}

class _VehicleCapacityDialogState extends State<_VehicleCapacityDialog> {
  late final payload =
      TextEditingController(text: widget.vehicle.payloadKg?.toString() ?? '');
  late final seats = TextEditingController(
      text: widget.vehicle.seatingCapacity?.toString() ?? '');

  @override
  void dispose() {
    payload.dispose();
    seats.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final load = parseDesignedPayload(payload.text);
    final seatCount = parseSeatCount(seats.text);
    final preview =
        widget.vehicle.copyWith(payloadKg: load, seatingCapacity: seatCount);
    final complete = VehicleClassificationEngine.eligibility(preview) !=
        VehicleTaxEligibility.needsCapacity;
    return AlertDialog(
      title: const Text('Check vehicle capacity'),
      content: SingleChildScrollView(
          child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
              'Car methods require designed payload below 1,000 kg and fewer than 9 seats, including the driver.'),
          VehicleCapacityFields(
              payload: payload, seats: seats, onChanged: () => setState(() {})),
        ],
      )),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: complete
                ? () =>
                    Navigator.pop(context, (payload: load, seats: seatCount))
                : null,
            child: const Text('Confirm capacity')),
      ],
    );
  }
}

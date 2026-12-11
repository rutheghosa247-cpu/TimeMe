import 'package:flutter/material.dart';

/// Prominent disclosure shown before TimeMe asks the system for location
/// access (SRS privacy requirements; Google Play prominent-disclosure policy).
///
/// Pops `true` when the user agrees and `false` when they decline.
class LocationDisclosureDialog extends StatelessWidget {
  const LocationDisclosureDialog({super.key, required this.background});

  /// True when the request is for "Allow all the time" (automatic tracking
  /// while the app is closed), which needs the stronger wording.
  final bool background;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      icon: const Icon(Icons.my_location_outlined),
      title: Text(background
          ? 'Allow location in the background'
          : 'TimeMe uses your location'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              background
                  ? 'TimeMe collects location data to detect and time your '
                      'trips automatically, even when the app is closed or '
                      'not in use.'
                  : 'TimeMe collects location data to record where your trips '
                      'start and end and to time them accurately.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            const _Point(
                icon: Icons.timer_outlined,
                text: 'Location is used only for travel timing, maps and '
                    'weather for your area.'),
            const _Point(
                icon: Icons.phone_android_outlined,
                text: 'Trips are stored on this device. They are copied to '
                    'your account only if you sign in and agree to sync.'),
            const _Point(
                icon: Icons.route_outlined,
                text: 'Your full route is saved only if you turn on '
                    '"Save route path".'),
            const _Point(
                icon: Icons.cloud_outlined,
                text: 'When you search places, plan a route or check the '
                    'weather, the location involved is sent to the map, '
                    'routing or weather service to answer that request.'),
            const SizedBox(height: 4),
            Text(
              'You can turn location off at any time in your phone settings.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Not now'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Continue'),
        ),
      ],
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(text)),
          ],
        ),
      );
}

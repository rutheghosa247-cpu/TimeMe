const builtInTransportModes = ['walking', 'cycling', 'car', 'bus'];

String normalizeTransportMode(String mode) =>
    builtInTransportModes.contains(mode) ? mode : 'walking';

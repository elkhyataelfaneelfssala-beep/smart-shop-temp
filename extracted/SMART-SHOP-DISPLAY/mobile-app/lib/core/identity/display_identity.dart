class DisplayIdentity {
  DisplayIdentity({
    required this.ownerId,
    required this.screenId,
  }) {
    if (!RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(ownerId)) {
      throw ArgumentError('Invalid ownerId format.');
    }
    if (!RegExp(r'^[A-Za-z0-9_-]{1,160}$').hasMatch(screenId)) {
      throw ArgumentError('Invalid screenId format.');
    }
  }

  final String ownerId;
  final String screenId;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is DisplayIdentity &&
            other.ownerId == ownerId &&
            other.screenId == screenId;
  }

  @override
  int get hashCode => Object.hash(ownerId, screenId);
}

abstract interface class DisplayIdentityProvider {
  Future<DisplayIdentity> loadIdentity();
}

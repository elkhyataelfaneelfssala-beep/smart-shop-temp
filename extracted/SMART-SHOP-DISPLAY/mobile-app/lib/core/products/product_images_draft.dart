
/// Result of applying the product's remaining image capacity to a selection.
class ProductImageSelection {
  ProductImageSelection({
    required List<String> acceptedImages,
    required this.rejectedCount,
  }) : acceptedImages = List.unmodifiable(acceptedImages);

  final List<String> acceptedImages;
  final int rejectedCount;
}

/// Purely selects images that fit without removing or reordering existing ones.
ProductImageSelection selectProductImages({
  required List<String> currentImages,
  required List<String> selectedImages,
  int maxImages = ProductImagesDraft.maxImages,
}) {
  if (maxImages < 0 || currentImages.length > maxImages) {
    throw ArgumentError('The current image count must fit the image limit.');
  }
  final remaining = maxImages - currentImages.length;
  final accepted = selectedImages.take(remaining).toList(growable: false);
  return ProductImageSelection(
    acceptedImages: accepted,
    rejectedCount: selectedImages.length - accepted.length,
  );
}

/// Pure draft state for the product image editor.
///
/// Storage and UI concerns are injected by the editor. Newly saved paths remain
/// staged until [commit], and [cancel] removes only those staged paths.
class ProductImagesDraft {
  ProductImagesDraft({List<String> initialPaths = const []})
      : _originalPaths = List.unmodifiable(initialPaths),
        _paths = List<String>.of(initialPaths) {
    if (initialPaths.length > maxImages) {
      throw ArgumentError.value(initialPaths.length, 'initialPaths');
    }
  }

  static const int maxImages = 4;

  final List<String> _originalPaths;
  final List<String> _paths;
  final Set<String> _stagedPaths = <String>{};

  List<String> get paths => List.unmodifiable(_paths);
  List<String> get stagedPaths => List.unmodifiable(_stagedPaths);
  bool get canAdd => _paths.length < maxImages;

  /// Saves and stages one image. A failed save leaves the draft unchanged.
  /// Returns null when the four-image limit has already been reached.
  Future<String?> addImage(Future<String> Function() saveImage) async {
    if (!canAdd) return null;
    final path = await saveImage();
    _paths.add(path);
    _stagedPaths.add(path);
    return path;
  }

  /// Removes a staged file before changing draft references. If deletion
  /// fails, the reference and staged marker are both preserved.
  Future<void> removeImage(
    String path,
    Future<void> Function(String path) deleteImage,
  ) async {
    if (_stagedPaths.contains(path)) {
      await deleteImage(path);
      _stagedPaths.remove(path);
    }
    _paths.remove(path);
  }

  void setMain(String path) {
    if (!_paths.contains(path)) return;
    _paths.remove(path);
    _paths.insert(0, path);
  }

  /// Discards staged files and restores the original product references.
  Future<void> cancel(
    Future<void> Function(String path) deleteImage,
  ) async {
    for (final path in _stagedPaths.toList()) {
      await deleteImage(path);
      _stagedPaths.remove(path);
    }
    _paths
      ..clear()
      ..addAll(_originalPaths);
  }

  /// Marks the current draft as accepted by the owning product form.
  List<String> commit() {
    _stagedPaths.clear();
    return paths;
  }
}

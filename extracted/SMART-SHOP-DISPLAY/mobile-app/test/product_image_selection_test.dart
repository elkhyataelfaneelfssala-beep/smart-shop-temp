import 'package:flutter_test/flutter_test.dart';

import '../lib/core/products/product_images_draft.dart';

void main() {
  group('selectProductImages', () {
    test('accepts all four selected images for a product without images', () {
      const currentImages = <String>[];
      const selectedImages = <String>[
        'one.png',
        'two.png',
        'three.png',
        'four.png',
      ];

      final result = selectProductImages(
        currentImages: currentImages,
        selectedImages: selectedImages,
      );

      expect(result.acceptedImages, selectedImages);
      expect(result.rejectedCount, 0);
      expect(currentImages, isEmpty);
    });

    test('keeps two existing images and accepts only two of three selected', () {
      const currentImages = <String>['existing-one.png', 'existing-two.png'];
      const selectedImages = <String>[
        'new-one.png',
        'new-two.png',
        'new-three.png',
      ];

      final result = selectProductImages(
        currentImages: currentImages,
        selectedImages: selectedImages,
      );

      expect(result.acceptedImages, ['new-one.png', 'new-two.png']);
      expect(result.rejectedCount, 1);
      expect(currentImages, ['existing-one.png', 'existing-two.png']);
    });
  });
}

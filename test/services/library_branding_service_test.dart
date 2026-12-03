import 'package:flutter_test/flutter_test.dart';
import 'package:my123/services/library_branding_service.dart';

void main() {
  test('branding paths are scoped to exactly one authenticated owner', () {
    expect(
      LibraryBrandingService.libraryDocumentPath('owner-a'),
      'users/owner-a/libraries/default_library',
    );
    expect(
      LibraryBrandingService.logoStoragePath('owner-a'),
      'users/owner-a/libraries/default_library/branding/library_logo.jpg',
    );
    expect(
      LibraryBrandingService.logoStoragePath('owner-a'),
      isNot(contains('owner-b')),
    );
  });

  test('historical receipt name wins over current branding name', () {
    expect(
      LibraryBrandingService.resolveReceiptLibraryName(
        historicalLibraryName: 'Historical Library',
        currentLibraryName: 'Current Library',
        fallbackLibraryName: 'Library',
      ),
      'Historical Library',
    );
  });

  test('old receipt without snapshot name uses current library name', () {
    expect(
      LibraryBrandingService.resolveReceiptLibraryName(
        historicalLibraryName: '',
        currentLibraryName: 'Current Library',
        fallbackLibraryName: 'Library',
      ),
      'Current Library',
    );
  });
}

# Third-party notices

Inklus is GPL-3.0-or-later (see `LICENSE`). The additions in this fork are
under the same licence. This file records the licences of the packages added
on top of upstream inklus, each checked at its source when it was added.

| Package | Version | Licence | Checked at |
| --- | --- | --- | --- |
| `fsrs` (open-spaced-repetition/dart-fsrs) | 2.0.1 | MIT | https://pub.dev/packages/fsrs/license |
| `pdfrx` (espresso3389/pdfrx, PDFium) | 3.8.2 | MIT | https://pub.dev/packages/pdfrx/license |

## Notes

- `syncfusion_flutter_pdf` was tried for the PDF reader and removed: its
  Community/commercial licence requires registration and is not a free
  licence for an open-source project. Do not add it back without checking
  https://www.syncfusion.com/products/communitylicense first.
- The rest of the dependency tree is upstream inklus's; its own notices and
  the GPL text live in `LICENSE` and in the app's
  Settings → Credits and licences screen, which is generated from the
  `LicenseRegistry` entries in `lib/main.dart`.

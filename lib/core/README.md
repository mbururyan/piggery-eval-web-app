# lib/core: copies of the phone app's rules

These files are **exact copies** of the phone app's files with the same
paths under `piggery_evaluator/lib/`:

| Here (piggery_web/lib/core/)     | Phone (piggery_evaluator/lib/)   |
|----------------------------------|----------------------------------|
| constants/visit_template.dart    | constants/visit_template.dart    |
| models/visit.dart                | models/visit.dart                |
| models/farmer.dart               | models/farmer.dart               |
| utils/formatters.dart            | utils/formatters.dart            |
| utils/search_tokens.dart         | utils/search_tokens.dart         |
| utils/validators.dart            | utils/validators.dart            |
| services/projections.dart        | services/projections.dart        |
| services/analytics.dart          | services/analytics.dart          |
| services/pdf_report.dart         | services/pdf_report.dart         |

They hold the visit scoring, rating bands, projections, the Farmer and
Visit models, FCL weeks, phone normalising, search tokens and the
farmer's PDF report. The phone
and the web must show the same number for the same data, so:

1. **Never edit these files here.** Change the phone's file, then copy
   it over this one, unchanged.
2. **Check they match** before every deploy and after any rule change.
   From `piggery_web\`, run `dart tool/check_core_sync.dart`.
3. **Run the web tests** after copying: `flutter test`.

The same folder layout in both apps is deliberate: the files import each
other with relative paths (`../constants/visit_template.dart`), so an
identical layout lets them be byte-for-byte copies.

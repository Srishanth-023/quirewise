import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quirewise_mobile/screens/compress_presets.dart';
import 'package:quirewise_mobile/theme/ink_paper_theme.dart';

void main() {
  testWidgets('Compress presets report the domain preset value', (tester) async {
    var value = 'recommended';
    await tester.pumpWidget(
      MaterialApp(
        theme: InkPaperTheme.build(Brightness.dark),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => CompressPresetPicker(
              value: value,
              onChanged: (v) => setState(() => value = v),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Balanced'), findsOneWidget);
    await tester.tap(find.text('Smallest'));
    await tester.pump();
    expect(value, 'extreme');
    await tester.tap(find.text('Light'));
    await tester.pump();
    expect(value, 'less');
  });
}

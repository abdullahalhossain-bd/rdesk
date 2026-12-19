import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rdesk_app/ui/rdesk_ui.dart';

void main() {
  testWidgets('RDesk page header keeps its title visible on compact layouts', (tester) async {
    await tester.view.setPhysicalSize(const Size(360, 800));
    await tester.view.setDevicePixelRatio(1);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: RDeskPageHeader(
              title: 'Control centre',
              subtitle: 'Manage your remote sessions.',
              trailing: RDeskStatusBadge(label: 'ONLINE', color: RDeskTokens.accent),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Control centre'), findsOneWidget);
    expect(find.text('ONLINE'), findsOneWidget);
  });

  testWidgets('RDesk status badge exposes a descriptive semantic label', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RDeskStatusBadge(
            label: 'CONNECTED',
            color: RDeskTokens.accent,
          ),
        ),
      ),
    );

    expect(
      find.byWidgetPredicate((widget) => widget is Semantics && widget.properties.label == 'CONNECTED status'),
      findsOneWidget,
    );
  });
}

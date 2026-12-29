import 'package:feedpulse/feedpulse.dart';
import 'package:feedpulse/src/feedpulse_target.dart';
import 'package:feedpulse/src/target_resolver.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// main ブランチ相当: Element マップが空なら null（Web release で起きうるずれの再現）。
FeedpulseTargetData? mainStyleResolveFromHitPath({
  required List<RenderObject> hit,
  required Map<RenderObject, Element> elements,
}) {
  if (elements.isEmpty) return null;
  RenderObject? explicit;
  for (final ro in hit) {
    if (ro is RenderFeedpulseTarget && elements.containsKey(ro)) {
      explicit = ro;
      break;
    }
  }
  if (explicit == null && hit.every((ro) => !elements.containsKey(ro))) {
    return null;
  }
  return resolveTargetFromHitPath(hit: hit, elements: elements);
}

void main() {
  testWidgets('RenderFeedpulseTarget は Element マップが空でも id を返す', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: FeedpulseTarget(
          id: 'checkout_button',
          child: SizedBox(width: 120, height: 48),
        ),
      ),
    );
    final explicit = tester.renderObject<RenderFeedpulseTarget>(
      find.byType(FeedpulseTarget),
    );

    final data = resolveTargetFromHitPath(hit: [explicit], elements: {});

    expect(data, isNotNull);
    expect(data!.id, 'checkout_button');
    expect(data.rect, isNotNull);
    expect(data.rect!.w, greaterThan(0));
    expect(data.path, 'FeedpulseTarget');

    expect(
      mainStyleResolveFromHitPath(hit: [explicit], elements: {}),
      isNull,
      reason: 'main 相当の早期 return が入ると Web release 向け修正が無効になる',
    );
  });

  testWidgets('Element マップに無い RenderFeedpulseTarget を明示 ID として優先する', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: FeedpulseTarget(
            id: 'checkout_button',
            child: SizedBox(width: 120, height: 48, child: Text('購入する')),
          ),
        ),
      ),
    );
    final explicit = tester.renderObject<RenderFeedpulseTarget>(
      find.byType(FeedpulseTarget),
    );
    final scaffoldBox = tester.renderObject<RenderBox>(find.byType(Scaffold));
    final scaffoldElement = tester.element(find.byType(Scaffold));

    final data = resolveTargetFromHitPath(
      hit: [explicit, scaffoldBox],
      elements: {scaffoldBox: scaffoldElement},
    );

    expect(data, isNotNull);
    expect(data!.id, 'checkout_button');
    expect(data.rect!.w, lessThan(scaffoldBox.size.width));
  });
}

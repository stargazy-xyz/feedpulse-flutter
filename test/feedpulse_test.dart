import 'dart:async';
import 'dart:convert';

import 'package:feedpulse/feedpulse.dart';
import 'package:feedpulse/src/sanitize.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

const _allowedKeys = {'platform', 'screen', 'id', 'path', 'rect', 'label'};

/// #106 の target スキーマ（形のみ）に通るか。
void expectValidTarget(FeedpulseTargetData t, {int maxLabel = 80}) {
  final json = t.toJson();
  expect(_allowedKeys, containsAll(json.keys));
  expect(json['platform'], 'flutter');
  for (final k in ['screen', 'id', 'path', 'label']) {
    if (json.containsKey(k)) expect(json[k], isA<String>());
  }
  if (json['label'] != null) {
    expect(
      (json['label']! as String).runes.length,
      lessThanOrEqualTo(maxLabel),
    );
  }
  if (json['rect'] != null) {
    final r = json['rect']! as Map<String, Object?>;
    expect(r.keys.toSet(), {'x', 'y', 'w', 'h'});
    for (final v in r.values) {
      expect((v! as double).isFinite, isTrue);
    }
  }
  // JSON 化できる（NaN / Infinity が無い）。
  expect(() => jsonEncode(json), returnsNormally);
}

class _Harness extends StatelessWidget {
  const _Harness({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      Scaffold(body: Column(children: children));
}

void main() {
  late FeedpulseTargetPicker picker;
  FeedpulseTargetData? picked;
  var done = false;

  setUp(() {
    picker = FeedpulseTargetPicker();
    picked = null;
    done = false;
  });

  Future<void> startPick(WidgetTester tester) async {
    final ctx = tester.element(find.byType(Scaffold));
    unawaited(
      picker.pick(ctx).then((v) {
        picked = v;
        done = true;
      }),
    );
    await tester.pump();
  }

  testWidgets('FeedpulseTarget の id は内部の連続空白を畳まない', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: _Harness(
          children: [
            FeedpulseTarget(id: '  checkout  button  ', child: Text('購入する')),
          ],
        ),
      ),
    );
    await startPick(tester);
    await tester.tap(find.text('購入する'));
    await tester.pump();
    expect(done, isTrue);
    expect(picked!.id, 'checkout  button');
  });

  testWidgets('ルート破棄で pick は null で完了する', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: _Harness(
          children: [FeedpulseTarget(id: 'btn', child: Text('購入する'))],
        ),
      ),
    );
    await startPick(tester);
    expect(picker.isPicking, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(done, isTrue);
    expect(picked, isNull);
    expect(picker.isPicking, isFalse);
  });

  testWidgets('FeedpulseTarget の id が target.id に入る', (tester) async {
    var pressed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: _Harness(
          children: [
            FeedpulseTarget(
              id: 'checkout_button',
              child: ElevatedButton(
                onPressed: () => pressed++,
                child: const Text('購入する'),
              ),
            ),
          ],
        ),
      ),
    );

    await startPick(tester);
    expect(picker.isPicking, isTrue);
    await tester.tap(find.text('購入する'));
    await tester.pump();

    expect(done, isTrue);
    expect(picker.isPicking, isFalse);
    expect(pressed, 0, reason: 'ピッカーがタップを奪い、下のボタンは反応しない');
    final t = picked!;
    expect(t.platform, 'flutter');
    expect(t.id, 'checkout_button');
    expect(t.label, '購入する');
    expect(t.rect, isNotNull);
    expect(t.rect!.w, greaterThan(0));
    expect(t.path, endsWith('FeedpulseTarget'));
    expectValidTarget(t);

    // ピッカー終了後は通常どおりタップできる。
    await tester.tap(find.text('購入する'));
    expect(pressed, 1);
  });

  testWidgets('明示 ID が無いとき path / label で補う', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: _Harness(children: [Text('ようこそ', key: ValueKey('welcome'))]),
      ),
    );
    await startPick(tester);
    await tester.tap(find.text('ようこそ'));
    await tester.pump();

    final t = picked!;
    expect(t.id, isNull);
    expect(t.label, 'ようこそ');
    expect(t.path, isNotNull);
    expectValidTarget(t);
  });

  testWidgets('path に ValueKey の値（個人データになりうる）を含めない', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: _Harness(
          children: [
            Container(
              key: const ValueKey('secret@example.com'),
              child: const Text('ようこそ', key: ValueKey('user-42')),
            ),
          ],
        ),
      ),
    );
    await startPick(tester);
    await tester.tap(find.text('ようこそ'));
    await tester.pump();

    final path = picked!.path!;
    expect(path, isNot(contains('secret@example.com')));
    expect(path, isNot(contains('user-42')));
    expect(path, isNot(contains('[')));
  });

  testWidgets('Semantics ラベルを使う', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: _Harness(
          children: [
            Semantics(
              label: '閉じる',
              child: const SizedBox(
                width: 80,
                height: 40,
                child: ColoredBox(color: Colors.red),
              ),
            ),
          ],
        ),
      ),
    );
    await startPick(tester);
    await tester.tapAt(const Offset(40, 20));
    await tester.pump();
    expect(picked!.label, '閉じる');
  });

  testWidgets('ラベルは先頭 N 文字に切る', (tester) async {
    picker = FeedpulseTargetPicker(
      limits: const FeedpulseTargetLimits(maxLabel: 5),
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: _Harness(
          children: [FeedpulseTarget(id: 'long', child: Text('あいうえおかきくけこ'))],
        ),
      ),
    );
    await startPick(tester);
    await tester.tap(find.text('あいうえおかきくけこ'));
    await tester.pump();
    expect(picked!.label, 'あいうえお');
    expectValidTarget(picked!, maxLabel: 5);
  });

  testWidgets('TextField の入力値・obscureText を取得しない', (tester) async {
    final plain = TextEditingController(text: 'my-plain-input-value');
    final secret = TextEditingController(text: 'p@ssw0rd-SECRET');
    await tester.pumpWidget(
      MaterialApp(
        home: _Harness(
          children: [
            FeedpulseTarget(
              id: 'email_field',
              child: TextField(controller: plain),
            ),
            FeedpulseTarget(
              id: 'password_field',
              child: TextField(controller: secret, obscureText: true),
            ),
            TextField(
              controller: TextEditingController(text: 'no-id-field-value'),
            ),
          ],
        ),
      ),
    );

    final fields = find.byType(TextField);
    for (var i = 0; i < 3; i++) {
      picked = null;
      await startPick(tester);
      await tester.tap(fields.at(i));
      await tester.pump();
      final t = picked!;
      final dump = jsonEncode(t.toJson());
      expect(dump, isNot(contains('my-plain-input-value')));
      expect(dump, isNot(contains('p@ssw0rd')));
      expect(dump, isNot(contains('SECRET')));
      expect(dump, isNot(contains('no-id-field-value')));
      expect(t.label, isNull, reason: '入力欄ではラベルも返さない');
      expectValidTarget(t);
      if (i == 0) expect(t.id, 'email_field');
      if (i == 1) expect(t.id, 'password_field');
    }
  });

  testWidgets('入力欄を含む FeedpulseTarget の周囲を指してもラベルを返さない', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: _Harness(
          children: [
            FeedpulseTarget(
              id: 'form',
              child: Column(
                children: [
                  const Text('メールアドレス'),
                  TextField(
                    controller: TextEditingController(text: 'secret-value'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    await startPick(tester);
    await tester.tap(find.text('メールアドレス'));
    await tester.pump();
    expect(picked!.id, 'form');
    expect(picked!.label, isNull);
    expect(jsonEncode(picked!.toJson()), isNot(contains('secret-value')));
  });

  testWidgets('includeLabel: false ならラベルを返さない', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: _Harness(
          children: [
            FeedpulseTarget(id: 'x', includeLabel: false, child: Text('非公開')),
          ],
        ),
      ),
    );
    await startPick(tester);
    await tester.tap(find.text('非公開'));
    await tester.pump();
    expect(picked!.id, 'x');
    expect(picked!.label, isNull);
  });

  testWidgets('cancel() で null を返しオーバーレイを外す', (tester) async {
    var pressed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: _Harness(
          children: [
            ElevatedButton(onPressed: () => pressed++, child: const Text('go')),
          ],
        ),
      ),
    );
    await startPick(tester);
    picker.cancel();
    await tester.pump();
    expect(done, isTrue);
    expect(picked, isNull);
    expect(picker.isPicking, isFalse);
    await tester.tap(find.text('go'));
    expect(pressed, 1);
  });

  testWidgets('画面名: 引数が無ければ ModalRoute の名前', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        initialRoute: '/checkout',
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (_) => const _Harness(
            children: [FeedpulseTarget(id: 'a', child: Text('A'))],
          ),
        ),
      ),
    );
    await startPick(tester);
    await tester.tap(find.text('A'));
    await tester.pump();
    expect(picked!.screen, '/checkout');
  });

  testWidgets('画面名: 顧客が渡した名前を優先', (tester) async {
    picker = FeedpulseTargetPicker(screen: 'CheckoutScreen');
    await tester.pumpWidget(
      const MaterialApp(
        home: _Harness(
          children: [FeedpulseTarget(id: 'a', child: Text('A'))],
        ),
      ),
    );
    await startPick(tester);
    await tester.tap(find.text('A'));
    await tester.pump();
    expect(picked!.screen, 'CheckoutScreen');
  });

  testWidgets('再度 pick するとき前の選択はキャンセルされる', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: _Harness(
          children: [FeedpulseTarget(id: 'a', child: Text('A'))],
        ),
      ),
    );
    final ctx = tester.element(find.byType(Scaffold));
    final first = picker.pick(ctx);
    await tester.pump();
    final second = picker.pick(ctx);
    await tester.pump();
    expect(await first, isNull);
    await tester.tap(find.text('A'));
    await tester.pump();
    expect((await second)!.id, 'a');
  });

  group('サーバー上限（#106）', () {
    test('既定の上限は web TARGET_LIMITS と同じ', () {
      const l = FeedpulseTargetLimits();
      expect(l.maxScreen, 512);
      expect(l.maxId, 128);
      expect(l.maxPath, 512);
      expect(FeedpulseTargetLimits.serverMaxLabel, 200);
      expect(FeedpulseTargetLimits.serverMaxRectAbs, 1000000);
    });

    testWidgets('上限を超える設定でもサーバー上限に収める', (tester) async {
      picker = FeedpulseTargetPicker(
        limits: const FeedpulseTargetLimits(
          maxLabel: 1000,
          maxId: 1000,
          maxPath: 1000,
          maxScreen: 1000,
        ),
        screen: 's' * 600,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: _Harness(
            children: [FeedpulseTarget(id: 'i' * 300, child: Text('l' * 300))],
          ),
        ),
      );
      await startPick(tester);
      await tester.tap(find.byType(Text).first);
      await tester.pump();
      final t = picked!;
      expect(t.id, isNull);
      expect(t.label!.length, 200);
      expect(t.screen!.length, 512);
      expect(t.path!.length, lessThanOrEqualTo(512));
      expect(t.platform, 'flutter');
    });

    testWidgets('maxId を超える内側の ID は省き、祖先の ID は使わない', (tester) async {
      picker = FeedpulseTargetPicker(
        limits: const FeedpulseTargetLimits(maxId: 5),
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: _Harness(
            children: [
              FeedpulseTarget(
                id: 'outer',
                child: FeedpulseTarget(id: 'too-long', child: Text('内側')),
              ),
            ],
          ),
        ),
      );
      await startPick(tester);
      await tester.tap(find.text('内側'));
      await tester.pump();
      expect(picked!.id, isNull);
      expect(picked!.path, isNotNull);
    });

    testWidgets('maxPath が 0 以下でも ID があれば返す', (tester) async {
      for (final maxPath in [0, -1]) {
        picked = null;
        done = false;
        picker = FeedpulseTargetPicker(
          limits: FeedpulseTargetLimits(maxPath: maxPath),
        );
        await tester.pumpWidget(
          const MaterialApp(
            home: _Harness(
              children: [FeedpulseTarget(id: 'ok', child: Text('対象'))],
            ),
          ),
        );
        await startPick(tester);
        await tester.tap(find.text('対象'), warnIfMissed: false);
        await tester.pump();
        expect(done, isTrue, reason: 'maxPath: $maxPath');
        expect(picked!.id, 'ok', reason: 'maxPath: $maxPath');
        expect(picked!.path, isNull);
      }
    });

    testWidgets('path も ID も無ければ返さない', (tester) async {
      picker = FeedpulseTargetPicker(
        limits: const FeedpulseTargetLimits(maxPath: 0),
      );
      await tester.pumpWidget(
        const MaterialApp(home: _Harness(children: [Text('対象')])),
      );
      await startPick(tester);
      await tester.tap(find.text('対象'), warnIfMissed: false);
      await tester.pump();
      expect(done, isTrue);
      expect(picked, isNull);
    });

    testWidgets('path が無く ID が上限超過でも他の項目は返す', (tester) async {
      picker = FeedpulseTargetPicker(
        limits: const FeedpulseTargetLimits(maxId: 5, maxPath: 0),
        screen: 'home',
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: _Harness(
            children: [FeedpulseTarget(id: 'too-long', child: Text('対象'))],
          ),
        ),
      );
      await startPick(tester);
      await tester.tap(find.text('対象'));
      await tester.pump();
      final t = picked!;
      expect(t.id, isNull);
      expect(t.path, isNull);
      expect(t.screen, 'home');
      expect(t.label, '対象');
      expect(t.rect, isNotNull);
    });

    test('toJson は screen / path / label もサーバー上限に切り詰める', () {
      final json = FeedpulseTargetData(
        screen: 's' * 600,
        id: 'i' * 300,
        path: 'p' * 600,
        label: 'l' * 300,
      ).toJson();
      expect((json['screen']! as String).length, 512);
      expect(json.containsKey('id'), isFalse);
      expect((json['path']! as String).length, 512);
      expect((json['label']! as String).length, 200);
    });

    test('URL 形の screen は切らず、2048 を超えると省く', () {
      for (final prefix in [
        '/',
        'https://example.com/',
        'HTTP://example.com/',
      ]) {
        final exact = prefix + 'a' * (2048 - prefix.length);
        expect(FeedpulseTargetData(screen: exact).toJson()['screen'], exact);
        expect(
          FeedpulseTargetData(screen: '${exact}a')
              .toJson()
              .containsKey('screen'),
          isFalse,
        );
      }
      final long = '/${'a' * 600}';
      expect(sanitizeTargetScreen(' \n$long\u0000 ', 100), long);
      expect(sanitizeTargetScreen('\u0080$long'), long);
    });

    testWidgets('ピッカー経由の URL 形 screen は切らない', (tester) async {
      final url = 'https://example.com/${'a' * 600}';
      picker = FeedpulseTargetPicker(screen: url);
      await tester.pumpWidget(
        const MaterialApp(
          home: _Harness(
            children: [FeedpulseTarget(id: 'a', child: Text('A'))],
          ),
        ),
      );
      await startPick(tester);
      await tester.tap(find.text('A'));
      await tester.pump();
      expect(picked!.screen, url);
      expect(picked!.toJson()['screen'], url);
    });

    test('http / https 以外の scheme に見える screen は省く', () {
      for (final screen in [
        'Settings:Profile',
        ' myapp://home ',
        '\u0085myapp:x',
        'MYAPP:x',
      ]) {
        expect(sanitizeTargetScreen(screen), isNull);
        expect(
          FeedpulseTargetData(screen: screen).toJson().containsKey('screen'),
          isFalse,
        );
      }
      for (final screen in [
        'Settings',
        'https://example.com/a:b',
        '/a:b',
        '設定: 通知',
        'http:foo',
      ]) {
        expect(sanitizeTargetScreen(screen), screen);
      }
    });

    test('UTF-16 長で切る（サロゲートペアを割らない）', () {
      final out = sanitizeTargetString('😀' * 5, 5)!;
      expect(out.length, 4);
      expect(out, '😀😀');
    });
  });

  group('sanitizeTargetString', () {
    test('制御文字を除き空白を畳み rune 単位で切る', () {
      expect(sanitizeTargetString('a\u0000b\n\tc', 10), 'a b c');
      expect(sanitizeTargetString('😀😀😀😀', 4), '😀😀');
      expect(sanitizeTargetString('   ', 5), isNull);
      expect(sanitizeTargetString(null, 5), isNull);
    });
  });

  group('FeedpulseTargetData.toJson', () {
    test('制御文字と前後の空白を除いて 128 以内の ID はそのまま送る', () {
      final id = 'i' * 128;
      expect(FeedpulseTargetData(id: ' \u0001$id  ').toJson()['id'], id);
    });

    test('指定した上限を超える ID は切り詰めず省く', () {
      expect(sanitizeTargetId('abc', 3), 'abc');
      expect(sanitizeTargetId('abcd', 3), isNull);
    });

    test('直接指定された ID はサーバー上限を超えると省く', () {
      final target = FeedpulseTargetData(id: '${'a' * 127}😀', label: 'label');
      final json = target.toJson();
      expect(json.containsKey('id'), isFalse);
      expect(json['label'], 'label');
      expect(FeedpulseTargetData(id: '  a  b\nc  ').toJson()['id'], 'a  bc');
      expect(
        FeedpulseTargetData(id: '${'a' * 126}😀').toJson()['id'],
        '${'a' * 126}😀',
      );
    });
    test('null を含めず rect は x/y/w/h', () {
      const t = FeedpulseTargetData(
        id: 'a',
        rect: FeedpulseRect(x: 1, y: 2, w: 3, h: 4),
      );
      expect(t.toJson(), {
        'platform': 'flutter',
        'id': 'a',
        'rect': {'x': 1.0, 'y': 2.0, 'w': 3.0, 'h': 4.0},
      });
    });
  });
}

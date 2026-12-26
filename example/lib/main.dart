import 'package:feedpulse/feedpulse.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // 自分のプロジェクトの公開鍵（pk_...）に置き換える。アプリの登録が必要。
  Feedpulse.configure(publicKey: 'pk_your_public_key');
  runApp(const ExampleApp());
}

class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(home: HomePage());
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _picker = FeedpulseTargetPicker();
  String _result = '（未選択）';
  FeedpulseTargetData? _target;

  Future<void> _pick() async {
    final future = _picker.pick(context);
    // 選択中は全画面のオーバーレイが画面内のタップを奪うため、キャンセルは
    // その上に重ねたボタンで受ける。
    final cancel = OverlayEntry(
      builder: (_) => Positioned(
        left: 0,
        right: 0,
        bottom: 32,
        child: Center(
          child: FilledButton(
            onPressed: _picker.cancel,
            child: const Text('キャンセル'),
          ),
        ),
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(cancel);
    final target = await future;
    cancel.remove();
    cancel.dispose();
    if (!mounted) return;
    setState(() {
      _target = target;
      _result = target == null ? 'キャンセル' : '${target.toJson()}';
    });
  }

  /// config 取得 → 入力検証 → 送信。失敗は FeedpulseException。
  Future<void> _send() async {
    try {
      final config = await Feedpulse.refreshConfig();
      final form = config.form('bug');
      if (form == null) {
        setState(() => _result = "slug 'bug' のフォームが無い");
        return;
      }
      final subject = form.blocks.firstWhere(
        (b) => b.label == '件名',
        orElse: () => form.blocks.first,
      );
      final receipt = await Feedpulse.submit(
        formId: form.id,
        fields: {subject.id: 'サンプルからの送信'},
        target: _target,
      );
      setState(() => _result = '送信済み: ${receipt.id}');
    } on FeedpulseException catch (e) {
      setState(() => _result = '$e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Feedpulse')),
    body: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FeedpulseTarget(
            id: 'checkout_button',
            child: ElevatedButton(onPressed: () {}, child: const Text('購入する')),
          ),
          const SizedBox(height: 16),
          const FeedpulseTarget(
            id: 'email_field',
            child: TextField(decoration: InputDecoration(labelText: 'Email')),
          ),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: _pick, child: const Text('該当箇所を選ぶ')),
          FilledButton(onPressed: _send, child: const Text('送信')),
          const SizedBox(height: 16),
          Text(_result),
        ],
      ),
    ),
  );
}

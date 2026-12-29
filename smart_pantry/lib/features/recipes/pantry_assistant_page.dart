import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/food_item.dart';
import '../../theme/pantry_theme.dart';
import 'pantry_assistant.dart';
import 'pantry_gemini_client.dart';
import 'recipe.dart';

class PantryAssistantPage extends StatefulWidget {
  const PantryAssistantPage({
    required this.pantry,
    required this.catalog,
    this.gemini,
    this.onRetry,
    super.key,
  });

  final AsyncValue<List<FoodItem>> pantry;
  final List<Recipe> catalog;
  final PantryGeminiClient? gemini;
  final VoidCallback? onRetry;

  @override
  State<PantryAssistantPage> createState() => _PantryAssistantPageState();
}

class _PantryAssistantPageState extends State<PantryAssistantPage> {
  static const _starters = [
    'What can I cook?',
    'What expires first?',
    'What can I make with spinach?',
  ];

  final _input = TextEditingController();
  final _messages = ScrollController();
  final _history =
      <({String question, PantryAssistantReply? reply, String? error})>[];
  Recipe? _lastRecipe;
  bool get _sending =>
      _history.isNotEmpty &&
      _history.last.reply == null &&
      _history.last.error == null;
  List<FoodItem>? get _readyPantry =>
      widget.pantry.isLoading ? null : widget.pantry.asData?.value;

  @override
  void dispose() {
    _input.dispose();
    _messages.dispose();
    super.dispose();
  }

  Future<void> _send(String question, {bool retry = false}) async {
    final pantry = _readyPantry;
    final gemini = widget.gemini;
    final prompt = question.trim();
    if (_sending || prompt.isEmpty || (gemini == null && pantry == null)) {
      return;
    }
    final catalog = widget.catalog;
    final previousRecipe = _lastRecipe;
    final recentTurns = _history.reversed
        .where((turn) => turn.reply != null)
        .take(4)
        .toList()
        .reversed
        .map((turn) => (question: turn.question, answer: turn.reply!.text));
    setState(() {
      if (retry) _history.removeLast();
      final reply = gemini == null
          ? answerPantryQuestion(
              prompt,
              pantry: pantry!,
              catalog: catalog,
              previousRecipe: previousRecipe,
            )
          : null;
      _history.add((question: prompt, reply: reply, error: null));
      _lastRecipe = reply?.recipe ?? _lastRecipe;
    });
    if (!retry) _input.clear();
    _showLatest();
    if (gemini == null) return;

    PantryAssistantReply? reply;
    String? error;
    try {
      reply = await gemini.answer(
        prompt,
        pantry: pantry ?? const [],
        pantryAvailable: pantry != null,
        catalog: catalog,
        history: recentTurns,
        previousRecipe: previousRecipe,
      );
    } on PantryGeminiException catch (problem) {
      error = problem.message;
    } catch (_) {
      error = 'Couldn’t get a reply. Try again.';
    }
    if (!mounted) return;
    setState(() {
      _history[_history.length - 1] = (
        question: prompt,
        reply: reply,
        error: error,
      );
      _lastRecipe = reply?.recipe ?? _lastRecipe;
    });
    _showLatest();
  }

  void _showLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _messages.hasClients) _messages.jumpTo(0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final available = _readyPantry != null;
    final canSend = (available || widget.gemini != null) && !_sending;
    return Scaffold(
      appBar: AppBar(title: const Text('Pantry Assistant')),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView.builder(
                controller: _messages,
                reverse: _history.isNotEmpty,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(16),
                itemCount: _history.length + 1,
                itemBuilder: (context, index) {
                  if (index == _history.length) {
                    return const _ReplyBubble(
                      text: 'Ask me what you can cook, what expires first, or what you still need for a recipe.',
                    );
                  }
                  final turn = _history[_history.length - 1 - index];
                  final recipe = turn.reply?.recipe;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 420),
                          margin: const EdgeInsets.only(bottom: 12, left: 36),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: pine,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text(
                            turn.question,
                            style: const TextStyle(color: Colors.white),
                          ),
                        ),
                      ),
                      _ReplyBubble(
                        text: turn.reply?.text ?? turn.error ?? '…',
                        onRetry: index == 0 && turn.error != null
                            ? () => _send(turn.question, retry: true)
                            : null,
                        onRecipe: recipe == null
                            ? null
                            : () => Navigator.of(context).pop(recipe),
                      ),
                    ],
                  );
                },
              ),
            ),
            if (!available)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.pantry.hasError
                            ? 'Could not refresh your pantry.'
                            : 'Loading your pantry…',
                      ),
                    ),
                    if (widget.pantry.hasError && widget.onRetry != null)
                      TextButton(
                        onPressed: widget.onRetry,
                        child: const Text('Retry'),
                      ),
                  ],
                ),
              ),
            if (canSend && _history.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final prompt in _starters)
                      ActionChip(
                        label: Text(prompt),
                        onPressed: () => _send(prompt),
                      ),
                  ],
                ),
              ),
            if (widget.gemini != null && _history.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  'Gemini uses your pantry items and recent chat to answer.',
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      enabled: canSend,
                      maxLength: 250,
                      decoration: InputDecoration(
                        hintText: widget.gemini == null
                            ? 'Ask about your pantry'
                            : 'Ask a question',
                        counterText: '',
                      ),
                      textInputAction: TextInputAction.send,
                      onSubmitted: _send,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ValueListenableBuilder(
                    valueListenable: _input,
                    builder: (context, value, _) => IconButton.filled(
                      tooltip: 'Send question',
                      onPressed: canSend && value.text.trim().isNotEmpty
                          ? () => _send(value.text)
                          : null,
                      icon: const Icon(Icons.send_rounded),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReplyBubble extends StatelessWidget {
  const _ReplyBubble({required this.text, this.onRecipe, this.onRetry});

  final String text;
  final VoidCallback? onRecipe;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Container(
      constraints: const BoxConstraints(maxWidth: 520),
      margin: const EdgeInsets.only(bottom: 16, right: 36),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: lime,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Retry reply')),
          if (onRecipe != null)
            TextButton.icon(
              onPressed: onRecipe,
              icon: const Icon(Icons.restaurant_menu),
              label: const Text('View recipe'),
            ),
        ],
      ),
    ),
  );
}

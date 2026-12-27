import 'package:flutter/material.dart';

import 'recipe_note_store.dart';

class RecipeNoteSection extends StatefulWidget {
  const RecipeNoteSection({required this.store, super.key});

  final RecipeNoteStore store;

  @override
  State<RecipeNoteSection> createState() => _RecipeNoteSectionState();
}

class _RecipeNoteSectionState extends State<RecipeNoteSection> {
  final _formKey = GlobalKey<FormState>();
  late Future<RecipeNote?> _note = widget.store.read();
  bool _editing = false;
  bool _busy = false;
  String _draft = '';

  void _edit(RecipeNote? note) => setState(() {
    _draft = note?.text ?? '';
    _editing = true;
  });

  Future<void> _save(RecipeNote? note) async {
    if (_busy || !_formKey.currentState!.validate()) return;
    final text = _draft.trim();
    await _changeNote(
      () =>
          note == null ? widget.store.create(text) : widget.store.update(text),
      'Could not save your note. Please try again.',
    );
  }

  Future<void> _delete() => _changeNote(() async {
    await widget.store.delete();
    return null;
  }, 'Could not delete your note. Please try again.');

  Future<void> _changeNote(
    Future<RecipeNote?> Function() change,
    String errorMessage,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final note = await change();
      if (!mounted) return;
      setState(() {
        _note = Future.value(note);
        _editing = false;
      });
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(errorMessage)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('My note', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          FutureBuilder<RecipeNote?>(
            future: _note,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (snapshot.hasError) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Could not load your note.'),
                    TextButton(
                      onPressed: () =>
                          setState(() => _note = widget.store.read()),
                      child: const Text('Retry note'),
                    ),
                  ],
                );
              }
              final note = snapshot.data;
              return _editing ? _editor(note) : _preview(note);
            },
          ),
        ],
      ),
    ),
  );

  Widget _preview(RecipeNote? note) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(note?.text ?? 'Save a cooking tip on this device.'),
      const SizedBox(height: 4),
      Wrap(
        spacing: 8,
        children: [
          TextButton.icon(
            onPressed: _busy ? null : () => _edit(note),
            icon: Icon(note == null ? Icons.add : Icons.edit_outlined),
            label: Text(note == null ? 'Add note' : 'Edit note'),
          ),
          if (note != null)
            TextButton.icon(
              onPressed: _busy ? null : _delete,
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete note'),
            ),
        ],
      ),
    ],
  );

  Widget _editor(RecipeNote? note) => Form(
    key: _formKey,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          initialValue: _draft,
          enabled: !_busy,
          minLines: 2,
          maxLines: 4,
          maxLength: 500,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Recipe note'),
          onChanged: (value) => _draft = value,
          validator: (value) => value == null || value.trim().isEmpty
              ? 'Enter a note before saving.'
              : null,
        ),
        Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: _busy ? null : () => _save(note),
              child: Text(_busy ? 'Saving…' : 'Save note'),
            ),
            TextButton(
              onPressed: _busy ? null : () => setState(() => _editing = false),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ],
    ),
  );
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mediavore/core/di/injection.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/widgets/app_message.dart';
import 'package:mediavore/features/books/domain/entities/book.dart';
import 'package:mediavore/features/books/domain/entities/book_sources.dart';
import 'package:mediavore/features/books/domain/entities/library_book.dart';
import 'package:mediavore/features/books/domain/repositories/book_library_repository.dart';
import 'package:mediavore/features/books/domain/services/isbn.dart';

/// Form to add a book the search does not find: title, authors, pages and an
/// optional ISBN. Pops with the created [LibraryBook] (status « À lire »).
class ManualBookFormPage extends StatefulWidget {
  const ManualBookFormPage({super.key, this.initialTitle, this.repository});

  /// Prefills the title (e.g. the query that found nothing).
  final String? initialTitle;

  /// Defaults to the registered [BookLibraryRepository].
  final BookLibraryRepository? repository;

  static const Key titleFieldKey = Key('manualBook.title');
  static const Key authorsFieldKey = Key('manualBook.authors');
  static const Key pagesFieldKey = Key('manualBook.pages');
  static const Key isbnFieldKey = Key('manualBook.isbn');
  static const Key saveButtonKey = Key('manualBook.save');

  /// Generates a local `sourceId` for a book of source `manual`.
  @visibleForTesting
  static String newSourceId(DateTime now) =>
      'm${now.microsecondsSinceEpoch.toRadixString(36)}';

  @override
  State<ManualBookFormPage> createState() => _ManualBookFormPageState();
}

class _ManualBookFormPageState extends State<ManualBookFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title = TextEditingController(
    text: widget.initialTitle ?? '',
  );
  final _authors = TextEditingController();
  final _pages = TextEditingController();
  final _isbn = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _authors.dispose();
    _pages.dispose();
    _isbn.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    final repository = widget.repository ?? locator<BookLibraryRepository>();
    try {
      final book = Book(
        title: _title.text.trim(),
        authors: [
          for (final a in _authors.text.split(','))
            if (a.trim().isNotEmpty) a.trim(),
        ],
        pageCount: int.tryParse(_pages.text.trim()),
        isbn: Isbn.toIsbn13(_isbn.text),
      );
      final saved = await repository.addBook(
        book,
        source: BookSources.manual,
        sourceId: ManualBookFormPage.newSourceId(DateTime.now()),
      );
      if (mounted) Navigator.of(context).pop(saved);
    } catch (e) {
      debugPrint('ManualBookFormPage: save failed: $e');
      if (mounted) {
        showAppMessage(context.l10n.manualMediaSaveError);
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.manualBookAddTitle)),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            TextFormField(
              key: ManualBookFormPage.titleFieldKey,
              controller: _title,
              autofocus: widget.initialTitle == null,
              decoration: InputDecoration(
                labelText: l10n.manualMediaTitleLabel,
                border: const OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.next,
              validator: (v) => (v == null || v.trim().isEmpty)
                  ? l10n.manualMediaTitleRequired
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: ManualBookFormPage.authorsFieldKey,
              controller: _authors,
              decoration: InputDecoration(
                labelText: l10n.manualBookAuthorsLabel,
                border: const OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: ManualBookFormPage.pagesFieldKey,
              controller: _pages,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: l10n.manualBookPagesLabel,
                border: const OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.next,
              validator: (v) {
                final text = v?.trim() ?? '';
                if (text.isEmpty) return null;
                final pages = int.tryParse(text);
                return pages == null || pages <= 0
                    ? l10n.bookPageCountInvalid
                    : null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: ManualBookFormPage.isbnFieldKey,
              controller: _isbn,
              keyboardType: TextInputType.text,
              decoration: InputDecoration(
                labelText: l10n.manualBookIsbnLabel,
                border: const OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _save(),
              validator: (v) {
                final text = v?.trim() ?? '';
                if (text.isEmpty) return null;
                return Isbn.toIsbn13(text) == null
                    ? l10n.manualBookIsbnInvalid
                    : null;
              },
            ),
            const SizedBox(height: 24),
            FilledButton(
              key: ManualBookFormPage.saveButtonKey,
              onPressed: _saving ? null : _save,
              child: Text(l10n.manualMediaSave),
            ),
          ],
        ),
      ),
    );
  }
}

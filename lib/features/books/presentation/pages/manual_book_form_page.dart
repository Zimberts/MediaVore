import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mediavore/core/constants/storage_keys.dart';
import 'package:mediavore/core/di/injection.dart';
import 'package:mediavore/core/di/locator_lookup.dart';
import 'package:mediavore/core/error/exceptions.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/security/google_books_key_store.dart';
import 'package:mediavore/core/widgets/app_dialog.dart';
import 'package:mediavore/core/widgets/app_message.dart';
import 'package:mediavore/core/widgets/code_scanner_sheet.dart';
import 'package:mediavore/features/books/domain/entities/book.dart';
import 'package:mediavore/features/books/domain/entities/book_sources.dart';
import 'package:mediavore/features/books/domain/entities/book_status.dart';
import 'package:mediavore/features/books/domain/entities/library_book.dart';
import 'package:mediavore/features/books/domain/repositories/book_library_repository.dart';
import 'package:mediavore/features/books/domain/repositories/book_repository.dart';
import 'package:mediavore/features/books/domain/services/isbn.dart';
import 'package:mediavore/features/settings/presentation/pages/google_books_key_page.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Prefill of the form or add-to-library choice of a book found by ISBN.
enum _FoundBookAction { add, fill }

/// Form to add a book the search does not find: title, authors, pages and an
/// optional ISBN. Pops with the created [LibraryBook] (status « À lire »).
class ManualBookFormPage extends StatefulWidget {
  const ManualBookFormPage({
    super.key,
    this.initialTitle,
    this.repository,
    this.bookRepository,
    this.scannerBuilder,
    this.googleBooksKeyStore,
    this.prefs,
  });

  /// Prefills the title (e.g. the query that found nothing).
  final String? initialTitle;

  /// Defaults to the registered [BookLibraryRepository].
  final BookLibraryRepository? repository;

  /// Defaults to the registered [BookRepository] (ISBN lookup).
  final BookRepository? bookRepository;

  /// Builds the camera view when scanning an ISBN; tests replace it, the
  /// camera being unavailable there.
  final CodeScannerBuilder? scannerBuilder;

  /// Defaults to the registered [GoogleBooksKeyStore]; the key prompt is only
  /// offered when none is set.
  final GoogleBooksKeyStore? googleBooksKeyStore;

  /// Defaults to [SharedPreferences.getInstance]; holds the « don't ask me
  /// again » flag.
  final SharedPreferences? prefs;

  static const Key titleFieldKey = Key('manualBook.title');
  static const Key authorsFieldKey = Key('manualBook.authors');
  static const Key pagesFieldKey = Key('manualBook.pages');
  static const Key isbnFieldKey = Key('manualBook.isbn');
  static const Key isbnLookupKey = Key('manualBook.isbnLookup');
  static const Key isbnScanKey = Key('manualBook.isbnScan');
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

  /// Field error of the ISBN lookup (an invalid ISBN or an empty field).
  /// Kept apart from the form validator, which would also flag the title.
  String? _isbnError;
  bool _saving = false;
  bool _lookingUp = false;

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

  /// Looks up [scannedIsbn] (already normalized) or the typed ISBN. The
  /// field error is shown first, and a running lookup ignores extra calls.
  Future<void> _lookupIsbn([String? scannedIsbn]) async {
    if (_lookingUp) return;
    final isbn13 = scannedIsbn ?? Isbn.toIsbn13(_isbn.text);
    if (isbn13 == null) {
      // Only the ISBN field is flagged: the whole-form validator would also
      // complain about the missing title, and an empty field gets a hint
      // instead of silently doing nothing.
      setState(() {
        _isbnError = _isbn.text.trim().isEmpty
            ? context.l10n.manualBookIsbnEmpty
            : context.l10n.manualBookIsbnInvalid;
      });
      return;
    }
    setState(() {
      _lookingUp = true;
      _isbnError = null;
    });
    final repository = widget.bookRepository ?? locator<BookRepository>();
    try {
      final book = await repository.fetchBookByIsbn(isbn13);
      if (!mounted) return;
      // The lookup is over: stop the indicator before showing a dialog or a
      // message, otherwise it would keep animating underneath them.
      setState(() => _lookingUp = false);
      if (book == null) {
        await _onLookupMiss(isbn13);
        return;
      }
      await _showFoundDialog(book);
    } on QuotaExceededException {
      debugPrint('ManualBookFormPage: ISBN lookup quota exceeded');
      if (!mounted) return;
      setState(() => _lookingUp = false);
      showAppMessage(context.l10n.googleBooksQuotaExceeded);
    } on InvalidApiKeyException {
      debugPrint('ManualBookFormPage: ISBN lookup rejected the API key');
      if (!mounted) return;
      setState(() => _lookingUp = false);
      showAppMessage(context.l10n.googleBooksInvalidApiKey);
    } on AppException catch (e) {
      debugPrint('ManualBookFormPage: ISBN lookup failed: $e');
      if (!mounted) return;
      setState(() => _lookingUp = false);
      showAppMessage(context.l10n.manualBookLookupError);
    }
  }

  /// After a lookup found nothing: when no Google Books key is set, offers to
  /// add one (unless the user asked never to see this again), then retries.
  /// Otherwise reports the miss.
  Future<void> _onLookupMiss(String isbn13) async {
    final l10n = context.l10n;
    final keyStore =
        widget.googleBooksKeyStore ?? locateOrNull<GoogleBooksKeyStore>();
    // Without a key store the miss is reported right away: readable from the
    // settings page, a missing registration must not trigger the prompt.
    if (keyStore == null || keyStore.hasValue) {
      if (mounted) showAppMessage(l10n.manualBookIsbnNotFound);
      return;
    }
    final prefs = widget.prefs ?? await SharedPreferences.getInstance();
    final dismissed =
        prefs.getBool(StorageKeys.googleBooksKeyPromptDismissed) ?? false;
    if (!mounted) return;
    if (dismissed) {
      showAppMessage(l10n.manualBookIsbnNotFound);
      return;
    }
    var dontAskAgain = false;
    final addKey = await showAppDialog<bool>(
      context: context,
      title: l10n.googleBooksKeyPromptTitle,
      message: l10n.googleBooksKeyPromptMessage,
      content: StatefulBuilder(
        builder: (context, setState) => CheckboxListTile(
          value: dontAskAgain,
          onChanged: (checked) =>
              setState(() => dontAskAgain = checked ?? false),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.googleBooksKeyPromptDismiss),
        ),
      ),
      actions: [
        AppDialogAction(label: l10n.googleBooksKeyPromptNotNow, value: false),
        AppDialogAction(label: l10n.googleBooksKeyPromptAddKey, value: true),
      ],
    );
    if (dontAskAgain) {
      await prefs.setBool(StorageKeys.googleBooksKeyPromptDismissed, true);
    }
    if (!mounted || addKey != true) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            GoogleBooksKeyPage(keyStore: widget.googleBooksKeyStore),
      ),
    );
    if (saved == true && mounted) await _lookupIsbn(isbn13);
  }

  Future<void> _scanIsbn() async {
    final l10n = context.l10n;
    final isbn13 = await showCodeScanner(
      context,
      title: l10n.manualBookScanTitle,
      hint: l10n.manualBookScanHint,
      formats: const [BarcodeFormat.ean13],
      accept: (code) {
        final normalized = Isbn.toIsbn13(code);
        if (normalized != null &&
            (normalized.startsWith('978') || normalized.startsWith('979'))) {
          return normalized;
        }
        return null;
      },
      builder: widget.scannerBuilder,
    );
    if (isbn13 == null || !mounted) return;
    _isbn.text = isbn13;
    await _lookupIsbn(isbn13);
  }

  /// Offers adding the found [book] directly to the library, or filling the
  /// manual form with it.
  Future<void> _showFoundDialog(Book book) async {
    final l10n = context.l10n;
    final authors = book.authorsDisplay;
    final action = await showAppDialog<_FoundBookAction>(
      context: context,
      title: book.title,
      message: l10n.manualBookFoundInCatalogue,
      content: authors.isEmpty ? null : Text(authors),
      actions: [
        AppDialogAction(
          label: l10n.manualBookFillForm,
          value: _FoundBookAction.fill,
        ),
        AppDialogAction(
          label: l10n.manualBookAddToLibrary,
          value: _FoundBookAction.add,
        ),
      ],
    );
    if (!mounted || action == null) return;
    switch (action) {
      case _FoundBookAction.add:
        await _addFoundBook(book);
      case _FoundBookAction.fill:
        _fillForm(book);
    }
  }

  /// Adds [book] to the library under its Open Library/ISBN key; reports and
  /// closes with the existing entry when it is already there.
  Future<void> _addFoundBook(Book book) async {
    final l10n = context.l10n;
    final key = BookSources.keyOf(book);
    if (key == null) {
      showAppMessage(l10n.manualBookIsbnNotFound);
      return;
    }
    final library = widget.repository ?? locator<BookLibraryRepository>();
    try {
      final existing = await library.findBySource(key.$1, key.$2);
      if (existing != null) {
        if (!mounted) return;
        showAppMessage(l10n.manualBookAlreadyInLibrary);
        Navigator.of(context).pop(existing);
        return;
      }
      final added = await library.addBook(
        book,
        source: key.$1,
        sourceId: key.$2,
        status: BookStatus.toRead,
      );
      if (!mounted) return;
      Navigator.of(context).pop(added);
    } catch (e) {
      debugPrint('ManualBookFormPage: add found book failed: $e');
      if (mounted) showAppMessage(l10n.manualMediaSaveError);
    }
  }

  /// Prefills the empty title, authors and pages fields; the ISBN field and
  /// the manual save stay untouched.
  void _fillForm(Book book) {
    if (_title.text.trim().isEmpty) _title.text = book.title;
    if (_authors.text.trim().isEmpty) _authors.text = book.authorsDisplay;
    final pages = book.pageCount;
    if (_pages.text.trim().isEmpty && pages != null) _pages.text = '$pages';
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
                errorText: _isbnError,
                suffixIcon: _lookingUp
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            key: ManualBookFormPage.isbnLookupKey,
                            icon: const Icon(Icons.search),
                            tooltip: l10n.manualBookIsbnLookupTooltip,
                            onPressed: () => unawaited(_lookupIsbn()),
                          ),
                          IconButton(
                            key: ManualBookFormPage.isbnScanKey,
                            icon: const Icon(Icons.qr_code_scanner),
                            tooltip: l10n.manualBookIsbnScanTooltip,
                            onPressed: () => unawaited(_scanIsbn()),
                          ),
                        ],
                      ),
              ),
              textInputAction: TextInputAction.done,
              onChanged: (_) {
                if (_isbnError != null) setState(() => _isbnError = null);
              },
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

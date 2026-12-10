import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mediavore/core/domain/entities/media_item.dart';
import 'package:mediavore/core/l10n/l10n.dart';
import 'package:mediavore/core/theme/app_palette.dart';
import 'package:mediavore/core/widgets/media_kind.dart';
import 'package:mediavore/features/search/domain/repositories/media_repository.dart';
import 'package:mediavore/features/search/presentation/providers/search_error.dart';

/// Opens the TMDB picker used to add a manual book ↔ film/series link.
Future<MediaItem?> showAdaptationMediaPicker(
  BuildContext context,
  MediaRepository repository,
) {
  return showModalBottomSheet<MediaItem>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _AdaptationMediaPicker(repository: repository),
  );
}

class _AdaptationMediaPicker extends StatefulWidget {
  const _AdaptationMediaPicker({required this.repository});

  final MediaRepository repository;

  @override
  State<_AdaptationMediaPicker> createState() => _AdaptationMediaPickerState();
}

class _AdaptationMediaPickerState extends State<_AdaptationMediaPicker> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  List<MediaItem> _results = const [];
  bool _loading = false;
  bool _searched = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final query = _controller.text.trim();
    if (query.isEmpty || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
      _searched = true;
    });
    try {
      final pages = await Future.wait([
        widget.repository.searchMedia(query, type: MediaType.movie),
        widget.repository.searchMedia(query, type: MediaType.tv),
      ]);
      if (!mounted) return;
      final byKey = <String, MediaItem>{};
      for (final page in pages) {
        for (final item in page) {
          if (item.id <= 0 ||
              (item.mediaType != MediaType.movie &&
                  item.mediaType != MediaType.tv)) {
            continue;
          }
          byKey['${item.id}:${item.mediaType.name}'] = item;
        }
      }
      setState(() {
        _results = byKey.values.toList();
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = searchErrorMessage(classifySearchError(error), context.l10n);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final theme = Theme.of(context);
    final height = MediaQuery.sizeOf(context).height * 0.75;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text(
                l10n.bookAdaptationSearchTitle,
                style: theme.textTheme.titleLarge,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                key: const Key('adaptationSearchField'),
                controller: _controller,
                focusNode: _focus,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: l10n.bookAdaptationSearchHint,
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    key: const Key('adaptationSearchButton'),
                    tooltip: l10n.bookAdaptationSearchTitle,
                    icon: const Icon(Icons.arrow_forward),
                    onPressed: () => unawaited(_search()),
                  ),
                ),
                onSubmitted: (_) => unawaited(_search()),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.text2,
                          ),
                        ),
                      ),
                    )
                  : _searched && _results.isEmpty
                  ? Center(
                      child: Text(
                        l10n.bookAdaptationSearchEmpty,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.text2,
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      itemCount: _results.length,
                      itemBuilder: (context, index) {
                        final item = _results[index];
                        final kind = MediaKind.fromMediaType(item.mediaType);
                        final year = item.releaseYearNumber;
                        return ListTile(
                          key: ValueKey(
                            'adaptationResult_${item.id}_${item.mediaType.name}',
                          ),
                          leading: Icon(kind.icon, color: kind.color(colors)),
                          title: Text(item.title),
                          subtitle: Text(
                            year == null
                                ? kind.label(l10n)
                                : '${kind.label(l10n)} · $year',
                          ),
                          onTap: () => Navigator.of(context).pop(item),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

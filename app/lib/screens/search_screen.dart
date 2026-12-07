import 'package:catalog_app/widgets/caps_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../l10n.dart';
import '../providers/providers.dart';
import '../services/old_designs.dart';
import '../widgets/old_design_finder.dart';
import '../widgets/photo_grid.dart';
import 'share_bar.dart';

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  late TextEditingController _ctrl;
  // Taken while mounted: `ref` must not be used from dispose() (Riverpod
  // throws "Cannot use ref after the widget was disposed" — seen 13-Oct).
  late final FilterNotifier _filter;

  @override
  void initState() {
    super.initState();
    _filter = ref.read(filterProvider.notifier);
    _ctrl = TextEditingController(text: ref.read(filterProvider).query);
  }

  @override
  void dispose() {
    // Clear the persisted query so other screens don't open with a stale
    // search filter applied.
    _filter.setQuery('');
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(filterProvider);
    final query = filter.query.trim();
    // Owner 7-Dec-2026 (customer delight): search never dead-ends — an old SORT choice (price /
    // category / folder) no longer hides what the customer searched for ...
    final results = ref.watch(searchResultsProvider);
    // ... the SORT sheet is still on for the other screens: say so, one tap clears it.
    final sortOn = filter.copyWith(query: '').isActive;
    // ... and a design number that is not in the app shows its photo to PRE ORDER.
    final preOrder = query.isNotEmpty &&
        results.isEmpty &&
        RegExp(r'\d').hasMatch(query) &&
        OldDesigns.keyOf(query).length >= 3;
    Widget body = query.isEmpty
        ? const _SearchEmptyState()
        : results.isEmpty
            ? (preOrder
                ? _SearchPreOrder(query: query)
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.search_off_rounded, size: 48, color: Theme.of(context).colorScheme.outline),
                        const SizedBox(height: 12),
                        UText('No design found for "$query".\nCheck the design number and try again.',
                            textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
                      ]),
                    ),
                  ))
            : PhotoGrid(photos: results);
    if (sortOn) {
      body = Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
          child: Align(
            alignment: Alignment.centerLeft,
            child: ActionChip(
              key: const ValueKey('search-sort-clear'),
              avatar: const Icon(Icons.close_rounded, size: 18),
              label: UText(t('SORT is ON - CLEAR', 'सॉर्ट चालू है - हटाएँ'),
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              onPressed: () => ref.read(filterProvider.notifier).clearKeepQuery(),
            ),
          ),
        ),
        Expanded(child: body),
      ]);
    }
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          ref.read(filterProvider.notifier).setQuery('');
        }
      },
      child: Scaffold(
        appBar: AppBar(
          actions: [_SearchSelectAllButton(), _SearchCartButton()],
          title: TextField(
            controller: _ctrl,
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search by design number…',
              border: InputBorder.none,
              suffixIcon: _ctrl.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _ctrl.clear();
                        ref.read(filterProvider.notifier).setQuery('');
                        setState(() {});
                      },
                    ),
            ),
            onChanged: (v) {
              ref.read(filterProvider.notifier).setQuery(v);
              setState(() {});
            },
          ),
        ),
        body: body,
        bottomNavigationBar: const SelectionBottomBar(),
      ),
    );
  }
}

/// Small toggle in the search app bar, next to the cart. Tap once to select
/// every result; tap again to clear the selection. Hidden when there are no
/// results to act on.
class _SearchSelectAllButton extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = ref.watch(filterProvider).query.trim();
    // Owner 7-Dec-2026 (customer delight): the same results the grid shows (SORT never hides them).
    final results = ref.watch(searchResultsProvider);
    final selection = ref.watch(selectionProvider);
    // Only show once the user has typed a design number — with an empty query
    // there are no "results" to select (the grid isn't even shown yet).
    // Owner 12-Oct: SELECT ALL only while photos are being selected (hold).
    if (query.isEmpty || results.isEmpty || selection.isEmpty) return const SizedBox.shrink();
    final ids = results.map((p) => p.id).toList(growable: false);
    final allSelected = ids.every(selection.contains);
    // Labelled (not icon-only) so customers immediately understand what it
    // does without being told.
    return TextButton.icon(
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      icon: Icon(
          allSelected ? Icons.remove_done_rounded : Icons.done_all_rounded,
          size: 18),
      label: UText(allSelected ? 'Unselect' : 'Select all',
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
      onPressed: () {
        final notifier = ref.read(selectionProvider.notifier);
        if (allSelected) {
          notifier.clear();
        } else {
          notifier.selectAll(ids);
        }
      },
    );
  }
}

class _SearchCartButton extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(favoritesProvider).length;
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: count == 0
          ? 'Cart (empty)'
          : 'Cart · $count design${count == 1 ? '' : 's'}',
      onPressed: () => context.push('/favorites'),
      icon: Badge(
        isLabelVisible: count > 0,
        backgroundColor: scheme.primary,
        textColor: scheme.onPrimary,
        textStyle: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0,
          height: 1.0,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        offset: const Offset(2, -4),
        label: UText('$count'),
        child: const Icon(Icons.shopping_cart_rounded, size: 24),
      ),
    );
  }
}

class _SearchEmptyState extends StatelessWidget {
  const _SearchEmptyState();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_rounded, size: 56, color: scheme.outline),
            const SizedBox(height: 16),
            UText(
              'PLEASE TYPE DESIGN NUMBER TO SEARCH',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.4,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Owner 7-Dec-2026 (customer delight): search never dead-ends. A design number that is not in the
/// app (no result, a number of 3+ letters / digits) shows the shop's photos of it right here — tap
/// one, select colours / pieces, DONE puts it in the cart as a PRE ORDER (ready in 2-3 weeks). The
/// look-up follows the search text (no box of its own to type in).
class _SearchPreOrder extends StatelessWidget {
  final String query;
  const _SearchPreOrder({required this.query});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      key: const ValueKey('search-pre-order'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.search_off_rounded, size: 44, color: scheme.outline),
          const SizedBox(height: 10),
          UText(
            t('No design found', 'कोई डिज़ाइन नहीं मिला'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          UText(
            t('Not in the app now - you can still PRE ORDER it (ready in 2-3 weeks)',
                'अभी ऐप में नहीं है - फिर भी प्री ऑर्डर कर सकते हैं (2-3 हफ़्ते में तैयार)'),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          // no layout reads ahead while the customer is still typing (the select screen reads its own)
          OldDesignFinder(query: query, prefetch: false),
        ],
      ),
    );
  }
}

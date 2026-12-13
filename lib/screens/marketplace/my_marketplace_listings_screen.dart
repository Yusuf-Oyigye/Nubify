import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../models/marketplace/marketplace_listing.dart';
import '../../services/marketplace/marketplace_service.dart';
import '../../utils/marketplace/marketplace_share.dart';
import '../../utils/marketplace/marketplace_theme.dart';
import '../../widgets/marketplace/marketplace_brand_icon.dart';
import 'create_marketplace_listing_screen.dart';
import 'marketplace_listing_details_screen.dart';
import '../../l10n/nubify_text.dart';

class MyMarketplaceListingsScreen extends StatefulWidget {
  const MyMarketplaceListingsScreen({super.key});

  @override
  State<MyMarketplaceListingsScreen> createState() =>
      _MyMarketplaceListingsScreenState();
}

class _MyMarketplaceListingsScreenState
    extends State<MyMarketplaceListingsScreen> {
  static const List<String> _statuses = <String>[
    'available',
    'sold',
    'unavailable',
    'draft',
    'archived',
  ];
  final MarketplaceService _service = MarketplaceService();
  Map<String, int> _counts = const <String, int>{};
  int _countGeneration = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadCounts());
  }

  Future<void> _loadCounts() async {
    final int generation = ++_countGeneration;
    try {
      final Map<String, int> values = await _service.myListingCounts();
      if (!mounted || generation != _countGeneration) {
        return;
      }
      setState(() => _counts = values);
    } catch (_) {
      // Each status tab still loads independently and displays its own error.
    }
  }

  String _tabLabel(String status) {
    final String name = switch (status) {
      'available' => context.tr('Available'),
      'sold' => context.tr('Sold'),
      'unavailable' => context.tr('Unavailable'),
      'draft' => context.tr('Drafts'),
      _ => context.tr('Archived'),
    };
    final int? count = _counts[status];
    return count == null ? name : '$name ($count)';
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.tr('My Listings')),
          bottom: TabBar(
            isScrollable: true,
            tabs: <Widget>[
              for (final String status in _statuses)
                Tab(text: _tabLabel(status)),
            ],
          ),
        ),
        body: TabBarView(
          children: <Widget>[
            for (final String status in _statuses)
              _ListingStatusTab(status: status, onChanged: _loadCounts),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () async {
            await Navigator.push<void>(
              context,
              MaterialPageRoute<void>(
                builder: (_) => const CreateMarketplaceListingScreen(),
              ),
            );
            unawaited(_loadCounts());
          },
          icon: const Icon(Icons.add_rounded),
          label: Text(context.tr('New Listing')),
        ),
      ),
    );
  }
}

class _ListingStatusTab extends StatefulWidget {
  const _ListingStatusTab({required this.status, required this.onChanged});

  final String status;
  final VoidCallback onChanged;

  @override
  State<_ListingStatusTab> createState() => _ListingStatusTabState();
}

class _ListingStatusTabState extends State<_ListingStatusTab>
    with AutomaticKeepAliveClientMixin<_ListingStatusTab> {
  final MarketplaceService _service = MarketplaceService();
  final ScrollController _scrollController = ScrollController();
  List<MarketplaceListing> _listings = const <MarketplaceListing>[];
  MarketplaceListingPage? _lastPage;
  Object? _loadError;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    MarketplaceService.listingsChanged.addListener(_handleListingsChanged);
    unawaited(_loadListings(reset: true));
  }

  // A listing was marked sold, restored, edited or deleted
  // anywhere in the app: every tab reloads, so it moves
  // straight to the right tab.
  void _handleListingsChanged() {
    if (mounted) {
      unawaited(_loadListings(reset: true));
    }
  }

  @override
  void didUpdateWidget(covariant _ListingStatusTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.status != widget.status) {
      unawaited(_loadListings(reset: true));
    }
  }

  void _handleScroll() {
    if (_scrollController.position.extentAfter < 450) {
      unawaited(_loadListings());
    }
  }

  Future<void> _loadListings({bool reset = false}) async {
    if (reset) {
      _generation += 1;
      setState(() {
        _loading = true;
        _loadingMore = false;
        _hasMore = true;
        _loadError = null;
        _lastPage = null;
      });
    } else if (_loading || _loadingMore || !_hasMore) {
      return;
    } else {
      setState(() {
        _loadingMore = true;
        _loadError = null;
      });
    }

    final int generation = _generation;
    try {
      final MarketplaceListingPage page = await _service.fetchMinePage(
        status: widget.status,
        after: reset ? null : _lastPage?.lastDocument,
      );
      if (!mounted || generation != _generation) {
        return;
      }
      final Set<String> existingIds = _listings
          .map((MarketplaceListing item) => item.listingId)
          .toSet();
      setState(() {
        _listings = reset
            ? page.listings
            : <MarketplaceListing>[
                ..._listings,
                ...page.listings.where(
                  (MarketplaceListing item) => existingIds.add(item.listingId),
                ),
              ];
        _lastPage = page;
        _hasMore = page.hasMore;
        _loading = false;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) {
        return;
      }
      setState(() {
        _loadError = error;
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  void _listingChanged() {
    widget.onChanged();
    unawaited(_loadListings(reset: true));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_listings.isEmpty) {
      return RefreshIndicator(
        onRefresh: () => _loadListings(reset: true),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: <Widget>[
            SliverFillRemaining(
              hasScrollBody: false,
              child: _EmptyStatus(status: widget.status),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _loadListings(reset: true),
      child: ListView.separated(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
        itemCount: _listings.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (BuildContext context, int index) {
          if (index == _listings.length) {
            return Center(
              child: _loadingMore
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : _loadError != null
                  ? TextButton.icon(
                      onPressed: () => unawaited(_loadListings()),
                      icon: const Icon(Icons.refresh_rounded),
                      label: Text(context.tr('Could not load more — retry')),
                    )
                  : !_hasMore
                  ? Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(context.tr('End of this section.')),
                    )
                  : const SizedBox(height: 24),
            );
          }
          return _OwnerListingTile(
            listing: _listings[index],
            onChanged: _listingChanged,
          );
        },
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    MarketplaceService.listingsChanged.removeListener(_handleListingsChanged);
    _scrollController.dispose();
    super.dispose();
  }
}

class _OwnerListingTile extends StatefulWidget {
  const _OwnerListingTile({required this.listing, required this.onChanged});

  final MarketplaceListing listing;
  final VoidCallback onChanged;

  @override
  State<_OwnerListingTile> createState() => _OwnerListingTileState();
}

class _OwnerListingTileState extends State<_OwnerListingTile> {
  final MarketplaceService _service = MarketplaceService();
  bool _working = false;

  Future<void> _action(String value) async {
    if (_working) {
      return;
    }
    if (value == 'view') {
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => MarketplaceListingDetailsScreen(
            listingId: widget.listing.listingId,
          ),
        ),
      );
      widget.onChanged();
      return;
    }
    if (value == 'story' || value == 'chat') {
      final bool done = value == 'story'
          ? await shareListingToStory(context, widget.listing)
          : await shareListingToChat(context, widget.listing);
      if (mounted && done) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              value == 'story'
                  ? context.tr('Listing added to your Story.')
                  : context.tr('Listing sent.'),
            ),
          ),
        );
      }
      return;
    }
    if (value == 'edit') {
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => CreateMarketplaceListingScreen(
            listingId: widget.listing.listingId,
          ),
        ),
      );
      widget.onChanged();
      return;
    }
    if (value == 'delete') {
      final bool? confirmed = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: Text(context.tr('Delete this listing?')),
          content: Text(context.tr('This cannot be undone.')),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(context.tr('Delete')),
            ),
          ],
        ),
      );
      if (confirmed != true) {
        return;
      }
    }
    setState(() => _working = true);
    try {
      if (value == 'publish') {
        await _service.publish(widget.listing.listingId);
      } else if (value == 'delete') {
        await _service.deleteListing(widget.listing);
      } else {
        await _service.updateStatus(widget.listing.listingId, value);
      }
      widget.onChanged();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) {
        setState(() => _working = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final MarketplaceListing listing = widget.listing;
    return Material(
      color: MarketplaceTheme.surface(context),
      borderRadius: BorderRadius.circular(18),
      child: ListTile(
        contentPadding: const EdgeInsets.all(10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: Theme.of(context).dividerColor),
        ),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: SizedBox(
            width: 68,
            height: 68,
            child: listing.coverUrl.isEmpty
                ? const ColoredBox(
                    color: MarketplaceTheme.navy,
                    child: MarketplaceBrandIcon(
                      size: 34,
                    ),
                  )
                : Image(image: CachedNetworkImageProvider(listing.coverUrl), fit: BoxFit.cover),
          ),
        ),
        title: Text(
          listing.title.isEmpty ? context.tr('Untitled draft') : listing.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              listing.priceType.isEmpty ? context.tr('Price not set') : listing.displayPrice,
            ),
            Text(
              listing.status.toUpperCase(),
              style: const TextStyle(
                color: MarketplaceTheme.sky,
                fontSize: 10,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
        trailing: _working
            ? const SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : PopupMenuButton<String>(
                onSelected: _action,
                itemBuilder: (_) => _actions(listing),
              ),
        onTap: () => _action('view'),
      ),
    );
  }

  List<PopupMenuEntry<String>> _actions(MarketplaceListing listing) {
    return <PopupMenuEntry<String>>[
      PopupMenuItem(value: 'view', child: Text(context.tr('View Details'))),
      PopupMenuItem(value: 'edit', child: Text(context.tr('Edit Listing'))),
      if (listing.status == 'draft')
        PopupMenuItem(value: 'publish', child: Text(context.tr('Publish Draft'))),
      if (listing.status == 'available') ...<PopupMenuEntry<String>>[
        PopupMenuItem(value: 'sold', child: Text(context.tr('Mark Sold'))),
        PopupMenuItem(
          value: 'unavailable',
          child: Text(context.tr('Mark Unavailable')),
        ),
      ],
      if (listing.status == 'unavailable' || listing.status == 'archived')
        PopupMenuItem(
          value: 'available',
          child: Text(context.tr('Restore Available')),
        ),
      if (listing.status != 'archived')
        PopupMenuItem(value: 'archived', child: Text(context.tr('Archive'))),
      // Only a live listing can be opened by the people you share it with.
      if (listing.status == 'available') ...<PopupMenuEntry<String>>[
        const PopupMenuDivider(),
        PopupMenuItem(value: 'story', child: Text(context.tr('Share to Story'))),
        PopupMenuItem(value: 'chat', child: Text(context.tr('Share to Chat'))),
      ],
      const PopupMenuDivider(),
      PopupMenuItem(value: 'delete', child: Text(context.tr('Delete'))),
    ];
  }
}

class _EmptyStatus extends StatelessWidget {
  const _EmptyStatus({required this.status});

  final String status;

  String get _title => switch (status) {
    'available' => NubifyText.tr('No available listings yet'),
    'sold' => NubifyText.tr('No sold listings yet'),
    'unavailable' => NubifyText.tr('No unavailable listings'),
    'draft' => NubifyText.tr('No drafts yet'),
    'archived' => NubifyText.tr('No archived listings'),
    _ => NubifyText.tr('No listings yet'),
  };

  String get _message => switch (status) {
    'available' => NubifyText.tr('Tap New Listing to publish your first Marketplace item.'),
    'sold' => NubifyText.tr('Items you mark as sold will appear here.'),
    'unavailable' => NubifyText.tr('Items you temporarily hide will appear here.'),
    'draft' => NubifyText.tr('Listings you save before publishing will appear here.'),
    'archived' => NubifyText.tr('Listings you archive will appear here.'),
    _ => NubifyText.tr('Your Marketplace items will appear here.'),
  };

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.inventory_2_outlined,
              size: 60,
              color: MarketplaceTheme.sky,
            ),
            const SizedBox(height: 14),
            Text(
              _title,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 6),
            Text(_message, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }
}

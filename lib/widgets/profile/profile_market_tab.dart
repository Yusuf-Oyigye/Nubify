import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../models/marketplace/marketplace_listing.dart';
import '../../screens/marketplace/marketplace_listing_details_screen.dart';
import '../../screens/marketplace/marketplace_seller_store_screen.dart';
import '../../services/marketplace/marketplace_service.dart';
import '../marketplace/marketplace_listing_card.dart';

//===================================================
// PROFILE: MARKET TAB (cart icon)
//
// The person's items for sale on the Marketplace, for
// anyone who opens the profile. Loads more as you scroll;
// "View Store" opens their full store (available + sold).
//===================================================

class ProfileMarketTab extends StatefulWidget {
  const ProfileMarketTab({
    super.key,
    required this.uid,
    required this.isOwner,
  });

  final String uid;

  final bool isOwner;

  @override
  State<ProfileMarketTab> createState() => _ProfileMarketTabState();
}

class _ProfileMarketTabState extends State<ProfileMarketTab>
    with AutomaticKeepAliveClientMixin<ProfileMarketTab> {
  static const Color _blue = Color(0xFF29B6F6);

  final MarketplaceService _service = MarketplaceService();

  final List<MarketplaceListing> _listings = <MarketplaceListing>[];

  DocumentSnapshot<Map<String, dynamic>>? _last;

  bool _hasMore = true;

  bool _loading = true;

  bool _loadingMore = false;

  bool _failed = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
  }

  Future<void> _load({bool reset = false}) async {
    if (_loadingMore || (!reset && !_hasMore)) {
      return;
    }

    setState(() {
      _failed = false;
      if (reset) {
        _loading = true;
      } else {
        _loadingMore = true;
      }
    });

    try {
      final MarketplaceListingPage page = await _service.fetchSellerStorePage(
        sellerId: widget.uid,
        status: 'available',
        after: reset ? null : _last,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        if (reset) {
          _listings.clear();
        }
        _listings.addAll(page.listings);
        _last = page.lastDocument;
        _hasMore = page.hasMore;
      });
    } catch (error) {
      debugPrint('Profile market error: $error');
      if (mounted) {
        setState(() {
          _failed = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  void _openListing(MarketplaceListing listing) {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            MarketplaceListingDetailsScreen(listingId: listing.listingId),
      ),
    );
  }

  void _openStore() {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => MarketplaceSellerStoreScreen(sellerId: widget.uid),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);

    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: _blue));
    }

    if (_listings.isEmpty) {
      return _message(
        icon: _failed ? Icons.wifi_off_rounded : Icons.shopping_cart_outlined,
        title: _failed
            ? context.tr("Couldn't open this shop")
            : context.tr('No items for sale yet'),
        subtitle: _failed
            ? context.tr('Please check your internet connection and try again.')
            : widget.isOwner
            ? context.tr('Items you list on the Marketplace will appear here.')
            : context.tr('Items this person lists on the Marketplace will appear here.'),
        action: _failed
            ? TextButton.icon(
                onPressed: () => unawaited(_load(reset: true)),
                icon: const Icon(Icons.refresh_rounded),
                label: Text(context.tr('Try Again')),
              )
            : null,
      );
    }

    return NotificationListener<ScrollNotification>(
      // Near the bottom: load the next items.
      onNotification: (ScrollNotification notification) {
        if (notification.metrics.extentAfter < 400) {
          unawaited(_load());
        }
        return false;
      },
      child: CustomScrollView(
        key: const PageStorageKey<String>('profile-market'),
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
              child: Row(
                children: <Widget>[
                  Text(
                    context.tr('Market'),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    _hasMore ? '${_listings.length}+' : '${_listings.length}',
                    style: const TextStyle(
                      color: _blue,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _openStore,
                    icon: const Icon(Icons.storefront_outlined, size: 18),
                    label: Text(context.tr('View Store')),
                  ),
                ],
              ),
            ),
          ),
          StreamBuilder<Set<String>>(
            stream: _service.watchSavedIds(),
            builder: (BuildContext context, AsyncSnapshot<Set<String>> saved) {
              return SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                sliver: SliverGrid.builder(
                  itemCount: _listings.length,
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 12,
                        crossAxisSpacing: 12,
                        childAspectRatio: 0.69,
                      ),
                  itemBuilder: (BuildContext context, int index) {
                    final MarketplaceListing listing = _listings[index];
                    return MarketplaceListingCard(
                      listing: listing,
                      saved: saved.data?.contains(listing.listingId) ?? false,
                      onOpen: () => _openListing(listing),
                    );
                  },
                ),
              );
            },
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
              child: Center(
                child: _loadingMore
                    ? const CircularProgressIndicator(
                        strokeWidth: 2,
                        color: _blue,
                      )
                    : _failed
                    ? TextButton.icon(
                        onPressed: () => unawaited(_load()),
                        icon: const Icon(Icons.refresh_rounded),
                        label: Text(context.tr('Try Again')),
                      )
                    : const SizedBox(height: 8),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _message({
    required IconData icon,
    required String title,
    String? subtitle,
    Widget? action,
  }) {
    // Scrollable, so a drag here still moves the profile header.
    return CustomScrollView(
      slivers: <Widget>[
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, color: _blue, size: 50),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            if (subtitle != null) ...<Widget>[
              const SizedBox(height: 5),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade500),
              ),
            ],
            if (action != null) ...<Widget>[
              const SizedBox(height: 10),
              action,
            ],
          ],
        ),
      ),
          ),
        ),
      ],
    );
  }
}

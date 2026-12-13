import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../models/marketplace/marketplace_listing.dart';
import '../../services/chat/cellular_call_service.dart';
import '../../services/chat/chat_sevice.dart';
import '../../services/marketplace/marketplace_service.dart';
import '../../utils/marketplace/marketplace_constants.dart';
import '../../utils/marketplace/marketplace_share.dart';
import '../../utils/marketplace/marketplace_theme.dart';
import '../../widgets/marketplace/marketplace_brand_icon.dart';
import '../../widgets/marketplace/marketplace_media_gallery.dart';
import '../../widgets/marketplace/marketplace_more_from_seller.dart';
import '../chat/conversation_screen.dart';
import 'create_marketplace_listing_screen.dart';
import 'marketplace_seller_store_screen.dart';
import '../../widgets/common/translatable_text.dart';
import '../../l10n/nubify_text.dart';
import '../common/report_screen.dart';
import '../../services/admin/admin_service.dart';
import '../../widgets/admin/nubify_verification_badge.dart';

class MarketplaceListingDetailsScreen extends StatefulWidget {
  const MarketplaceListingDetailsScreen({super.key, required this.listingId});

  final String listingId;

  @override
  State<MarketplaceListingDetailsScreen> createState() =>
      _MarketplaceListingDetailsScreenState();
}

class _MarketplaceListingDetailsScreenState
    extends State<MarketplaceListingDetailsScreen> {
  final MarketplaceService _service = MarketplaceService();
  final CellularCallService _calls = CellularCallService();
  final ChatService _chat = ChatService();
  bool _working = false;
  bool _calling = false;

  //===================================================
  // NUBIFY MODERATION (remove / restore)
  //===================================================

  Future<void> _moderateListing(MarketplaceListing listing) async {
    final DocumentSnapshot<Map<String, dynamic>> doc = await FirebaseFirestore.instance
        .collection('marketplaceProducts')
        .doc(listing.listingId)
        .get();
    if (!mounted) return;
    final bool removed = doc.data()?['adminRemoved'] == true;
    final String action = removed ? 'restore' : 'remove';
    if (!AdminService.current.value.can(removed ? 'market.restore' : 'market.remove')) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr(AdminService.notAuthorized))));
      return;
    }
    final TextEditingController reason = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(context.tr(removed ? 'Restore this listing?' : 'Remove from Marketplace?')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(context.tr(removed
                ? 'It goes back to how it was. The seller is told.'
                : 'It is hidden from everyone and the seller cannot list it again. The seller is told why.')),
            if (!removed)
              TextField(
                controller: reason,
                maxLines: 3,
                minLines: 1,
                decoration: InputDecoration(labelText: context.tr('Reason (kept in the audit log)')),
              ),
          ],
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(context.tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(context.tr(removed ? 'Restore' : 'Remove'))),
        ],
      ),
    );
    final String note = reason.text.trim();
    reason.dispose();
    if (ok != true || !mounted) return;
    String message = removed ? 'Listing restored.' : 'Listing removed from Marketplace.';
    try {
      await AdminService().run('marketModerateListing', <String, dynamic>{
        'listingId': listing.listingId,
        'action': action,
        'note': note,
      });
    } catch (error) {
      message = error is AdminFailure ? error.message : 'Something went wrong. Please try again.';
    }
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr(message))));
  }

  Future<void> _messageSeller(MarketplaceListing listing) async {
    if (_working ||
        listing.sellerId == FirebaseAuth.instance.currentUser?.uid) {
      return;
    }
    setState(() => _working = true);
    // Open the DM from the denormalized listing data immediately. Conversation
    // creation and the rich listing card are safe background writes; waiting
    // for both network calls here made the button look permanently busy.
    final Future<void> preparation = _prepareListingConversation(listing);
    if (!mounted) {
      return;
    }
    setState(() => _working = false);
    unawaited(preparation);
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ConversationScreen(
          otherUserId: listing.sellerId,
          otherName: listing.sellerName.trim().isEmpty
              ? context.tr('Student Seller')
              : listing.sellerName,
          otherUsername: '',
          otherPhotoUrl: listing.sellerPhotoUrl,
        ),
      ),
    );
  }

  Future<void> _prepareListingConversation(MarketplaceListing listing) async {
    try {
      await _chat.ensureConversationExists(listing.sellerId);
      await _chat.sendProductMessage(
        receiverId: listing.sellerId,
        productId: listing.listingId,
        productSellerId: listing.sellerId,
        productName: listing.title,
        productImageUrl: listing.coverUrl,
        productPrice: listing.priceLabel,
      );
    } catch (error) {
      debugPrint('Marketplace chat preparation failed: $error');
    }
  }

  Future<void> _callSeller(MarketplaceListing listing) async {
    if (_calling) {
      return;
    }
    setState(() => _calling = true);
    try {
      await _calls.callSeller(listing.listingId);
    } catch (error) {
      if (mounted) {
        _message(_contactError(error));
      }
    } finally {
      if (mounted) {
        setState(() => _calling = false);
      }
    }
  }

  String _listingLink(MarketplaceListing listing) {
    return 'https://nubify.app/marketplace/${listing.listingId}';
  }

  String _contactError(Object error) {
    final String value = error.toString();
    final String lower = value.toLowerCase();
    if (lower.contains('not-found') ||
        lower.contains('failed-precondition') ||
        lower.contains('phone contact is not available') ||
        lower.contains('has not added a valid phone')) {
      return context.tr('This seller has not added their Egyptian mobile number yet.');
    }
    if (lower.contains('permission-denied') ||
        lower.contains('unauthenticated')) {
      return context.tr('Sign in to call this seller.');
    }
    if (lower.contains('call_unavailable') || lower.contains('missingplugin')) {
      return context.tr('Calling is not available on this device.');
    }
    return value
        .replaceFirst('Bad state: ', '')
        .replaceFirst('Exception: ', '');
  }

  Future<void> _shareExternal(MarketplaceListing listing) async {
    await SharePlus.instance.share(
      ShareParams(
        subject: listing.title,
        text:
            '${listing.title}\n${listing.priceLabel}\n${_listingLink(listing)}',
      ),
    );
  }

  Future<void> _copyLink(MarketplaceListing listing) async {
    await Clipboard.setData(ClipboardData(text: _listingLink(listing)));
    if (mounted) {
      _message(context.tr('Listing link copied.'));
    }
  }

  Future<void> _shareToStory(MarketplaceListing listing) async {
    final bool shared = await shareListingToStory(context, listing);
    if (mounted && shared) {
      _message(context.tr('Listing added to your Story.'));
    }
  }

  Future<void> _shareToChat(MarketplaceListing listing) async {
    final bool sent = await shareListingToChat(context, listing);
    if (mounted && sent) {
      _message(context.tr('Listing sent.'));
    }
  }

  // Share to Story and Share to Chat, for both the owner's
  // and the buyer's ⋮ menu.
  List<PopupMenuEntry<String>> _shareMenuItems() {
    return <PopupMenuEntry<String>>[
      PopupMenuItem(
        value: 'story',
        child: Row(
          children: <Widget>[
            Icon(Icons.auto_stories_outlined),
            SizedBox(width: 10),
            Text(context.tr('Share to Story')),
          ],
        ),
      ),
      PopupMenuItem(
        value: 'chat',
        child: Row(
          children: <Widget>[
            Icon(Icons.near_me_outlined),
            SizedBox(width: 10),
            Text(context.tr('Share to Chat')),
          ],
        ),
      ),
    ];
  }

  Future<void> _showShareOptions(MarketplaceListing listing) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(context.tr('Share Listing'),
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.auto_stories_outlined),
                title: Text(context.tr('Share to Story')),
                subtitle: Text(context.tr('Edit it in the existing Nubify Story editor'),
                ),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _shareToStory(listing);
                },
              ),
              ListTile(
                leading: const Icon(Icons.forum_outlined),
                title: Text(context.tr('Share to Chat')),
                subtitle: Text(context.tr('Choose direct messages or groups')),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _shareToChat(listing);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _reportListing(MarketplaceListing listing) async {
    final bool sent = await NubifyReportScreen.open(
      context,
      NubifyReportScreen(
        title: 'Report Listing',
        question: 'Why are you reporting this listing?',
        icon: Icons.storefront_outlined,
        reasons: MarketplaceConstants.reportReasons,
        // Moderators need a few words when the reason is "Other".
        detailsRequiredFor: const <String>{'Other'},
        onSubmit: (String reason, String details) => _service.reportListing(
          listing: listing,
          reason: reason,
          explanation: details,
        ),
      ),
    );
    if (sent && mounted) {
      _message(context.tr('Report submitted for moderator review.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<MarketplaceListing?>(
      stream: _service.watchListing(widget.listingId),
      builder: (BuildContext context, AsyncSnapshot<MarketplaceListing?> snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.hasError) {
          return _UnavailableListingView(
            message:
                context.tr('This listing is sold, unavailable, private, or you no longer have access to it.'),
          );
        }
        final MarketplaceListing? listing = snapshot.data;
        if (listing == null) {
          return _UnavailableListingView(
            message: context.tr('This listing was removed or no longer exists.'),
          );
        }
        final bool owner =
            listing.sellerId == FirebaseAuth.instance.currentUser?.uid;
        return Scaffold(
          body: CustomScrollView(
            slivers: <Widget>[
              SliverAppBar(
                pinned: true,
                expandedHeight: 390,
                backgroundColor: MarketplaceTheme.midnight,
                foregroundColor: Colors.white,
                surfaceTintColor: Colors.transparent,
                title: Text(context.tr('Listing details'),
                  style: TextStyle(fontWeight: FontWeight.w900),
                ),
                actions: <Widget>[
                  // Save: the heart turns red and the listing is
                  // added to your Saved Listings (tap again to
                  // take it out).
                  if (!owner)
                    _SaveListingButton(
                      listingId: listing.listingId,
                      service: _service,
                    ),
                  if (owner || !listing.isAvailable)
                    IconButton(
                      tooltip: context.tr('Share listing'),
                      onPressed: () => _showShareOptions(listing),
                      icon: const Icon(Icons.near_me_outlined),
                    ),
                  if (owner)
                    PopupMenuButton<String>(
                      onSelected: (String value) =>
                          _ownerAction(listing, value),
                      itemBuilder: (_) => <PopupMenuEntry<String>>[
                        PopupMenuItem(
                          value: 'edit',
                          child: Text(context.tr('Edit Listing')),
                        ),
                        if (listing.status ==
                            'available') ...<PopupMenuEntry<String>>[
                          PopupMenuItem(
                            value: 'sold',
                            child: Text(context.tr('Mark Sold')),
                          ),
                          PopupMenuItem(
                            value: 'unavailable',
                            child: Text(context.tr('Mark Unavailable')),
                          ),
                        ],
                        if (listing.status == 'unavailable' ||
                            listing.status == 'archived')
                          PopupMenuItem(
                            value: 'available',
                            child: Text(context.tr('Restore Available')),
                          ),
                        if (listing.status != 'archived')
                          PopupMenuItem(
                            value: 'archived',
                            child: Text(context.tr('Archive')),
                          ),
                        const PopupMenuDivider(),
                        ..._shareMenuItems(),
                        PopupMenuItem(
                          value: 'copy',
                          child: Row(
                            children: <Widget>[
                              Icon(Icons.link_rounded),
                              SizedBox(width: 10),
                              Text(context.tr('Copy Link')),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'share_external',
                          child: Row(
                            children: <Widget>[
                              Icon(Icons.share_rounded),
                              SizedBox(width: 10),
                              Text(context.tr('Share to Other Apps')),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Row(
                            children: <Widget>[
                              Icon(Icons.delete_outline_rounded),
                              SizedBox(width: 10),
                              Text(context.tr('Delete')),
                            ],
                          ),
                        ),
                      ],
                    ),
                  if (!owner && listing.isAvailable)
                    PopupMenuButton<String>(
                      onSelected: (String value) {
                        if (value == 'report') {
                          _reportListing(listing);
                        } else if (value == 'story') {
                          _shareToStory(listing);
                        } else if (value == 'chat') {
                          _shareToChat(listing);
                        } else if (value == 'copy') {
                          _copyLink(listing);
                        } else if (value == 'share_external') {
                          _shareExternal(listing);
                        }
                      },
                      itemBuilder: (_) => <PopupMenuEntry<String>>[
                        ..._shareMenuItems(),
                        PopupMenuItem(
                          value: 'copy',
                          child: Row(
                            children: <Widget>[
                              Icon(Icons.link_rounded),
                              SizedBox(width: 10),
                              Text(context.tr('Copy Link')),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'share_external',
                          child: Row(
                            children: <Widget>[
                              Icon(Icons.share_rounded),
                              SizedBox(width: 10),
                              Text(context.tr('Share to Other Apps')),
                            ],
                          ),
                        ),
                        PopupMenuItem(
                          value: 'report',
                          child: Row(
                            children: <Widget>[
                              Icon(Icons.flag_outlined),
                              SizedBox(width: 10),
                              Text(context.tr('Report Listing')),
                            ],
                          ),
                        ),
                      ],
                    ),
                  // Marketplace Managers and the Super Admin: remove
                  // or restore (checked again on the server).
                  if (!owner &&
                      AdminService.current.value.canAny(<String>['market.remove', 'market.restore']))
                    IconButton(
                      tooltip: context.tr('Nubify moderation'),
                      icon: const Icon(Icons.gavel_rounded),
                      onPressed: () => _moderateListing(listing),
                    ),
                ],
                flexibleSpace: FlexibleSpaceBar(
                  background: Stack(
                    fit: StackFit.expand,
                    children: <Widget>[
                      Hero(
                        tag: 'marketplace-cover-${listing.listingId}',
                        child: MarketplaceMediaGallery(listing: listing),
                      ),
                      IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: <Color>[
                                Colors.black.withValues(alpha: 0.24),
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.28),
                              ],
                              stops: const <double>[0, 0.3, 1],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 34),
                sliver: SliverList.list(
                  children: <Widget>[
                    if (!listing.isAvailable)
                      Container(
                        padding: const EdgeInsets.all(12),
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: Colors.orange.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          listing.status == 'sold'
                              ? context.tr('Sold · No Longer Available')
                              : context.tr('No Longer Available'),
                          style: const TextStyle(
                            color: Colors.orange,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        _ListingBadge(
                          icon: MarketplaceConstants.categories
                              .firstWhere(
                                (MarketplaceCategory category) =>
                                    category.id == listing.category,
                                orElse: () =>
                                    MarketplaceConstants.categories.last,
                              )
                              .icon,
                          label: MarketplaceConstants.categoryLabel(
                            listing.category,
                          ),
                        ),
                        _ListingBadge(
                          icon: listing.condition == 'service'
                              ? Icons.design_services_rounded
                              : listing.condition == 'new'
                              ? Icons.auto_awesome_rounded
                              : Icons.recycling_rounded,
                          label: MarketplaceConstants.conditionLabel(
                            listing.condition,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text(
                      listing.title,
                      style: TextStyle(
                        fontSize: 28,
                        height: 1.12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      listing.displayPrice,
                      style: const TextStyle(
                        color: MarketplaceTheme.sky,
                        fontSize: 25,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    if (listing.description.trim().isNotEmpty) ...<Widget>[
                      const SizedBox(height: 26),
                      // "文A Translate" sits beside the title.
                      TranslatableText(
                        text: listing.description,
                        heading: Text(context.tr('Description'),
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        builder: (String shown) => Text(
                          shown,
                          style: TextStyle(
                            color: MarketplaceTheme.mutedText(context),
                            fontSize: 16,
                            height: 1.55,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 30),
                    InkWell(
                      borderRadius: BorderRadius.circular(18),
                      // The seller's Marketplace profile (their
                      // store); it links on to their Nubify profile.
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => MarketplaceSellerStoreScreen(
                            sellerId: listing.sellerId,
                          ),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: <Widget>[
                            CircleAvatar(
                              radius: 25,
                              backgroundImage: listing.sellerPhotoUrl.isEmpty
                                  ? null
                                  : CachedNetworkImageProvider(listing.sellerPhotoUrl),
                              child: listing.sellerPhotoUrl.isEmpty
                                  ? const Icon(Icons.person_rounded)
                                  : null,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  NameWithBadge(
                                    uid: listing.sellerId,
                                    text: listing.sellerName,
                                    maxLines: 2,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w900,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(context.tr('View seller profile'),
                                    style: TextStyle(
                                      color: MarketplaceTheme.mutedText(
                                        context,
                                      ),
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right_rounded, size: 26),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),
                    MarketplaceMoreFromSeller(
                      sellerId: listing.sellerId,
                      currentListingId: listing.listingId,
                      onViewStore: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => MarketplaceSellerStoreScreen(
                            sellerId: listing.sellerId,
                          ),
                        ),
                      ),
                      onOpenListing: (MarketplaceListing other) =>
                          Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => MarketplaceListingDetailsScreen(
                                listingId: other.listingId,
                              ),
                            ),
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          bottomNavigationBar: owner || !listing.isAvailable
              ? null
              : SafeArea(
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                    decoration: BoxDecoration(
                      color: MarketplaceTheme.surface(context),
                      border: Border(
                        top: BorderSide(
                          color: Theme.of(
                            context,
                          ).dividerColor.withValues(alpha: 0.3),
                        ),
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: _working
                                  ? null
                                  : MarketplaceTheme.sellGradient,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: FilledButton.icon(
                              onPressed: _working
                                  ? null
                                  : () => _messageSeller(listing),
                              icon: const Icon(
                                Icons.chat_bubble_outline_rounded,
                              ),
                              label: Text(context.tr('Message seller')),
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                foregroundColor: MarketplaceTheme.midnight,
                                shadowColor: Colors.transparent,
                                minimumSize: const Size.fromHeight(56),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                                textStyle: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Semantics(
                          button: true,
                          label: context.tr('Call seller using cellular phone'),
                          child: IconButton.filled(
                            tooltip: context.tr('Call seller'),
                            onPressed: _calling
                                ? null
                                : () => _callSeller(listing),
                            icon: const Icon(Icons.phone_in_talk_rounded),
                            style: IconButton.styleFrom(
                              backgroundColor: MarketplaceTheme.softSurface(
                                context,
                              ),
                              foregroundColor: MarketplaceTheme.sky,
                              side: BorderSide(
                                color: MarketplaceTheme.sky.withValues(
                                  alpha: 0.38,
                                ),
                              ),
                              minimumSize: const Size(56, 56),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Semantics(
                          button: true,
                          label: context.tr('Share listing to Story or Chat'),
                          child: IconButton.filled(
                            tooltip: context.tr('Share to Story or Chat'),
                            onPressed: () => _showShareOptions(listing),
                            icon: const Icon(Icons.near_me_outlined),
                            style: IconButton.styleFrom(
                              backgroundColor: MarketplaceTheme.softSurface(
                                context,
                              ),
                              foregroundColor: MarketplaceTheme.sky,
                              side: BorderSide(
                                color: MarketplaceTheme.sky.withValues(
                                  alpha: 0.38,
                                ),
                              ),
                              minimumSize: const Size(52, 56),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }

  Future<void> _ownerAction(MarketplaceListing listing, String action) async {
    try {
      if (action == 'edit') {
        await Navigator.push<void>(
          context,
          MaterialPageRoute<void>(
            builder: (_) =>
                CreateMarketplaceListingScreen(listingId: listing.listingId),
          ),
        );
      } else if (action == 'delete') {
        final bool? confirmed = await showDialog<bool>(
          context: context,
          builder: (BuildContext dialogContext) => AlertDialog(
            title: Text(context.tr('Delete listing?')),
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
        if (confirmed == true) {
          await _service.deleteListing(listing);
          if (mounted) Navigator.pop(context);
        }
      } else if (action == 'story') {
        await _shareToStory(listing);
      } else if (action == 'chat') {
        await _shareToChat(listing);
      } else if (action == 'copy') {
        await _copyLink(listing);
      } else if (action == 'share_external') {
        await _shareExternal(listing);
      } else {
        await _service.updateStatus(listing.listingId, action);
      }
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));
  }
}

class _ListingBadge extends StatelessWidget {
  const _ListingBadge({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    const Color accent = MarketplaceTheme.sky;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: accent.withValues(alpha: 0.24)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 17, color: accent),
          const SizedBox(width: 7),
          Text(
            label,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _UnavailableListingView extends StatelessWidget {
  const _UnavailableListingView({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Listing'))),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 82,
                height: 82,
                decoration: BoxDecoration(
                  color: MarketplaceTheme.sky.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const MarketplaceBrandIcon(
                  size: 42,
                ),
              ),
              const SizedBox(height: 18),
              Text(context.tr('No Longer Available'),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 23, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () => Navigator.maybePop(context),
                icon: const Icon(Icons.arrow_back_rounded),
                label: Text(context.tr('Go Back')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

//===================================================
// SAVE THIS LISTING (the heart in the top bar)
//===================================================

class _SaveListingButton extends StatefulWidget {
  const _SaveListingButton({required this.listingId, required this.service});

  final String listingId;
  final MarketplaceService service;

  @override
  State<_SaveListingButton> createState() => _SaveListingButtonState();
}

class _SaveListingButtonState extends State<_SaveListingButton> {
  late final Stream<Set<String>> _savedIds = widget.service.watchSavedIds();

  // Shown at once while the save goes through.
  bool? _optimistic;
  bool _busy = false;

  Future<void> _toggle(bool saved) async {
    if (_busy) {
      return;
    }
    final bool next = !saved;
    setState(() {
      _busy = true;
      _optimistic = next;
    });
    try {
      await widget.service.setSaved(widget.listingId, saved: next);
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                next
                    ? context.tr('Saved to your Saved Listings.')
                    : context.tr('Removed from your Saved Listings.'),
              ),
            ),
          );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _optimistic = saved);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('Could not update Saved Listings.'))),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<Set<String>>(
      stream: _savedIds,
      builder: (BuildContext context, AsyncSnapshot<Set<String>> snapshot) {
        final bool stored = snapshot.data?.contains(widget.listingId) ?? false;
        final bool saved = _busy ? (_optimistic ?? stored) : stored;
        return IconButton(
          tooltip: saved ? context.tr('Remove from saved') : context.tr('Save listing'),
          onPressed: () => _toggle(saved),
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            transitionBuilder: (Widget child, Animation<double> animation) =>
                ScaleTransition(scale: animation, child: child),
            child: Icon(
              saved ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              key: ValueKey<bool>(saved),
              color: saved ? Colors.redAccent : Colors.white,
            ),
          ),
        );
      },
    );
  }
}

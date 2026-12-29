import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ranking_app/data/models/drink_matching.dart';
import 'package:ranking_app/data/models/drink_model.dart';
import '../../ranking/views/add_drink_view.dart';
import '../../ranking/views/duplicate_review_view.dart';
import '../../app_view_model.dart';
import '../../social/social_view_model.dart';
import '../../../core/theme.dart';

import 'package:ranking_app/data/services/storage_service.dart';

class DrinkDetailView extends StatefulWidget {
  final String drinkId;
  final DrinkModel? initialDrink;
  final bool isReadOnly;
  final String? friendName;
  final String? friendUserId;

  const DrinkDetailView({
    super.key,
    required this.drinkId,
    this.initialDrink,
    this.isReadOnly = false,
    this.friendName,
    this.friendUserId,
  });

  @override
  State<DrinkDetailView> createState() => _DrinkDetailViewState();
}

class _DrinkDetailViewState extends State<DrinkDetailView> {
  DrinkModel? _loadedDrink;
  Uint8List? _fullImageBytes;
  bool _isLoading = false;
  bool _requestedFullImage = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialDrink == null) {
      // Check if we already have it in local viewmodel (own drinks), otherwise load from cloud
      final appVm = Provider.of<AppViewModel>(context, listen: false);
      final localMatch = widget.isReadOnly
          ? const Iterable<DrinkModel>.empty()
          : appVm.allDrinks.where((d) => d.id == widget.drinkId);
      if (localMatch.isEmpty) {
        _loadDrink();
      } else {
        _maybeLoadFullImage(localMatch.first);
      }
    } else {
      _maybeLoadFullImage(widget.initialDrink!);
    }
  }

  Future<void> _maybeLoadFullImage(DrinkModel drink) async {
    if (_requestedFullImage || drink.imageBytes != null || !drink.hasFullImage) {
      return;
    }
    _requestedFullImage = true;

    final appVm = Provider.of<AppViewModel>(context, listen: false);
    final ownerId = widget.friendUserId ?? (appVm.isLoggedIn ? appVm.currentUser!.uid : null);
    if (ownerId == null) return;

    final fullBytes = await StorageService().getDrinkFullImageFromCloud(ownerId, drink.id);
    if (fullBytes != null && mounted) {
      setState(() {
        _fullImageBytes = fullBytes;
      });
    }
  }

  Future<void> _loadDrink() async {
    setState(() {
      _isLoading = true;
    });
    try {
      final appVm = Provider.of<AppViewModel>(context, listen: false);
      final userId = widget.friendUserId ?? (appVm.isLoggedIn ? appVm.currentUser!.uid : null);
      if (userId != null) {
        final storage = StorageService();
        final drink = await storage.getDrinkFromCloud(userId, widget.drinkId);
        if (mounted) {
          setState(() {
            _loadedDrink = drink;
            _isLoading = false;
          });
          if (drink != null) {
            _maybeLoadFullImage(drink);
          }
        }
      } else {
        setState(() {
          _isLoading = false;
        });
      }
    } catch (e) {
      print('Error loading drink details: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        appBar: AppBar(title: const Text('Dryckesdetaljer')),
        body: const Center(
          child: CircularProgressIndicator(color: AppTheme.accentGold),
        ),
      );
    }

    return Consumer<AppViewModel>(
      builder: (context, viewModel, _) {
        final drinkIndex = viewModel.allDrinks.indexWhere((d) => d.id == widget.drinkId);
        final DrinkModel? targetDrink = widget.initialDrink ?? _loadedDrink ?? (drinkIndex != -1 ? viewModel.allDrinks[drinkIndex] : null);

        if (targetDrink == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Dryckesdetaljer')),
            body: const Center(
              child: Text('Kunde inte hitta drycken.', style: TextStyle(color: AppTheme.textSecondary)),
            ),
          );
        }
        final DrinkModel drink = targetDrink;
        final Uint8List? displayImageBytes = _fullImageBytes ?? drink.fullImageBytes;
        final DrinkModel fullDrink = displayImageBytes != null && drink.imageBytes == null
            ? drink.copyWith(imageBytes: displayImageBytes)
            : drink;
        final bool canEdit = !widget.isReadOnly && drinkIndex != -1;
        final matchingOwnDrinks = viewModel.allDrinks.where(
          (d) => DrinkMatching.isMatch(
            nameA: d.name,
            brandA: d.brand,
            nameB: drink.name,
            brandB: drink.brand,
          ),
        );
        final DrinkModel? matchingOwnDrink = matchingOwnDrinks.isNotEmpty ? matchingOwnDrinks.first : null;
        final bool hasAlreadyRated = matchingOwnDrink != null;

        return Scaffold(
          body: CustomScrollView(
            slivers: [
              // Sliver App Bar with Image
              SliverAppBar(
                expandedHeight: MediaQuery.of(context).size.height * 0.45,
                pinned: true,
                actions: [
                  if (canEdit) ...[
                    IconButton(
                      icon: const Icon(Icons.edit_outlined, color: Colors.white),
                      tooltip: 'Redigera dryck',
                      onPressed: () => _editDrink(context, fullDrink),
                    ),
                    if (viewModel.allDrinks.length > 1)
                      IconButton(
                        icon: const Icon(Icons.merge_type, color: Colors.white),
                        tooltip: 'Slå ihop med annan dryck',
                        onPressed: () async {
                          final merged = await showManualMergeSheet(context, fullDrink);
                          if (merged != null && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Slogs ihop till "${merged.name}" (${merged.tastingCount} provningar)!',
                                ),
                                backgroundColor: AppTheme.ratingGreen,
                              ),
                            );
                            if (merged.id != widget.drinkId) {
                              Navigator.pushReplacement(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => DrinkDetailView(drinkId: merged.id),
                                ),
                              );
                            }
                          }
                        },
                      ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline, color: Colors.white),
                      tooltip: 'Ta bort dryck',
                      onPressed: () => _confirmDelete(context, viewModel, drink.name),
                    ),
                  ],
                ],
                flexibleSpace: FlexibleSpaceBar(
                  background: displayImageBytes != null
                      ? Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.memory(
                              displayImageBytes,
                              fit: BoxFit.cover,
                              gaplessPlayback: true,
                            ),
                            // Black gradient at the bottom of the image for readibility
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Colors.black87,
                                  ],
                                ),
                              ),
                            ),
                          ],
                        )
                      : Container(
                          color: AppTheme.surfaceColor,
                          child: const Icon(
                            Icons.sports_bar,
                            size: 100,
                            color: AppTheme.borderLight,
                          ),
                        ),
                ),
              ),

              // Detail content body
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Center(
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 600),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Category and ABV badges + Date
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  if (drink.country != null && drink.country!.isNotEmpty) ...[
                                    Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: AppTheme.accentGold.withOpacity(0.15),
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: AppTheme.accentGold.withOpacity(0.4)),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.flag, color: AppTheme.accentGold, size: 12),
                                            const SizedBox(width: 4),
                                            Text(
                                              drink.country!,
                                              style: const TextStyle(
                                                color: AppTheme.accentGold,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (drink.mainCategory != null && drink.mainCategory!.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: AppTheme.accentPink.withOpacity(0.15),
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: AppTheme.accentPink.withOpacity(0.4)),
                                        ),
                                        child: Text(
                                          drink.mainCategory!,
                                          style: const TextStyle(
                                            color: AppTheme.accentPink,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ...drink.type.split(',').map((tag) {
                                    final t = tag.trim();
                                    if (t.isEmpty) return const SizedBox.shrink();
                                    return Padding(
                                      padding: const EdgeInsets.only(right: 6),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                        decoration: BoxDecoration(
                                          color: AppTheme.accentCyan.withOpacity(0.15),
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: AppTheme.accentCyan.withOpacity(0.4)),
                                        ),
                                        child: Text(
                                          t,
                                          style: const TextStyle(
                                            color: AppTheme.accentCyan,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: AppTheme.surfaceCardColor,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: AppTheme.borderLight),
                                    ),
                                    child: Text(
                                      drink.abv > 0 ? '${drink.abv}% ABV' : 'Alkoholfri',
                                      style: const TextStyle(
                                        color: AppTheme.textSecondary,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                '${drink.createdAt.day}/${drink.createdAt.month} - ${drink.createdAt.year}',
                                style: const TextStyle(
                                  color: AppTheme.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // Rating and Title Row
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      drink.name,
                                      style: const TextStyle(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w900,
                                        color: AppTheme.textPrimary,
                                        height: 1.1,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      drink.brand,
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w500,
                                        color: AppTheme.accentGold,
                                      ),
                                    ),
                                    if (!widget.isReadOnly && canEdit) ...[
                                      const SizedBox(height: 18),
                                      ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppTheme.accentGold,
                                          foregroundColor: Colors.black,
                                          minimumSize: const Size.fromHeight(46),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(12),
                                          ),
                                        ),
                                        onPressed: () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (context) => AddDrinkView(
                                                addTastingToDrink: fullDrink,
                                              ),
                                            ),
                                          );
                                        },
                                        icon: const Icon(Icons.add_circle_outline, size: 20),
                                        label: const Text(
                                          'Logga ny provning',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 15,
                                          ),
                                        ),
                                      ),
                                    ] else if (widget.isReadOnly && !hasAlreadyRated) ...[
                                      const SizedBox(height: 24),
                                      ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppTheme.accentGold,
                                          foregroundColor: Colors.black,
                                          minimumSize: const Size.fromHeight(50),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                        ),
                                        onPressed: () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (context) => AddDrinkView(prefillDrink: fullDrink),
                                            ),
                                          );
                                        },
                                        icon: const Icon(Icons.rate_review, size: 20),
                                        label: const Text(
                                          'Gör egen recension',
                                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                        ),
                                      ),
                                    ] else if (widget.isReadOnly && matchingOwnDrink != null) ...[
                                      const SizedBox(height: 18),
                                      ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppTheme.accentGold,
                                          foregroundColor: Colors.black,
                                          minimumSize: const Size.fromHeight(46),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                        ),
                                        onPressed: () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (context) => AddDrinkView(
                                                addTastingToDrink: matchingOwnDrink,
                                              ),
                                            ),
                                          );
                                        },
                                        icon: const Icon(Icons.add_circle_outline, size: 20),
                                        label: const Text(
                                          'Logga ny provning',
                                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 16),
                              // Glowing rating circle
                              Column(
                                children: [
                                  Container(
                                    height: 70,
                                    width: 70,
                                    decoration: BoxDecoration(
                                      color: AppTheme.getRatingColor(drink.rating),
                                      shape: BoxShape.circle,
                                      boxShadow: AppTheme.glowShadow(AppTheme.getRatingColor(drink.rating)),
                                    ),
                                    child: Center(
                                      child: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Text(
                                            drink.rating.toStringAsFixed(1),
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 22,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                          const Text(
                                            'av 10',
                                            style: TextStyle(
                                              color: Colors.white70,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (drink.tastingCount > 1) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      'Senaste (${drink.tastingCount}x)',
                                      style: const TextStyle(
                                        color: AppTheme.accentGold,
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Text(
                                      'Snitt ${drink.averageTastingRating}',
                                      style: const TextStyle(
                                        color: AppTheme.textSecondary,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 28),

                          if (drink.comment.isNotEmpty) ...[
                            // Comment section
                            Text(
                              widget.isReadOnly ? '${widget.friendName ?? "Vännens"} recension' : 'Din recension',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 10),
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(20.0),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.format_quote, color: AppTheme.accentGold, size: 28),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        drink.comment,
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontStyle: FontStyle.italic,
                                          color: AppTheme.textPrimary,
                                          height: 1.4,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 28),
                          ],
                          if ((drink.location != null && drink.location!.isNotEmpty) ||
                              (drink.companion != null && drink.companion!.isNotEmpty)) ...[
                            const SizedBox(height: 16),
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(16.0),
                                child: Column(
                                  children: [
                                    if (drink.location != null && drink.location!.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 4.0),
                                        child: Row(
                                          children: [
                                            const Icon(Icons.location_on, color: AppTheme.accentGold, size: 18),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                'Dracks på ${drink.location}',
                                                style: const TextStyle(color: AppTheme.textPrimary, fontSize: 14),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    if (drink.location != null && drink.location!.isNotEmpty &&
                                        drink.companion != null && drink.companion!.isNotEmpty)
                                      const Divider(height: 12, thickness: 0.5, color: Colors.white24),
                                    if (drink.companion != null && drink.companion!.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 4.0),
                                        child: Row(
                                          children: [
                                            const Icon(Icons.people, color: AppTheme.accentGold, size: 18),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                'Tillsammans med ${drink.companion}',
                                                style: const TextStyle(color: AppTheme.textPrimary, fontSize: 14),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 28),

                          // Tasting history section when multiple tastings are logged
                          if (drink.tastingCount > 1) ...[
                            _buildTastingsHistorySection(
                              context,
                              viewModel,
                              fullDrink,
                              canEdit: canEdit,
                            ),
                            const SizedBox(height: 28),
                          ],

                          // AI label description section
                          if (drink.scannedDescription.isNotEmpty) ...[
                            Text(
                              'Om drycken (AI-analys)',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            const SizedBox(height: 10),
                            Card(
                              color: AppTheme.surfaceColor,
                              child: Padding(
                                padding: const EdgeInsets.all(16.0),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Icon(Icons.psychology, color: AppTheme.accentCyan, size: 24),
                                    const SizedBox(width: 12),
                                    Expanded(
                                       child: Text(
                                         drink.scannedDescription,
                                         style: const TextStyle(
                                           fontSize: 14,
                                           color: AppTheme.textSecondary,
                                           height: 1.4,
                                         ),
                                       ),
                                     ),
                                   ],
                                 ),
                               ),
                             ),
                             const SizedBox(height: 24),
                           ],

                           // Social Actions & Friend Ratings
                           Consumer<SocialViewModel>(
                             builder: (context, socialVm, _) {
                               return Column(
                                 crossAxisAlignment: CrossAxisAlignment.start,
                                 children: [
                                   Row(
                                     children: [
                                       Expanded(
                                         child: OutlinedButton.icon(
                                           style: OutlinedButton.styleFrom(
                                             side: const BorderSide(color: AppTheme.accentGold),
                                             padding: const EdgeInsets.symmetric(vertical: 12),
                                           ),
                                           onPressed: () async {
                                             await socialVm.addToWishlist(
                                               drinkName: drink.name,
                                               brand: drink.brand,
                                               type: drink.type,
                                             );
                                             if (context.mounted) {
                                               ScaffoldMessenger.of(context).showSnackBar(
                                                 SnackBar(content: Text('${drink.name} sparad på din Borde-prova-lista! 📝')),
                                               );
                                             }
                                           },
                                           icon: const Icon(Icons.bookmark_add_outlined, color: AppTheme.accentGold, size: 18),
                                           label: const Text('Borde-prova-lista', style: TextStyle(color: AppTheme.accentGold, fontSize: 12, fontWeight: FontWeight.bold)),
                                         ),
                                       ),
                                       const SizedBox(width: 12),
                                       Expanded(
                                         child: ElevatedButton.icon(
                                           style: ElevatedButton.styleFrom(
                                             backgroundColor: AppTheme.accentCyan,
                                             foregroundColor: Colors.black,
                                             padding: const EdgeInsets.symmetric(vertical: 12),
                                           ),
                                           onPressed: () => _showRecommendModal(context, socialVm, drink),
                                           icon: const Icon(Icons.send_rounded, size: 18),
                                           label: const Text('Rekommendera', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                         ),
                                       ),
                                     ],
                                   ),
                                   const SizedBox(height: 28),

                                   // Dedicated "Ditt betyg" section when viewing a friend's drink
                                   if (widget.isReadOnly && matchingOwnDrink != null) ...[
                                     Text(
                                       'Ditt betyg',
                                       style: Theme.of(context).textTheme.titleLarge,
                                     ),
                                     const SizedBox(height: 10),
                                     Card(
                                       child: InkWell(
                                         onTap: () {
                                           Navigator.push(
                                             context,
                                             MaterialPageRoute(
                                               builder: (context) => DrinkDetailView(drinkId: matchingOwnDrink.id),
                                             ),
                                           );
                                         },
                                         child: Padding(
                                           padding: const EdgeInsets.all(16.0),
                                           child: Row(
                                             children: [
                                               CircleAvatar(
                                                 radius: 20,
                                                 backgroundColor: AppTheme.accentGold.withOpacity(0.2),
                                                 child: const Icon(Icons.star, color: AppTheme.accentGold),
                                               ),
                                               const SizedBox(width: 12),
                                               Expanded(
                                                 child: Column(
                                                   crossAxisAlignment: CrossAxisAlignment.start,
                                                   children: [
                                                     Text(
                                                       matchingOwnDrink.tastingCount > 1
                                                           ? 'Senaste: ${matchingOwnDrink.rating.toStringAsFixed(1)} / 10 ⭐ (${matchingOwnDrink.tastingCount} provningar)'
                                                           : 'Du gav denna dryck ${matchingOwnDrink.rating.toStringAsFixed(1)} / 10 ⭐',
                                                       style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                                     ),
                                                     if (matchingOwnDrink.comment.isNotEmpty) ...[
                                                       const SizedBox(height: 4),
                                                       Text(
                                                         '"${matchingOwnDrink.comment}"',
                                                         style: const TextStyle(color: AppTheme.textSecondary, fontStyle: FontStyle.italic, fontSize: 13),
                                                         maxLines: 1,
                                                         overflow: TextOverflow.ellipsis,
                                                       ),
                                                     ],
                                                   ],
                                                 ),
                                               ),
                                               const Icon(Icons.chevron_right, color: AppTheme.textSecondary),
                                             ],
                                           ),
                                         ),
                                       ),
                                     ),
                                     const SizedBox(height: 28),
                                   ],

                                   // Friends' Ratings Section
                                   Text(
                                     widget.isReadOnly
                                         ? 'Dina andra vänners betyg'
                                         : 'Vänners betyg',
                                     style: Theme.of(context).textTheme.titleLarge,
                                   ),
                                   const SizedBox(height: 10),
                                   FutureBuilder<List<Map<String, dynamic>>>(
                                     future: socialVm.getFriendsDrinkRatings(
                                       drink.name,
                                       drinkBrand: drink.brand,
                                     ),
                                     builder: (context, snapshot) {
                                       if (snapshot.connectionState == ConnectionState.waiting) {
                                         return const Center(child: CircularProgressIndicator(color: AppTheme.accentGold));
                                       }
                                       final ratings = snapshot.data ?? [];
                                       final filteredRatings = ratings.where((item) {
                                         final name = item['friendName'] as String? ?? '';
                                         final friendId = item['friendId'] as String?;
                                         // Exclude friend whose profile we are looking at
                                         if (widget.isReadOnly) {
                                           if (widget.friendUserId != null && friendId != null) {
                                             if (friendId == widget.friendUserId) return false;
                                           } else if (name.toLowerCase() == widget.friendName?.toLowerCase()) {
                                             return false;
                                           }
                                         }
                                         // Exclude current user (us)
                                         if (socialVm.currentUserId != null && friendId != null) {
                                           if (friendId == socialVm.currentUserId) return false;
                                         } else if (name.toLowerCase() == socialVm.currentUserName?.toLowerCase()) {
                                           return false;
                                         }
                                         return true;
                                       }).toList();

                                       if (filteredRatings.isEmpty) {
                                         return Card(
                                           child: Padding(
                                             padding: const EdgeInsets.all(16.0),
                                             child: Row(
                                               children: [
                                                 const Icon(Icons.info_outline, color: AppTheme.textSecondary, size: 20),
                                                 const SizedBox(width: 12),
                                                 Expanded(
                                                   child: Text(
                                                     widget.isReadOnly
                                                         ? 'Ingen av dina andra vänner har betygsatt denna dryck än.'
                                                         : 'Ingen av dina vänner har betygsatt denna dryck än.',
                                                     style: const TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                                                   ),
                                                 ),
                                               ],
                                             ),
                                           ),
                                         );
                                       }

                                       return Column(
                                         children: filteredRatings.map((item) {
                                           final fId = item['friendId'] as String?;
                                           final fDrinkId = item['drinkId'] as String?;
                                           final fName = item['friendName'] as String? ?? 'Vän';
                                           final fPhoto = item['friendPhoto'] as String?;
                                           final hasPhoto = fPhoto != null && fPhoto.isNotEmpty;
                                           final score = (item['rating'] as num? ?? 5.0).toDouble();
                                           final comment = item['comment'] as String? ?? '';
                                           final canOpenFriendDrink = fId != null &&
                                               fId.isNotEmpty &&
                                               fDrinkId != null &&
                                               fDrinkId.isNotEmpty;

                                           return Card(
                                             clipBehavior: Clip.antiAlias,
                                             margin: const EdgeInsets.only(bottom: 12),
                                             child: InkWell(
                                               onTap: canOpenFriendDrink
                                                   ? () {
                                                       Navigator.push(
                                                         context,
                                                         MaterialPageRoute(
                                                           builder: (context) => DrinkDetailView(
                                                             drinkId: fDrinkId,
                                                             isReadOnly: true,
                                                             friendName: fName,
                                                             friendUserId: fId,
                                                           ),
                                                         ),
                                                       );
                                                     }
                                                   : null,
                                               child: Padding(
                                                 padding: const EdgeInsets.all(16.0),
                                                 child: Column(
                                                   crossAxisAlignment: CrossAxisAlignment.start,
                                                   children: [
                                                     Row(
                                                       mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                       children: [
                                                         Expanded(
                                                           child: Row(
                                                             children: [
                                                               CircleAvatar(
                                                                 radius: 16,
                                                                 backgroundColor: AppTheme.accentGold.withOpacity(0.2),
                                                                 backgroundImage: hasPhoto ? NetworkImage(fPhoto) : null,
                                                                 child: !hasPhoto
                                                                     ? Text(
                                                                         fName.isNotEmpty ? fName[0].toUpperCase() : 'V',
                                                                         style: const TextStyle(color: AppTheme.accentGold, fontSize: 12),
                                                                       )
                                                                     : null,
                                                               ),
                                                               const SizedBox(width: 10),
                                                               Flexible(
                                                                 child: Text(
                                                                   fName,
                                                                   style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                                                   overflow: TextOverflow.ellipsis,
                                                                 ),
                                                               ),
                                                             ],
                                                           ),
                                                         ),
                                                         Row(
                                                           mainAxisSize: MainAxisSize.min,
                                                           children: [
                                                             Container(
                                                               padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                                               decoration: BoxDecoration(
                                                                 color: AppTheme.accentGold.withOpacity(0.2),
                                                                 borderRadius: BorderRadius.circular(8),
                                                                 border: Border.all(color: AppTheme.accentGold.withOpacity(0.5)),
                                                               ),
                                                               child: Text(
                                                                 '${score.toStringAsFixed(1)} / 10 ⭐',
                                                                 style: const TextStyle(color: AppTheme.accentGold, fontWeight: FontWeight.bold, fontSize: 12),
                                                               ),
                                                             ),
                                                             if (canOpenFriendDrink) ...[
                                                               const SizedBox(width: 6),
                                                               const Icon(Icons.chevron_right, color: AppTheme.textSecondary, size: 20),
                                                             ],
                                                           ],
                                                         ),
                                                       ],
                                                     ),
                                                     if (comment.isNotEmpty) ...[
                                                       const SizedBox(height: 10),
                                                       Text(
                                                         '"$comment"',
                                                         style: const TextStyle(color: AppTheme.textPrimary, fontStyle: FontStyle.italic, fontSize: 13),
                                                       ),
                                                     ],
                                                   ],
                                                 ),
                                               ),
                                             ),
                                           );
                                         }).toList(),
                                       );
                                     },
                                   ),
                                 ],
                               );
                             },
                           ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTastingsHistorySection(
    BuildContext context,
    AppViewModel viewModel,
    DrinkModel drink, {
    required bool canEdit,
  }) {
    final tastings = drink.effectiveTastings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Provningshistorik (${tastings.length})',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(
              'Snitt: ${drink.averageTastingRating} / 10',
              style: const TextStyle(
                color: AppTheme.accentGold,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        ...List.generate(tastings.length, (index) {
          final t = tastings[index];
          final isLatest = index == 0;
          return Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppTheme.getRatingColor(t.rating),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          t.rating.toStringAsFixed(1),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${t.createdAt.day}/${t.createdAt.month} - ${t.createdAt.year}',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      if (isLatest) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.accentGold.withOpacity(0.18),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'Senaste',
                            style: TextStyle(
                              color: AppTheme.accentGold,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                      const Spacer(),
                      if (canEdit) ...[
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          icon: const Icon(
                            Icons.edit_outlined,
                            size: 18,
                            color: AppTheme.textSecondary,
                          ),
                          tooltip: 'Redigera provning',
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => AddDrinkView(
                                  drinkToEdit: drink,
                                  tastingToEdit: t,
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(width: 12),
                        IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(),
                          icon: const Icon(
                            Icons.delete_outline,
                            size: 18,
                            color: AppTheme.ratingRed,
                          ),
                          tooltip: 'Ta bort provning',
                          onPressed: () => _confirmDeleteTasting(
                            context,
                            viewModel,
                            drink,
                            t,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (t.comment.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      '"${t.comment}"',
                      style: const TextStyle(
                        fontStyle: FontStyle.italic,
                        color: AppTheme.textPrimary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                  if ((t.location != null && t.location!.isNotEmpty) ||
                      (t.companion != null && t.companion!.isNotEmpty)) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        if (t.location != null && t.location!.isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.location_on, size: 13, color: AppTheme.accentGold),
                              const SizedBox(width: 4),
                              Text(
                                t.location!,
                                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                              ),
                            ],
                          ),
                        if (t.companion != null && t.companion!.isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.people, size: 13, color: AppTheme.accentGold),
                              const SizedBox(width: 4),
                              Text(
                                t.companion!,
                                style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  void _confirmDeleteTasting(
    BuildContext context,
    AppViewModel viewModel,
    DrinkModel drink,
    TastingEntry tasting,
  ) {
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Ta bort provning?'),
          content: Text(
            'Vill du ta bort provningen från ${tasting.createdAt.day}/${tasting.createdAt.month} ${tasting.createdAt.year}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Avbryt'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: AppTheme.textPrimary,
              ),
              onPressed: () async {
                Navigator.pop(ctx);
                await viewModel.removeTastingFromDrink(drink.id, tasting.id);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Provningen har tagits bort.')),
                  );
                }
              },
              child: const Text('Ta bort'),
            ),
          ],
        );
      },
    );
  }

  void _confirmDelete(BuildContext context, AppViewModel viewModel, String drinkName) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Ta bort recension?'),
          content: Text('Vill du ta bort din recension av "$drinkName" permanent?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Avbryt'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: AppTheme.textPrimary,
              ),
              onPressed: () async {
                final navigator = Navigator.of(context);
                final messenger = ScaffoldMessenger.of(context);
                await viewModel.deleteDrink(widget.drinkId);
                // Pop the dialog
                navigator.pop();
                // Pop the details view back to dashboard
                navigator.pop();
                messenger.showSnackBar(
                  SnackBar(content: Text('"$drinkName" har raderats.')),
                );
              },
              child: const Text('Ja, ta bort'),
            ),
          ],
        );
      },
    );
  }

  void _editDrink(BuildContext context, DrinkModel drink) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => AddDrinkView(drinkToEdit: drink),
      ),
    );
  }

  void _showRecommendModal(BuildContext context, SocialViewModel socialVm, DrinkModel drink) {
    if (socialVm.friends.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Du behöver ha minst en vän för att rekommendera drycker.')),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Rekommendera "${drink.name}" till:',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: socialVm.friends.length,
                  itemBuilder: (context, index) {
                    final friend = socialVm.friends[index];
                    final fName = friend['displayName'] as String? ?? 'Vän';
                    final fPhoto = friend['photoURL'] as String?;
                    final fUid = friend['uid'] as String;

                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: AppTheme.accentCyan.withOpacity(0.2),
                        backgroundImage: fPhoto != null ? NetworkImage(fPhoto) : null,
                        child: fPhoto == null ? Text(fName[0].toUpperCase(), style: const TextStyle(color: AppTheme.accentCyan, fontWeight: FontWeight.bold)) : null,
                      ),
                      title: Text(fName, style: const TextStyle(fontWeight: FontWeight.bold)),
                      trailing: const Icon(Icons.send_rounded, color: AppTheme.accentCyan, size: 20),
                      onTap: () async {
                        Navigator.pop(ctx);
                        await socialVm.recommendDrinkToFriend(targetFriendId: fUid, drink: drink);
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Rekommendation skickad till $fName! 🤝')),
                          );
                        }
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ranking_app/data/models/drink_model.dart';
import 'package:ranking_app/ui/core/theme.dart';
import '../../app_view_model.dart';

/// Screen for reviewing automatically detected duplicate drinks and merging
/// them into a single card with full tasting history.
class DuplicateReviewView extends StatefulWidget {
  const DuplicateReviewView({super.key});

  @override
  State<DuplicateReviewView> createState() => _DuplicateReviewViewState();
}

class _DuplicateReviewViewState extends State<DuplicateReviewView> {
  // Tracks which drink ID is selected as the primary card per group index/key
  final Map<String, String> _selectedPrimaryIds = {};
  final Set<String> _busyGroupKeys = {};

  String _groupKey(List<DrinkModel> group) {
    final ids = group.map((d) => d.id).toList()..sort();
    return ids.join('|');
  }

  DrinkModel _defaultPrimary(List<DrinkModel> group) {
    // Prefer the most recent drink that has an image; otherwise the newest one.
    final withImage = group.where((d) => d.cardImageBytes != null).toList();
    if (withImage.isNotEmpty) return withImage.first;
    return group.first;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Granska dubbletter'),
      ),
      body: Consumer<AppViewModel>(
        builder: (context, viewModel, _) {
          final groups = viewModel.duplicateGroups;
          if (groups.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.check_circle_outline,
                      size: 72,
                      color: AppTheme.ratingGreen,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Inga dubbletter kvar!',
                      style: Theme.of(context).textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Alla dina drycker ser unika ut. Du kan också slå ihop valfria drycker manuellt via detaljvyn.',
                      style: TextStyle(color: AppTheme.textSecondary),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Tillbaka'),
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: groups.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.accentGold.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppTheme.accentGold.withValues(alpha: 0.35),
                      ),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.merge_type, color: AppTheme.accentGold),
                        SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Välj vilket kort som ska behållas som huvudkort. Alla betyg, datum, platser och kommentarer sparas som provningar på samma kort.',
                            style: TextStyle(fontSize: 13, color: AppTheme.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final group = groups[index - 1];
              final gKey = _groupKey(group);
              final selectedPrimaryId =
                  _selectedPrimaryIds[gKey] ?? _defaultPrimary(group).id;
              final primary = group.firstWhere(
                (d) => d.id == selectedPrimaryId,
                orElse: () => group.first,
              );
              final totalTastings =
                  group.fold<int>(0, (sum, d) => sum + d.tastingCount);
              final isBusy = _busyGroupKeys.contains(gKey);

              return Card(
                margin: const EdgeInsets.only(bottom: 16),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              primary.name,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.accentCyan.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${group.length} kort · $totalTastings provningar',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.accentCyan,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (primary.brand.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          primary.brand,
                          style: const TextStyle(
                            color: AppTheme.accentGold,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      const Text(
                        'Klicka för att välja huvudkort (bild & namn behålls):',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ...group.map((drink) {
                        final isSelected = drink.id == primary.id;
                        final bytes = drink.cardImageBytes;
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: isBusy
                              ? null
                              : () {
                                  setState(() {
                                    _selectedPrimaryIds[gKey] = drink.id;
                                  });
                                },
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? AppTheme.accentGold.withValues(alpha: 0.12)
                                  : AppTheme.surfaceColor,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSelected
                                    ? AppTheme.accentGold
                                    : AppTheme.borderLight,
                                width: isSelected ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isSelected
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_off,
                                  color: isSelected
                                      ? AppTheme.accentGold
                                      : AppTheme.textSecondary,
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: bytes != null
                                      ? Image.memory(
                                          bytes,
                                          width: 44,
                                          height: 44,
                                          fit: BoxFit.cover,
                                        )
                                      : Container(
                                          width: 44,
                                          height: 44,
                                          color: AppTheme.surfaceCardColor,
                                          child: const Icon(
                                            Icons.local_bar,
                                            size: 22,
                                            color: AppTheme.borderLight,
                                          ),
                                        ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${drink.createdAt.day}/${drink.createdAt.month} ${drink.createdAt.year}'
                                        '${drink.tastingCount > 1 ? " (${drink.tastingCount} provningar)" : ""}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                          color: AppTheme.textPrimary,
                                        ),
                                      ),
                                      if (drink.comment.isNotEmpty)
                                        Text(
                                          '"${drink.comment}"',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontStyle: FontStyle.italic,
                                            color: AppTheme.textSecondary,
                                          ),
                                        )
                                      else if (drink.location != null &&
                                          drink.location!.isNotEmpty)
                                        Text(
                                          drink.location!,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: AppTheme.textSecondary,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.getRatingColor(drink.rating),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    drink.rating.toStringAsFixed(1),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: isBusy
                                  ? null
                                  : () async {
                                      await viewModel.dismissDuplicateGroup(group);
                                    },
                              child: const Text('Behåll separat'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton.icon(
                              onPressed: isBusy
                                  ? null
                                  : () async {
                                      setState(() {
                                        _busyGroupKeys.add(gKey);
                                      });
                                      try {
                                        final others = group
                                            .where((d) => d.id != primary.id)
                                            .toList();
                                        await viewModel.mergeDrinks(
                                          primaryDrink: primary,
                                          duplicates: others,
                                        );
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                '${primary.name} slogs ihop ($totalTastings provningar)!',
                                              ),
                                              backgroundColor: AppTheme.ratingGreen,
                                            ),
                                          );
                                        }
                                      } catch (e) {
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context).showSnackBar(
                                            SnackBar(
                                              content: Text('Kunde inte slå ihop: $e'),
                                              backgroundColor: AppTheme.ratingRed,
                                            ),
                                          );
                                        }
                                      } finally {
                                        if (mounted) {
                                          setState(() {
                                            _busyGroupKeys.remove(gKey);
                                          });
                                        }
                                      }
                                    },
                              icon: isBusy
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.black,
                                      ),
                                    )
                                  : const Icon(Icons.merge_type, size: 18),
                              label: Text('Slå ihop ($totalTastings)'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// Opens a bottom sheet letting the user manually pick another drink to merge
/// [sourceDrink] with (or vice versa). Returns the surviving DrinkModel if merged.
Future<DrinkModel?> showManualMergeSheet(
  BuildContext context,
  DrinkModel sourceDrink,
) async {
  final viewModel = Provider.of<AppViewModel>(context, listen: false);
  final candidates =
      viewModel.allDrinks.where((d) => d.id != sourceDrink.id).toList();
  if (candidates.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Du har inga andra drycker att slå ihop med.')),
    );
    return null;
  }

  return showModalBottomSheet<DrinkModel>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) {
      String query = '';
      bool keepSourceAsPrimary = true;
      bool isMerging = false;

      return StatefulBuilder(
        builder: (context, setModalState) {
          final filtered = candidates.where((d) {
            if (query.trim().isEmpty) return true;
            final q = query.trim().toLowerCase();
            return d.name.toLowerCase().contains(q) ||
                d.brand.toLowerCase().contains(q);
          }).toList();

          return DraggableScrollableSheet(
            initialChildSize: 0.75,
            minChildSize: 0.5,
            maxChildSize: 0.95,
            expand: false,
            builder: (context, scrollController) {
              return Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Slå ihop "${sourceDrink.name}" med:',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        'Behåll "${sourceDrink.name}" som huvudkort',
                        style: const TextStyle(fontSize: 13),
                      ),
                      subtitle: Text(
                        keepSourceAsPrimary
                            ? 'Den valda dryckens provningar flyttas hit.'
                            : 'Denna drycks provningar flyttas till den valda drycken.',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                      value: keepSourceAsPrimary,
                      activeThumbColor: AppTheme.accentGold,
                      onChanged: isMerging
                          ? null
                          : (val) => setModalState(() => keepSourceAsPrimary = val),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      decoration: const InputDecoration(
                        hintText: 'Sök dryck att slå ihop med...',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (v) => setModalState(() => query = v),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ListView.builder(
                        controller: scrollController,
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final target = filtered[index];
                          final bytes = target.cardImageBytes;
                          return ListTile(
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: bytes != null
                                  ? Image.memory(
                                      bytes,
                                      width: 42,
                                      height: 42,
                                      fit: BoxFit.cover,
                                    )
                                  : Container(
                                      width: 42,
                                      height: 42,
                                      color: AppTheme.surfaceColor,
                                      child: const Icon(Icons.local_bar, size: 20),
                                    ),
                            ),
                            title: Text(
                              target.name,
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            subtitle: Text(
                              '${target.brand} · ★ ${target.rating.toStringAsFixed(1)} · ${target.tastingCount} provn.',
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: const Icon(
                              Icons.merge_type,
                              color: AppTheme.accentGold,
                            ),
                            onTap: isMerging
                                ? null
                                : () async {
                                    setModalState(() => isMerging = true);
                                    try {
                                      final primary = keepSourceAsPrimary
                                          ? sourceDrink
                                          : target;
                                      final duplicate = keepSourceAsPrimary
                                          ? target
                                          : sourceDrink;
                                      final merged = await viewModel.mergeDrinks(
                                        primaryDrink: primary,
                                        duplicates: [duplicate],
                                      );
                                      if (ctx.mounted) {
                                        Navigator.pop(ctx, merged);
                                      }
                                    } catch (e) {
                                      setModalState(() => isMerging = false);
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(
                                            content: Text('Kunde inte slå ihop: $e'),
                                            backgroundColor: AppTheme.ratingRed,
                                          ),
                                        );
                                      }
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
        },
      );
    },
  );
}

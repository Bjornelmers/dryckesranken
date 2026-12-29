import 'package:flutter/material.dart';
import 'package:ranking_app/data/models/drink_model.dart';
import 'package:ranking_app/ui/core/theme.dart';

enum DuplicateSaveAction {
  addTasting,
  replaceLatest,
  createSeparate,
}

/// Reusable inline card shown in Add/Batch views when an entered or scanned
/// drink matches an existing drink in the user's library.
class DuplicateMatchCard extends StatelessWidget {
  final List<DrinkModel> matches;
  final DrinkModel selectedMatch;
  final DuplicateSaveAction selectedAction;
  final bool updatePhoto;
  final bool showPhotoToggle;
  final ValueChanged<DrinkModel> onSelectMatch;
  final ValueChanged<DuplicateSaveAction> onSelectAction;
  final ValueChanged<bool>? onToggleUpdatePhoto;

  const DuplicateMatchCard({
    super.key,
    required this.matches,
    required this.selectedMatch,
    required this.selectedAction,
    required this.updatePhoto,
    required this.showPhotoToggle,
    required this.onSelectMatch,
    required this.onSelectAction,
    this.onToggleUpdatePhoto,
  });

  @override
  Widget build(BuildContext context) {
    final thumb = selectedMatch.cardImageBytes;
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.accentGold.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.accentGold.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.history, color: AppTheme.accentGold, size: 20),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Du har redan rankat denna dryck',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: AppTheme.accentGold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.surfaceCardColor,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.borderLight),
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: thumb != null
                      ? Image.memory(
                          thumb,
                          width: 44,
                          height: 44,
                          fit: BoxFit.cover,
                        )
                      : Container(
                          width: 44,
                          height: 44,
                          color: AppTheme.surfaceColor,
                          child: const Icon(Icons.local_bar, size: 22),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        selectedMatch.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: AppTheme.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        '${selectedMatch.brand} · Senast: ★ ${selectedMatch.rating.toStringAsFixed(1)} · ${selectedMatch.tastingCount} provn.',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (matches.length > 1) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: matches.take(3).map((m) {
                final isChosen = m.id == selectedMatch.id;
                return ChoiceChip(
                  label: Text(
                    '${m.name} (${m.brand})',
                    style: const TextStyle(fontSize: 11),
                  ),
                  selected: isChosen,
                  selectedColor: AppTheme.accentGold.withValues(alpha: 0.25),
                  onSelected: (_) => onSelectMatch(m),
                );
              }).toList(),
            ),
          ],
          const SizedBox(height: 12),
          const Text(
            'Hur vill du spara?',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          _OptionTile(
            title: 'Lägg till ny provning (Rekommenderas)',
            subtitle: 'Behåller ett kort och uppdaterar till detta betyg som senaste.',
            selected: selectedAction == DuplicateSaveAction.addTasting,
            onTap: () => onSelectAction(DuplicateSaveAction.addTasting),
          ),
          _OptionTile(
            title: 'Ersätt senaste ranking',
            subtitle: 'Skriver över ditt senaste betyg på befintligt kort.',
            selected: selectedAction == DuplicateSaveAction.replaceLatest,
            onTap: () => onSelectAction(DuplicateSaveAction.replaceLatest),
          ),
          _OptionTile(
            title: 'Spara som separat dryck',
            subtitle: 'Skapar ett helt nytt kort i listan.',
            selected: selectedAction == DuplicateSaveAction.createSeparate,
            onTap: () => onSelectAction(DuplicateSaveAction.createSeparate),
          ),
          if (showPhotoToggle &&
              selectedAction != DuplicateSaveAction.createSeparate &&
              onToggleUpdatePhoto != null) ...[
            const SizedBox(height: 4),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: AppTheme.accentGold,
              value: updatePhoto,
              onChanged: (v) => onToggleUpdatePhoto!(v ?? false),
              title: const Text(
                'Uppdatera dryckens bild med det nya fotot',
                style: TextStyle(fontSize: 12, color: AppTheme.textPrimary),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OptionTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _OptionTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: selected ? AppTheme.accentGold : AppTheme.textSecondary,
              size: 18,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

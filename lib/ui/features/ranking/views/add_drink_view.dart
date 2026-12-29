import 'dart:convert';
import 'package:http/http.dart' as http;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:ranking_app/data/models/drink_model.dart';
import 'package:ranking_app/data/services/social_service.dart';
import 'package:ranking_app/data/services/web_utils.dart';
import 'package:ranking_app/ui/core/theme.dart';
import '../../details/views/drink_detail_view.dart';
import '../widgets/duplicate_match_card.dart';
import '../../app_view_model.dart';
import '../../social/social_view_model.dart';

class AddDrinkView extends StatefulWidget {
  final DrinkModel? drinkToEdit;
  final DrinkModel? prefillDrink;
  final DrinkModel? addTastingToDrink;
  final TastingEntry? tastingToEdit;
  final ImageSource? initialSource;
  final bool skipScan;
  final Uint8List? initialImageBytes;

  const AddDrinkView({
    super.key,
    this.drinkToEdit,
    this.prefillDrink,
    this.addTastingToDrink,
    this.tastingToEdit,
    this.initialSource,
    this.skipScan = false,
    this.initialImageBytes,
  });

  @override
  State<AddDrinkView> createState() => _AddDrinkViewState();
}

class _AddDrinkViewState extends State<AddDrinkView> with SingleTickerProviderStateMixin {
  Uint8List? _imageBytes;
  ImageSource? _lastImageSource;
  
  bool get _isMobile {
    return defaultTargetPlatform == TargetPlatform.iOS ||
           defaultTargetPlatform == TargetPlatform.android;
  }
  bool _isScanning = false;
  bool _hasScanned = false;
  String _scanStatus = '';
  bool _isSaving = false;
  bool _isAutoLaunching = false; // true while auto-triggering picker from initialSource
  String _errorMessage = '';
  bool _didPickNewImage = false;
  List<DrinkModel> _matchedDrinks = [];
  DrinkModel? _selectedMatch;
  DuplicateSaveAction _duplicateAction = DuplicateSaveAction.addTasting;
  bool _updateExistingPhoto = false;

  // Scan result controllers
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _brandController = TextEditingController();
  final _abvController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _commentController = TextEditingController();
  final _locationController = TextEditingController();
  final _companionController = TextEditingController();
  final _countryController = TextEditingController();
  String? _companionUid;
  bool _isLocating = false;
  
  final _typeController = TextEditingController();
  double _rating = 5.0;
  DateTime _selectedDate = DateTime.now();
  String _selectedMainCategory = 'Öl';

  static const List<String> _mainCategories = [
    'Öl',
    'Vin',
    'Sprit',
    'Cider',
    'Likör',
    'Alkoholfritt',
    'Övrigt'
  ];

  String _guessMainCategory(String type, String desc) {
    final t = '${type.toLowerCase()} ${desc.toLowerCase()}';
    if (t.contains('öl') || t.contains('ipa') || t.contains('lager') || t.contains('stout') || t.contains('pilsner') || t.contains('ale') || t.contains('porter') || t.contains('saison') || t.contains('apa')) {
      return 'Öl';
    }
    if (t.contains('vin') || t.contains('rött') || t.contains('vitt') || t.contains('rosé') || t.contains('champagne') || t.contains('mousserande') || t.contains('cava') || t.contains('prosecco')) {
      return 'Vin';
    }
    if (t.contains('sprit') || t.contains('whisky') || t.contains('rom') || t.contains('gin') || t.contains('vodka') || t.contains('tequila') || t.contains('cognac') || t.contains('brandy') || t.contains('likör')) {
      return t.contains('likör') ? 'Likör' : 'Sprit';
    }
    if (t.contains('cider')) {
      return 'Cider';
    }
    if (t.contains('alkoholfritt') || t.contains('non-alcoholic') || t.contains('alkoholfri')) {
      return 'Alkoholfritt';
    }
    return 'Övrigt';
  }

  List<String> get _quickTagsForMainCategory {
    switch (_selectedMainCategory) {
      case 'Öl':
        return ['IPA', 'Lager', 'Stout', 'Pilsner', 'Suröl', 'APA', 'Double IPA', 'Veteöl'];
      case 'Vin':
        return ['Rött', 'Vitt', 'Rosé', 'Mousserande', 'Champagne', 'Portvin'];
      case 'Sprit':
        return ['Whisky', 'Rom', 'Gin', 'Vodka', 'Tequila', 'Cognac', 'Snaps'];
      case 'Cider':
        return ['Äppelcider', 'Päroncider', 'Torr', 'Söt', 'Smaksatt'];
      case 'Likör':
        return ['Gräddlikör', 'Kaffelikör', 'Fruktlikör', 'Örtlikör'];
      case 'Alkoholfritt':
        return ['Öl', 'Vin', 'Cider', 'Mocktail'];
      default:
        return [];
    }
  }

  // Scanning laser animation
  late AnimationController _animationController;
  late Animation<double> _laserAnimation;

  @override
  void initState() {
    super.initState();

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
    _laserAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _animationController.reverse();
        } else if (status == AnimationStatus.dismissed) {
          _animationController.forward();
        }
      });

    // Pre-populate if editing, adding a tasting, or prefilling from friend's review
    if (widget.drinkToEdit != null) {
      final drink = widget.drinkToEdit!;
      final tasting = widget.tastingToEdit ?? drink.effectiveTastings.first;
      _imageBytes = drink.fullImageBytes;
      _hasScanned = true;
      _nameController.text = drink.name;
      _brandController.text = drink.brand;
      _abvController.text = drink.abv.toString();
      _descriptionController.text = drink.scannedDescription;
      _commentController.text = tasting.comment;
      _typeController.text = drink.type;
      _rating = tasting.rating;
      _locationController.text = tasting.location ?? '';
      _companionController.text = tasting.companion ?? '';
      _companionUid = tasting.companionUid;
      _countryController.text = drink.country ?? '';
      _selectedDate = tasting.createdAt;
      _selectedMainCategory = drink.mainCategory ?? 'Öl';
    } else if (widget.addTastingToDrink != null) {
      final drink = widget.addTastingToDrink!;
      _imageBytes = drink.fullImageBytes;
      _hasScanned = true;
      _nameController.text = drink.name;
      _brandController.text = drink.brand;
      _abvController.text = drink.abv.toString();
      _descriptionController.text = drink.scannedDescription;
      _typeController.text = drink.type;
      _commentController.text = '';
      _rating = 5.0;
      _countryController.text = drink.country ?? '';
      _selectedDate = DateTime.now();
      _selectedMainCategory = drink.mainCategory ?? 'Öl';
    } else if (widget.prefillDrink != null) {
      final drink = widget.prefillDrink!;
      _imageBytes = drink.fullImageBytes;
      _hasScanned = true;
      _nameController.text = drink.name;
      _brandController.text = drink.brand;
      _abvController.text = drink.abv.toString();
      _descriptionController.text = drink.scannedDescription;
      _typeController.text = drink.type;
      _commentController.text = '';
      _rating = 5.0;
      _locationController.text = drink.location ?? '';
      _companionController.text = drink.companion ?? '';
      _companionUid = drink.companionUid;
      _countryController.text = drink.country ?? '';
      _selectedMainCategory = drink.mainCategory ?? 'Öl';
    } else {
      _typeController.text = 'Lager';
      _selectedMainCategory = 'Öl';
    }

    _nameController.addListener(_refreshMatches);
    _brandController.addListener(_refreshMatches);

    if (widget.prefillDrink != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _refreshMatches());
    }

    if (widget.initialImageBytes != null) {
      _imageBytes = widget.initialImageBytes;
      _hasScanned = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _runLabelScan();
      });
    } else if (widget.initialSource != null) {
      _isAutoLaunching = true;
      _lastImageSource = widget.initialSource;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _pickImage(widget.initialSource!).whenComplete(() {
          if (mounted) setState(() => _isAutoLaunching = false);
        });
      });
    }
  }

  @override
  void dispose() {
    _nameController.removeListener(_refreshMatches);
    _brandController.removeListener(_refreshMatches);
    _animationController.dispose();
    _nameController.dispose();
    _brandController.dispose();
    _abvController.dispose();
    _typeController.dispose();
    _countryController.dispose();
    _descriptionController.dispose();
    _commentController.dispose();
    _locationController.dispose();
    _companionController.dispose();
    super.dispose();
  }

  // Pick image helper
  Future<void> _pickImage(ImageSource source) async {
    setState(() {
      _errorMessage = '';
      _lastImageSource = source;
    });
    
    try {
      final ImagePicker picker = ImagePicker();
      final XFile? image = await picker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 85,
      );

      if (image != null) {
        final bytes = await image.readAsBytes();
        if (widget.skipScan) {
          setState(() {
            _imageBytes = bytes;
            _didPickNewImage = true;
            _hasScanned = true;
          });
        } else {
          setState(() {
            _imageBytes = bytes;
            _didPickNewImage = true;
            _hasScanned = false;
          });
          _runLabelScan();
        }
      } else if (_isAutoLaunching && mounted) {
        // User cancelled picker that was auto-launched — go back to Dashboard
        Navigator.of(context).pop();
      }
    } catch (e) {
      setState(() {
        _errorMessage = 'Det gick inte att välja bild: $e';
      });
    }
  }

  // Save/Share captured photo to local storage/gallery
  Future<void> _saveImageToGallery() async {
    if (_imageBytes == null) return;

    try {
      final fileName = 'dryck_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final shared = await WebUtils.shareOrDownloadImage(_imageBytes!, filename: fileName);

      if (!shared && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Delning stöds inte på denna enhet. Bilden sparas i dina hämtade filer.'),
            backgroundColor: AppTheme.surfaceCardColor,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Det gick inte att spara bilden: $e';
        });
      }
    }
  }

  // AI label scan runner
  Future<void> _runLabelScan() async {
    if (_imageBytes == null) return;

    setState(() {
      _isScanning = true;
      _scanStatus = 'Analyserar etiketten…';
      _errorMessage = '';
    });
    _animationController.forward();

    try {
      final viewModel = Provider.of<AppViewModel>(context, listen: false);
      final result = await viewModel.scanDrink(
        _imageBytes!,
        onStatusUpdate: (msg) {
          if (mounted) setState(() => _scanStatus = msg);
        },
      );

      setState(() {
        _nameController.text = result['name'] ?? '';
        _brandController.text = result['brand'] ?? '';
        _descriptionController.text = result['description'] ?? '';
        
        final detectedType = result['type'] as String?;
        final detectedCountry = result['country'] as String?;
        
        String cleanCountry = '';
        if (detectedCountry != null && detectedCountry.trim().isNotEmpty) {
          final c = detectedCountry.trim().toLowerCase();
          if (c == 'sweden') cleanCountry = 'Sverige';
          else if (c == 'germany') cleanCountry = 'Tyskland';
          else if (c == 'belgium') cleanCountry = 'Belgien';
          else if (c == 'usa' || c == 'united states') cleanCountry = 'USA';
          else if (c == 'united kingdom' || c == 'uk' || c == 'england') cleanCountry = 'Storbritannien';
          else if (c == 'czech republic') cleanCountry = 'Tjeckien';
          else {
            cleanCountry = detectedCountry.trim();
            if (cleanCountry.isNotEmpty) {
              cleanCountry = cleanCountry[0].toUpperCase() + cleanCountry.substring(1);
            }
          }
        }

        _typeController.text = detectedType ?? '';
        _countryController.text = cleanCountry;
        
        final detectedMain = result['mainCategory'] as String?;
        _selectedMainCategory = _mainCategories.firstWhere(
          (m) => m.toLowerCase() == (detectedMain ?? '').trim().toLowerCase(),
          orElse: () => _guessMainCategory(detectedType ?? '', _descriptionController.text),
        );

        final detectedAbv = result['abv'];
        if (detectedAbv is num) {
          _abvController.text = detectedAbv.toString();
        } else {
          _abvController.text = '0.0';
        }

        _isScanning = false;
        _scanStatus = '';
        _hasScanned = true;
      });
      _refreshMatches();
    } catch (e) {
      setState(() {
        _isScanning = false;
        _scanStatus = '';
        _errorMessage = e.toString().replaceAll('Exception: ', '');
      });
    } finally {
      _animationController.stop();
      _animationController.reset();
    }
  }

  void _refreshMatches() {
    if (!mounted) return;
    if (widget.drinkToEdit != null || widget.addTastingToDrink != null) return;

    final viewModel = Provider.of<AppViewModel>(context, listen: false);
    final matches = viewModel.findMatchingDrinks(
      _nameController.text,
      _brandController.text,
    );

    final prevId = _selectedMatch?.id;
    DrinkModel? nextSelected;
    if (matches.isNotEmpty) {
      nextSelected = matches.firstWhere(
        (m) => m.id == prevId,
        orElse: () => matches.first,
      );
    }

    final shouldUpdatePhoto =
        nextSelected != null && nextSelected.cardImageBytes == null && _imageBytes != null;

    setState(() {
      _matchedDrinks = matches;
      _selectedMatch = nextSelected;
      if (prevId != nextSelected?.id) {
        _duplicateAction = DuplicateSaveAction.addTasting;
        _updateExistingPhoto = shouldUpdatePhoto;
      }
    });
  }

  // Save the drink entry
  Future<void> _saveDrink() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    final isEditing = widget.drinkToEdit != null;
    final isExplicitAddTasting = widget.addTastingToDrink != null;

    if (_imageBytes == null && !isEditing && !isExplicitAddTasting) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Lägg till en bild på drycken först.')),
      );
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      final abv = double.tryParse(_abvController.text.replaceAll(',', '.')) ?? 0.0;
      final viewModel = Provider.of<AppViewModel>(context, listen: false);

      late DrinkModel savedDrink;
      bool shouldNotifyRating = false;
      bool shouldNotifyCompanion = false;
      String successMessage = '';

      if (isExplicitAddTasting) {
        final target = widget.addTastingToDrink!;
        final entry = TastingEntry(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          rating: _rating,
          comment: _commentController.text.trim(),
          createdAt: _selectedDate,
          location: _locationController.text.trim(),
          companion: _companionController.text.trim(),
          companionUid: _companionUid,
        );
        savedDrink = await viewModel.addTastingToDrink(
          target.id,
          entry,
          newImageBytes: _didPickNewImage ? _imageBytes : null,
        );
        shouldNotifyRating = true;
        shouldNotifyCompanion = _companionUid != null && _companionUid!.isNotEmpty;
        successMessage = 'Ny provning sparad för ${savedDrink.name}!';
      } else if (isEditing) {
        final oldDrink = widget.drinkToEdit!;
        final oldTasting = widget.tastingToEdit ?? oldDrink.effectiveTastings.first;
        final updatedTasting = oldTasting.copyWith(
          rating: _rating,
          comment: _commentController.text.trim(),
          createdAt: _selectedDate,
          location: _locationController.text.trim(),
          companion: _companionController.text.trim(),
          companionUid: _companionUid,
        );
        var updatedDrink = oldDrink.copyWith(
          name: _nameController.text.trim(),
          brand: _brandController.text.trim(),
          type: _typeController.text.trim(),
          abv: abv,
          scannedDescription: _descriptionController.text.trim(),
          country: _countryController.text.trim(),
          mainCategory: _selectedMainCategory,
          imageBytes: _didPickNewImage ? _imageBytes : oldDrink.imageBytes,
          thumbnailBytes: _didPickNewImage ? null : oldDrink.thumbnailBytes,
          hasFullImage: _didPickNewImage ? (_imageBytes != null) : oldDrink.hasFullImage,
        );
        updatedDrink = updatedDrink.updateTasting(updatedTasting);
        await viewModel.addDrink(updatedDrink);
        savedDrink = updatedDrink;
        shouldNotifyRating = savedDrink.rating != oldDrink.rating;
        shouldNotifyCompanion = (_companionUid != null && _companionUid!.isNotEmpty) &&
            (_companionUid != oldTasting.companionUid);
        successMessage = widget.tastingToEdit != null
            ? 'Provningen har uppdaterats!'
            : '${savedDrink.name} har uppdaterats!';
      } else if (_matchedDrinks.isNotEmpty &&
          _selectedMatch != null &&
          _duplicateAction != DuplicateSaveAction.createSeparate) {
        final target = _selectedMatch!;
        if (_duplicateAction == DuplicateSaveAction.addTasting) {
          final entry = TastingEntry(
            id: DateTime.now().microsecondsSinceEpoch.toString(),
            rating: _rating,
            comment: _commentController.text.trim(),
            createdAt: _selectedDate,
            location: _locationController.text.trim(),
            companion: _companionController.text.trim(),
            companionUid: _companionUid,
          );
          savedDrink = await viewModel.addTastingToDrink(
            target.id,
            entry,
            newImageBytes: _updateExistingPhoto ? _imageBytes : null,
          );
          shouldNotifyRating = true;
          shouldNotifyCompanion = _companionUid != null && _companionUid!.isNotEmpty;
          successMessage = 'Ny provning tillagd på ${savedDrink.name}!';
        } else {
          // replaceLatest
          final latest = target.effectiveTastings.first;
          final replaced = latest.copyWith(
            rating: _rating,
            comment: _commentController.text.trim(),
            createdAt: _selectedDate,
            location: _locationController.text.trim(),
            companion: _companionController.text.trim(),
            companionUid: _companionUid,
          );
          var updated = target;
          if (_updateExistingPhoto && _imageBytes != null) {
            updated = updated.copyWith(
              imageBytes: _imageBytes,
              thumbnailBytes: null,
              hasFullImage: true,
            );
          }
          updated = updated.updateTasting(replaced);
          await viewModel.addDrink(updated);
          savedDrink = updated;
          shouldNotifyRating = savedDrink.rating != target.rating;
          shouldNotifyCompanion = (_companionUid != null && _companionUid!.isNotEmpty) &&
              (_companionUid != latest.companionUid);
          successMessage = 'Senaste betyget för ${savedDrink.name} uppdaterades!';
        }
      } else {
        final drinkId = DateTime.now().microsecondsSinceEpoch.toString();
        final drink = DrinkModel(
          id: drinkId,
          name: _nameController.text.trim(),
          brand: _brandController.text.trim(),
          type: _typeController.text.trim(),
          abv: abv,
          rating: _rating,
          comment: _commentController.text.trim(),
          imageBytes: _imageBytes,
          scannedDescription: _descriptionController.text.trim(),
          createdAt: _selectedDate,
          location: _locationController.text.trim(),
          companion: _companionController.text.trim(),
          companionUid: _companionUid,
          country: _countryController.text.trim(),
          mainCategory: _selectedMainCategory,
        );
        await viewModel.addDrink(drink);
        savedDrink = drink;
        shouldNotifyRating = true;
        shouldNotifyCompanion = _companionUid != null && _companionUid!.isNotEmpty;
        successMessage = '${savedDrink.name} sparades framgångsrikt!';
      }

      final isNewDrinkOrTasting = isExplicitAddTasting ||
          (!isEditing &&
              (_matchedDrinks.isEmpty ||
                  _selectedMatch == null ||
                  _duplicateAction != DuplicateSaveAction.replaceLatest));

      List<Map<String, dynamic>> friendMatches = [];
      try {
        final socialVm = Provider.of<SocialViewModel>(context, listen: false);
        if (shouldNotifyRating) {
          friendMatches = await socialVm.notifyFriendsOfRating(savedDrink);
        }
        if (shouldNotifyCompanion) {
          await socialVm.notifyCompanionOfDrink(
            targetCompanionUid: _companionUid!,
            drink: savedDrink,
          );
        }
      } catch (socialError) {
        print('Could not send companion/friend notifications (likely offline): $socialError');
      }

      if (mounted) {
        final navigator = Navigator.of(context);
        final messenger = ScaffoldMessenger.of(context);
        navigator.pop();

        if (isNewDrinkOrTasting && friendMatches.isNotEmpty) {
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                SocialService.buildFriendComparisonSnackText(friendMatches),
                style: const TextStyle(color: AppTheme.textPrimary),
              ),
              backgroundColor: AppTheme.surfaceCardColor,
              duration: const Duration(seconds: 6),
              action: SnackBarAction(
                label: 'Se betyg',
                textColor: AppTheme.accentGold,
                onPressed: () {
                  navigator.push(
                    MaterialPageRoute(
                      builder: (_) => DrinkDetailView(drinkId: savedDrink.id),
                    ),
                  );
                },
              ),
            ),
          );
        } else {
          messenger.showSnackBar(
            SnackBar(
              content: Text(successMessage),
              backgroundColor: AppTheme.ratingGreen,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Det gick inte att spara: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = Provider.of<AppViewModel>(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.tastingToEdit != null
              ? 'Redigera provning'
              : widget.drinkToEdit != null
                  ? 'Redigera Dryck'
                  : widget.addTastingToDrink != null
                      ? 'Logga ny provning'
                      : 'Ranka Ny Dryck',
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 10.0),
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 700),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_errorMessage.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16.0),
                    child: Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppTheme.ratingRed.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppTheme.ratingRed.withOpacity(0.3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.error_outline, color: AppTheme.ratingRed, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _errorMessage,
                                  style: const TextStyle(color: AppTheme.textPrimary, fontSize: 14),
                                ),
                              ),
                            ],
                          ),
                          if (_imageBytes != null && !_hasScanned) ...[
                            const SizedBox(height: 12),
                            const Divider(color: AppTheme.borderLight),
                            const SizedBox(height: 8),
                            const Text(
                              'Misslyckades skanningen? Du kan fortfarande lägga in bilden och fylla i all information själv manuellt.',
                              style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                            ),
                            const SizedBox(height: 12),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.accentCyan,
                                foregroundColor: Colors.black,
                              ),
                              onPressed: () {
                                setState(() {
                                  _errorMessage = '';
                                  _hasScanned = true;
                                });
                              },
                              icon: const Icon(Icons.edit, size: 18),
                              label: const Text('Skriv in information manuellt', style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                // Step 1: Select/Take Photo Box
                _buildPhotoSelectorBox(),
                const SizedBox(height: 24),

                if (_imageBytes != null && !_hasScanned && !_isScanning) ...[
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.accentCyan,
                      foregroundColor: AppTheme.darkBackground,
                    ),
                    onPressed: _runLabelScan,
                    icon: const Icon(Icons.psychology),
                    label: Text(
                      viewModel.hasApiKey
                          ? 'Analysera etikett med Gemini AI'
                          : 'Kör test-analys (Demo)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.textSecondary,
                      side: const BorderSide(color: AppTheme.borderLight),
                    ),
                    onPressed: () {
                      setState(() {
                        _hasScanned = true;
                      });
                    },
                    icon: const Icon(Icons.edit, size: 18),
                    label: const Text('Fyll i informationen manuellt direkt'),
                  ),
                ],

                if (_isScanning)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20.0),
                    child: Column(
                      children: [
                        const CircularProgressIndicator(color: AppTheme.accentGold),
                        const SizedBox(height: 12),
                        Text(
                          viewModel.hasApiKey
                              ? 'Analyserar etiketten med Gemini AI...'
                              : 'Simulerar skanning av flaska/burk...',
                          style: const TextStyle(color: AppTheme.accentGold, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 16),
                        TextButton.icon(
                          onPressed: () {
                            setState(() {
                              _isScanning = false;
                              _hasScanned = true;
                              _animationController.stop();
                              _animationController.reset();
                            });
                          },
                          icon: const Icon(Icons.keyboard_arrow_right, color: AppTheme.accentPink),
                          label: const Text(
                            'Avbryt skanning & fyll i manuellt',
                            style: TextStyle(color: AppTheme.accentPink, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                  ),

                // Step 2: Input forms and rank sliders (Only show once scanned/skipped)
                if (_hasScanned && !_isScanning) ...[
                  Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: 8),
                        Text(
                          ' Dryckesdetaljer',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 12),

                        // Form card
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(20.0),
                            child: Column(
                              children: [
                                TextFormField(
                                  controller: _nameController,
                                  decoration: const InputDecoration(labelText: 'Dryckesnamn *'),
                                  validator: (v) => v == null || v.trim().isEmpty ? 'Ange dryckesnamn' : null,
                                ),
                                const SizedBox(height: 16),
                                TextFormField(
                                  controller: _brandController,
                                  decoration: const InputDecoration(labelText: 'Varumärke / Bryggeri *'),
                                  validator: (v) => v == null || v.trim().isEmpty ? 'Ange varumärke' : null,
                                ),
                                Row(
                                  children: [
                                    Expanded(
                                      child: DropdownButtonFormField<String>(
                                        value: _selectedMainCategory,
                                        decoration: const InputDecoration(
                                          labelText: 'Huvudkategori *',
                                        ),
                                        items: _mainCategories.map((cat) {
                                          return DropdownMenuItem(
                                            value: cat,
                                            child: Text(cat),
                                          );
                                        }).toList(),
                                        onChanged: (val) {
                                          if (val != null) {
                                            setState(() {
                                              _selectedMainCategory = val;
                                            });
                                          }
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: TextFormField(
                                        controller: _typeController,
                                        decoration: const InputDecoration(
                                          labelText: 'Underkategori / Stil *',
                                          hintText: 't.ex. IPA, Lager, Rött vin',
                                        ),
                                        validator: (v) => v == null || v.trim().isEmpty ? 'Ange underkategori/stil' : null,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextFormField(
                                        controller: _countryController,
                                        decoration: const InputDecoration(
                                          labelText: 'Ursprungsland',
                                          hintText: 'Sverige',
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    Expanded(
                                      child: TextFormField(
                                        controller: _abvController,
                                        decoration: const InputDecoration(labelText: 'ABV (%)', hintText: '5.0'),
                                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                        validator: (v) {
                                          if (v != null && v.isNotEmpty) {
                                            final cleanVal = v.replaceAll(',', '.');
                                            if (double.tryParse(cleanVal) == null) {
                                              return 'Fel format';
                                            }
                                          }
                                          return null;
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                                if (_quickTagsForMainCategory.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Snabbtaggar (klicka för att välja):',
                                          style: TextStyle(fontSize: 12, color: AppTheme.textSecondary, fontWeight: FontWeight.w600),
                                        ),
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 6.0,
                                          runSpacing: 6.0,
                                          children: _quickTagsForMainCategory.map((tag) {
                                            final currentText = _typeController.text;
                                            final tagsList = currentText
                                                .split(',')
                                                .map((t) => t.trim())
                                                .where((t) => t.isNotEmpty)
                                                .toList();
                                            final isSelected = tagsList.any((t) => t.toLowerCase() == tag.toLowerCase());
                                            return FilterChip(
                                              label: Text(tag, style: const TextStyle(fontSize: 12)),
                                              selected: isSelected,
                                              selectedColor: AppTheme.accentGold.withOpacity(0.2),
                                              checkmarkColor: AppTheme.accentGold,
                                              onSelected: (selected) {
                                                setState(() {
                                                  if (selected) {
                                                    if (!tagsList.any((t) => t.toLowerCase() == tag.toLowerCase())) {
                                                      tagsList.add(tag);
                                                    }
                                                  } else {
                                                    tagsList.removeWhere((t) => t.toLowerCase() == tag.toLowerCase());
                                                  }
                                                  _typeController.text = tagsList.join(', ');
                                                });
                                              },
                                            );
                                          }).toList(),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 16),
                                TextFormField(
                                  controller: _descriptionController,
                                  decoration: const InputDecoration(
                                    labelText: 'AI-Etikettbeskrivning',
                                    hintText: 'Läses in automatiskt från skanningen...',
                                  ),
                                  maxLines: 2,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),

                        if (widget.addTastingToDrink != null)
                          Container(
                            margin: const EdgeInsets.only(bottom: 20),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppTheme.accentGold.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: AppTheme.accentGold.withOpacity(0.4),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.repeat, color: AppTheme.accentGold),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Loggar en ny provning av ${widget.addTastingToDrink!.name} (${widget.addTastingToDrink!.tastingCount} tidigare). Senaste betyget på kortet uppdateras till detta.',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (_matchedDrinks.isNotEmpty && _selectedMatch != null)
                          DuplicateMatchCard(
                            matches: _matchedDrinks,
                            selectedMatch: _selectedMatch!,
                            selectedAction: _duplicateAction,
                            updatePhoto: _updateExistingPhoto,
                            showPhotoToggle: _imageBytes != null,
                            onSelectMatch: (m) {
                              setState(() {
                                _selectedMatch = m;
                                _updateExistingPhoto =
                                    m.cardImageBytes == null && _imageBytes != null;
                              });
                            },
                            onSelectAction: (action) {
                              setState(() {
                                _duplicateAction = action;
                              });
                            },
                            onToggleUpdatePhoto: (val) {
                              setState(() {
                                _updateExistingPhoto = val;
                              });
                            },
                          ),

                        // Rating Slider card
                        Text(
                          ' Betygsätt & Recensera',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 12),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(20.0),
                            child: Column(
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Row(
                                      children: [
                                        Icon(Icons.calendar_today, color: AppTheme.accentGold, size: 18),
                                        SizedBox(width: 8),
                                        Text(
                                          'Datum för avsmakning:',
                                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                                        ),
                                      ],
                                    ),
                                    TextButton.icon(
                                      onPressed: () async {
                                        final picked = await showDatePicker(
                                          context: context,
                                          initialDate: _selectedDate,
                                          firstDate: DateTime(2020),
                                          lastDate: DateTime.now().add(const Duration(days: 365)),
                                          builder: (context, child) {
                                            return Theme(
                                              data: Theme.of(context).copyWith(
                                                colorScheme: const ColorScheme.dark(
                                                  primary: AppTheme.accentGold,
                                                  onPrimary: Colors.black,
                                                  surface: AppTheme.surfaceCardColor,
                                                  onSurface: AppTheme.textPrimary,
                                                ),
                                              ),
                                              child: child!,
                                            );
                                          },
                                        );
                                        if (picked != null) {
                                          setState(() {
                                            _selectedDate = picked;
                                          });
                                        }
                                      },
                                      icon: const Icon(Icons.edit, color: AppTheme.accentGold, size: 14),
                                      label: Text(
                                        '${_selectedDate.day}/${_selectedDate.month} - ${_selectedDate.year}',
                                        style: const TextStyle(
                                          color: AppTheme.accentGold,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                const Divider(color: AppTheme.borderLight),
                                const SizedBox(height: 12),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    const Text(
                                      'Ditt betyg:',
                                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: AppTheme.getRatingColor(_rating),
                                        borderRadius: BorderRadius.circular(10),
                                        boxShadow: AppTheme.glowShadow(AppTheme.getRatingColor(_rating)),
                                      ),
                                      child: Text(
                                        _rating.toStringAsFixed(1),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 20,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                Slider(
                                  value: _rating,
                                  min: 1.0,
                                  max: 10.0,
                                  divisions: 18, // 0.5 steps
                                  onChanged: (val) {
                                    setState(() {
                                      _rating = val;
                                    });
                                  },
                                ),
                                const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 8.0),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text('1.0 (Blä)', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                                      Text('5.0 (Helt ok)', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                                      Text('10.0 (Himmelsk)', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 24),
                                 TextFormField(
                                   controller: _commentController,
                                   decoration: const InputDecoration(
                                     labelText: 'Recension / Kommentar (valfritt)',
                                     hintText: 'Hur smakade den? Vad tycker du?',
                                   ),
                                   maxLines: 3,
                                 ),
                                 const SizedBox(height: 24),
                                 Row(
                                   children: [
                                     Expanded(
                                       child: TextFormField(
                                         controller: _locationController,
                                         decoration: InputDecoration(
                                           labelText: 'Var dracks den? (valfritt)',
                                           hintText: _isLocating ? 'Hämtar plats...' : 'T.ex. Stockholm, Sverige',
                                           prefixIcon: const Icon(Icons.location_on, color: AppTheme.accentGold),
                                         ),
                                       ),
                                     ),
                                     const SizedBox(width: 8),
                                     IconButton(
                                       icon: _isLocating 
                                           ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.accentGold))
                                           : const Icon(Icons.my_location, color: AppTheme.accentGold),
                                       tooltip: 'Hämta min nuvarande position',
                                       onPressed: _getCurrentLocation,
                                     ),
                                   ],
                                 ),
                                 const SizedBox(height: 24),
                                 Row(
                                   children: [
                                     Expanded(
                                       child: TextFormField(
                                         controller: _companionController,
                                         decoration: const InputDecoration(
                                           labelText: 'Med vem dracks den? (valfritt)',
                                           hintText: 'T.ex. Johan, Mamma eller välj vän',
                                           prefixIcon: Icon(Icons.people, color: AppTheme.accentGold),
                                         ),
                                       ),
                                     ),
                                     const SizedBox(width: 8),
                                     IconButton(
                                       icon: const Icon(Icons.person_add, color: AppTheme.accentGold),
                                       tooltip: 'Välj vän från appen',
                                       onPressed: () => _showFriendPicker(context),
                                     ),
                                   ],
                                 ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 30),

                        ElevatedButton(
                          onPressed: _isSaving ? null : _saveDrink,
                          child: _isSaving
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    color: Colors.black,
                                    strokeWidth: 2,
                                  ),
                                )
                              : Text(
                                  widget.addTastingToDrink != null ||
                                          (_matchedDrinks.isNotEmpty &&
                                              _duplicateAction == DuplicateSaveAction.addTasting)
                                      ? 'Spara ny provning'
                                      : widget.drinkToEdit != null ||
                                              (_matchedDrinks.isNotEmpty &&
                                                  _duplicateAction ==
                                                      DuplicateSaveAction.replaceLatest)
                                          ? 'Uppdatera ranking'
                                          : 'Spara recension',
                                ),
                        ),
                        const SizedBox(height: 40),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPhotoSelectorBox() {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Container(
        height: 350,
        decoration: BoxDecoration(
          color: AppTheme.surfaceColor,
        ),
        child: Stack(
          children: [
            // Preview Image
            if (_imageBytes != null)
              Positioned.fill(
                child: Image.memory(
                  _imageBytes!,
                  fit: BoxFit.cover,
                ),
              )
            else if (_isAutoLaunching)
              Positioned.fill(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: const [
                    CircularProgressIndicator(),
                    SizedBox(height: 16),
                    Text(
                      'Öppnar bildväljare...',
                      style: TextStyle(color: AppTheme.textSecondary, fontSize: 14),
                    ),
                  ],
                ),
              )
            else
              Positioned.fill(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.add_a_photo,
                      size: 60,
                      color: AppTheme.borderLight,
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Ingen bild vald',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'Fota eller ladda upp en bild på flaskan/burken',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (_isMobile) ...[
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.surfaceCardColor,
                              foregroundColor: AppTheme.textPrimary,
                              minimumSize: const Size(140, 44),
                              side: const BorderSide(color: AppTheme.borderLight),
                            ),
                            onPressed: () => _pickImage(ImageSource.camera),
                            icon: const Icon(Icons.camera_alt),
                            label: const Text('Kamera'),
                          ),
                          const SizedBox(width: 12),
                        ],
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.surfaceCardColor,
                            foregroundColor: AppTheme.textPrimary,
                            minimumSize: Size(_isMobile ? 140 : 220, 44),
                            side: const BorderSide(color: AppTheme.borderLight),
                          ),
                          onPressed: () => _pickImage(ImageSource.gallery),
                          icon: const Icon(Icons.photo_library),
                          label: Text(_isMobile ? 'Galleri / Fil' : 'Välj bild från datorn'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

            // Scanning Overlay Laser Animation
            if (_imageBytes != null && _isScanning)
              AnimatedBuilder(
                animation: _laserAnimation,
                builder: (context, child) {
                  final offset = _laserAnimation.value * 350;
                  return Stack(
                    children: [
                      // Translucent dark layer
                      Container(color: Colors.black.withOpacity(0.3)),
                      // The moving laser line
                      Positioned(
                        top: offset,
                        left: 0,
                        right: 0,
                        child: Container(
                          height: 3,
                          decoration: BoxDecoration(
                            color: AppTheme.accentGold,
                            boxShadow: [
                              BoxShadow(
                                color: AppTheme.accentGold.withOpacity(0.8),
                                blurRadius: 10,
                                spreadRadius: 3,
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Status text at bottom of overlay
                      if (_scanStatus.isNotEmpty)
                        Positioned(
                          bottom: 20,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withOpacity(0.65),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                _scanStatus,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),

            // Save to Library Button overlay
            if (_imageBytes != null && !_isScanning && _lastImageSource == ImageSource.camera)
              Positioned(
                bottom: 12,
                left: 12,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black.withOpacity(0.65),
                    foregroundColor: AppTheme.accentGold,
                    side: BorderSide(color: AppTheme.accentGold.withOpacity(0.4), width: 1),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  onPressed: _saveImageToGallery,
                  icon: const Icon(Icons.save_alt, size: 16),
                  label: const Text(
                    'Spara i bildbiblioteket',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),

            // Change Photo Button overlay
            if (_imageBytes != null && !_isScanning)
              Positioned(
                bottom: 12,
                right: 12,
                child: Row(
                  children: [
                    if (_isMobile) ...[
                      IconButton(
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black.withOpacity(0.6),
                          foregroundColor: AppTheme.textPrimary,
                        ),
                        icon: const Icon(Icons.camera_alt),
                        onPressed: () => _pickImage(ImageSource.camera),
                      ),
                      const SizedBox(width: 8),
                    ],
                    IconButton(
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.black.withOpacity(0.6),
                        foregroundColor: AppTheme.textPrimary,
                      ),
                      icon: const Icon(Icons.photo_library),
                      onPressed: () => _pickImage(ImageSource.gallery),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
  Future<void> _getCurrentLocation() async {
    setState(() {
      _isLocating = true;
    });

    try {
      final pos = await WebUtils.getCurrentPosition();
      if (pos != null) {
        final lat = pos.lat;
        final lng = pos.lng;

        final url = Uri.parse('https://nominatim.openstreetmap.org/reverse?format=json&lat=$lat&lon=$lng');
        final response = await http.get(url, headers: {'User-Agent': 'Dryckesranken_App'});
        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          final address = data['address'] as Map?;
          if (address != null) {
            final city = address['city'] ?? address['town'] ?? address['village'] ?? address['suburb'] ?? '';
            final country = address['country'] ?? '';
            if (mounted) {
              setState(() {
                _locationController.text = city.isNotEmpty ? '$city, $country' : country;
                _isLocating = false;
              });
            }
            return;
          }
        }
        if (mounted) {
          setState(() {
            _locationController.text = '$lat, $lng';
            _isLocating = false;
          });
        }
      } else if (mounted) {
        setState(() {
          _isLocating = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLocating = false;
        });
      }
    }
  }

  void _showFriendPicker(BuildContext context) {
    final socialVm = Provider.of<SocialViewModel>(context, listen: false);
    if (socialVm.friends.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Du har inga tillagda vänner än.')),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Välj vem du drack med:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 16),
              Expanded(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: socialVm.friends.length,
                  itemBuilder: (context, index) {
                    final friend = socialVm.friends[index];
                    final name = friend['displayName'] as String? ?? 'Vän';
                    final photo = friend['photoURL'] as String?;
                    final uid = friend['uid'] as String;

                    return ListTile(
                      leading: CircleAvatar(
                        backgroundImage: photo != null ? NetworkImage(photo) : null,
                        child: photo == null ? Text(name[0].toUpperCase()) : null,
                      ),
                      title: Text(name),
                      onTap: () {
                        setState(() {
                          _companionController.text = name;
                          _companionUid = uid;
                        });
                        Navigator.pop(ctx);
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


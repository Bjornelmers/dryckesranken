import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'data/services/storage_service.dart';
import 'data/services/gemini_service.dart';
import 'ui/core/theme.dart';
import 'ui/features/app_view_model.dart';
import 'ui/features/dashboard/views/dashboard_view.dart';
import 'ui/features/auth/views/login_view.dart';
import 'ui/features/auth/views/api_key_setup_view.dart';

import 'ui/features/social/social_view_model.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  final storageService = StorageService();
  final geminiService = GeminiService();

  final viewModel = AppViewModel(storageService, geminiService);

  // Start local Hive + auth/cloud initialization without blocking first paint
  viewModel.init();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AppViewModel>.value(value: viewModel),
        ChangeNotifierProvider<SocialViewModel>(create: (_) => SocialViewModel()),
      ],
      child: const MyApp(),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DryckesRanken',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: const AppHomeSelector(),
    );
  }
}

class AppHomeSelector extends StatelessWidget {
  const AppHomeSelector({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<AppViewModel>(
      builder: (context, viewModel, _) {
        if (viewModel.isInitializing) {
          return const Scaffold(
            backgroundColor: AppTheme.darkBackground,
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.sports_bar, color: AppTheme.accentGold, size: 56),
                  SizedBox(height: 16),
                  Text(
                    'DryckesRanken',
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  SizedBox(height: 24),
                  CircularProgressIndicator(color: AppTheme.accentGold),
                ],
              ),
            ),
          );
        }

        // Sync social view model only when active user context actually changes
        final socialVm = Provider.of<SocialViewModel>(context, listen: false);
        final targetUid = viewModel.isLoggedIn ? viewModel.currentUser?.uid : null;
        if (socialVm.currentUserId != targetUid) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (viewModel.isLoggedIn) {
              socialVm.updateUserContext(
                userId: viewModel.currentUser?.uid,
                userName: viewModel.currentUser?.displayName,
                userPhoto: viewModel.currentUser?.photoURL,
                userEmail: viewModel.currentUser?.email,
              );
            } else {
              socialVm.updateUserContext(
                userId: null,
                userName: null,
                userPhoto: null,
                userEmail: null,
              );
            }
          });
        }

        // Redirect to LoginView if not logged in AND not opted for offline local mode
        if (!viewModel.isLoggedIn && !viewModel.useOfflineMode) {
          return const LoginView();
        }

        // Redirect to ApiKeySetupView if no API Key is saved and setup hasn't been skipped
        if (!viewModel.hasApiKey && !viewModel.skippedApiKeySetup) {
          return const ApiKeySetupView();
        }

        return const DashboardView();
      },
    );
  }
}

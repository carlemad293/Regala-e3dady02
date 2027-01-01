import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:regala_e3dady/features/app/splash_screen/splash_screen.dart';
import 'package:regala_e3dady/features/app/notification_service.dart';
import 'package:provider/provider.dart';
import 'package:regala_e3dady/features/app/theme/theme_provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:go_router/go_router.dart';
import 'package:regala_e3dady/features/user_auth/presentation/pages/login_page.dart';
import 'package:regala_e3dady/features/user_auth/presentation/pages/home_page.dart';
import 'package:regala_e3dady/features/user_auth/presentation/pages/account_page.dart';
import 'package:regala_e3dady/features/user_auth/presentation/pages/points_page.dart';
import 'package:regala_e3dady/features/user_auth/presentation/pages/help_page.dart';
import 'package:regala_e3dady/features/user_auth/presentation/pages/dawra_organizer_screen.dart';

// Background message handler function
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    // Check if Firebase is already initialized
    Firebase.app();
    print("Firebase already initialized in background handler");
  } catch (e) {
    // Initialize Firebase only if not already initialized
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'AIzaSyDGKsJEnyO4GSLA2GDi-Hi2wbl68T0a0xo',
        appId: '1:697018854717:web:9d42721dc27e8966396954',
        messagingSenderId: '697018854717',
        projectId: 'dma-app-a8112',
        storageBucket: "dma-app-a8112.appspot.com",
      ),
    );
    print("Firebase initialized in background handler");
  }
  print("Handling a background message: ${message.messageId}");
}

Future<void> initializeFirebase() async {
  try {
    if (kIsWeb) {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: "AIzaSyDGKsJEnyO4GSLA2GDi-Hi2wbl68T0a0xo",
          appId: "1:697018854717:web:9d42721dc27e8966396954",
          messagingSenderId: "697018854717",
          projectId: "dma-app-a8112",
          storageBucket: "dma-app-a8112.appspot.com",
        ),
      );
    } else {
      // Try to initialize with default configuration first
      try {
        await Firebase.initializeApp();
        print('Firebase initialized with default configuration');
      } catch (e) {
        print(
            'Default Firebase initialization failed, trying explicit configuration: $e');
        // Fallback to explicit configuration
        await Firebase.initializeApp(
          options: const FirebaseOptions(
            apiKey: "AIzaSyCrN8GdZqFmbO02BwOKs8yRluc9oKiXQmU",
            appId: "1:697018854717:ios:4c61095b22d053d3396954",
            messagingSenderId: "697018854717",
            projectId: "dma-app-a8112",
            storageBucket: "dma-app-a8112.appspot.com",
          ),
        );
        print('Firebase initialized with explicit configuration');
      }
    }

    // Verify Firebase initialization
    Firebase.app();
    print('Firebase verification successful');

    // Register the background message handler
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);
    print('Background message handler registered');
  } catch (e) {
    print('Firebase initialization failed: $e');
    print('App will continue without Firebase services');
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize Firebase
  await initializeFirebase();

  runApp(
    ChangeNotifierProvider(
      create: (_) => ThemeProvider(),
      child: MyApp(),
    ),
  );

  // Initialize Notification Service after app is running
  try {
    await NotificationService().initialize();
    print('Notification service initialized successfully');

    // For web, test token generation after a delay
    if (kIsWeb) {
      Future.delayed(Duration(seconds: 5), () async {
        print('Testing web token generation...');
        await NotificationService().forceTokenGeneration();

        // Clean up any test tokens
        await NotificationService().cleanupTestTokens();
      });
    }
  } catch (e) {
    print('Failed to initialize notification service: $e');
  }
}

class _AuthRefreshNotifier extends ChangeNotifier {
  _AuthRefreshNotifier() {
    _subscription = FirebaseAuth.instance.authStateChanges().listen((_) {
      isReady = true;
      notifyListeners();
    });
  }
  late final StreamSubscription<User?> _subscription;
  bool isReady = false;
  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
final _authRefreshNotifier = _AuthRefreshNotifier();
Widget _authLoadingPage() => const Scaffold(
  body: Center(child: CircularProgressIndicator()),
);

final GoRouter appRouter = GoRouter(
  initialLocation: '/',
  refreshListenable: _authRefreshNotifier,
  redirect: (context, state) {
    if (!_authRefreshNotifier.isReady || state.matchedLocation == '/') return null;
    final signedIn = FirebaseAuth.instance.currentUser != null;
    if (!signedIn && state.matchedLocation != '/login') return '/login';
    if (signedIn && state.matchedLocation == '/login') return '/home';
    return null;
  },
  routes: [
    GoRoute(path: '/', builder: (context, state) => const SplashScreen()),
    GoRoute(path: '/login', builder: (context, state) => SignInScreen()),
    GoRoute(path: '/home', builder: (context, state) {
      final user = FirebaseAuth.instance.currentUser;
      return user == null ? _authLoadingPage() : HomeScreen(user: user, points: 0);
    }),
    GoRoute(path: '/account', builder: (context, state) {
      final user = FirebaseAuth.instance.currentUser;
      return user == null ? _authLoadingPage() : AccountScreen(user: user);
    }),
    GoRoute(path: '/points', builder: (context, state) =>
      FirebaseAuth.instance.currentUser == null
          ? _authLoadingPage()
          : PointScreen(isAdmin: state.uri.queryParameters['admin'] == 'true')),
    GoRoute(path: '/help', builder: (context, state) =>
      FirebaseAuth.instance.currentUser == null ? _authLoadingPage() : HelpScreen()),
    GoRoute(path: '/organizer', builder: (context, state) =>
      FirebaseAuth.instance.currentUser == null ? _authLoadingPage() : DawraOrganizerScreen()),
  ],
);
class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final lightTheme = _buildLiquidGlassTheme(Brightness.light);
    final darkTheme = _buildLiquidGlassTheme(Brightness.dark);
    return AnimatedTheme(
      data: themeProvider.themeMode == ThemeMode.dark ? darkTheme : lightTheme,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOut,
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        title: "Regala e3dady",
        themeMode: themeProvider.themeMode,
        theme: lightTheme,
        darkTheme: darkTheme,
        routerConfig: appRouter,
      ),
    );
  }
}

ThemeData _buildLiquidGlassTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  const accent = Color(0xFF80B9FF);
  final background = isDark ? const Color(0xFF090D16) : const Color(0xFFF0F4FA);
  final surface = isDark
      ? const Color(0xCC1B2433)
      : const Color(0xCCFFFFFF);
  final foreground = isDark ? Colors.white : const Color(0xFF172033);
  final muted = isDark ? const Color(0xFFB5C0D0) : const Color(0xFF5D687A);
  final outline = isDark
      ? Colors.white.withOpacity(0.16)
      : const Color(0xFF8795AA).withOpacity(0.24);

  final scheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: brightness,
    primary: isDark ? const Color(0xFF9BCBFF) : const Color(0xFF1769C2),
    secondary: isDark ? const Color(0xFFB8C8E8) : const Color(0xFF526D98),
    surface: surface,
    background: background,
    error: isDark ? const Color(0xFFFF8A8A) : const Color(0xFFB3261E),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: background,
    canvasColor: background,
    textTheme: GoogleFonts.poppinsTextTheme(
      ThemeData(brightness: brightness).textTheme,
    ).apply(
      bodyColor: foreground,
      displayColor: foreground,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: surface.withOpacity(0.72),
      foregroundColor: foreground,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      surfaceTintColor: Colors.transparent,
      iconTheme: IconThemeData(color: foreground),
      titleTextStyle: GoogleFonts.poppins(
        color: foreground,
        fontSize: 19,
        fontWeight: FontWeight.w600,
      ),
    ),
    cardColor: surface,
    drawerTheme: DrawerThemeData(
      backgroundColor: isDark
          ? const Color(0xF21A2331)
          : const Color(0xF2F8FAFF),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(28)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: isDark
          ? const Color(0xF21B2534)
          : const Color(0xF7FFFFFF),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: BorderSide(color: outline),
      ),
      titleTextStyle: GoogleFonts.poppins(
        color: foreground,
        fontSize: 20,
        fontWeight: FontWeight.w600,
      ),
      contentTextStyle: GoogleFonts.poppins(color: muted, fontSize: 14),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: isDark
          ? Colors.white.withOpacity(0.065)
          : Colors.white.withOpacity(0.72),
      hintStyle: TextStyle(color: muted.withOpacity(0.8)),
      labelStyle: TextStyle(color: muted),
      prefixIconColor: muted,
      suffixIconColor: muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: scheme.primary, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: scheme.error),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: scheme.error, width: 1.6),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: isDark
            ? const Color(0xFFB8D7FF).withOpacity(0.2)
            : const Color(0xFF1769C2),
        foregroundColor: isDark ? Colors.white : Colors.white,
        elevation: 0,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: isDark ? const Color(0xFF31577F) : const Color(0xFF1769C2),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: foreground,
        side: BorderSide(color: outline),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: scheme.primary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: isDark ? const Color(0xFF344D6B) : const Color(0xFF1769C2),
      foregroundColor: Colors.white,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: isDark
          ? const Color(0xF21B2534)
          : const Color(0xF7FFFFFF),
      modalBackgroundColor: isDark
          ? const Color(0xF21B2534)
          : const Color(0xF7FFFFFF),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: isDark ? const Color(0xF21B2534) : const Color(0xF7FFFFFF),
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: outline),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: isDark ? const Color(0xFF293548) : const Color(0xFF26364B),
      contentTextStyle: GoogleFonts.poppins(color: Colors.white, fontSize: 13),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    dividerTheme: DividerThemeData(
      color: outline,
      thickness: 0.7,
      space: 1,
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: scheme.primary,
      linearTrackColor: scheme.primary.withOpacity(0.16),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: muted,
      textColor: foreground,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    visualDensity: VisualDensity.standard,
  );
}

Future<bool> _checkLoginStatus() async {
  final prefs = await SharedPreferences.getInstance();
  final isLoggedIn = prefs.getBool('isLoggedIn') ?? false;

  if (isLoggedIn) {
    final secureStorage = FlutterSecureStorage();
    final email = await secureStorage.read(key: 'email');
    final password = await secureStorage.read(key: 'password');

    if (email != null && password != null) {
      try {
        final userCredential =
            await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email,
          password: password,
        );

        if (userCredential.user != null) {
          return true;
        }
      } catch (e) {
        print('Auto-login check failed: $e');
        await secureStorage.deleteAll();
        await prefs.setBool('isLoggedIn', false);
      }
    }
  }
  return false;
}

Future<Map<String, dynamic>> _getUserData() async {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return {};

  final userDoc = await FirebaseFirestore.instance
      .collection('users')
      .doc(user.email)
      .get();

  return userDoc.data() ?? {};
}

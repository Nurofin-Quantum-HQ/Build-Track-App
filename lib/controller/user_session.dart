import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:buildtrack_mobile/common/themes/app_colors.dart';
import 'package:buildtrack_mobile/services/api_service.dart';
import 'package:buildtrack_mobile/design/bt_motion.dart';
enum UserRole { admin, supervisor, mason }
class UserSession extends ChangeNotifier {
  static final UserSession _instance = UserSession._();
  factory UserSession() => _instance;
  UserSession._();
  static const String _kSessionKey = 'buildtrack_user_session';
  static String _userId = '';
  static UserRole _role = UserRole.mason;
  static String? _profilePhoto;
  static String _companyName = '';
  static String _companyFontStyle = 'Inter';
  static String? _companyLogo;
  static String _rawRoleName = '';
  static List<String> _overseesRoles = [];
  static List<String> _visitedModules = [];
  static bool _hasSkippedTour = false;
  static bool _hasCreatedProject = false;
  static bool _hasAddedEntry = false;
  static bool _hasViewedReports = false;
  static bool _globalTourActive = false;
  static bool _appTourPrompted = false;
  static Map<String, dynamic>? _passwordExpiry;
  static Map<String, dynamic>? get passwordExpiry => _passwordExpiry;
  static void setPasswordExpiry(Map<String, dynamic>? expiry) {
    _passwordExpiry = expiry;
    _persist();
    _instance.notifyListeners();
  }

  static List<String> _projectIds = [];
  static String get projectId =>
      _projectIds.isNotEmpty ? _projectIds.first : '';
  static set projectId(String value) {
    if (value.isEmpty) {
      _projectIds = [];
    } else if (!_projectIds.contains(value)) {
      _projectIds = [value, ..._projectIds];
    }
    _instance.notifyListeners();
  }
  static List<String> _permissions = [];
  static bool _initialized = false;
  static String get userId => _userId;
  static UserRole get role => _role;
  static String get companyName => _companyName;
  static String get companyFontStyle => _companyFontStyle;
  static String? get companyLogo => _companyLogo;
  static List<String> get projectIds => List.unmodifiable(_projectIds);
  static List<String> get overseesRoles => List.unmodifiable(_overseesRoles);
  static List<String> get permissions => List.unmodifiable(_permissions);
  static bool get isInitialized => _initialized;
  static String? get profilePhoto => _profilePhoto;
  static bool get isAdmin => _role == UserRole.admin;
  static bool get isSupervisor => _role == UserRole.supervisor;
  static bool get isMason => _role == UserRole.mason;
  static TextStyle getCompanyTextStyle({
    double fontSize = 18,
    FontWeight fontWeight = FontWeight.w700,
    Color? color,
    double? letterSpacing,
  }) {
    final baseStyle = TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
    );
    switch (_companyFontStyle.toLowerCase().trim()) {
      case 'outfit':
        return GoogleFonts.outfit(textStyle: baseStyle);
      case 'poppins':
        return GoogleFonts.poppins(textStyle: baseStyle);
      case 'montserrat':
        return GoogleFonts.montserrat(textStyle: baseStyle);
      case 'roboto':
        return GoogleFonts.roboto(textStyle: baseStyle);
      case 'playfair display':
        return GoogleFonts.playfairDisplay(textStyle: baseStyle);
      case 'cinzel':
        return GoogleFonts.cinzel(textStyle: baseStyle);
      case 'caveat':
        return GoogleFonts.caveat(textStyle: baseStyle);
      case 'inter':
      default:
        return GoogleFonts.inter(textStyle: baseStyle);
    }
  }

  static bool get hasSkippedTour => _hasSkippedTour;
  static bool get hasCreatedProject => _hasCreatedProject;
  static bool get hasAddedEntry => _hasAddedEntry;
  static bool get hasViewedReports => _hasViewedReports;
  static bool get globalTourActive => _globalTourActive;
  static bool get appTourPrompted => _appTourPrompted;
  static List<String> get visitedModules => List.unmodifiable(_visitedModules);

  static Future<void> skipTour() async {
    _hasSkippedTour = true;
    _globalTourActive = false;
    await _persist();
    _instance.notifyListeners();
  }

  static Future<void> resetTour() async {
    _hasSkippedTour = false;
    _visitedModules = [];
    await _persist();
    _instance.notifyListeners();
  }

  /// "App Guidelines" (Account page): replay the guided app tour from the
  /// start. Clears the visited-module flags so every tab's tour runs again,
  /// marks the tour prompt as answered (no "take the tour?" dialog — the user
  /// just asked for it) and switches the cross-tab tour on. The caller then
  /// takes the user to Home, where the tour starts.
  static Future<void> restartAppTour() async {
    _hasSkippedTour = false;
    _visitedModules = [];
    _appTourPrompted = true;
    _globalTourActive = true;
    await _persist();
    await _rememberTourPrompted();
    _instance.notifyListeners();
  }

  static Future<void> setGlobalTourActive(bool active) async {
    _globalTourActive = active;
    await _persist();
    _instance.notifyListeners();
  }
  
  static Future<void> markAppTourPrompted() async {
    _appTourPrompted = true;
    await _persist();
    await _rememberTourPrompted();
    _instance.notifyListeners();
  }

  static Future<void> _rememberTourPrompted() async {
    if (_userId.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_tourPromptKey(_userId), true);
    } catch (_) {}
  }

  static Future<void> markModuleVisited(String moduleName) async {
    if (_visitedModules.contains(moduleName)) return;
    _visitedModules.add(moduleName);
    await _persist();
    _instance.notifyListeners();

    try {
      await ApiService.post('/users/onboarding/visit-module', {'moduleName': moduleName});
    } catch (e) {
      debugPrint('[UserSession] markModuleVisited error: $e');
    }
  }

  static Future<void> markAllModulesVisited() async {
    _visitedModules = [
      'HomeScreen',
      'AddProjectScreen',
      'Settings',
      'AssignRole',
      'AddEntryScreen',
      'ApprovalDashboard',
      'AssignTaskPage',
      'InventoryPage',
      'VoiceAssistant',
      'AuditLogsPage',
      'ProjectDetailPage',
      'FinancialReport',
      'SubscriptionPage',
      'ProjectsScreen',
      'ReportsScreen',
      'profile',
      'inventory',
      'subscription',
      'assign_task',
      'ai_voice_entry'
    ];
    await _persist();
    _instance.notifyListeners();
  }

  static bool hasProjectAccess(String pid) {
    if (isAdmin) return true;
    return _projectIds.any((id) => id.trim() == pid.trim());
  }
  static String get roleLabel {
    if (_rawRoleName.isNotEmpty) return _rawRoleName;
    switch (_role) {
      case UserRole.admin:
        return 'Admin';
      case UserRole.supervisor:
        return 'Supervisor';
      case UserRole.mason:
        return 'Mason';
    }
  }
  static bool hasPermission(String key) {
    if (isAdmin) return true;
    return _permissions.contains(key);
  }
  /// Per-user "the welcome-tour question was answered" flag. Kept in its own
  /// key so it survives logout (prefs are cleared) and session refreshes.
  static String _tourPromptKey(String userId) => 'app_tour_prompted_$userId';

  static Future<void> fromLoginResponse(Map<String, dynamic> user) async {
    final newUserId = (user['id'] ?? user['_id'])?.toString() ?? '';
    final sameUser = newUserId.isNotEmpty && newUserId == _userId;
    _userId = newUserId;
    await BtMotion.instance.loadFor(newUserId); // per-user Motion setting
    final rawRoleStr = user['role']?.toString() ?? '';
    
    // Sync themePreference from backend
    final themePref = user['themePreference']?.toString();
    if (themePref != null && themePref.isNotEmpty) {
      try {
        final hex = themePref.replaceAll('#', '');
        if (hex.length == 6) {
          final colorVal = int.parse('FF$hex', radix: 16);
          final prefs = await SharedPreferences.getInstance();
          await prefs.setInt('app_theme_color', colorVal);
          // Update global color for immediate effect before provider reloads
          AppColors.primary = Color(colorVal);
        }
      } catch (e) {
        debugPrint('Failed to parse themePreference: ');
      }
    }
    _rawRoleName = _toDisplayName(rawRoleStr);
    _role = _parseRole(rawRoleStr);
    // A session refresh (startup /auth/me, Account page, profile save) must
    // not reset the tour state — that re-showed the welcome-tour dialog on
    // every launch. Only a different user starts fresh.
    if (!sameUser) {
      _globalTourActive = false;
      _appTourPrompted = false;
    }
    if (!_appTourPrompted && newUserId.isNotEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        _appTourPrompted = prefs.getBool(_tourPromptKey(newUserId)) ?? false;
      } catch (_) {}
    }

    final rawIds = user['projectIds'];
    if (rawIds is List) {
      _projectIds = rawIds
          .where((e) => e != null && e.toString().isNotEmpty)
          .map((e) => e.toString())
          .toList();
    } else {
      final legacyId = user['projectId']?.toString() ?? '';
      _projectIds = legacyId.isNotEmpty ? [legacyId] : [];
    }
    final raw = user['permissions'];
    if (raw is List) {
      _permissions = raw.map((e) => e.toString()).toList();
    } else {
      _permissions = [];
    }
    final rawOversees = user['overseesRoles'];
    if (rawOversees is List) {
      _overseesRoles = rawOversees.map((e) => e.toString()).toList();
    } else {
      _overseesRoles = [];
    }
    
    final onboarding = user['onboarding'];
    if (onboarding is Map) {
      _hasSkippedTour = onboarding['hasSkippedTour'] == true;
      _hasCreatedProject = onboarding['hasCreatedProject'] == true;
      _hasAddedEntry = onboarding['hasAddedEntry'] == true;
      _hasViewedReports = onboarding['hasViewedReports'] == true;
      if (onboarding['visitedModules'] is List) {
        _visitedModules = (onboarding['visitedModules'] as List).map((e) => e.toString()).toList();
      } else {
        _visitedModules = [];
      }
    } else {
      _hasSkippedTour = user['hasSkippedTour'] == true;
      _hasCreatedProject = false;
      _hasAddedEntry = false;
      _hasViewedReports = false;
      _visitedModules = [];
    }

    if ((_projectIds.isNotEmpty || _hasAddedEntry || _hasCreatedProject) && _visitedModules.isEmpty) {
      _hasSkippedTour = true;
      _visitedModules = [
        'HomeScreen',
        'AddProjectScreen',
        'Settings',
        'AssignRole',
        'AddEntryPage',
        'ApprovalDashboard',
        'AssignTaskPage',
        'InventoryPage',
        'VoiceAssistant',
        'AuditLogsPage',
        'ProjectDetailPage',
        'FinancialReport',
        'SubscriptionPage',
        'ProjectsScreen',
        'ReportsScreen',
        'profile',
        'inventory',
        'subscription',
        'assign_task',
        'ai_voice_entry'
      ];
    }

    
    _profilePhoto = user['profilePhoto']?.toString();
    _companyName = user['companyName']?.toString() ?? '';
    _companyFontStyle = user['companyFontStyle']?.toString() ?? 'Inter';
    _companyLogo = user['companyLogo']?.toString();
    if (user['passwordExpiry'] is Map) {
      _passwordExpiry = Map<String, dynamic>.from(user['passwordExpiry'] as Map);
    } else if (!sameUser) {
      _passwordExpiry = null;
    }
    _initialized = true;
    await _persist();
    _instance.notifyListeners();
    debugPrint(
      '[UserSession] fromLoginResponse → '
      'role=$roleLabel (_raw=$_rawRoleName) company=$_companyName font=$_companyFontStyle projectIds=$_projectIds permissions=$_permissions',
    );
  }
  static Future<void> loadFromPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kSessionKey);
      if (raw == null || raw.isEmpty) {
        _initialized = true;
        _instance.notifyListeners();
        return;
      }
      final data = json.decode(raw) as Map<String, dynamic>;
      _userId = data['id']?.toString() ?? '';
      await BtMotion.instance.loadFor(_userId);
      _profilePhoto = data['profilePhoto']?.toString();
      _companyName = data['companyName']?.toString() ?? '';
      _companyFontStyle = data['companyFontStyle']?.toString() ?? 'Inter';
      _companyLogo = data['companyLogo']?.toString();
      _role = _parseRole(data['role']?.toString());
      _rawRoleName = data['rawRoleName']?.toString() ?? _enumToDisplay(_role);
      final rawProj = data['projectIds'];
      if (rawProj is List) {
        _projectIds = rawProj.map((e) => e.toString()).toList();
      } else {
        final legacyId = data['projectId']?.toString() ?? '';
        _projectIds = legacyId.isNotEmpty ? [legacyId] : [];
      }
      final rawPerms = data['permissions'];
      if (rawPerms is List) {
        _permissions = rawPerms.map((e) => e.toString()).toList();
      } else {
        _permissions = [];
      }
      final rawOversees = data['overseesRoles'];
      if (rawOversees is List) {
        _overseesRoles = rawOversees.map((e) => e.toString()).toList();
      } else {
        _overseesRoles = [];
      }
      _hasSkippedTour = data['hasSkippedTour'] == true;
      _hasCreatedProject = data['hasCreatedProject'] == true;
      _hasAddedEntry = data['hasAddedEntry'] == true;
      _hasViewedReports = data['hasViewedReports'] == true;
      _globalTourActive = data['globalTourActive'] == true;
      _appTourPrompted = data['appTourPrompted'] == true ||
          (_userId.isNotEmpty && (prefs.getBool(_tourPromptKey(_userId)) ?? false));
      if (data['visitedModules'] is List) {
        _visitedModules = (data['visitedModules'] as List).map((e) => e.toString()).toList();
      } else {
        _visitedModules = [];
      }
      if (data['passwordExpiry'] is Map) {
        _passwordExpiry = Map<String, dynamic>.from(data['passwordExpiry'] as Map);
      } else {
        _passwordExpiry = null;
      }
      _initialized = true;
      _instance.notifyListeners();
      debugPrint(
        '[UserSession] loadFromPrefs → '
        'role=$roleLabel (_raw=$_rawRoleName) company=$_companyName font=$_companyFontStyle projectIds=$_projectIds',
      );
    } catch (e) {
      debugPrint('[UserSession] loadFromPrefs error: $e');
      _initialized = true;
      _instance.notifyListeners();
    }
  }
  static Future<void> clear() async {
    _userId = '';
    _role = UserRole.mason;
    _rawRoleName = '';
    _companyName = '';
    _companyFontStyle = 'Inter';
    _companyLogo = null;
    _projectIds = [];
    _overseesRoles = [];
    _permissions = [];
    _profilePhoto = null;
    _hasSkippedTour = false;
    _hasCreatedProject = false;
    _hasAddedEntry = false;
    _hasViewedReports = false;
    _globalTourActive = false;
    _appTourPrompted = false;
    _visitedModules = [];
    _passwordExpiry = null;
    _initialized = false;
    final prefs = await SharedPreferences.getInstance();
    final cachedEmail = prefs.getString('cached_email');
    
    // Backup activeColumns preferences so they persist across logouts
    final allKeys = prefs.getKeys();
    final columnPrefs = <String, List<String>>{};
    for (final key in allKeys) {
      if (key.startsWith('activeColumns')) {
        final val = prefs.getStringList(key);
        if (val != null) columnPrefs[key] = val;
      }
    }
    final tourPrompted = <String>[
      for (final key in allKeys)
        if (key.startsWith('app_tour_prompted_') && prefs.getBool(key) == true) key,
    ];
    // Motion setting is per user and local-only: keep it for their next login.
    final motionPrefs = <String, String>{
      for (final key in allKeys)
        if (BtMotion.isPrefsKey(key) && prefs.getString(key) != null) key: prefs.getString(key)!,
    };
    // Unsynced offline entries belong to the user who made them (each item
    // carries its userId) — keep them so they sync on that user's next login.
    final offlineQueue = prefs.getString('offline_post_queue');

    await prefs.clear();

    for (final key in tourPrompted) {
      await prefs.setBool(key, true);
    }
    for (final e in motionPrefs.entries) {
      await prefs.setString(e.key, e.value);
    }
    BtMotion.instance.reset();
    if (offlineQueue != null && offlineQueue != '[]') {
      await prefs.setString('offline_post_queue', offlineQueue);
    }
    
    if (cachedEmail != null) {
      await prefs.setString('cached_email', cachedEmail);
    }
    
    // Restore column preferences
    for (final entry in columnPrefs.entries) {
      await prefs.setStringList(entry.key, entry.value);
    }
    _instance.notifyListeners();
    debugPrint('[UserSession] cleared');
  }
  static void set({
    required String userId,
    required UserRole role,
    List<String> projectIds = const [],
    List<String> overseesRoles = const [],
    String projectId = '',
    List<String> permissions = const [],
    String rawRoleName = '',
    String? profilePhoto,
    String companyName = '',
    String companyFontStyle = 'Inter',
    String? companyLogo,
  }) {
    _userId = userId;
    _role = role;
    _rawRoleName = rawRoleName.isNotEmpty ? rawRoleName : _enumToDisplay(role);
    _profilePhoto = profilePhoto;
    _companyName = companyName;
    _companyFontStyle = companyFontStyle;
    _companyLogo = companyLogo;
    final merged = List<String>.from(projectIds);
    if (projectId.isNotEmpty && !merged.contains(projectId)) {
      merged.insert(0, projectId);
    }
    _projectIds = merged;
    _overseesRoles = List<String>.from(overseesRoles);
    _permissions = List<String>.from(permissions);
    _hasSkippedTour = false;
    _hasCreatedProject = false;
    _hasAddedEntry = false;
    _hasViewedReports = false;
    _visitedModules = [];
    _initialized = true;
    _instance.notifyListeners();
  }
  static String _toDisplayName(String? roleStr) {
    if (roleStr == null || roleStr.trim().isEmpty) return 'Worker';
    final trimmed = roleStr.trim();
    switch (trimmed.toLowerCase()) {
      case 'admin':
        return 'Admin';
      case 'supervisor':
        return 'Supervisor';
      case 'mason':
        return 'Mason';
      case 'worker':
        return 'Worker';
      default:
        return trimmed[0].toUpperCase() + trimmed.substring(1);
    }
  }
  static String _enumToDisplay(UserRole role) {
    switch (role) {
      case UserRole.admin:
        return 'Admin';
      case UserRole.supervisor:
        return 'Supervisor';
      case UserRole.mason:
        return 'Mason';
    }
  }
  static UserRole _parseRole(String? roleStr) {
    switch (roleStr?.toLowerCase().trim()) {
      case 'admin':
        return UserRole.admin;
      case 'supervisor':
        return UserRole.supervisor;
      case 'mason':
      case 'worker':
        return UserRole.mason;
      default:
        debugPrint(
          '[UserSession] _parseRole: unknown role "$roleStr" '
          '→ defaulting to UserRole.mason',
        );
        return UserRole.mason;
    }
  }
  static Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _kSessionKey,
        json.encode({
          'id': _userId,
          'role': roleLabel,
          'rawRoleName': _rawRoleName,
          'companyName': _companyName,
          'companyFontStyle': _companyFontStyle,
          'companyLogo': _companyLogo,
          'projectIds': _projectIds,
          'projectId': projectId,
          'permissions': _permissions,
          'overseesRoles': _overseesRoles,
          'hasSkippedTour': _hasSkippedTour,
          'hasCreatedProject': _hasCreatedProject,
          'hasAddedEntry': _hasAddedEntry,
          'hasViewedReports': _hasViewedReports,
          'globalTourActive': _globalTourActive,
          'appTourPrompted': _appTourPrompted,
          'visitedModules': _visitedModules,
          'profilePhoto': _profilePhoto,
          if (_passwordExpiry != null) 'passwordExpiry': _passwordExpiry,
        }),
      );
    } catch (e) {
      debugPrint('[UserSession] _persist error: $e');
    }
  }
  static void simulateAdmin() => set(
    userId: 'sim_admin',
    role: UserRole.admin,
    projectIds: ['proj_001'],
    rawRoleName: 'Admin',
  );
  static void simulateSupervisor() => set(
    userId: 'sim_sup',
    role: UserRole.supervisor,
    projectIds: ['proj_001', 'proj_002'],
    rawRoleName: 'Supervisor',
    permissions: const [
      'view_assigned_project',
      'submit_daily_update',
      'upload_photos',
      'upload_videos',
      'submit_checklist',
      'report_issue',
      'report_delay',
      'approve_updates',
      'reject_updates',
      'add_supervisor_remarks',
      'view_progress_dashboard',
      'view_issue_tracker',
      'view_delay_tracker',
      'view_media_gallery',
      'view_reports',
      'view_projects',
      'add_entries',
      'approve_payments',
      'mark_paid',
    ],
  );
  static void simulateMason() => set(
    userId: 'sim_mason',
    role: UserRole.mason,
    projectIds: ['proj_001'],
    rawRoleName: 'Mason',
    permissions: const [
      'view_assigned_project',
      'submit_daily_update',
      'upload_photos',
      'upload_videos',
      'submit_checklist',
      'report_issue',
      'report_delay',
      'view_projects',
      'add_entries',
    ],
  );
  static void simulateContractor() => set(
    userId: 'sim_contractor',
    role: UserRole.mason,
    projectIds: ['proj_001'],
    rawRoleName: 'Contractor',
    permissions: const [
      'view_assigned_project',
      'submit_daily_update',
      'upload_photos',
    ],
  );
}

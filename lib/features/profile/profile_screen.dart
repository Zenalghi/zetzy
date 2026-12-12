import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:zetzy/core/constants/app_constants.dart';
import 'package:zetzy/core/routing/app_router.dart';
import 'package:zetzy/core/services/avatar_picker_service.dart';
import 'package:zetzy/core/theme/zetzy_theme.dart';
import 'package:zetzy/core/widgets/difficulty_badge.dart';
import 'package:zetzy/core/widgets/game_type_icon.dart';
import 'package:zetzy/core/widgets/in_game_settings_sheet.dart';
import 'package:zetzy/core/widgets/tactile_card.dart';
import 'package:zetzy/core/widgets/user_avatar.dart';
import 'package:zetzy/l10n/app_localizations.dart';
import 'package:zetzy/providers/app_providers.dart';

String _formatAuthError(Object error) {
  if (error is AuthException) return error.message;
  if (error is PostgrestException) return error.message;
  if (error is StorageException) return error.message;
  if (error is ArgumentError) return '${error.message}';
  if (error is StateError) return error.message;
  return error.toString();
}

InputDecoration _dialogInputDecoration({
  required String label,
  String? helperText,
  Widget? suffixIcon,
}) => InputDecoration(
  labelText: label,
  helperText: helperText,
  helperMaxLines: 2,
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
  suffixIcon: suffixIcon,
);

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _uploadingAvatar = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(_recoverLostAndroidAvatar);
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _recoverLostAndroidAvatar() async {
    try {
      final bytes = await ref
          .read(avatarPickerServiceProvider)
          .retrieveLostAndroidBytes();
      if (!mounted || bytes == null || ref.read(authProvider).isGuest) return;
      await _uploadAvatarBytes(bytes);
    } catch (e) {
      _showSnack(_formatAuthError(e));
    }
  }

  Future<void> _handleAvatarTap(AppLocalizations l10n) async {
    if (_uploadingAvatar) return;
    if (ref.read(authProvider).isGuest) {
      _showSnack(l10n.profileAvatarSignInRequired);
      return;
    }

    final picker = ref.read(avatarPickerServiceProvider);
    if (!picker.supportsCameraChoice) {
      await _pickAndUploadFromSource(AvatarPickSource.gallery, l10n);
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(l10n.profileAvatarSourceGallery),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                _pickAndUploadFromSource(AvatarPickSource.gallery, l10n);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(l10n.profileAvatarSourceCamera),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                _pickAndUploadFromSource(AvatarPickSource.camera, l10n);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickAndUploadFromSource(
    AvatarPickSource source,
    AppLocalizations l10n,
  ) async {
    try {
      final bytes = await ref
          .read(avatarPickerServiceProvider)
          .pickImageBytes(source: source);
      if (bytes == null || !mounted) return;
      await _uploadAvatarBytes(bytes, successMessage: l10n.profileAvatarUpdated);
    } catch (e) {
      _showSnack(_formatAuthError(e));
    }
  }

  Future<void> _uploadAvatarBytes(
    Uint8List bytes, {
    String? successMessage,
  }) async {
    setState(() => _uploadingAvatar = true);
    try {
      await ref.read(authProvider.notifier).uploadAvatar(bytes);
      if (successMessage != null) {
        _showSnack(successMessage);
      }
    } catch (e) {
      _showSnack(_formatAuthError(e));
    } finally {
      if (mounted) setState(() => _uploadingAvatar = false);
    }
  }

  void _showAuthSheet({required bool isRegister}) {
    showDialog<void>(
      context: context,
      builder: (_) => _AuthDialog(
        isRegister: isRegister,
        onOpenForgotPassword: _showForgotPasswordDialog,
      ),
    );
  }

  void _showForgotPasswordDialog() {
    showDialog<void>(
      context: context,
      builder: (_) => const _ForgotPasswordDialog(),
    );
  }

  void _showChangeUsernameDialog() {
    showDialog<void>(
      context: context,
      builder: (_) => _ChangeUsernameDialog(
        initialUsername: ref.read(authProvider).username,
      ),
    );
  }

  void _showChangePasswordDialog() {
    showDialog<void>(
      context: context,
      builder: (_) => const _ChangePasswordDialog(),
    );
  }

  void _showConfigureAccountDialog(AppLocalizations l10n) {
    final p = context.palette;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: p.border),
        ),
        title: Row(
          children: [
            Icon(Icons.manage_accounts_rounded, color: p.accent, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                l10n.profileConfigureAccount,
                style: TextStyle(
                  color: p.textPrimary,
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _showChangeUsernameDialog();
                },
                icon: const Icon(Icons.badge_outlined, size: 18),
                label: Text(l10n.profileChangeUsername),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _showChangePasswordDialog();
                },
                icon: const Icon(Icons.lock_reset_rounded, size: 18),
                label: Text(l10n.profileChangePassword),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: p.danger,
                  side: BorderSide(color: p.danger.withValues(alpha: 0.45)),
                ),
                onPressed: () {
                  Navigator.of(ctx).pop();
                  ref.read(authProvider.notifier).signOut();
                },
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: Text(l10n.profileSignOut),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l10n.cancel),
          ),
        ],
      ),
    );
  }

  Future<void> _showDataManagementDialog(
    AppLocalizations l10n, {
    required bool isGuest,
  }) async {
    final p = context.palette;
    var busy = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => PopScope(
          canPop: !busy,
          child: AlertDialog(
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 24,
            ),
            title: Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: p.danger, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n.profileDangerZone,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 17,
                      color: p.danger,
                    ),
                  ),
                ),
              ],
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l10n.profileDangerZoneDesc,
                    style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () async {
                            setDialogState(() => busy = true);
                            try {
                              await ref
                                  .read(authProvider.notifier)
                                  .resetAllStats();
                            } finally {
                              if (ctx.mounted) Navigator.of(ctx).pop();
                            }
                          },
                    icon: const Icon(Icons.restart_alt_rounded, size: 18),
                    label: Text(l10n.profileResetStats),
                  ),
                  if (!isGuest) ...[
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: p.danger,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: busy
                          ? null
                          : () async {
                              setDialogState(() => busy = true);
                              try {
                                await ref
                                    .read(authProvider.notifier)
                                    .deleteAccount();
                              } finally {
                                if (ctx.mounted) Navigator.of(ctx).pop();
                              }
                            },
                      icon: const Icon(Icons.delete_forever_rounded, size: 18),
                      label: Text(l10n.profileDeleteAccount),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.of(ctx).pop(),
                child: Text(l10n.close),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final l10n = AppLocalizations.of(context)!;
    final user = ref.watch(authProvider);
    final settings = ref.watch(settingsProvider);
    final settingsCtrl = ref.read(settingsProvider.notifier);
    final supa = ref.watch(supabaseServiceProvider);
    final hasAudio = ref.watch(audioServiceProvider).hasAudioAssets;
    final appVersionAsync = ref.watch(appVersionProvider);
    final pendingFeedbackCount = ref.watch(adminPendingFeedbackCountProvider);
    final showAdminFeedbackAlert = user.isAdmin && pendingFeedbackCount > 0;
    final localRecords = ref.watch(localRecordsProvider).value ?? const [];
    final badgeSummary = BadgeProgressSummary.fromData(
      user: user,
      records: localRecords,
    );
    final highestBadge = badgeSummary.highestConqueredTier;

    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                l10n.navProfile,
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 14),
              // Account Card
              TactileCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(32),
                          onTap: _uploadingAvatar
                              ? null
                              : () => _handleAvatarTap(l10n),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              UserAvatar(
                                avatarUrl: user.avatarUrl,
                                username: user.username,
                                radius: 28,
                                fontSize: 22,
                              ),
                              if (_uploadingAvatar)
                                Container(
                                  width: 56,
                                  height: 56,
                                  decoration: BoxDecoration(
                                    color: Colors.black54,
                                    shape: BoxShape.circle,
                                  ),
                                  padding: const EdgeInsets.all(16),
                                  child: const CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: Colors.white,
                                  ),
                                )
                              else if (!user.isGuest)
                                Positioned(
                                  right: 0,
                                  bottom: 0,
                                  child: Container(
                                    padding: const EdgeInsets.all(4),
                                    decoration: BoxDecoration(
                                      color: p.accent,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: p.surface,
                                        width: 1.5,
                                      ),
                                    ),
                                    child: Icon(
                                      Icons.camera_alt_rounded,
                                      size: 11,
                                      color: p.surface,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      user.isGuest
                                          ? l10n.profileGuest
                                          : '@${user.username}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(fontWeight: FontWeight.w800),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (user.isAdmin) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: p.accent.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: p.accent.withValues(
                                            alpha: 0.5,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        l10n.profileRoleAdminBadge,
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          color: p.accent,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              Text(
                                'Chess ELO: ${user.chessElo}',
                                style: ZetzyThemes.monoStyle(
                                  fontSize: 13,
                                  color: p.accent,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (highestBadge != null) ...[
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => showDifficultyBadgeInspectDialog(
                              context: context,
                              initialDifficulty: highestBadge,
                              summary: badgeSummary,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: DifficultyBadgeImage(
                                difficulty: highestBadge,
                                size: 44,
                                showGlow: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                        ],
                        if (!user.isGuest)
                          IconButton(
                            tooltip: l10n.profileUploadAvatar,
                            onPressed: _uploadingAvatar
                                ? null
                                : () => _handleAvatarTap(l10n),
                            icon: _uploadingAvatar
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.camera_alt_outlined),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (user.isGuest) ...[
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton(
                              onPressed: supa.isAvailable
                                  ? () => _showAuthSheet(isRegister: false)
                                  : null,
                              child: Text(l10n.profileSignIn),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: supa.isAvailable
                                  ? () => _showAuthSheet(isRegister: true)
                                  : null,
                              child: Text(l10n.profileRegister),
                            ),
                          ),
                        ],
                      ),
                      if (!supa.isAvailable) ...[
                        const SizedBox(height: 8),
                        Text(
                          l10n.settingsSupabaseLocalOnly,
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: () =>
                              Navigator.of(context).pushNamed(AppRouter.feedback),
                          icon: const Icon(Icons.feedback_outlined, size: 18),
                          label: Text(l10n.profileFeedbackButton),
                        ),
                      ),
                    ] else
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _showConfigureAccountDialog(l10n),
                              icon: const Icon(
                                Icons.manage_accounts_rounded,
                                size: 18,
                              ),
                              label: GameSettingsControls.segmentLabel(
                                l10n.profileConfigureAccount,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () async {
                                await Navigator.of(
                                  context,
                                ).pushNamed(AppRouter.feedback);
                                if (mounted) {
                                  ref
                                      .read(
                                        adminPendingFeedbackCountProvider
                                            .notifier,
                                      )
                                      .refresh();
                                }
                              },
                              icon: const Icon(
                                Icons.feedback_outlined,
                                size: 18,
                              ),
                              label: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: GameSettingsControls.segmentLabel(
                                      l10n.profileFeedbackButton,
                                    ),
                                  ),
                                  if (showAdminFeedbackAlert) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      key: const Key('admin_feedback_alert_icon'),
                                      width: 18,
                                      height: 18,
                                      decoration: BoxDecoration(
                                        color: p.danger,
                                        shape: BoxShape.circle,
                                      ),
                                      alignment: Alignment.center,
                                      child: const Icon(
                                        Icons.priority_high_rounded,
                                        size: 13,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    if (!user.isGuest) ...[
                      const Divider(height: 22),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        value: user.hasRecoveryCode,
                        title: Text(l10n.profileRecoveryToggle),
                        subtitle: Text(
                          l10n.profileRecoveryDesc,
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                        onChanged: (enabled) async {
                          if (!enabled) {
                            await ref
                                .read(authProvider.notifier)
                                .setRecoveryPhrase(null);
                            return;
                          }
                          final ctrl = TextEditingController();
                          final phrase = await showDialog<String>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: Text(l10n.profileRecoveryPhrase),
                              content: TextField(controller: ctrl),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  child: Text(l10n.cancel),
                                ),
                                FilledButton(
                                  onPressed: () =>
                                      Navigator.pop(ctx, ctrl.text.trim()),
                                  child: Text(l10n.save),
                                ),
                              ],
                            ),
                          );
                          if (phrase != null && phrase.isNotEmpty) {
                            await ref
                                .read(authProvider.notifier)
                                .setRecoveryPhrase(phrase);
                          }
                        },
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // Appearance & Language
              TactileCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.settingsAppearance,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      l10n.settingsTheme,
                      style: TextStyle(fontSize: 12, color: p.textSecondary),
                    ),
                    const SizedBox(height: 8),
                    GameSettingsControls.themePicker(
                      selected: settings.themeMode,
                      onSelected: settingsCtrl.setTheme,
                      l10n: l10n,
                      abyssalAlterEgo: settings.abyssalCyanAlterEgo,
                    ),
                    const SizedBox(height: 14),
                    GameSettingsControls.inlineSegmentedRow<String>(
                      label: l10n.settingsLanguage,
                      selected: settings.localeCode,
                      onSelected: settingsCtrl.setLocale,
                      options: const [
                        ('en', 'English'),
                        ('id', 'Indonesia'),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              DifficultyBadgeShowcaseCard(summary: badgeSummary),
              const SizedBox(height: 14),
              // Audio & Device Feedback
              TactileCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.settingsGameplay,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    ...GameSettingsControls.sharedAudioFeedback(
                      settings,
                      settingsCtrl,
                      p,
                      l10n,
                      hasAudio: hasAudio,
                      audioService: ref.watch(audioServiceProvider),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // Sudoku Settings Card
              _buildGameSettingsCard(
                game: GameType.sudoku,
                p: p,
                l10n: l10n,
                children: GameSettingsControls.sudoku(
                  settings,
                  settingsCtrl,
                  p,
                  l10n,
                ),
              ),
              const SizedBox(height: 14),
              // Chess Settings Card
              _buildGameSettingsCard(
                game: GameType.chess,
                p: p,
                l10n: l10n,
                children: GameSettingsControls.chess(
                  settings,
                  settingsCtrl,
                  p,
                  l10n,
                ),
              ),
              const SizedBox(height: 14),
              // Minesweeper Settings Card
              _buildGameSettingsCard(
                game: GameType.minesweeper,
                p: p,
                l10n: l10n,
                children: GameSettingsControls.minesweeper(
                  settings,
                  settingsCtrl,
                  p,
                  l10n,
                ),
              ),
              const SizedBox(height: 14),
              // Snake Settings Card
              _buildGameSettingsCard(
                game: GameType.snake,
                p: p,
                l10n: l10n,
                children: GameSettingsControls.snake(
                  settings,
                  settingsCtrl,
                  p,
                  l10n,
                ),
              ),
              const SizedBox(height: 14),
              // Practice Mode Card
              TactileCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: p.accentSecondary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.history_rounded,
                            size: 18,
                            color: p.accentSecondary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          l10n.settingsPracticeSection,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: settings.practiceRewindOnLoss,
                      onChanged: settingsCtrl.setPracticeRewindOnLoss,
                      title: Text(l10n.settingsPracticeRewind),
                      subtitle: Text(
                        l10n.settingsPracticeRewindDesc,
                        style: TextStyle(fontSize: 12, color: p.textSecondary),
                      ),
                    ),
                    if (settings.practiceRewindOnLoss) ...[
                      const SizedBox(height: 6),
                      Text(
                        l10n.settingsPracticeRewindSteps,
                        style: TextStyle(fontSize: 12, color: p.textSecondary),
                      ),
                      const SizedBox(height: 8),
                      SegmentedButton<int>(
                        expandedInsets: EdgeInsets.zero,
                        selected: {settings.practiceRewindSteps},
                        onSelectionChanged: (s) =>
                            settingsCtrl.setPracticeRewindSteps(s.first),
                        segments: [
                          for (final step in const [1, 2, 3])
                            ButtonSegment(
                              value: step,
                              label: GameSettingsControls.segmentLabel(
                                l10n.practiceRewindStepOption(step),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              // Cloud & Danger Zone
              TactileCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.settingsCloudStatus,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      supa.isAvailable
                          ? l10n.settingsSupabaseConfigured
                          : l10n.settingsSupabaseLocalOnly,
                      style: TextStyle(
                        color: supa.isAvailable ? p.success : p.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.danger,
                          side: BorderSide(
                            color: p.danger.withValues(alpha: 0.45),
                          ),
                        ),
                        onPressed: () => _showDataManagementDialog(
                          l10n,
                          isGuest: user.isGuest,
                        ),
                        icon: const Icon(
                          Icons.admin_panel_settings_outlined,
                          size: 18,
                        ),
                        label: Text(l10n.profileDangerZone),
                      ),
                    ),
                  ],
                ),
              ),
              appVersionAsync.whenOrNull(
                    data: (version) => version == null
                        ? null
                        : Padding(
                            padding: const EdgeInsets.only(top: 18, bottom: 8),
                            child: Center(
                              child: Text(
                                l10n.profileAppVersion(version),
                                style: ZetzyThemes.monoStyle(
                                  fontSize: 12,
                                  color: p.textSecondary.withValues(
                                    alpha: 0.72,
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ) ??
                  const SizedBox.shrink(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGameSettingsCard({
    required GameType game,
    required ZetzyPalette p,
    required AppLocalizations l10n,
    required List<Widget> children,
  }) {
    return TactileCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: p.accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: GameTypeIcon(game: game, size: 18, color: p.accent),
              ),
              const SizedBox(width: 10),
              Text(
                game.localizedTitle(l10n),
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }
}

class _DialogErrorBanner extends StatelessWidget {
  const _DialogErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final danger = context.palette.danger;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: danger.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: danger.withValues(alpha: 0.4)),
      ),
      child: Text(message, style: TextStyle(color: danger, fontSize: 12.5)),
    );
  }
}

class _AuthDialog extends ConsumerStatefulWidget {
  const _AuthDialog({
    required this.isRegister,
    required this.onOpenForgotPassword,
  });

  final bool isRegister;
  final VoidCallback onOpenForgotPassword;

  @override
  ConsumerState<_AuthDialog> createState() => _AuthDialogState();
}

class _AuthDialogState extends ConsumerState<_AuthDialog> {
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _recoveryCtrl = TextEditingController();

  String? _errorMsg;
  bool _loading = false;
  bool _obscurePass = true;

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    _recoveryCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit(AppLocalizations l10n) async {
    final u = _userCtrl.text.trim();
    final pw = _passCtrl.text;

    if (!ValidationRules.isValidUsername(u)) {
      setState(() => _errorMsg = l10n.invalidUsername);
      return;
    }
    if (!ValidationRules.isValidPassword(pw)) {
      setState(() => _errorMsg = l10n.invalidPassword);
      return;
    }

    setState(() {
      _loading = true;
      _errorMsg = null;
    });

    try {
      if (widget.isRegister) {
        await ref
            .read(authProvider.notifier)
            .register(
              username: u,
              password: pw,
              recoveryPhrase: _recoveryCtrl.text.trim(),
            );
      } else {
        await ref.read(authProvider.notifier).signIn(u, pw);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMsg = _formatAuthError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final p = context.palette;

    return PopScope(
      canPop: !_loading,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        title: Text(
          widget.isRegister ? l10n.profileRegister : l10n.profileSignIn,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.requiredHint,
                  style: TextStyle(fontSize: 12, color: p.textSecondary),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _userCtrl,
                  enabled: !_loading,
                  textInputAction: TextInputAction.next,
                  decoration: _dialogInputDecoration(
                    label: '${l10n.profileUsername} *',
                    helperText: l10n.invalidUsername,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _passCtrl,
                  enabled: !_loading,
                  obscureText: _obscurePass,
                  textInputAction: widget.isRegister
                      ? TextInputAction.next
                      : TextInputAction.done,
                  onSubmitted: widget.isRegister ? null : (_) => _submit(l10n),
                  decoration: _dialogInputDecoration(
                    label: '${l10n.profilePassword} *',
                    helperText: l10n.invalidPassword,
                    suffixIcon: IconButton(
                      onPressed: () =>
                          setState(() => _obscurePass = !_obscurePass),
                      icon: Icon(
                        _obscurePass
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                if (widget.isRegister) ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: _recoveryCtrl,
                    enabled: !_loading,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submit(l10n),
                    decoration: _dialogInputDecoration(
                      label:
                          '${l10n.profileRecoveryPhrase} (${l10n.optionalLabel})',
                      helperText: l10n.profileRecoveryDesc,
                    ),
                  ),
                ],
                if (_errorMsg != null) ...[
                  const SizedBox(height: 14),
                  _DialogErrorBanner(message: _errorMsg!),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (!widget.isRegister)
            TextButton(
              onPressed: _loading
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      widget.onOpenForgotPassword();
                    },
              child: Text(l10n.profileForgotPassword),
            ),
          TextButton(
            onPressed: _loading ? null : () => Navigator.of(context).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: _loading ? null : () => _submit(l10n),
            child: _loading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    widget.isRegister
                        ? l10n.profileRegister
                        : l10n.profileSignIn,
                  ),
          ),
        ],
      ),
    );
  }
}

class _ForgotPasswordDialog extends ConsumerStatefulWidget {
  const _ForgotPasswordDialog();

  @override
  ConsumerState<_ForgotPasswordDialog> createState() =>
      _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends ConsumerState<_ForgotPasswordDialog> {
  final _userCtrl = TextEditingController();
  final _phraseCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();

  String? _msg;
  bool _loading = false;

  @override
  void dispose() {
    _userCtrl.dispose();
    _phraseCtrl.dispose();
    _newPassCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return PopScope(
      canPop: !_loading,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        title: Text(
          l10n.profileForgotPassword,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.requiredHint,
                  style: TextStyle(
                    fontSize: 12,
                    color: context.palette.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _userCtrl,
                  enabled: !_loading,
                  decoration: _dialogInputDecoration(
                    label: '${l10n.profileUsername} *',
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _phraseCtrl,
                  enabled: !_loading,
                  decoration: _dialogInputDecoration(
                    label: '${l10n.profileRecoveryPhrase} *',
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _newPassCtrl,
                  enabled: !_loading,
                  obscureText: true,
                  decoration: _dialogInputDecoration(
                    label: '${l10n.profileNewPassword} *',
                    helperText: l10n.invalidPassword,
                  ),
                ),
                if (_msg != null) ...[
                  const SizedBox(height: 14),
                  _DialogErrorBanner(message: _msg!),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _loading ? null : () => Navigator.of(context).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: _loading
                ? null
                : () async {
                    if (!ValidationRules.isValidPassword(_newPassCtrl.text)) {
                      setState(() => _msg = l10n.invalidPassword);
                      return;
                    }
                    setState(() {
                      _loading = true;
                      _msg = null;
                    });
                    try {
                      final ok = await ref
                          .read(supabaseServiceProvider)
                          .resetPasswordWithRecovery(
                            username: _userCtrl.text.trim(),
                            recoveryPhrase: _phraseCtrl.text.trim(),
                            newPassword: _newPassCtrl.text,
                          );
                      if (!context.mounted) return;
                      if (ok) {
                        Navigator.of(context).pop();
                      } else {
                        setState(() {
                          _loading = false;
                          _msg = 'Invalid username or phrase';
                        });
                      }
                    } catch (e) {
                      if (!mounted) return;
                      setState(() {
                        _loading = false;
                        _msg = _formatAuthError(e);
                      });
                    }
                  },
            child: Text(l10n.confirm),
          ),
        ],
      ),
    );
  }
}

class _ChangeUsernameDialog extends ConsumerStatefulWidget {
  const _ChangeUsernameDialog({required this.initialUsername});

  final String initialUsername;

  @override
  ConsumerState<_ChangeUsernameDialog> createState() =>
      _ChangeUsernameDialogState();
}

class _ChangeUsernameDialogState extends ConsumerState<_ChangeUsernameDialog> {
  late final TextEditingController _ctrl;
  String? _err;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialUsername);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return PopScope(
      canPop: !_loading,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        title: Text(
          l10n.profileChangeUsername,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _ctrl,
                  enabled: !_loading,
                  decoration: _dialogInputDecoration(
                    label: '${l10n.profileUsername} *',
                    helperText: l10n.invalidUsername,
                  ),
                ),
                if (_err != null) ...[
                  const SizedBox(height: 14),
                  _DialogErrorBanner(message: _err!),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _loading ? null : () => Navigator.of(context).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: _loading
                ? null
                : () async {
                    final v = _ctrl.text.trim();
                    if (!ValidationRules.isValidUsername(v)) {
                      setState(() => _err = l10n.invalidUsername);
                      return;
                    }
                    setState(() {
                      _loading = true;
                      _err = null;
                    });
                    try {
                      await ref.read(authProvider.notifier).updateUsername(v);
                      if (context.mounted) Navigator.of(context).pop();
                    } catch (e) {
                      if (!mounted) return;
                      setState(() {
                        _loading = false;
                        _err = _formatAuthError(e);
                      });
                    }
                  },
            child: Text(l10n.save),
          ),
        ],
      ),
    );
  }
}

class _ChangePasswordDialog extends ConsumerStatefulWidget {
  const _ChangePasswordDialog();

  @override
  ConsumerState<_ChangePasswordDialog> createState() =>
      _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends ConsumerState<_ChangePasswordDialog> {
  final _oldCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  String? _err;
  bool _loading = false;

  @override
  void dispose() {
    _oldCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return PopScope(
      canPop: !_loading,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        title: Text(
          l10n.profileChangePassword,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _oldCtrl,
                  enabled: !_loading,
                  obscureText: true,
                  decoration: _dialogInputDecoration(
                    label: '${l10n.profileOldPassword} *',
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _newCtrl,
                  enabled: !_loading,
                  obscureText: true,
                  decoration: _dialogInputDecoration(
                    label: '${l10n.profileNewPassword} *',
                    helperText: l10n.invalidPassword,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _confirmCtrl,
                  enabled: !_loading,
                  obscureText: true,
                  decoration: _dialogInputDecoration(
                    label: '${l10n.profileConfirmPassword} *',
                  ),
                ),
                if (_err != null) ...[
                  const SizedBox(height: 14),
                  _DialogErrorBanner(message: _err!),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _loading ? null : () => Navigator.of(context).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: _loading
                ? null
                : () async {
                    if (_newCtrl.text != _confirmCtrl.text) {
                      setState(() => _err = 'Passwords do not match');
                      return;
                    }
                    if (!ValidationRules.isValidPassword(_newCtrl.text)) {
                      setState(() => _err = l10n.invalidPassword);
                      return;
                    }
                    setState(() {
                      _loading = true;
                      _err = null;
                    });
                    try {
                      await ref
                          .read(authProvider.notifier)
                          .changePassword(
                            oldPassword: _oldCtrl.text,
                            newPassword: _newCtrl.text,
                          );
                      if (context.mounted) Navigator.of(context).pop();
                    } catch (e) {
                      if (!mounted) return;
                      setState(() {
                        _loading = false;
                        _err = _formatAuthError(e);
                      });
                    }
                  },
            child: Text(l10n.save),
          ),
        ],
      ),
    );
  }
}

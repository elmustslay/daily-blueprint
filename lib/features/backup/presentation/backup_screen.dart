import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/app_restarter.dart';
import '../../../core/storage/backup_service.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool _busy = false;
  String? _busyLabel;
  bool _hasUndo = false;

  @override
  void initState() {
    super.initState();
    _refreshUndo();
  }

  Future<void> _refreshUndo() async {
    final has = await BackupService.hasUndoSnapshot();
    if (mounted) setState(() => _hasUndo = has);
  }

  Future<void> _run(String label, Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _busyLabel = label;
    });
    try {
      await action();
    } on BackupFormatException catch (e) {
      _showError(e.message);
    } catch (e) {
      _showError('Something went wrong: $e');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyLabel = null;
        });
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Export
  // ---------------------------------------------------------------------------

  Future<void> _exportFile(BuildContext buttonContext) async {
    final box = buttonContext.findRenderObject() as RenderBox?;
    await _run('Creating backup…', () async {
      final file = await BackupService.exportToFile();
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/json')],
        subject: 'El App backup',
        sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
      );
    });
  }

  Future<void> _exportClipboard() async {
    await _run('Copying backup…', () async {
      final json = await BackupService.exportToJsonString();
      await Clipboard.setData(ClipboardData(text: json));
      _snack('Backup copied (${_kb(json.length)}). Paste it on the other phone.');
    });
  }

  // ---------------------------------------------------------------------------
  // Import
  // ---------------------------------------------------------------------------

  Future<void> _importFile() async {
    final result = await FilePicker.platform.pickFiles(type: FileType.any, withData: false);
    final path = result?.files.single.path;
    if (path == null) return;
    String text = '';
    await _run('Reading backup…', () async {
      text = await File(path).readAsString();
    });
    if (text.isNotEmpty) await _confirmAndImport(text);
  }

  Future<void> _importClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (text.trim().isEmpty) {
      _showError('Clipboard is empty. Copy a backup on the other phone first.');
      return;
    }
    await _confirmAndImport(text);
  }

  Future<void> _confirmAndImport(String text) async {
    final Map<String, dynamic> snap;
    try {
      snap = BackupService.parse(text);
    } on BackupFormatException catch (e) {
      _showError(e.message);
      return;
    }
    final summary = BackupService.summarize(snap);
    final confirmed = await _showConfirm(summary);
    if (confirmed != true) return;

    bool ok = false;
    await _run('Restoring…', () async {
      await BackupService.importWithSafetyNet(snap);
      ok = true;
    });
    if (ok) await _finishAndRestart('Import complete', 'All data was replaced with the backup.');
  }

  Future<void> _undo() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).cardColor,
        title: const Text('Undo last import?', style: TextStyle(color: Colors.white)),
        content: const Text(
          'This restores your data to exactly how it was right before the last import.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Undo import', style: TextStyle(color: Colors.orangeAccent)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    bool ok = false;
    await _run('Restoring previous data…', () async {
      await BackupService.undoLastImport();
      ok = true;
    });
    if (ok) await _finishAndRestart('Import undone', 'Your previous data is back.');
  }

  Future<void> _finishAndRestart(String title, String body) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).cardColor,
        icon: const Icon(Icons.check_circle_rounded, color: Colors.greenAccent, size: 48),
        title: Text(title, style: const TextStyle(color: Colors.white)),
        content: Text('$body The app will now reload.', style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Reload app')),
        ],
      ),
    );
    if (mounted) AppRestarter.restart(context);
  }

  Future<bool?> _showConfirm(BackupSummary s) {
    final created = s.createdAt == null
        ? 'unknown date'
        : DateFormat('MMM d, yyyy · h:mm a').format(s.createdAt!);
    Widget row(IconData icon, String label, int count, Color color) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 10),
            Expanded(child: Text(label, style: const TextStyle(color: Colors.white70))),
            Text('$count', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ]),
        );

    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).cardColor,
        title: const Text('Replace all data?', style: TextStyle(color: Colors.white)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Backup from $created', style: const TextStyle(color: Colors.white54, fontSize: 13)),
            const SizedBox(height: 12),
            row(Icons.fitness_center_rounded, 'Gym sets', s.tableRowCounts['logs'] ?? 0, Colors.redAccent),
            row(Icons.monitor_weight_rounded, 'Weigh-ins', s.tableRowCounts['body_weight'] ?? 0, Colors.tealAccent),
            row(Icons.language_rounded, 'Tigrinya cards', s.srsCardCount, Colors.lightBlueAccent),
            row(Icons.book_rounded, 'Books tracked', s.bookProgressCount, Colors.purpleAccent),
            row(Icons.tune_rounded, 'Saved settings (total)', s.prefsCount, Colors.white54),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.redAccent.withValues(alpha: 0.1),
                border: Border.all(color: Colors.redAccent.withValues(alpha: 0.6)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                'Everything currently on this phone will be overwritten. You can undo this once from this screen.',
                style: TextStyle(color: Colors.white, fontSize: 13, height: 1.4),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Replace everything'),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  String _kb(int bytes) => bytes < 1024 ? '$bytes B' : '${(bytes / 1024).toStringAsFixed(0)} KB';

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _showError(String msg) {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).cardColor,
        icon: const Icon(Icons.error_outline_rounded, color: Colors.redAccent, size: 40),
        title: const Text('Nothing was changed', style: TextStyle(color: Colors.white)),
        content: Text(msg, style: const TextStyle(color: Colors.white70)),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Backup & Restore')),
      body: Stack(
        children: [
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Move everything (gym logs, weight, book plan, Tigrinya progress, daily plan, settings) to another phone.',
                style: TextStyle(color: Colors.white70, height: 1.4),
              ),
              const SizedBox(height: 20),
              _Section(
                title: 'Export',
                subtitle: 'On the OLD phone',
                color: Colors.greenAccent,
                icon: Icons.upload_rounded,
                children: [
                  Builder(
                    builder: (btnCtx) => _ActionTile(
                      id: 'backup_export_file',
                      icon: Icons.ios_share_rounded,
                      title: 'Export backup file',
                      subtitle: 'AirDrop it, or save it to Files / iCloud Drive',
                      onTap: _busy ? null : () => _exportFile(btnCtx),
                    ),
                  ),
                  _ActionTile(
                    id: 'backup_export_clipboard',
                    icon: Icons.copy_rounded,
                    title: 'Copy backup to clipboard',
                    subtitle: 'Universal Clipboard works if both phones use your Apple ID',
                    onTap: _busy ? null : _exportClipboard,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _Section(
                title: 'Import',
                subtitle: 'On the NEW phone. Replaces all data',
                color: Colors.orangeAccent,
                icon: Icons.download_rounded,
                children: [
                  _ActionTile(
                    id: 'backup_import_file',
                    icon: Icons.folder_open_rounded,
                    title: 'Import from file',
                    subtitle: 'Pick the .json backup (AirDrop saves to Files › Downloads)',
                    onTap: _busy ? null : _importFile,
                  ),
                  _ActionTile(
                    id: 'backup_import_clipboard',
                    icon: Icons.paste_rounded,
                    title: 'Paste from clipboard',
                    subtitle: 'Use a backup copied on the other phone',
                    onTap: _busy ? null : _importClipboard,
                  ),
                ],
              ),
              if (_hasUndo) ...[
                const SizedBox(height: 16),
                _Section(
                  title: 'Undo',
                  subtitle: 'Snapshot saved automatically before the last import',
                  color: Colors.redAccent,
                  icon: Icons.history_rounded,
                  children: [
                    _ActionTile(
                      id: 'backup_undo_import',
                      icon: Icons.undo_rounded,
                      title: 'Undo last import',
                      subtitle: 'Go back to the data from before the import',
                      onTap: _busy ? null : _undo,
                    ),
                  ],
                ),
              ],
            ],
          ),
          if (_busy)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black54,
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 16),
                    Text(_busyLabel ?? '', style: const TextStyle(color: Colors.white)),
                  ]),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final String subtitle;
  final Color color;
  final IconData icon;
  final List<Widget> children;

  const _Section({
    required this.title,
    required this.subtitle,
    required this.color,
    required this.icon,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), shape: BoxShape.circle),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                Text(subtitle, style: TextStyle(color: color, fontSize: 12)),
              ]),
            ),
          ]),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  final String id;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  const _ActionTile({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      key: ValueKey(id),
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle, style: const TextStyle(color: Colors.white54, fontSize: 12)),
      trailing: const Icon(Icons.chevron_right_rounded, color: Colors.white38),
      onTap: onTap,
    );
  }
}

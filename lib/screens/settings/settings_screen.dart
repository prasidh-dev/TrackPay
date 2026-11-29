import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'categories_screen.dart';
import 'accounts_screen.dart';
import '../../providers/settings_provider.dart';
import 'package:trackpay/services/backup_service.dart';
import 'package:trackpay/services/export_service.dart';
import 'package:trackpay/utils/app_snackbar.dart';
import 'package:open_filex/open_filex.dart';
import 'package:trackpay/providers/account_provider.dart';
import 'package:trackpay/providers/category_provider.dart';
import 'package:trackpay/providers/budget_provider.dart';
import 'package:trackpay/providers/transaction_provider.dart';
import 'dart:io';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:trackpay/services/import_service.dart';
import 'package:trackpay/services/sheet_sync.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:trackpay/services/quick_add_service.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text("Settings")),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Card(child: _SheetTile()),
          const SizedBox(height: 16),
          const Card(child: _ShakeTile()),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: const Text("User Name"),
                  subtitle: Text(settings.userName),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () => _editUserName(context, ref, settings.userName),
                ),
                const Divider(height: 0),
                ListTile(
                  leading: const Icon(Icons.dark_mode_outlined),
                  title: const Text("Theme"),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'system', label: Text('Auto')),
                        ButtonSegment(value: 'light', label: Text('Light')),
                        ButtonSegment(value: 'dark', label: Text('Dark')),
                      ],
                      selected: {settings.theme},
                      showSelectedIcon: false,
                      onSelectionChanged: (v) =>
                          ref.read(settingsProvider.notifier).updateTheme(v.first),
                    ),
                  ),
                ),
                const Divider(height: 0),
                ListTile(
                  leading: const Icon(Icons.currency_rupee_outlined),
                  title: const Text("Currency"),
                  subtitle: Text(settings.currency),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () => _changeCurrency(context, ref, settings.currency),
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.category_outlined),
                  title: const Text("Manage Categories"),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const CategoriesScreen(),
                      ),
                    );
                  },
                ),
                const Divider(height: 0),
                ListTile(
                  leading: const Icon(Icons.account_balance_wallet_outlined),
                  title: const Text("Manage Accounts"),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const AccountsScreen()),
                    );
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 16),

          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.file_download_done_outlined),
                  title: const Text("Import entries"),
                  subtitle: const Text("From a TrackPay import file (.json)"),
                  onTap: () => _importEntries(context, ref),
                ),
                const Divider(height: 0),
                ListTile(
                  leading: const Icon(Icons.cloud_download_outlined),
                  title: const Text("Export CSV (Backup)"),
                  onTap: () => _exportCsv(context),
                ),
                const Divider(height: 0),
                ListTile(
                  leading: const Icon(Icons.cloud_upload_outlined),
                  title: const Text("Import CSV (Restore)"),
                  onTap: () => _importCsv(context, ref),
                ),
                const Divider(height: 0),
                ListTile(
                  leading: const Icon(Icons.file_present_outlined),
                  title: const Text("Export Excel to Downloads"),
                  onTap: () => _exportExcel(context),
                ),
                const Divider(height: 0),
                ListTile(
                  leading: const Icon(Icons.picture_as_pdf_outlined),
                  title: const Text("Export PDF to Downloads"),
                  onTap: () => _exportPdf(context),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _importEntries(BuildContext context, WidgetRef ref) async {
    try {
      final path = await FlutterFileDialog.pickFile(
        params: const OpenFileDialogParams(fileExtensionsFilter: ['json'], copyFileToCacheDir: true),
      );
      if (path == null) return;
      final msg = await ImportService.importFile(path, ref);
      if (context.mounted) AppSnackbar.show(context, message: msg);
    } catch (e) {
      if (context.mounted) AppSnackbar.show(context, message: 'Could not import that file', isError: true);
    }
  }

  void _editUserName(BuildContext context, WidgetRef ref, String currentName) {
    final controller = TextEditingController(text: currentName);

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text("Edit User Name"),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: "User Name"),
        ),
        actions: [
          TextButton(
            onPressed: () {
              final name = controller.text.trim();
              if (name.isEmpty) return;
              ref.read(settingsProvider.notifier).updateUserName(name);
              Navigator.pop(context);
            },
            child: const Text("Save"),
          ),
        ],
      ),
    );
  }

  void _changeCurrency(BuildContext context, WidgetRef ref, String current) {
    const currencies = ['INR', 'USD', 'EUR', 'GBP'];
    String selected = (current.isNotEmpty ? current.toUpperCase() : 'INR');
    if (!currencies.contains(selected)) selected = 'INR';

    String symbolFor(String code) {
      switch (code.toUpperCase()) {
        case 'INR':
          return '₹';
        case 'USD':
          return '\$';
        case 'EUR':
          return '€';
        case 'GBP':
          return '£';
        default:
          return code;
      }
    }

    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text("Change Currency"),
        content: DropdownButtonFormField<String>(
          initialValue: selected,
          items: currencies
              .map(
                (c) => DropdownMenuItem(
                  value: c,
                  child: Text('$c  ${symbolFor(c)}'),
                ),
              )
              .toList(),
          onChanged: (val) {
            if (val != null) selected = val;
          },
        ),
        actions: [
          TextButton(
            onPressed: () {
              ref.read(settingsProvider.notifier).updateCurrency(selected);
              Navigator.pop(context);
            },
            child: const Text("Save"),
          ),
        ],
      ),
    );
  }

  Future<void> _exportCsv(BuildContext context) async {
    try {
      final path = await BackupService.exportAllToCsv();
      AppSnackbar.show(context, message: 'Backup created at $path');
    } catch (e) {
      AppSnackbar.show(context, message: 'Export failed', isError: true);
    }
  }

  Future<void> _importCsv(BuildContext context, WidgetRef ref) async {
    try {
      final backups = await BackupService.listBackups();
      if (backups.isEmpty) {
        AppSnackbar.show(context, message: 'No backups found', isError: true);
        return;
      }
      Directory? selected;
      await showDialog(
        context: context,
        builder: (_) {
          return AlertDialog(
            title: const Text('Select Backup'),
            content: SizedBox(
              width: double.maxFinite,
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: backups.length,
                itemBuilder: (ctx, i) {
                  final b = backups[i];
                  return ListTile(
                    title: Text(b.path.split(Platform.pathSeparator).last),
                    onTap: () {
                      selected = b;
                      Navigator.pop(ctx);
                    },
                  );
                },
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ],
          );
        },
      );
      if (selected == null) return;
      await BackupService.importAllFromCsv(
        sourceDir: selected,
        clearExisting: true,
      );
      ref.read(accountNotifierProvider.notifier).loadAccounts();
      ref.read(categoryNotifierProvider.notifier).loadCategories();
      ref.read(budgetNotifierProvider.notifier).loadBudgets();
      ref.read(transactionProvider.notifier).loadTransactions();
      AppSnackbar.show(context, message: 'Data restored');
    } catch (e) {
      AppSnackbar.show(context, message: 'Import failed', isError: true);
    }
  }

  Future<void> _exportExcel(BuildContext context) async {
    try {
      final path = await ExportService.exportExcelToStorage();
      await showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Excel Exported'),
          content: Text(path),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                OpenFilex.open(path);
              },
              child: const Text('Open'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      AppSnackbar.show(context, message: 'Excel export failed', isError: true);
    }
  }

  Future<void> _exportPdf(BuildContext context) async {
    try {
      final path = await ExportService.exportPdfToStorage();
      await showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('PDF Exported'),
          content: Text(path),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                OpenFilex.open(path);
              },
              child: const Text('Open'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      AppSnackbar.show(context, message: 'PDF export failed', isError: true);
    }
  }
}


/// "Shake to add": shake the phone in any app and a small add box opens.
class _ShakeTile extends StatefulWidget {
  const _ShakeTile();
  @override
  State<_ShakeTile> createState() => _ShakeTileState();
}

class _ShakeTileState extends State<_ShakeTile> with WidgetsBindingObserver {
  bool on = false;
  bool waitingForPermission = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    QuickAddService.isOn().then((v) => mounted ? setState(() => on = v) : null).catchError((_) {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // back from the "Display over other apps" screen: finish turning it on
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) async {
    if (s != AppLifecycleState.resumed || !waitingForPermission) return;
    waitingForPermission = false;
    if (await QuickAddService.canOverlay()) {
      await _turnOn();
    } else if (mounted) {
      AppSnackbar.show(context, message: 'Allow "Display over other apps" to use shake to add', isError: true);
    }
  }

  Future<void> _turnOn() async {
    await Permission.notification.request();
    await QuickAddService.setOn(true);
    if (mounted) setState(() => on = true);
    if (mounted) AppSnackbar.show(context, message: 'Shake your phone in any app to add');
  }

  Future<void> _toggle(bool v) async {
    if (!v) {
      await QuickAddService.setOn(false);
      setState(() => on = false);
      return;
    }
    if (await QuickAddService.canOverlay()) return _turnOn();
    if (!mounted) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('One permission'),
        content: const Text('To open the add box over other apps, TrackPay needs "Display over other apps". Turn it on in the next screen, then come back.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Not now')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Open settings')),
        ],
      ),
    );
    if (go == true) {
      waitingForPermission = true;
      await QuickAddService.openOverlaySettings();
    }
  }

  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
        secondary: const Icon(Icons.vibration),
        title: const Text('Shake to add'),
        subtitle: const Text('Shake your phone in any app to quickly add an expense'),
        value: on,
        onChanged: _toggle,
      );
}


/// Google Sheet backup: connect once, then it keeps itself in step.
class _SheetTile extends ConsumerWidget {
  const _SheetTile();

  String _ago(DateTime? t) {
    if (t == null) return 'not synced yet';
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'synced just now';
    if (d.inHours < 1) return 'synced ${d.inMinutes} min ago';
    if (d.inDays < 1) return 'synced ${d.inHours} h ago';
    return 'synced ${d.inDays} days ago';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = SheetSync.instance;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final cs = Theme.of(context).colorScheme;
        if (!sync.connected) {
          return ListTile(
            leading: const Icon(Icons.table_chart_outlined),
            title: Text(sync.sheetId.isEmpty ? 'Back up to Google Sheet' : 'Google Sheet: sign in again'),
            subtitle: const Text('Keep a copy in your Google Drive. Edits there come back to the app.'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () async {
              final name = ref.read(settingsProvider).userName;
              final err = await sync.connect(title: name.isEmpty || name == 'User' ? 'TrackPay' : 'TrackPay – $name');
              if (err != null && context.mounted) AppSnackbar.show(context, message: err, isError: true);
            },
          );
        }
        return ListTile(
          leading: Icon(Icons.table_chart_rounded, color: sync.error == null ? cs.primary : cs.error),
          title: const Text('Google Sheet'),
          subtitle: Text(
            sync.error ?? '${_ago(sync.lastSync)} · ${sync.user?.email ?? ''}',
            style: TextStyle(color: sync.error == null ? null : cs.error),
          ),
          trailing: sync.busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
              : IconButton(tooltip: 'Sync now', icon: const Icon(Icons.sync_rounded), onPressed: () => sync.sync(prompt: true)),
          onTap: () => showModalBottomSheet(
            context: context,
            builder: (ctx) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ListTile(
                  leading: const Icon(Icons.open_in_new_rounded),
                  title: const Text('Open the sheet'),
                  onTap: () {
                    Navigator.pop(ctx);
                    QuickAddService.openUrl(sync.sheetUrl);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.link_rounded),
                  title: const Text('Copy sheet link'),
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: sync.sheetUrl));
                    Navigator.pop(ctx);
                    AppSnackbar.show(context, message: 'Link copied');
                  },
                ),
                ListTile(
                  leading: Icon(Icons.link_off_rounded, color: cs.error),
                  title: const Text('Stop syncing'),
                  subtitle: const Text('The sheet stays in your Drive. The app keeps its data.'),
                  onTap: () {
                    Navigator.pop(ctx);
                    sync.disconnect();
                  },
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:local_auth/local_auth.dart';

import 'app_state.dart';
import 'models.dart';
import 'screens.dart';
import 'services.dart';

// ---------------------------------------------------------------------- editor

class _BlockEdit {
  _BlockEdit(this.block)
    : controller = block.isImage
          ? null
          : TextEditingController(text: block.text);
  final Block block;
  final TextEditingController? controller;
}

class Editor extends StatefulWidget {
  const Editor({super.key, required this.state, this.existing});
  final AppState state;
  final Entry? existing;
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  late final Entry entry;
  late final TextEditingController titleCtrl;
  late final TextEditingController tagsCtrl;
  late List<_BlockEdit> blocks;

  @override
  void initState() {
    super.initState();
    entry =
        widget.existing?.copy() ??
        Entry(
          id: newId(),
          title: '',
          date: DateTime.now(),
          blocks: [Block.text('')],
        );
    titleCtrl = TextEditingController(text: entry.title);
    tagsCtrl = TextEditingController(text: entry.tags.join(', '));
    blocks = entry.blocks.map(_BlockEdit.new).toList();
    if (blocks.isEmpty) blocks = [_BlockEdit(Block.text(''))];
  }

  @override
  void dispose() {
    titleCtrl.dispose();
    tagsCtrl.dispose();
    for (final b in blocks) {
      b.controller?.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDateTime() async {
    final date = await showDatePicker(
      context: context,
      initialDate: entry.date,
      firstDate: DateTime(1990),
      lastDate: DateTime(2100),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(entry.date),
    );
    setState(() {
      entry.date = DateTime(
        date.year,
        date.month,
        date.day,
        time?.hour ?? entry.date.hour,
        time?.minute ?? entry.date.minute,
      );
    });
  }

  Future<void> _addPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    final picked = await LockGuard.run(
      () => ImagePicker().pickImage(source: source, imageQuality: 88),
    );
    if (picked == null) return;
    final rel = await copyImageIntoEntry(entry.id, picked.path);
    setState(() {
      blocks.add(_BlockEdit(Block.image(rel)));
      blocks.add(_BlockEdit(Block.text('')));
    });
  }

  void _move(int i, int delta) {
    final j = i + delta;
    if (j < 0 || j >= blocks.length) return;
    setState(() {
      final item = blocks.removeAt(i);
      blocks.insert(j, item);
    });
  }

  Future<void> _save() async {
    for (final b in blocks) {
      if (!b.block.isImage) b.block.text = b.controller!.text;
    }
    entry.blocks = blocks
        .map((b) => b.block)
        .where((b) => b.isImage || b.text.trim().isNotEmpty)
        .toList();
    if (entry.blocks.isEmpty) entry.blocks = [Block.text('')];
    entry.title = titleCtrl.text.trim();
    if (entry.title.isEmpty) {
      final firstText = entry.plainText.trim();
      entry.title = firstText.isEmpty
          ? fmtDate(entry.date)
          : (firstText.length > 60
                ? '${firstText.substring(0, 60)}…'
                : firstText.split('\n').first);
    }
    entry.tags = tagsCtrl.text
        .split(',')
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    await widget.state.save(entry);
    if (mounted) {
      Navigator.pop(context);
      snack(context, 'Saved');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.existing == null ? 'New entry' : 'Edit entry'),
        actions: [
          IconButton(
            icon: Icon(
              entry.favourite ? Icons.favorite : Icons.favorite_border,
            ),
            tooltip: 'Favourite',
            onPressed: () => setState(() => entry.favourite = !entry.favourite),
          ),
          IconButton(
            icon: Icon(entry.pinned ? Icons.push_pin : Icons.push_pin_outlined),
            tooltip: 'Pin',
            onPressed: () => setState(() => entry.pinned = !entry.pinned),
          ),
          TextButton(onPressed: _save, child: const Text('Save')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          TextField(
            controller: titleCtrl,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontFamily: 'serif',
              fontWeight: FontWeight.w600,
            ),
            decoration: const InputDecoration(
              hintText: 'Title',
              border: InputBorder.none,
            ),
          ),
          Row(
            children: [
              TextButton.icon(
                icon: const Icon(Icons.calendar_month, size: 18),
                label: Text(fmtDateTime(entry.date)),
                onPressed: _pickDateTime,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            children: [
              ChoiceChip(
                label: const Text('No mood'),
                selected: entry.mood.isEmpty,
                onSelected: (_) => setState(() => entry.mood = ''),
              ),
              for (final m in moods)
                ChoiceChip(
                  label: Text(m, style: const TextStyle(fontSize: 17)),
                  selected: entry.mood == m,
                  onSelected: (_) => setState(() => entry.mood = m),
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: tagsCtrl,
            decoration: const InputDecoration(
              labelText: 'Tags (comma separated)',
              hintText: 'travel, family, work',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < blocks.length; i++) _blockEditor(i),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.text_fields),
                  label: const Text('Add text'),
                  onPressed: () =>
                      setState(() => blocks.add(_BlockEdit(Block.text('')))),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.add_a_photo),
                  label: const Text('Add photo'),
                  onPressed: _addPhoto,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Photos are blocks too — use the up/down arrows to place a photo '
            'exactly between two paragraphs.',
            style: TextStyle(fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _blockEditor(int i) {
    final item = blocks[i];
    final block = item.block;
    final toolbar = Row(
      children: [
        if (!block.isImage) ...[
          DropdownButton<String>(
            value: block.style,
            items: const [
              DropdownMenuItem(value: 'normal', child: Text('Text')),
              DropdownMenuItem(value: 'heading', child: Text('Heading')),
              DropdownMenuItem(value: 'quote', child: Text('Quote')),
            ],
            onChanged: (v) => setState(() => block.style = v ?? 'normal'),
          ),
          IconButton(
            icon: const Icon(Icons.format_bold, size: 20),
            color: block.bold ? Theme.of(context).colorScheme.primary : null,
            onPressed: () => setState(() => block.bold = !block.bold),
          ),
          IconButton(
            icon: const Icon(Icons.format_italic, size: 20),
            color: block.italic ? Theme.of(context).colorScheme.primary : null,
            onPressed: () => setState(() => block.italic = !block.italic),
          ),
        ] else
          const Padding(
            padding: EdgeInsets.only(left: 4),
            child: Text('Photo', style: TextStyle(fontWeight: FontWeight.w600)),
          ),
        const Spacer(),
        IconButton(
          icon: const Icon(Icons.arrow_upward, size: 19),
          tooltip: 'Move up',
          onPressed: () => _move(i, -1),
        ),
        IconButton(
          icon: const Icon(Icons.arrow_downward, size: 19),
          tooltip: 'Move down',
          onPressed: () => _move(i, 1),
        ),
        IconButton(
          icon: const Icon(Icons.delete_outline, size: 19),
          tooltip: 'Delete block',
          onPressed: () => setState(() {
            blocks.removeAt(i).controller?.dispose();
            if (blocks.isEmpty) blocks.add(_BlockEdit(Block.text('')));
          }),
        ),
      ],
    );

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            toolbar,
            if (block.isImage)
              AttachmentImage(block.imagePath)
            else
              TextField(
                controller: item.controller,
                maxLines: null,
                minLines: 3,
                style: TextStyle(
                  fontSize: block.style == 'heading' ? 20 : 16,
                  height: 1.5,
                  fontWeight: block.bold || block.style == 'heading'
                      ? FontWeight.bold
                      : FontWeight.normal,
                  fontStyle: block.italic || block.style == 'quote'
                      ? FontStyle.italic
                      : FontStyle.normal,
                ),
                decoration: const InputDecoration(
                  hintText: 'Write…',
                  border: InputBorder.none,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// -------------------------------------------------------------------- settings

class SettingsTab extends StatefulWidget {
  const SettingsTab({super.key, required this.state});
  final AppState state;
  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  bool busy = false;
  String? lastBackup;

  @override
  void initState() {
    super.initState();
    _loadBackupInfo();
  }

  Future<void> _loadBackupInfo() async {
    final last = await Settings.lastBackup();
    lastBackup = last == null ? null : fmtDateTime(DateTime.parse(last));
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<void> Function() fn) async {
    setState(() => busy = true);
    try {
      await fn();
    } catch (e) {
      // Only our own friendly string messages are shown; raw exceptions
      // (file picker, ZIP parsing, …) never reach the user.
      final message = e is String
          ? e
          : 'Something went wrong. Please try again.';
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('Something went wrong'),
            content: SingleChildScrollView(child: Text(message)),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
      await _loadBackupInfo();
    }
  }

  List<Entry> get _exportable =>
      widget.state.entries.where((e) => !e.archived).toList();

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: [
        if (busy) const LinearProgressIndicator(),
        _heading('Appearance'),
        RadioGroup<String>(
          groupValue: state.themeName,
          onChanged: (v) => state.setTheme(v ?? 'light'),
          child: Column(
            children: [
              for (final (value, label, sub) in [
                ('light', 'Warm paper', 'Light theme'),
                ('dark', 'Dark', 'Easy at night'),
                ('sepia', 'Eye comfort', 'Soft sepia for long writing'),
              ])
                RadioListTile<String>(
                  value: value,
                  title: Text(label),
                  subtitle: Text(sub),
                ),
            ],
          ),
        ),
        _heading('Lock'),
        SwitchListTile(
          title: const Text('Fingerprint / face unlock'),
          subtitle: const Text('PIN still works as fallback'),
          value: state.biometric,
          onChanged: (v) => _run(() async {
            if (v) {
              final auth = LocalAuthentication();
              final supported = await auth.isDeviceSupported();
              final canCheck = await auth.canCheckBiometrics;
              if (!supported || !canCheck) {
                throw 'No fingerprint/face is set up on this phone.';
              }
              final ok = await LockGuard.run(
                () => auth.authenticate(
                  localizedReason: 'Confirm to enable biometric unlock',
                  biometricOnly: true,
                  persistAcrossBackgrounding: true,
                ),
              );
              if (!ok) throw 'Biometric check was not completed.';
            }
            await state.setBiometric(v);
          }),
        ),
        ListTile(
          leading: const Icon(Icons.pin),
          title: const Text('Change PIN'),
          onTap: () => _changePin(context),
        ),
        _heading('Export'),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Exports are readable files — anyone who gets one can read it.',
          ),
        ),
        ListTile(
          leading: const Icon(Icons.description),
          title: const Text('Export all as TXT'),
          onTap: () => _run(() async {
            if (!await confirmExportWarning(context) || !context.mounted) {
              return;
            }
            await shareBytes(
              context,
              'private-diary.txt',
              utf8.encode(entriesToTxt(_exportable)),
              'text/plain',
            );
          }),
        ),
        ListTile(
          leading: const Icon(Icons.picture_as_pdf),
          title: const Text('Export diary book PDF'),
          subtitle: const Text('A4, photos between paragraphs, page numbers'),
          onTap: () => _run(() async {
            if (!await confirmExportWarning(context)) return;
            final pdf = await buildPdfBytes(_exportable);
            if (!context.mounted) return;
            await shareBytes(
              context,
              'private-diary.pdf',
              pdf,
              'application/pdf',
            );
          }),
        ),
        _heading('Import / restore'),
        ListTile(
          leading: const Icon(Icons.upload_file),
          title: const Text('Import backup ZIP or TXT'),
          subtitle: const Text(
            'Pick a backup ZIP from Google Drive or Files, or an old-app '
            'TXT export. You see a preview before anything is saved.',
          ),
          onTap: () => _run(() => importFromFile(context, state)),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'PDF import from the old app is not in v1 yet — it needs one '
            'dummy sample export to build against. TXT import works now; '
            'note a TXT export contains no photos.',
            style: TextStyle(fontSize: 13),
          ),
        ),
        _heading('Backup to Drive / Files'),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'No Google sign-in needed. Save the backup ZIP into your own '
            'Drive folder; on a new phone, install the app and import '
            'that ZIP from Drive.\n\n'
            'The backup ZIP is a readable file — anyone who gets it can '
            'read your diary. Keep it in a private Drive folder and '
            'don\'t share its link.',
          ),
        ),
        ListTile(
          leading: const Icon(Icons.cloud_upload),
          title: const Text('Save backup to Drive / Files'),
          subtitle: Text(
            lastBackup == null
                ? 'Entries + photos in one ZIP; pick your Drive folder '
                      'or Downloads'
                : 'Last backup saved: $lastBackup',
          ),
          onTap: () => _run(() async {
            if (!await confirmExportWarning(context)) return;
            final zip = await buildBackupZipBytes(state.entries);
            final fileName = backupZipFileName();
            final uri = await LockGuard.run(
              () => FilePicker.saveFile(
                fileName: fileName,
                bytes: Uint8List.fromList(zip),
                mimeType: 'application/zip',
                dialogTitle: 'Save backup ZIP',
              ),
            );
            if (uri == null) {
              // User cancelled the picker — not an error.
              if (context.mounted) {
                snack(context, 'Save cancelled — no backup written');
              }
              return;
            }
            await Settings.setLastBackup(DateTime.now());
            if (context.mounted) {
              snack(context, 'Backup saved: ${_savedFileName(uri, fileName)}');
            }
          }),
        ),
        ListTile(
          leading: const Icon(Icons.share),
          title: const Text('Share backup ZIP'),
          subtitle: const Text('Send it to Drive, WhatsApp or email yourself'),
          onTap: () => _run(() async {
            if (!await confirmExportWarning(context)) return;
            final zip = await buildBackupZipBytes(state.entries);
            if (!context.mounted) return;
            await shareBytes(
              context,
              backupZipFileName(),
              zip,
              'application/zip',
            );
            await Settings.setLastBackup(DateTime.now());
          }),
        ),
        _heading('Data'),
        ListTile(
          leading: const Icon(Icons.delete_outline),
          title: Text('Trash (${state.trashEntries.length})'),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => TrashScreen(state: state)),
          ),
        ),
        const AboutListTile(
          icon: Icon(Icons.book),
          applicationName: 'Private Diary',
          applicationVersion: '1.1.0',
          aboutBoxChildren: [
            Text(
              'No ads. No analytics. No sign-in, and the app has no '
              'internet permission — it makes zero network calls. Your '
              'diary stays on this phone; back it up by saving the '
              'backup ZIP to your own Drive folder or Files. Separate '
              'private diaries: each person installs the app, sets their '
              'own PIN, and keeps their own backup ZIP.',
            ),
          ],
        ),
      ],
    );
  }

  /// Best-effort display name from a Storage Access Framework URI,
  /// falling back to the name we suggested in the save dialog.
  String _savedFileName(Uri uri, String fallback) {
    final decoded = Uri.decodeComponent(uri.toString());
    final tail = decoded.split('/').last.trim();
    return tail.toLowerCase().endsWith('.zip') && tail.length > 4
        ? tail
        : fallback;
  }

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 22, 16, 6),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );

  Future<void> _changePin(BuildContext context) async {
    final current = TextEditingController();
    final next = TextEditingController();
    final confirm = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Change PIN'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: current,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Current PIN'),
            ),
            TextField(
              controller: next,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'New PIN (4–6 digits)',
              ),
            ),
            TextField(
              controller: confirm,
              obscureText: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Confirm new PIN'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Change'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    if (!await Settings.checkPin(current.text.trim())) {
      if (context.mounted) snack(context, 'Current PIN is wrong');
      return;
    }
    final pin = next.text.trim();
    if (!RegExp(r'^\d{4,6}$').hasMatch(pin) || pin != confirm.text.trim()) {
      if (context.mounted) {
        snack(context, 'New PIN must be 4–6 digits and match confirmation');
      }
      return;
    }
    await Settings.setPin(pin);
    if (context.mounted) snack(context, 'PIN changed');
  }
}

// ---------------------------------------------------------------------- import

Future<void> importFromFile(BuildContext context, AppState state) async {
  final file = await LockGuard.run(
    () => FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['txt', 'zip'],
    ),
  );
  if (file == null) return;
  final bytes = await file.readAsBytes();
  if (!context.mounted) return;

  if (file.extension?.toLowerCase() == 'zip') {
    await previewAndImportZip(context, state, bytes);
    return;
  }
  // TXT: old-app export or our own.
  final text = utf8.decode(bytes, allowMalformed: true);
  final parsed = parseTxtImport(text);
  if (parsed.isEmpty) {
    throw 'No entries could be found in that TXT file.';
  }
  final preview = previewImport(parsed, state.entries);
  final range = preview.entries.isEmpty
      ? '—'
      : '${fmtDate(preview.from!)} to ${fmtDate(preview.to!)}';
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Import preview'),
      content: SingleChildScrollView(
        child: Text(
          '${preview.entries.length} new entries ($range)\n'
          '${preview.duplicates} duplicates will be skipped.\n\n'
          '${preview.entries.take(12).map((e) => '• ${fmtDate(e.date)} — ${e.title}').join('\n')}'
          '${preview.entries.length > 12 ? '\n…' : ''}\n\n'
          'Nothing is saved until you tap Import.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Import'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  final written = await state.mergeIn(preview.entries);
  if (context.mounted) snack(context, 'Imported $written entries');
}

Future<void> previewAndImportZip(
  BuildContext context,
  AppState state,
  List<int> bytes,
) async {
  final (List<Entry> incoming, Map<String, List<int>> attachments) decoded;
  try {
    decoded = decodeBackupZip(bytes);
  } catch (_) {
    throw 'That file is not a Private Diary backup ZIP. '
        'Pick the ZIP you saved from Settings → Save backup, '
        'or import a TXT export instead.';
  }
  final (incoming, attachments) = decoded;
  final existing = {
    for (final e in [...state.entries, ...state.trashEntries]) e.id: e,
  };
  var fresh = 0, updates = 0, skipped = 0;
  for (final e in incoming) {
    final old = existing[e.id];
    if (old == null) {
      fresh++;
    } else if (e.updatedAt.isAfter(old.updatedAt)) {
      updates++;
    } else {
      skipped++;
    }
  }
  if (!context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Restore preview'),
      content: Text(
        '${incoming.length} entries in backup\n'
        '$fresh new, $updates newer versions, $skipped already up to date.\n'
        '${attachments.length} photo files.\n\n'
        'Merging never deletes entries that are only on this phone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Restore'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  await restoreAttachmentFiles(attachments);
  final written = await state.mergeIn(incoming);
  if (context.mounted) snack(context, 'Restored $written entries');
}

// ----------------------------------------------------------------------- trash

class TrashScreen extends StatelessWidget {
  const TrashScreen({super.key, required this.state});
  final AppState state;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Trash')),
      body: ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          if (state.trashEntries.isEmpty) {
            return const Center(child: Text('Trash is empty.'));
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: state.trashEntries.length,
            itemBuilder: (_, i) {
              final e = state.trashEntries[i];
              return Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: ListTile(
                  title: Text(e.title.isEmpty ? 'Untitled' : e.title),
                  subtitle: Text(
                    '${fmtDate(e.date)} · deleted ${e.deletedAt == null ? '' : fmtDate(e.deletedAt!)}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.restore),
                        tooltip: 'Restore',
                        onPressed: () {
                          e.deletedAt = null;
                          state.save(e);
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_forever),
                        tooltip: 'Delete forever',
                        onPressed: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (_) => AlertDialog(
                              title: const Text('Delete forever?'),
                              content: const Text(
                                'This entry cannot be recovered after this.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.pop(context, false),
                                  child: const Text('Cancel'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(context, true),
                                  child: const Text('Delete'),
                                ),
                              ],
                            ),
                          );
                          if (ok == true) {
                            await state.db!.deleteForever(e.id);
                            await state.reload();
                          }
                        },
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

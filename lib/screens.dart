import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import 'app_state.dart';
import 'models.dart';
import 'screens2.dart';
import 'services.dart';

void snack(BuildContext context, String msg) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
}

class AttachmentImage extends StatelessWidget {
  const AttachmentImage(this.relPath, {super.key, this.height});
  final String? relPath;
  final double? height;

  @override
  Widget build(BuildContext context) {
    if (relPath == null) return const SizedBox.shrink();
    return FutureBuilder<File>(
      future: attachmentFile(relPath!),
      builder: (context, snap) {
        if (!snap.hasData) return SizedBox(height: height ?? 120);
        return ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.file(
            snap.data!,
            height: height,
            width: double.infinity,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Container(
              height: height ?? 120,
              alignment: Alignment.center,
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: const Text('[image missing]'),
            ),
          ),
        );
      },
    );
  }
}

Future<void> shareBytes(
  BuildContext context,
  String name,
  List<int> bytes,
  String mime,
) async {
  final f = await writeTempFile(name, bytes);
  await LockGuard.run(
    () => SharePlus.instance.share(
      ShareParams(
        files: [XFile(f.path, mimeType: mime)],
        subject: name,
      ),
    ),
  );
}

Future<bool> confirmExportWarning(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: const Text('Readable export'),
      content: const Text(
        'Exports (TXT, PDF, ZIP) are readable files. Anyone who gets the '
        'file can read your diary. Share and store it carefully.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Export'),
        ),
      ],
    ),
  );
  return ok ?? false;
}

// ---------------------------------------------------------------- entries tab

class EntriesTab extends StatefulWidget {
  const EntriesTab({super.key, required this.state});
  final AppState state;
  @override
  State<EntriesTab> createState() => _EntriesTabState();
}

class _EntriesTabState extends State<EntriesTab> {
  String query = '';
  String filter = 'all'; // all | favourites | archived
  String? tag;
  String? mood;

  List<Entry> get visible {
    final q = query.trim().toLowerCase();
    return widget.state.entries.where((e) {
      if (filter == 'archived' ? !e.archived : e.archived) return false;
      if (filter == 'favourites' && !e.favourite) return false;
      if (tag != null && !e.tags.contains(tag)) return false;
      if (mood != null && e.mood != mood) return false;
      if (q.isEmpty) return true;
      return e.title.toLowerCase().contains(q) ||
          e.plainText.toLowerCase().contains(q) ||
          e.tags.any((t) => t.toLowerCase().contains(q));
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final list = visible;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SearchBar(
            hintText: 'Search title, text, tags…',
            leading: const Icon(Icons.search),
            onChanged: (v) => setState(() => query = v),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              for (final (value, label) in [
                ('all', 'All'),
                ('favourites', 'Favourites'),
                ('archived', 'Archived'),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(label),
                    selected: filter == value,
                    onSelected: (_) => setState(() => filter = value),
                  ),
                ),
              if (state.allTags.isNotEmpty)
                DropdownButton<String?>(
                  value: tag,
                  hint: const Text('Tag'),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('All tags'),
                    ),
                    for (final t in state.allTags)
                      DropdownMenuItem(value: t, child: Text(t)),
                  ],
                  onChanged: (v) => setState(() => tag = v),
                ),
              const SizedBox(width: 8),
              DropdownButton<String?>(
                value: mood,
                hint: const Text('Mood'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('All moods')),
                  for (final m in moods)
                    DropdownMenuItem(value: m, child: Text(m)),
                ],
                onChanged: (v) => setState(() => mood = v),
              ),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? const Center(
                  child: Text(
                    'Nothing here yet.\nTap + to write your first entry.',
                    textAlign: TextAlign.center,
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                  itemCount: list.length,
                  itemBuilder: (_, i) => EntryCard(
                    entry: list[i],
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            EntryView(state: state, entryId: list[i].id),
                      ),
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

class EntryCard extends StatelessWidget {
  const EntryCard({super.key, required this.entry, required this.onTap});
  final Entry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    fmtDate(entry.date),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  const Spacer(),
                  if (entry.pinned) const Icon(Icons.push_pin, size: 16),
                  if (entry.favourite)
                    const Icon(
                      Icons.favorite,
                      size: 16,
                      color: Colors.redAccent,
                    ),
                  if (entry.mood.isNotEmpty)
                    Text(
                      ' ${entry.mood}',
                      style: const TextStyle(fontSize: 18),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                entry.title.isEmpty ? 'Untitled' : entry.title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontFamily: 'serif',
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (entry.snippet.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  entry.snippet,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (entry.firstImage != null) ...[
                const SizedBox(height: 10),
                AttachmentImage(entry.firstImage, height: 160),
              ],
              if (entry.tags.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final t in entry.tags)
                      Chip(
                        label: Text(t),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ entry view

class EntryView extends StatelessWidget {
  const EntryView({super.key, required this.state, required this.entryId});
  final AppState state;
  final String entryId;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final matches = state.entries.where((e) => e.id == entryId);
        if (matches.isEmpty) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('Entry not found.')),
          );
        }
        final e = matches.first;
        final theme = Theme.of(context);
        return Scaffold(
          appBar: AppBar(
            actions: [
              IconButton(
                icon: Icon(
                  e.favourite ? Icons.favorite : Icons.favorite_border,
                ),
                tooltip: 'Favourite',
                onPressed: () {
                  e.favourite = !e.favourite;
                  state.save(e);
                },
              ),
              IconButton(
                icon: Icon(e.pinned ? Icons.push_pin : Icons.push_pin_outlined),
                tooltip: 'Pin',
                onPressed: () {
                  e.pinned = !e.pinned;
                  state.save(e);
                },
              ),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  switch (v) {
                    case 'archive':
                      e.archived = !e.archived;
                      await state.save(e);
                      if (context.mounted) {
                        snack(context, e.archived ? 'Archived' : 'Unarchived');
                      }
                    case 'txt':
                      if (await confirmExportWarning(context) &&
                          context.mounted) {
                        await shareBytes(
                          context,
                          'diary-entry.txt',
                          utf8.encode(entryToTxt(e)),
                          'text/plain',
                        );
                      }
                    case 'pdf':
                      if (await confirmExportWarning(context) &&
                          context.mounted) {
                        final pdf = await buildPdfBytes([e]);
                        if (context.mounted) {
                          await shareBytes(
                            context,
                            'diary-entry.pdf',
                            pdf,
                            'application/pdf',
                          );
                        }
                      }
                    case 'trash':
                      e.deletedAt = DateTime.now();
                      await state.save(e);
                      if (context.mounted) {
                        Navigator.pop(context);
                        snack(context, 'Moved to trash');
                      }
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'archive',
                    child: Text(e.archived ? 'Unarchive' : 'Archive'),
                  ),
                  const PopupMenuItem(value: 'txt', child: Text('Export TXT')),
                  const PopupMenuItem(value: 'pdf', child: Text('Export PDF')),
                  const PopupMenuItem(
                    value: 'trash',
                    child: Text('Move to trash'),
                  ),
                ],
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            icon: const Icon(Icons.edit),
            label: const Text('Edit'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => Editor(state: state, existing: e),
              ),
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
            children: [
              Text(
                e.title.isEmpty ? 'Untitled' : e.title,
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontFamily: 'serif',
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${fmtDateTime(e.date)}${e.mood.isEmpty ? '' : '  ${e.mood}'}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (e.tags.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final t in e.tags)
                      Chip(
                        label: Text(t),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ],
              const Divider(height: 32),
              for (final block in e.blocks)
                if (block.isImage)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: AttachmentImage(block.imagePath),
                  )
                else if (block.text.trim().isNotEmpty)
                  Padding(
                    padding: block.style == 'quote'
                        ? const EdgeInsets.only(left: 16, top: 4, bottom: 12)
                        : const EdgeInsets.only(bottom: 12),
                    child: Text(
                      block.text.trim(),
                      style: switch (block.style) {
                        'heading' => theme.textTheme.titleLarge?.copyWith(
                          fontFamily: 'serif',
                          fontWeight: FontWeight.w600,
                          fontStyle: block.italic
                              ? FontStyle.italic
                              : FontStyle.normal,
                        ),
                        'quote' => theme.textTheme.bodyLarge?.copyWith(
                          fontStyle: FontStyle.italic,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        _ => theme.textTheme.bodyLarge?.copyWith(
                          height: 1.55,
                          fontWeight: block.bold
                              ? FontWeight.bold
                              : FontWeight.normal,
                          fontStyle: block.italic
                              ? FontStyle.italic
                              : FontStyle.normal,
                        ),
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

// -------------------------------------------------------------------- calendar

class CalendarTab extends StatefulWidget {
  const CalendarTab({super.key, required this.state});
  final AppState state;
  @override
  State<CalendarTab> createState() => _CalendarTabState();
}

class _CalendarTabState extends State<CalendarTab> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime selected = DateTime.now();

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final theme = Theme.of(context);
    final first = DateTime(month.year, month.month, 1);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final leadBlanks = first.weekday - 1; // Monday first
    final byDay = <int, List<Entry>>{};
    for (final e in state.entries) {
      if (e.date.year == month.year && e.date.month == month.month) {
        byDay.putIfAbsent(e.date.day, () => []).add(e);
      }
    }
    final selectedEntries = state.entries
        .where(
          (e) =>
              e.date.year == selected.year &&
              e.date.month == selected.month &&
              e.date.day == selected.day,
        )
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: [
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.chevron_left),
              onPressed: () =>
                  setState(() => month = DateTime(month.year, month.month - 1)),
            ),
            Expanded(
              child: Text(
                '${monthNames[month.month - 1]} ${month.year}',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontFamily: 'serif',
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.chevron_right),
              onPressed: () =>
                  setState(() => month = DateTime(month.year, month.month + 1)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final d in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'])
              Expanded(
                child: Text(
                  d,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium,
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
          ),
          itemCount: leadBlanks + daysInMonth,
          itemBuilder: (_, i) {
            if (i < leadBlanks) return const SizedBox.shrink();
            final day = i - leadBlanks + 1;
            final dayEntries = byDay[day] ?? [];
            final isSelected =
                selected.year == month.year &&
                selected.month == month.month &&
                selected.day == day;
            final mood = dayEntries
                .map((e) => e.mood)
                .firstWhere((m) => m.isNotEmpty, orElse: () => '');
            return InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(
                () => selected = DateTime(month.year, month.month, day),
              ),
              child: Container(
                margin: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: isSelected ? theme.colorScheme.primaryContainer : null,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('$day'),
                    if (mood.isNotEmpty)
                      Text(mood, style: const TextStyle(fontSize: 13))
                    else if (dayEntries.isNotEmpty)
                      Icon(
                        Icons.circle,
                        size: 6,
                        color: theme.colorScheme.primary,
                      )
                    else
                      const SizedBox(height: 15),
                  ],
                ),
              ),
            );
          },
        ),
        const Divider(height: 32),
        Text(fmtDate(selected), style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (selectedEntries.isEmpty)
          const Text('No entries on this day.')
        else
          for (final e in selectedEntries)
            EntryCard(
              entry: e,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => EntryView(state: state, entryId: e.id),
                ),
              ),
            ),
      ],
    );
  }
}

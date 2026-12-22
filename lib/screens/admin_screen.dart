import 'dart:io';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/booth_settings.dart';
import '../services/dev_logger.dart';
import '../services/photo_printer.dart';
import '../widgets/framed_photo_view.dart';
import '../widgets/layout_editor_sheet.dart';

/// Prompts for the admin PIN when [BoothSettings.requireAdminPin] is enabled.
///
/// Returns `true` if authentication succeeded or PIN protection is disabled.
Future<bool> showAdminPinDialog(
  BuildContext context, {
  BoothSettings? settings,
  DevLogger? logger,
}) async {
  final effectiveSettings = settings ?? BoothSettings.instance;
  final effectiveLogger = logger ?? DevLogger.instance;

  if (!effectiveSettings.requireAdminPin) {
    return true;
  }

  final authorized = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => _PinEntryDialog(
      title: const Row(
        children: [
          Icon(Icons.lock_outline),
          SizedBox(width: 8),
          Text('Admin Access'),
        ],
      ),
      labelText: 'Enter Admin PIN',
      confirmLabel: 'Unlock',
      onValidate: (input) {
        if (effectiveSettings.verifyPin(input)) {
          effectiveLogger.info('Admin', 'Admin panel unlocked');
          return null;
        }
        effectiveLogger.warn('Admin', 'Failed admin PIN attempt');
        return 'Incorrect PIN. Please try again.';
      },
    ),
  );

  return authorized == true;
}

class _PinEntryDialog extends StatefulWidget {
  const _PinEntryDialog({
    required this.title,
    required this.labelText,
    required this.confirmLabel,
    required this.onValidate,
  });

  final Widget title;
  final String labelText;
  final String confirmLabel;
  final String? Function(String input) onValidate;

  @override
  State<_PinEntryDialog> createState() => _PinEntryDialogState();
}

class _PinEntryDialogState extends State<_PinEntryDialog> {
  final TextEditingController _controller = TextEditingController();
  String? _errorText;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final error = widget.onValidate(_controller.text);
    if (error == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _errorText = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: widget.title,
      content: TextField(
        controller: _controller,
        autofocus: true,
        obscureText: true,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: widget.labelText,
          errorText: _errorText,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

/// Tabbed screen providing booth configuration (Admin Panel) and live runtime
/// diagnostics (Developer Logs).
class AdminScreen extends StatelessWidget {
  AdminScreen({
    super.key,
    BoothSettings? settings,
    DevLogger? logger,
    this.cameraSummary,
  })  : settings = settings ?? BoothSettings.instance,
        logger = logger ?? DevLogger.instance;

  final BoothSettings settings;
  final DevLogger logger;
  final String? cameraSummary;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin & Developer Tools'),
          bottom: const TabBar(
            tabs: [
              Tab(
                icon: Icon(Icons.admin_panel_settings_outlined),
                text: 'Admin Panel',
              ),
              Tab(
                icon: Icon(Icons.terminal_outlined),
                text: 'Developer Logs',
              ),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _AdminPanelTab(
              settings: settings,
              logger: logger,
              cameraSummary: cameraSummary,
            ),
            _DeveloperLogsTab(
              settings: settings,
              logger: logger,
            ),
          ],
        ),
      ),
    );
  }
}

class _AdminPanelTab extends StatefulWidget {
  const _AdminPanelTab({
    required this.settings,
    required this.logger,
    this.cameraSummary,
  });

  final BoothSettings settings;
  final DevLogger logger;
  final String? cameraSummary;

  @override
  State<_AdminPanelTab> createState() => _AdminPanelTabState();
}

class _AdminPanelTabState extends State<_AdminPanelTab> {
  late final TextEditingController _titleController;
  bool _isPrinterBusy = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.settings.eventTitle);
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  String get _platformLabel {
    if (kIsWeb) return 'Web';
    if (Platform.isIOS) return 'iOS / iPadOS';
    if (Platform.isAndroid) return 'Android';
    if (Platform.isMacOS) return 'macOS';
    if (Platform.isWindows) return 'Windows';
    return Platform.operatingSystem;
  }

  Future<void> _pickDefaultPrinter(BuildContext anchorContext) async {
    if (_isPrinterBusy) return;
    setState(() => _isPrinterBusy = true);
    Rect? bounds;
    final renderObject = anchorContext.findRenderObject();
    if (renderObject is RenderBox && renderObject.hasSize) {
      bounds = renderObject.localToGlobal(Offset.zero) & renderObject.size;
    }

    try {
      final picked = await PhotoPrinter.pickPrinter(
        anchorContext,
        bounds: bounds,
      );
      if (!mounted) return;
      if (picked != null) {
        widget.settings.setSelectedPrinter(picked);
        widget.logger.info('Admin', 'Default printer set to ${picked.name}');
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Selected printer: ${picked.name}')),
        );
      } else {
        widget.logger.info('Admin', 'Printer selection closed with no change');
      }
    } catch (error) {
      widget.logger.error('Admin', 'Printer picker failed', details: '$error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Theme.of(context).colorScheme.error,
          content: Text('Could not open printer picker: $error'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isPrinterBusy = false);
      }
    }
  }

  Future<void> _runTestPrint({bool openSystemDialog = false}) async {
    if (_isPrinterBusy) return;
    setState(() => _isPrinterBusy = true);
    try {
      final printed = await PhotoPrinter.printTestPage(
        printer: widget.settings.selectedPrinter,
        paperSize: widget.settings.defaultPaperSize,
        openSystemDialog: openSystemDialog,
      );
      if (!mounted) return;
      if (printed) {
        widget.logger.recordPrintCompleted();
        widget.logger.info(
          'Printer',
          openSystemDialog
              ? 'Admin print setup dialog completed'
              : 'Admin direct test print sent',
        );
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            printed ? 'Test page sent to printer.' : 'Print cancelled.',
          ),
        ),
      );
    } catch (error) {
      widget.logger.error('Printer', 'Admin test print failed', details: '$error');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Theme.of(context).colorScheme.error,
          content: Text('Failed to print test page: $error'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isPrinterBusy = false);
      }
    }
  }

  Future<void> _changePinDialog() async {
    final updated = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => _PinEntryDialog(
        title: const Text('Change Admin PIN'),
        labelText: 'New PIN (4–12 digits)',
        confirmLabel: 'Save PIN',
        onValidate: (input) {
          if (widget.settings.setAdminPin(input)) {
            widget.logger.info('Admin', 'Admin PIN updated');
            return null;
          }
          return 'PIN must be 4 to 12 characters.';
        },
      ),
    );

    if (updated == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Admin PIN updated.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: Listenable.merge([widget.settings, widget.logger]),
      builder: (context, _) {
        final s = widget.settings;
        final log = widget.logger;

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Session Overview', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        _StatChip(label: 'Platform', value: _platformLabel),
                        _StatChip(label: 'Captures', value: '${log.capturesCompleted}'),
                        _StatChip(label: 'Prints', value: '${log.printsCompleted}'),
                        _StatChip(label: 'Frames', value: '${log.framesProcessed}'),
                        _StatChip(label: 'Last ML', value: '${log.lastInferenceMs} ms'),
                        _StatChip(label: 'Errors', value: '${log.errorCount}'),
                      ],
                    ),
                    if (widget.cameraSummary != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        'Camera: ${widget.cameraSummary}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Booth & Capture', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _titleController,
                      decoration: const InputDecoration(
                        labelText: 'Event / Booth Title',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: s.setEventTitle,
                    ),
                    const SizedBox(height: 16),
                    Text('Countdown Duration: ${s.countdownSeconds}s'),
                    Slider(
                      value: s.countdownSeconds.toDouble(),
                      min: 1,
                      max: 15,
                      divisions: 14,
                      label: '${s.countdownSeconds}s',
                      onChanged: (value) {
                        s.setCountdownSeconds(value.round());
                      },
                      onChangeEnd: (value) {
                        log.info('Admin', 'Countdown set to ${value.round()}s');
                      },
                    ),
                    Text('Face Miss Grace Period: ${s.missGracePeriodMs} ms'),
                    Slider(
                      value: s.missGracePeriodMs.toDouble(),
                      min: 200,
                      max: 2000,
                      divisions: 18,
                      label: '${s.missGracePeriodMs} ms',
                      onChanged: (value) {
                        s.setMissGracePeriodMs(value.round());
                      },
                      onChangeEnd: (value) {
                        log.info('Admin', 'Grace period set to ${value.round()} ms');
                      },
                    ),
                    Text('Detection Throttle Interval: ${s.inferenceIntervalMs} ms'),
                    Slider(
                      value: s.inferenceIntervalMs.toDouble(),
                      min: 50,
                      max: 1000,
                      divisions: 19,
                      label: '${s.inferenceIntervalMs} ms',
                      onChanged: (value) {
                        s.setInferenceIntervalMs(value.round());
                      },
                      onChangeEnd: (value) {
                        log.info('Admin', 'Throttle interval set to ${value.round()} ms');
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Show Face Overlay Brackets'),
                      subtitle: const Text('Draws corner brackets around detected faces'),
                      value: s.showFaceOverlay,
                      onChanged: (value) {
                        s.setShowFaceOverlay(value);
                        log.info('Admin', 'Face overlay ${value ? "enabled" : "disabled"}');
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Mirror Front Camera Overlay'),
                      subtitle: const Text('Flip face brackets horizontally on front camera'),
                      value: s.mirrorFrontOverlay,
                      onChanged: (value) {
                        s.setMirrorFrontOverlay(value);
                        log.info('Admin', 'Mirror front overlay ${value ? "enabled" : "disabled"}');
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Kiosk Mode'),
                      subtitle: const Text(
                        'Hides manual buttons from guests (long-press title to open Admin)',
                      ),
                      value: s.kioskMode,
                      onChanged: (value) {
                        s.setKioskMode(value);
                        log.info('Admin', 'Kiosk mode ${value ? "enabled" : "disabled"}');
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Photo Layout', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    if (s.activeLayout == null)
                      Text(
                        'No layout selected. Choose a frame or background from your gallery to place captured photos inside it.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      )
                    else
                      Row(
                        children: [
                          SizedBox(
                            width: 84,
                            height: 84,
                            child: Center(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: FramedPhotoView(
                                  layout: s.activeLayout!,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  s.activeLayout!.name,
                                  style: theme.textTheme.titleSmall,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${s.activeLayout!.imageWidth} × ${s.activeLayout!.imageHeight} • '
                                  '${s.activeLayout!.placementMode.label}',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: () => showLayoutEditorSheet(
                            context,
                            settings: s,
                            logger: log,
                          ),
                          icon: Icon(
                            s.activeLayout != null
                                ? Icons.tune
                                : Icons.photo_library_outlined,
                          ),
                          label: Text(
                            s.activeLayout != null
                                ? 'Adjust Layout & Zoom'
                                : 'Choose from Gallery',
                          ),
                        ),
                        if (s.activeLayout != null)
                          OutlinedButton.icon(
                            onPressed: () {
                              s.clearActiveLayout();
                              log.info('Admin', 'Removed active photo layout');
                            },
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Remove'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Printing', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Expanded(child: Text('Default Paper Size')),
                        DropdownButton<PrintPaperSize>(
                          value: s.defaultPaperSize,
                          onChanged: (size) {
                            if (size != null) {
                              s.setDefaultPaperSize(size);
                              log.info('Admin', 'Default paper size set to ${size.label}');
                            }
                          },
                          items: PrintPaperSize.values
                              .map(
                                (size) => DropdownMenuItem(
                                  value: size,
                                  child: Text(size.label),
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    ),
                    const Divider(height: 24),
                    Text(
                      'Default Printer: ${s.selectedPrinter?.name ?? 'None selected'}',
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      s.selectedPrinter != null
                          ? [
                              if (s.selectedPrinter!.model != null &&
                                  s.selectedPrinter!.model!.isNotEmpty)
                                s.selectedPrinter!.model!,
                              'Photos print directly without opening a popup.',
                            ].join(' · ')
                          : 'Choose a printer here so Print Photo prints directly without opening a popup after taking a photo.',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Builder(
                          builder: (buttonContext) => FilledButton.icon(
                            onPressed: _isPrinterBusy
                                ? null
                                : () => _pickDefaultPrinter(buttonContext),
                            icon: const Icon(Icons.print_outlined),
                            label: Text(
                              s.selectedPrinter == null
                                  ? 'Select Printer'
                                  : 'Change Printer',
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: _isPrinterBusy
                              ? null
                              : () => _runTestPrint(openSystemDialog: true),
                          icon: const Icon(Icons.tune),
                          label: const Text('Print Setup Dialog'),
                        ),
                        if (s.selectedPrinter != null)
                          OutlinedButton.icon(
                            onPressed: _isPrinterBusy ? null : _runTestPrint,
                            icon: const Icon(Icons.check_circle_outline),
                            label: const Text('Test Print'),
                          ),
                        if (s.selectedPrinter != null)
                          OutlinedButton.icon(
                            onPressed: _isPrinterBusy
                                ? null
                                : () {
                                    s.clearSelectedPrinter();
                                    log.info('Admin', 'Cleared default printer');
                                  },
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Clear Printer'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Security & Maintenance', style: theme.textTheme.titleMedium),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Require Admin PIN'),
                      subtitle: const Text('Ask for PIN before opening Admin & Developer Tools'),
                      value: s.requireAdminPin,
                      onChanged: (value) {
                        s.setRequireAdminPin(value);
                        log.info('Admin', 'Require PIN ${value ? "enabled" : "disabled"}');
                      },
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _changePinDialog,
                          icon: const Icon(Icons.password),
                          label: const Text('Change PIN'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            s.resetToDefaults();
                            _titleController.text = s.eventTitle;
                            log.info('Admin', 'Settings reset to defaults');
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Settings reset to defaults.')),
                            );
                          },
                          icon: const Icon(Icons.restore),
                          label: const Text('Reset Settings'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            log.resetAll();
                            log.info('Admin', 'Session stats and logs reset');
                          },
                          icon: const Icon(Icons.cleaning_services_outlined),
                          label: const Text('Reset Stats'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _DeveloperLogsTab extends StatefulWidget {
  const _DeveloperLogsTab({
    required this.settings,
    required this.logger,
  });

  final BoothSettings settings;
  final DevLogger logger;

  @override
  State<_DeveloperLogsTab> createState() => _DeveloperLogsTabState();
}

class _DeveloperLogsTabState extends State<_DeveloperLogsTab> {
  LogLevel? _selectedLevel;
  String _searchQuery = '';

  Color _levelColor(LogLevel level, ColorScheme scheme) {
    return switch (level) {
      LogLevel.debug => Colors.blueGrey.shade300,
      LogLevel.info => scheme.primary,
      LogLevel.warning => Colors.amber.shade400,
      LogLevel.error => scheme.error,
    };
  }

  Future<void> _copyLogs() async {
    final text = widget.logger.exportAsText();
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Developer logs copied to clipboard.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return ListenableBuilder(
      listenable: Listenable.merge([widget.logger, widget.settings]),
      builder: (context, _) {
        final entries = widget.logger.filteredEntries(
          level: _selectedLevel,
          query: _searchQuery,
        );

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          decoration: const InputDecoration(
                            hintText: 'Filter logs by tag or message...',
                            prefixIcon: Icon(Icons.search),
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (value) => setState(() => _searchQuery = value),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'Copy Logs',
                        onPressed: _copyLogs,
                        icon: const Icon(Icons.copy_all_outlined),
                      ),
                      IconButton(
                        tooltip: 'Clear Logs',
                        onPressed: () {
                          widget.logger.clearLogs();
                        },
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        FilterChip(
                          label: Text('All (${widget.logger.entries.length})'),
                          selected: _selectedLevel == null,
                          onSelected: (_) => setState(() => _selectedLevel = null),
                        ),
                        const SizedBox(width: 6),
                        for (final level in LogLevel.values) ...[
                          FilterChip(
                            label: Text(level.shortLabel),
                            selected: _selectedLevel == level,
                            onSelected: (_) {
                              setState(() {
                                _selectedLevel =
                                    _selectedLevel == level ? null : level;
                              });
                            },
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                  SwitchListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Verbose Frame Detection Logs'),
                    subtitle: Text(
                      'Frames: ${widget.logger.framesProcessed} | '
                      'Last ML: ${widget.logger.lastInferenceMs}ms',
                    ),
                    value: widget.settings.verboseDetectionLogs,
                    onChanged: (value) {
                      widget.settings.setVerboseDetectionLogs(value);
                      widget.logger.info(
                        'Admin',
                        'Verbose frame logging ${value ? "enabled" : "disabled"}',
                      );
                    },
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: entries.isEmpty
                  ? const Center(
                      child: Text('No log entries match the current filter.'),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: entries.length,
                      separatorBuilder: (_, __) => const Divider(height: 10),
                      itemBuilder: (context, index) {
                        final entry = entries[index];
                        final color = _levelColor(entry.level, scheme);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: color, width: 0.8),
                                  ),
                                  child: Text(
                                    entry.level.shortLabel,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: color,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  entry.formattedTime,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontFamily: 'monospace',
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '[${entry.tag}]',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              entry.message,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontFamily: 'monospace',
                                fontSize: 12.5,
                              ),
                            ),
                            if (entry.details != null && entry.details!.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                entry.details!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontFamily: 'monospace',
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Chip(
      label: Text('$label: $value'),
      visualDensity: VisualDensity.compact,
    );
  }
}

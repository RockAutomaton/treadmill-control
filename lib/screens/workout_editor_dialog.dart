import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/treadmill_types.dart';
import '../models/workout_plan.dart';

class WorkoutEditorDialog extends StatefulWidget {
  const WorkoutEditorDialog({
    super.key,
    this.initialPlan,
    required this.speedUnit,
    required this.speedRange,
    this.inclineRange = InclineRange.unsupported,
  });

  final WorkoutPlan? initialPlan;
  final SpeedUnit speedUnit;
  final SpeedRange speedRange;
  final InclineRange inclineRange;

  @override
  State<WorkoutEditorDialog> createState() => _WorkoutEditorDialogState();
}

class _EditableSegment {
  _EditableSegment({
    required String label,
    required int durationSeconds,
    required this.speedKmh,
    this.inclinePercent,
  })  : labelController = TextEditingController(text: label),
        minutesController =
            TextEditingController(text: '${durationSeconds ~/ 60}'),
        secondsController =
            TextEditingController(text: '${durationSeconds % 60}');

  final TextEditingController labelController;
  final TextEditingController minutesController;
  final TextEditingController secondsController;
  double speedKmh;
  double? inclinePercent;

  int get totalSeconds {
    final m = int.tryParse(minutesController.text.trim()) ?? 0;
    final s = int.tryParse(secondsController.text.trim()) ?? 0;
    final total = m * 60 + s;
    return total < 5 ? 5 : total;
  }

  WorkoutSegment toSegment() {
    final lbl = labelController.text.trim();
    return WorkoutSegment(
      label: lbl.isEmpty ? 'Interval' : lbl,
      durationSeconds: totalSeconds,
      speedKmh: (speedKmh * 10.0).round() / 10.0,
      inclinePercent: inclinePercent,
    );
  }

  void dispose() {
    labelController.dispose();
    minutesController.dispose();
    secondsController.dispose();
  }
}

class _WorkoutEditorDialogState extends State<WorkoutEditorDialog> {
  late final TextEditingController _nameController;
  late final List<_EditableSegment> _segments;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialPlan;
    _nameController = TextEditingController(
      text: initial?.name ?? 'Custom Intervals',
    );
    if (initial != null && initial.segments.isNotEmpty) {
      _segments = initial.segments
          .map(
            (s) => _EditableSegment(
              label: s.label,
              durationSeconds: s.durationSeconds,
              speedKmh: widget.speedRange.clamp(s.speedKmh),
              inclinePercent: s.inclinePercent != null && widget.inclineRange.isSupported
                  ? widget.inclineRange.snap(s.inclinePercent!)
                  : s.inclinePercent,
            ),
          )
          .toList();
    } else {
      _segments = [
        _EditableSegment(
          label: 'Warm-up',
          durationSeconds: 180,
          speedKmh: widget.speedRange.clamp(2.0),
        ),
        _EditableSegment(
          label: 'Brisk',
          durationSeconds: 300,
          speedKmh: widget.speedRange.clamp(4.0),
        ),
        _EditableSegment(
          label: 'Cool-down',
          durationSeconds: 180,
          speedKmh: widget.speedRange.clamp(2.0),
        ),
      ];
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    for (final s in _segments) {
      s.dispose();
    }
    super.dispose();
  }

  int get _totalSeconds =>
      _segments.fold(0, (sum, seg) => sum + seg.totalSeconds);

  void _addSegment() {
    setState(() {
      final lastSpeed = _segments.isNotEmpty ? _segments.last.speedKmh : 2.5;
      _segments.add(
        _EditableSegment(
          label: 'Interval ${_segments.length + 1}',
          durationSeconds: 300,
          speedKmh: widget.speedRange.clamp(lastSpeed),
        ),
      );
    });
  }

  void _removeSegment(int index) {
    if (_segments.length <= 1) return;
    setState(() {
      final removed = _segments.removeAt(index);
      removed.dispose();
    });
  }

  void _moveSegment(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _segments.length) return;
    setState(() {
      final item = _segments.removeAt(index);
      _segments.insert(target, item);
    });
  }

  void _adjustSpeed(_EditableSegment seg, double deltaDisplay) {
    final currentDisplay = widget.speedUnit.toDisplay(seg.speedKmh);
    final nextKmh = widget.speedUnit.toKmh(currentDisplay + deltaDisplay);
    setState(() {
      seg.speedKmh = (widget.speedRange.clamp(nextKmh) * 10.0).round() / 10.0;
    });
  }

  void _adjustIncline(_EditableSegment seg, double delta) {
    if (!widget.inclineRange.isSupported) return;
    final current = seg.inclinePercent ?? 0.0;
    setState(() {
      seg.inclinePercent = widget.inclineRange.snap(current + delta);
    });
  }

  void _save() {
    final name = _nameController.text.trim();
    final plan = WorkoutPlan(
      id: widget.initialPlan?.id ??
          'custom_${DateTime.now().microsecondsSinceEpoch}',
      name: name.isEmpty ? 'Custom Workout' : name,
      segments: _segments.map((s) => s.toSegment()).toList(),
      isBuiltIn: false,
    );
    Navigator.of(context).pop(plan);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Text(
        widget.initialPlan == null ? 'New Interval Workout' : 'Edit Workout',
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Workout name',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    'Intervals (${_segments.length})',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const Spacer(),
                  Text(
                    'Total: ${WorkoutRunner.formatDuration(_totalSeconds)}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.primary,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ...List.generate(_segments.length, (index) {
                final seg = _segments[index];
                final displaySpeed = widget.speedUnit.toDisplay(seg.speedKmh);
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 11,
                            backgroundColor: cs.primaryContainer,
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: cs.onPrimaryContainer,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: seg.labelController,
                              decoration: const InputDecoration(
                                labelText: 'Label',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                            onPressed:
                                index > 0 ? () => _moveSegment(index, -1) : null,
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Move up',
                          ),
                          IconButton(
                            icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                            onPressed: index < _segments.length - 1
                                ? () => _moveSegment(index, 1)
                                : null,
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Move down',
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline_rounded, size: 18),
                            onPressed: _segments.length > 1
                                ? () => _removeSegment(index)
                                : null,
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Delete interval',
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 68,
                                child: TextField(
                                  controller: seg.minutesController,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                    labelText: 'Min',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                width: 68,
                                child: TextField(
                                  controller: seg.secondsController,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  onChanged: (_) => setState(() {}),
                                  decoration: const InputDecoration(
                                    labelText: 'Sec',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton.filledTonal(
                                onPressed: () => _adjustSpeed(seg, -0.5),
                                icon: const Icon(Icons.remove_rounded, size: 18),
                                visualDensity: VisualDensity.compact,
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                child: Text(
                                  '${displaySpeed.toStringAsFixed(1)} ${widget.speedUnit.label}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ),
                              IconButton.filledTonal(
                                onPressed: () => _adjustSpeed(seg, 0.5),
                                icon: const Icon(Icons.add_rounded, size: 18),
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          ),
                          if (widget.inclineRange.isSupported)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton.filledTonal(
                                  onPressed: () => _adjustIncline(
                                    seg,
                                    -widget.inclineRange.incrementPercent,
                                  ),
                                  icon: const Icon(Icons.remove_rounded, size: 18),
                                  visualDensity: VisualDensity.compact,
                                ),
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 6),
                                  child: Text(
                                    '▲ ${(seg.inclinePercent ?? 0).toStringAsFixed(widget.inclineRange.incrementPercent < 1 ? 1 : 0)}%',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                                IconButton.filledTonal(
                                  onPressed: () => _adjustIncline(
                                    seg,
                                    widget.inclineRange.incrementPercent,
                                  ),
                                  icon: const Icon(Icons.add_rounded, size: 18),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ],
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              }),
              OutlinedButton.icon(
                onPressed: _addSegment,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add Interval'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _save,
          child: const Text('Save Workout'),
        ),
      ],
    );
  }
}

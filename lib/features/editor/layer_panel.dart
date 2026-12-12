import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/glass_surface.dart';
import '../../domain/clock_element.dart';
import 'editor_controller.dart';

/// Layer stack for the current face.
///
/// Presented top-of-stack first, which is the reverse of the element list's
/// paint order — the item at the top of this list is the one drawn last and
/// therefore appears on top.
class LayerPanel extends StatelessWidget {
  const LayerPanel({super.key, required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final elements = controller.face.elements;
        if (elements.isEmpty) {
          return Center(
            child: Text('No elements yet', style: Tokens.secondary),
          );
        }

        return Column(
          children: [
            Expanded(
              child: ReorderableListView.builder(
                padding: const EdgeInsets.all(Tokens.spaceMd),
                itemCount: elements.length,
                buildDefaultDragHandles: false,
                onReorder: (oldVisual, newVisual) {
                  // Both indices arrive in display order; convert to list
                  // order, accounting for ReorderableListView reporting the
                  // target as the slot *before* removal.
                  final last = elements.length - 1;
                  final from = last - oldVisual;
                  final adjusted = newVisual > oldVisual
                      ? newVisual - 1
                      : newVisual;
                  controller.reorder(from, last - adjusted);
                },
                itemBuilder: (context, visualIndex) {
                  final index = elements.length - 1 - visualIndex;
                  final element = elements[index];
                  return _LayerTile(
                    key: ValueKey(element.id),
                    dragIndex: visualIndex,
                    element: element,
                    selected: element.id == controller.selectedId,
                    onTap: () => controller.select(element.id),
                    onToggleVisible: () =>
                        controller.toggleVisibility(element.id),
                    onToggleLock: () => controller.toggleLock(element.id),
                  );
                },
              ),
            ),
            _LayerActions(controller: controller),
          ],
        );
      },
    );
  }
}

class _LayerTile extends StatelessWidget {
  const _LayerTile({
    super.key,
    required this.dragIndex,
    required this.element,
    required this.selected,
    required this.onTap,
    required this.onToggleVisible,
    required this.onToggleLock,
  });

  final int dragIndex;
  final ClockElement element;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onToggleVisible;
  final VoidCallback onToggleLock;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Tokens.spaceSm),
      child: GlassSurface(
        borderRadius: Tokens.tileRadius,
        elevated: selected,
        tint: selected ? Color(element.color) : null,
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            ReorderableDragStartListener(
              index: dragIndex,
              child: const Padding(
                padding: EdgeInsets.only(right: 10),
                child: Icon(
                  Icons.drag_indicator,
                  size: 18,
                  color: Tokens.inkTertiary,
                ),
              ),
            ),
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: Color(element.color).withValues(alpha: element.opacity),
                shape: BoxShape.circle,
                border: Border.all(color: Tokens.hairlineStrong),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    element.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tokens.body.copyWith(
                      fontSize: 14,
                      color: element.visible
                          ? Tokens.inkPrimary
                          : Tokens.inkDisabled,
                    ),
                  ),
                  Text(
                    kindToken(element.kind),
                    style: Tokens.overline.copyWith(
                      fontSize: 9.5,
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
              ),
            ),
            _IconToggle(
              icon: element.locked
                  ? Icons.lock_outline
                  : Icons.lock_open_outlined,
              active: element.locked,
              onTap: onToggleLock,
            ),
            _IconToggle(
              icon: element.visible
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              active: !element.visible,
              onTap: onToggleVisible,
            ),
          ],
        ),
      ),
    );
  }
}

class _IconToggle extends StatelessWidget {
  const _IconToggle({
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Icon(
          icon,
          size: 17,
          color: active ? Tokens.accentWarm : Tokens.inkTertiary,
        ),
      ),
    );
  }
}

class _LayerActions extends StatelessWidget {
  const _LayerActions({required this.controller});

  final EditorController controller;

  @override
  Widget build(BuildContext context) {
    final hasSelection = controller.selected != null;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Tokens.spaceMd,
        0,
        Tokens.spaceMd,
        Tokens.spaceMd,
      ),
      child: Row(
        children: [
          _ActionButton(
            icon: Icons.vertical_align_top,
            tooltip: 'Bring to front',
            enabled: hasSelection,
            onTap: () => controller.moveLayer(LayerMove.top),
          ),
          _ActionButton(
            icon: Icons.keyboard_arrow_up,
            tooltip: 'Move up',
            enabled: hasSelection,
            onTap: () => controller.moveLayer(LayerMove.up),
          ),
          _ActionButton(
            icon: Icons.keyboard_arrow_down,
            tooltip: 'Move down',
            enabled: hasSelection,
            onTap: () => controller.moveLayer(LayerMove.down),
          ),
          _ActionButton(
            icon: Icons.vertical_align_bottom,
            tooltip: 'Send to back',
            enabled: hasSelection,
            onTap: () => controller.moveLayer(LayerMove.bottom),
          ),
          const Spacer(),
          _ActionButton(
            icon: Icons.copy_outlined,
            tooltip: 'Duplicate',
            enabled: hasSelection,
            onTap: controller.duplicateSelected,
          ),
          _ActionButton(
            icon: Icons.delete_outline,
            tooltip: 'Delete',
            enabled: hasSelection,
            danger: true,
            onTap: controller.deleteSelected,
          ),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: Icon(
            icon,
            size: 20,
            color: !enabled
                ? Tokens.inkDisabled
                : danger
                ? Tokens.danger
                : Tokens.inkSecondary,
          ),
        ),
      ),
    );
  }
}

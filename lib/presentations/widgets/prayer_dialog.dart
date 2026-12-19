import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../data/models/data.dart';
import 'mystery_switch.dart';

/// Modo de apertura de [PrayerDialog].
enum PrayerDialogMode {
  /// Abierto desde el botón de la oración actual:
  /// muestra en vivo la oración actual (o el misterio cuando corresponde),
  /// ofrece flechas `<` y `>` para avance/retroceso manual y se actualiza
  /// automáticamente cuando la voz está activa.
  prayer,

  /// Abierto desde el botón de Misterios:
  /// mantiene siempre visible la meditación del misterio mientras avanzan las
  /// oraciones y permite elegir si cambia automáticamente al pasar de misterio
  /// o si permanece fijo en el misterio actual.
  mystery,
}

/// Estado reactivo que alimenta a [PrayerDialog] mientras está abierto.
class PrayerDialogState {
  final String prayer;
  final int? currentMysteryOrder;
  final String errorMessage;
  final bool canGoPrevious;
  final bool canGoNext;
  final bool isVoiceActive;

  const PrayerDialogState({
    required this.prayer,
    required this.currentMysteryOrder,
    required this.errorMessage,
    this.canGoPrevious = true,
    this.canGoNext = true,
    this.isVoiceActive = false,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PrayerDialogState &&
        other.prayer == prayer &&
        other.currentMysteryOrder == currentMysteryOrder &&
        other.errorMessage == errorMessage &&
        other.canGoPrevious == canGoPrevious &&
        other.canGoNext == canGoNext &&
        other.isVoiceActive == isVoiceActive;
  }

  @override
  int get hashCode => Object.hash(
        prayer,
        currentMysteryOrder,
        errorMessage,
        canGoPrevious,
        canGoNext,
        isVoiceActive,
      );
}

class PrayerDialog extends StatefulWidget {
  final ValueListenable<PrayerDialogState> stateListenable;
  final PrayerDialogMode mode;
  final String? mystery;
  final int? initialMysteryOrder;
  final bool initialAutoFollowMystery;
  final ValueChanged<bool>? onAutoFollowMysteryChanged;
  final VoidCallback? onPreviousPrayer;
  final VoidCallback? onNextPrayer;

  const PrayerDialog({
    super.key,
    required this.stateListenable,
    required this.mode,
    this.mystery,
    this.initialMysteryOrder,
    this.initialAutoFollowMystery = true,
    this.onAutoFollowMysteryChanged,
    this.onPreviousPrayer,
    this.onNextPrayer,
  });

  @override
  State<PrayerDialog> createState() => _PrayerDialogState();
}

class _PrayerDialogState extends State<PrayerDialog> {
  static const Color _goldTitleColor = Color.fromARGB(255, 228, 207, 143);
  static const Color _closeIconColor = Color.fromARGB(255, 255, 192, 121);

  final ScrollController _scrollController = ScrollController();

  late bool _autoFollowMystery;
  late int? _pinnedMysteryOrder;
  String? _lastContentKey;

  @override
  void initState() {
    super.initState();
    _autoFollowMystery = widget.initialAutoFollowMystery;
    _pinnedMysteryOrder =
        widget.initialMysteryOrder ?? widget.stateListenable.value.currentMysteryOrder;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  MysteriesMeditations? _getMeditation(String mysteryName, int orderNumber) {
    for (final m in Data.meditations) {
      if (m.mystery == mysteryName && m.order == orderNumber) {
        return m;
      }
    }
    return null;
  }

  void _scheduleScrollResetIfContentChanged(String contentKey) {
    if (_lastContentKey == contentKey) return;
    _lastContentKey = contentKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    });
  }

  void _toggleAutoFollowMystery(bool nextValue, int? liveMysteryOrder) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!nextValue) {
        // Al desactivar, congelamos el misterio que se estaba viendo.
        _pinnedMysteryOrder = liveMysteryOrder ?? _pinnedMysteryOrder;
      }
      _autoFollowMystery = nextValue;
    });
    widget.onAutoFollowMysteryChanged?.call(nextValue);
  }

  Widget _buildPrayerNavButton({
    required String tooltip,
    required IconData icon,
    required bool enabled,
    required VoidCallback? onTap,
  }) {
    final bool canTap = enabled && onTap != null;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: canTap
            ? Colors.white.withValues(alpha: 0.12)
            : Colors.white.withValues(alpha: 0.04),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: canTap
              ? () {
                  HapticFeedback.lightImpact();
                  onTap();
                }
              : null,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Icon(
                icon,
                size: 30,
                color: canTap
                    ? _goldTitleColor
                    : _goldTitleColor.withValues(alpha: 0.32),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCloseButton(BuildContext context) {
    return Tooltip(
      message: 'Cerrar',
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => Navigator.of(context).pop(),
          child: const SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Icon(
                Icons.close,
                color: _closeIconColor,
                size: 26,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<PrayerDialogState>(
      valueListenable: widget.stateListenable,
      builder: (context, liveState, _) {
        final bool isMysteryMode = widget.mode == PrayerDialogMode.mystery;
        final String displayedPrayer =
            isMysteryMode ? 'Misterio' : liveState.prayer;

        final int? displayedMysteryOrder = isMysteryMode
            ? (_autoFollowMystery
                ? (liveState.currentMysteryOrder ?? _pinnedMysteryOrder)
                : _pinnedMysteryOrder)
            : liveState.currentMysteryOrder;

        final bool showMeditationView =
            isMysteryMode || displayedPrayer.isEmpty || displayedPrayer == 'Misterio';

        MysteriesMeditations? meditation;
        if (showMeditationView &&
            widget.mystery != null &&
            displayedMysteryOrder != null) {
          meditation = _getMeditation(widget.mystery!, displayedMysteryOrder);
        }

        final String contentKey = showMeditationView
            ? 'mystery_${widget.mystery}_$displayedMysteryOrder'
            : 'prayer_$displayedPrayer';
        _scheduleScrollResetIfContentChanged(contentKey);

        return AlertDialog(
          backgroundColor: const Color.fromRGBO(29, 64, 76, 0.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15.0),
          ),
          title: !showMeditationView
              ? Text(
                  displayedPrayer,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: _goldTitleColor,
                        fontSize: 20,
                      ),
                )
              : Text(
                  meditation == null
                      ? 'Meditación no disponible'
                      : meditation.meditation,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: _goldTitleColor,
                        fontSize: 20,
                      ),
                ),
          content: !showMeditationView
              ? SingleChildScrollView(
                  controller: _scrollController,
                  child: Text(
                    Data.prayers[displayedPrayer] ?? '',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: Colors.white,
                          fontSize: 16,
                        ),
                  ),
                )
              : SingleChildScrollView(
                  controller: _scrollController,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (meditation == null)
                        Text(
                          'No pudimos cargar esta meditación en este momento.\nPuedes continuar con la siguiente cuenta.',
                          textAlign: TextAlign.center,
                          style:
                              Theme.of(context).textTheme.bodyLarge?.copyWith(
                                    color: Colors.white,
                                    fontSize: 16,
                                  ),
                        )
                      else
                        Image.asset(
                          meditation.image,
                          height: 300,
                          width: 300,
                          fit: BoxFit.cover,
                        ),
                      Padding(
                        padding: const EdgeInsets.all(8.0),
                        child: Text(
                          meditation == null
                              ? (liveState.errorMessage.isEmpty
                                  ? 'Intenta nuevamente en unos segundos.'
                                  : liveState.errorMessage)
                              : meditation.scriptural,
                          textAlign: TextAlign.center,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(
                                color: Colors.white,
                                fontSize: 16,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
          actionsPadding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          actions: <Widget>[
            if (!isMysteryMode)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildPrayerNavButton(
                    tooltip: 'Oración anterior',
                    icon: Icons.chevron_left_rounded,
                    enabled: liveState.canGoPrevious,
                    onTap: widget.onPreviousPrayer,
                  ),
                  _buildCloseButton(context),
                  _buildPrayerNavButton(
                    tooltip: 'Oración siguiente',
                    icon: Icons.chevron_right_rounded,
                    enabled: liveState.canGoNext,
                    onTap: widget.onNextPrayer,
                  ),
                ],
              )
            else
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Material(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _toggleAutoFollowMystery(
                        !_autoFollowMystery,
                        liveState.currentMysteryOrder,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.22),
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(
                                    'Cambio automático',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    _autoFollowMystery
                                        ? 'Cambia al avanzar al siguiente misterio'
                                        : 'Permanece fijo en este misterio',
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.75),
                                      fontSize: 11,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            MysterySwitch(
                              value: _autoFollowMystery,
                              scale: 0.9,
                              onChanged: (value) => _toggleAutoFollowMystery(
                                value,
                                liveState.currentMysteryOrder,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Center(child: _buildCloseButton(context)),
                ],
              ),
          ],
        );
      },
    );
  }
}

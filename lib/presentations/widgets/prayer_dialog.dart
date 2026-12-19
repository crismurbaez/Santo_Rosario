import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../data/models/data.dart';

/// Modo de apertura de [PrayerDialog].
enum PrayerDialogMode {
  /// Abierto desde el botón de la oración actual:
  /// muestra en vivo la oración actual (o el misterio cuando corresponde),
  /// ofrece flechas `<` y `>` para avanzar/retroceder oraciones y se actualiza
  /// automáticamente cuando la voz está activa.
  prayer,

  /// Abierto desde el botón de Misterios:
  /// mantiene siempre visible la meditación del misterio mientras avanzan las
  /// oraciones, cambia automáticamente al pasar de misterio y ofrece flechas
  /// `<` y `>` para avanzar o retroceder entre misterios.
  mystery,
}

/// Estado reactivo que alimenta a [PrayerDialog] mientras está abierto.
class PrayerDialogState {
  final String prayer;
  final int? currentMysteryOrder;
  final String errorMessage;
  final bool canGoPrevious;
  final bool canGoNext;
  final bool canGoPreviousMystery;
  final bool canGoNextMystery;
  final bool isVoiceActive;

  const PrayerDialogState({
    required this.prayer,
    required this.currentMysteryOrder,
    required this.errorMessage,
    this.canGoPrevious = true,
    this.canGoNext = true,
    this.canGoPreviousMystery = false,
    this.canGoNextMystery = false,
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
        other.canGoPreviousMystery == canGoPreviousMystery &&
        other.canGoNextMystery == canGoNextMystery &&
        other.isVoiceActive == isVoiceActive;
  }

  @override
  int get hashCode => Object.hash(
    prayer,
    currentMysteryOrder,
    errorMessage,
    canGoPrevious,
    canGoNext,
    canGoPreviousMystery,
    canGoNextMystery,
    isVoiceActive,
  );
}

class PrayerDialog extends StatefulWidget {
  final ValueListenable<PrayerDialogState> stateListenable;
  final PrayerDialogMode mode;
  final String? mystery;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  const PrayerDialog({
    super.key,
    required this.stateListenable,
    required this.mode,
    this.mystery,
    this.onPrevious,
    this.onNext,
  });

  @override
  State<PrayerDialog> createState() => _PrayerDialogState();
}

class _PrayerDialogState extends State<PrayerDialog> {
  static const Color _goldTitleColor = Color.fromARGB(255, 228, 207, 143);
  static const Color _closeIconColor = Color.fromARGB(255, 255, 192, 121);

  final ScrollController _scrollController = ScrollController();
  String? _lastContentKey;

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

  Widget _buildNavButton({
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
              child: Icon(Icons.close, color: _closeIconColor, size: 26),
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
        final String displayedPrayer = isMysteryMode
            ? 'Misterio'
            : liveState.prayer;
        final int? displayedMysteryOrder = liveState.currentMysteryOrder;

        final bool showMeditationView =
            isMysteryMode ||
            displayedPrayer.isEmpty ||
            displayedPrayer == 'Misterio';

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

        final bool canPrev = isMysteryMode
            ? liveState.canGoPreviousMystery
            : liveState.canGoPrevious;
        final bool canNext = isMysteryMode
            ? liveState.canGoNextMystery
            : liveState.canGoNext;

        return AlertDialog(
          // Ancla la ventana en la parte inferior para que el contenido crezca
          // hacia arriba y las flechas `<` / `>` queden siempre fijas en el mismo lugar.
          alignment: Alignment.bottomCenter,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 12.0,
            vertical: 16.0,
          ),
          backgroundColor: const Color.fromRGBO(29, 64, 76, 0.8),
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
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (displayedMysteryOrder != null) ...[
                      Text(
                        '$displayedMysteryOrderº Misterio',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.82),
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    Text(
                      meditation == null
                          ? 'Meditación no disponible'
                          : meditation.meditation,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(color: _goldTitleColor, fontSize: 20),
                    ),
                  ],
                ),
          content: SizedBox(
            // Ocupa siempre el máximo ancho disponible de la pantalla (respetando
            // insetPadding), manteniendo fijas las flechas en horizontal y vertical.
            width: MediaQuery.sizeOf(context).width,
            child: !showMeditationView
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
                            style: Theme.of(context).textTheme.bodyLarge
                                ?.copyWith(color: Colors.white, fontSize: 16),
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
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(color: Colors.white, fontSize: 16),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          actions: <Widget>[
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildNavButton(
                      tooltip: isMysteryMode
                          ? 'Misterio anterior'
                          : 'Oración anterior',
                      icon: Icons.chevron_left_rounded,
                      enabled: canPrev,
                      onTap: widget.onPrevious,
                    ),
                    _buildCloseButton(context),
                    _buildNavButton(
                      tooltip: isMysteryMode
                          ? 'Misterio siguiente'
                          : 'Oración siguiente',
                      icon: Icons.chevron_right_rounded,
                      enabled: canNext,
                      onTap: widget.onNext,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  isMysteryMode
                      ? 'Avance por misterios'
                      : 'Avance por oraciones',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.78),
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.3,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

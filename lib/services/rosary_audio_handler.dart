import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:santo_rosario/constants/app_constants.dart';
import 'package:santo_rosario/data/models/data.dart';

class RosaryAudioHandler extends BaseAudioHandler {
  final _prayerPlayer = AudioPlayer();
  final _backgroundPlayer = AudioPlayer();

  // Estado local para la secuencia
  int _counter = 0;
  int _orderPrayer = 0;
  int _orderMystery = 0;
  String? _mystery;
  bool _isBackgroundMusicPlaying = true;
  bool _isPrayersAudioPlaying = true;
  bool _isSessionActive = false;

  // Control de concurrencia para evitar carreras entre setAsset / completion
  int _playRequestId = 0;
  bool _isAdvancing = false;

  RosaryAudioHandler() {
    // Asegurar que la voz nunca quede en modo bucle.
    unawaited(_prayerPlayer.setLoopMode(LoopMode.off));

    // Escuchar cambios en el estado del reproductor de oraciones
    _prayerPlayer.playbackEventStream.listen(_broadcastState);
    _prayerPlayer.processingStateStream.listen((state) {
      if (state == ProcessingState.completed) {
        unawaited(_handlePlaybackCompleted());
      }
    });
  }

  // --- Métodos de Control ---

  @override
  Future<void> play() async {
    _isSessionActive = true;
    if (_isPrayersAudioPlaying) {
      await _playCurrentStep();
    }
    if (_isBackgroundMusicPlaying) {
      await _startBackgroundMusic();
    }
    _updatePlaybackState();
  }

  @override
  Future<void> pause() async {
    _isSessionActive = false;
    _playRequestId++;
    await _prayerPlayer.pause();
    await _backgroundPlayer.pause();
    _updatePlaybackState();
  }

  @override
  Future<void> stop() async {
    _isSessionActive = false;
    _playRequestId++;
    await _prayerPlayer.stop();
    await _backgroundPlayer.stop();
    playbackState.add(
      playbackState.value.copyWith(
        playing: false,
        processingState: AudioProcessingState.idle,
      ),
    );
    return super.stop();
  }

  @override
  Future<void> skipToNext() async {
    final wasPlaying = _prayerPlayer.playing || _isSessionActive;
    _incrementCounter();
    if (wasPlaying && _isPrayersAudioPlaying) {
      await _playCurrentStep();
    }
  }

  @override
  Future<void> skipToPrevious() async {
    final wasPlaying = _prayerPlayer.playing || _isSessionActive;
    _decrementCounter();
    if (wasPlaying && _isPrayersAudioPlaying) {
      await _playCurrentStep();
    }
  }

  // --- Lógica Interna del Rosario ---

  void updateParams({
    int? counter,
    int? orderPrayer,
    int? orderMystery,
    String? mystery,
    bool? isBackgroundMusicPlaying,
    bool? isPrayersAudioPlaying,
  }) {
    if (counter != null) _counter = counter;
    if (orderPrayer != null) _orderPrayer = orderPrayer;
    if (orderMystery != null) _orderMystery = orderMystery;
    if (mystery != null) _mystery = mystery;
    if (isBackgroundMusicPlaying != null &&
        isBackgroundMusicPlaying != _isBackgroundMusicPlaying) {
      _isBackgroundMusicPlaying = isBackgroundMusicPlaying;
      if (!_isBackgroundMusicPlaying) {
        _backgroundPlayer.pause();
      } else if (_isSessionActive) {
        _startBackgroundMusic();
      }
    }
    if (isPrayersAudioPlaying != null &&
        isPrayersAudioPlaying != _isPrayersAudioPlaying) {
      _isPrayersAudioPlaying = isPrayersAudioPlaying;
      if (!_isPrayersAudioPlaying) {
        _playRequestId++;
        _prayerPlayer.pause();
      } else if (_isSessionActive) {
        _playCurrentStep();
      }
    }

    _updateMediaItem();
  }

  Future<void> _playCurrentStep() async {
    final int requestId = ++_playRequestId;
    final int safeCounter = _counter.clamp(0, Data.rosaryBeadSteps.length - 1);
    final step = Data.rosaryBeadSteps[safeCounter];
    final prayers = step.prayers;
    final int safeOrderPrayer =
        prayers.isEmpty ? 0 : _orderPrayer.clamp(0, prayers.length - 1);
    final prayerLabel = prayers.isEmpty ? '' : prayers[safeOrderPrayer];

    String? assetPath;
    if (Data.prayersSounds.containsKey(prayerLabel)) {
      assetPath = Data.prayersSounds[prayerLabel];
    }

    if (prayerLabel == 'Misterio' && _mystery != null) {
      final int mysteryNum = (_orderMystery <= 0
              ? step.orderMystery
              : _orderMystery)
          .clamp(1, 5);
      final String soundMystery = '$_mystery$mysteryNum';
      assetPath = Data.prayersSounds[soundMystery];
    }

    if (assetPath != null) {
      try {
        // IMPORTANTE: Llamar a stop() antes de setAsset() destruye la instancia
        // interna del reproductor nativo/web. Esto evita un bug de
        // just_audio 0.10 + just_audio_web 0.4 donde _playlist reutiliza el
        // mismo ID y just_audio_web devuelve siempre el primer audio en caché
        // aunque cambie assetPath.
        // Como _broadcastState usa `_isSessionActive`, stop() no apaga el botón Play.
        await _prayerPlayer.stop();
        if (requestId != _playRequestId ||
            !_isSessionActive ||
            !_isPrayersAudioPlaying) {
          return;
        }

        await _prayerPlayer.setAsset(
          assetPath,
          initialPosition: Duration.zero,
        );
        if (requestId != _playRequestId ||
            !_isSessionActive ||
            !_isPrayersAudioPlaying) {
          return;
        }

        await _prayerPlayer.setLoopMode(LoopMode.off);
        if (requestId != _playRequestId ||
            !_isSessionActive ||
            !_isPrayersAudioPlaying) {
          return;
        }

        _updateMediaItem(title: prayerLabel);
        unawaited(
          _prayerPlayer.play().catchError((Object e, StackTrace st) {
            debugPrint(
              '[RosaryAudioHandler] Error al reproducir $assetPath: $e',
            );
          }),
        );
      } catch (e) {
        if (e is PlayerInterruptedException) return;
        debugPrint('[RosaryAudioHandler] Error setting asset ($assetPath): $e');
      }
    } else {
      // Si no hay asset, detener el audio y actualizar media item
      await _prayerPlayer.stop();
      _updateMediaItem(title: prayerLabel);
    }
  }

  Future<void> _startBackgroundMusic() async {
    if (_backgroundPlayer.playing) return;
    await _backgroundPlayer.setAsset(AppAssets.soundAveMariaBackground);
    await _backgroundPlayer.setLoopMode(LoopMode.all);
    await _backgroundPlayer.setVolume(AppAudio.backgroundMusicVolume);
    unawaited(_backgroundPlayer.play());
  }

  Future<void> _handlePlaybackCompleted() async {
    if (!_isSessionActive || !_isPrayersAudioPlaying || _isAdvancing) {
      return;
    }

    // Si estamos en la última cuenta y última oración, detenemos solo la oración.
    // Mantenemos la música de fondo activa.
    final step =
        Data.rosaryBeadSteps[_counter.clamp(0, Data.rosaryBeadSteps.length - 1)];
    if (_counter >= Data.rosaryBeadSteps.length - 1 &&
        _orderPrayer >= step.prayers.length - 1) {
      await _prayerPlayer.pause();
      return;
    }

    _isAdvancing = true;
    try {
      _incrementCounter();
      await _playCurrentStep();
    } finally {
      _isAdvancing = false;
    }
  }

  void _incrementCounter() {
    final step =
        Data.rosaryBeadSteps[_counter.clamp(0, Data.rosaryBeadSteps.length - 1)];
    if (_orderPrayer < step.prayers.length - 1) {
      _orderPrayer++;
    } else {
      if (_counter < Data.rosaryBeadSteps.length - 1) {
        _counter++;
        _orderPrayer = 0;
      }
    }
    // Sincronizar el misterio con la nueva cuenta
    _orderMystery = Data.rosaryBeadSteps[_counter].orderMystery;
    _updateMediaItem();
  }

  void _decrementCounter() {
    if (_orderPrayer > 0) {
      _orderPrayer--;
    } else if (_counter > 0) {
      _counter--;
      // Al volver atrás, empezamos por la última oración de la cuenta anterior
      final prevStep = Data.rosaryBeadSteps[_counter];
      _orderPrayer = prevStep.prayers.length - 1;
    }
    // Sincronizar el misterio con la nueva cuenta
    _orderMystery = Data.rosaryBeadSteps[_counter].orderMystery;
    _updateMediaItem();
  }

  void _updateMediaItem({String? title}) {
    final step =
        Data.rosaryBeadSteps[_counter.clamp(0, Data.rosaryBeadSteps.length - 1)];
    final label =
        title ?? step.prayers[_orderPrayer.clamp(0, step.prayers.length - 1)];

    mediaItem.add(
      MediaItem(
        id: 'rosary_step_${_counter}_$_orderPrayer',
        album: 'Santo Rosario - $_mystery',
        title: label,
        artist: 'Santo Rosario',
        duration: _prayerPlayer.duration,
        extras: {
          'counter': _counter,
          'orderPrayer': _orderPrayer,
          'orderMystery': _orderMystery,
        },
      ),
    );
  }

  void _updatePlaybackState() {
    _broadcastState(_prayerPlayer.playbackEvent);
  }

  void _broadcastState(PlaybackEvent event) {
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (_isSessionActive) MediaControl.pause else MediaControl.play,
          MediaControl.stop,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 3],
        processingState: const {
          ProcessingState.idle: AudioProcessingState.idle,
          ProcessingState.loading: AudioProcessingState.loading,
          ProcessingState.buffering: AudioProcessingState.buffering,
          ProcessingState.ready: AudioProcessingState.ready,
          ProcessingState.completed: AudioProcessingState.completed,
        }[_prayerPlayer.processingState]!,
        playing: _isSessionActive,
        updatePosition: _prayerPlayer.position,
        bufferedPosition: _prayerPlayer.bufferedPosition,
        speed: _prayerPlayer.speed,
        queueIndex: event.currentIndex,
      ),
    );
  }
}

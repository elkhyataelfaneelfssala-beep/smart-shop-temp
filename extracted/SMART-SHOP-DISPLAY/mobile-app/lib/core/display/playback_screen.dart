import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'playback_controller.dart';
import 'playback_plan.dart';

/// Renders a cyclic, full-screen image/video playback plan.
class PlaybackScreen extends StatefulWidget {
  const PlaybackScreen({
    super.key,
    required this.items,
    required this.baseDirectory,
    this.itemBuilder,
  });

  final Iterable<PlaybackPlanItem> items;
  final String baseDirectory;

  /// Optional content builder for tests and custom playback surfaces.
  ///
  /// The callback must be invoked when the item has finished.
  final Widget Function(PlaybackPlanItem item, VoidCallback onFinished)?
      itemBuilder;

  @override
  State<PlaybackScreen> createState() => _PlaybackScreenState();
}

class _PlaybackScreenState extends State<PlaybackScreen> {
  late final PlaybackController _playbackController;
  Timer? _itemTimer;
  VideoPlayerController? _videoController;
  VoidCallback? _videoListener;
  PlaybackPlanItem? _activeItem;
  int _itemGeneration = 0;
  bool _transitionStarted = false;

  @override
  void initState() {
    super.initState();
    _playbackController = PlaybackController(widget.items);
    _activateCurrentItem();
  }

  File _fileFor(PlaybackPlanItem item) {
    return File(
      '${widget.baseDirectory}${Platform.pathSeparator}${item.filePath}',
    );
  }

  void _activateCurrentItem() {
    final item = _playbackController.current;
    _activeItem = item;
    _transitionStarted = false;
    final generation = ++_itemGeneration;

    _itemTimer?.cancel();
    _itemTimer = null;
    _disposeVideoController();

    if (item == null) {
      return;
    }

    final durationMs = item.durationMs;
    if (durationMs != null && durationMs > 0) {
      _itemTimer = Timer(
        Duration(milliseconds: durationMs),
        () => _finishCurrentItem(generation),
      );
    }

    if (item.mediaType == PlaybackMediaType.video &&
        widget.itemBuilder == null) {
      _initializeVideo(item, generation);
    }
  }

  Future<void> _initializeVideo(
    PlaybackPlanItem item,
    int generation,
  ) async {
    final videoController = VideoPlayerController.file(_fileFor(item));
    _videoController = videoController;
    final listener = () => _handleVideoUpdate(
          videoController,
          generation,
        );
    _videoListener = listener;
    videoController.addListener(listener);

    try {
      await videoController.initialize();
      if (!mounted ||
          generation != _itemGeneration ||
          !identical(_videoController, videoController)) {
        return;
      }
      await videoController.play();
      if (!mounted ||
          generation != _itemGeneration ||
          !identical(_videoController, videoController)) {
        return;
      }
      setState(() {});
      _handleVideoUpdate(videoController, generation);
    } catch (_) {
      _finishCurrentItem(generation);
    }
  }

  void _handleVideoUpdate(
    VideoPlayerController videoController,
    int generation,
  ) {
    if (!mounted ||
        generation != _itemGeneration ||
        !identical(_videoController, videoController)) {
      return;
    }

    final value = videoController.value;
    if (value.hasError || value.isCompleted) {
      _finishCurrentItem(generation);
    }
  }

  void _finishCurrentItem(int generation) {
    if (!mounted ||
        generation != _itemGeneration ||
        _transitionStarted) {
      return;
    }

    _transitionStarted = true;
    _itemTimer?.cancel();
    _itemTimer = null;
    _disposeVideoController();

    setState(() {
      _playbackController.advance();
      _activateCurrentItem();
    });
  }

  void _disposeVideoController() {
    final controller = _videoController;
    final listener = _videoListener;
    _videoController = null;
    _videoListener = null;
    if (controller != null) {
      if (listener != null) {
        controller.removeListener(listener);
      }
      unawaited(controller.dispose());
    }
  }

  @override
  void dispose() {
    _itemGeneration++;
    _itemTimer?.cancel();
    _itemTimer = null;
    _disposeVideoController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final item = _activeItem;
    if (item == null) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Text(
            'لا توجد قائمة عرض نشطة',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontSize: 22),
          ),
        ),
      );
    }

    final builder = widget.itemBuilder;
    if (builder != null) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: SizedBox.expand(
          child: builder(item, () => _finishCurrentItem(_itemGeneration)),
        ),
      );
    }

    if (item.mediaType == PlaybackMediaType.image) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: SizedBox.expand(
          child: Image.file(
            _fileFor(item),
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                _finishCurrentItem(_itemGeneration);
              });
              return const ColoredBox(color: Colors.black);
            },
          ),
        ),
      );
    }

    final videoController = _videoController;
    final isReady = videoController != null &&
        videoController.value.isInitialized &&
        !videoController.value.hasError;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SizedBox.expand(
        child: isReady
            ? Center(
                child: AspectRatio(
                  aspectRatio: videoController.value.aspectRatio,
                  child: VideoPlayer(videoController),
                ),
              )
            : const Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
      ),
    );
  }
}

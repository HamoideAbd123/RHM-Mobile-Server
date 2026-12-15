import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

class RhmAudioLibraryScreen extends StatefulWidget {
  const RhmAudioLibraryScreen({super.key});

  @override
  State<RhmAudioLibraryScreen> createState() => _RhmAudioLibraryScreenState();
}

class _RhmAudioLibraryScreenState extends State<RhmAudioLibraryScreen> {
  final AudioRecorder _recorder = AudioRecorder();
  final AudioPlayer _player = AudioPlayer();
  final Stopwatch _stopwatch = Stopwatch();
  StreamSubscription<PlayerState>? _playerSubscription;
  Timer? _ticker;
  Directory? _directory;
  List<File> _recordings = [];
  String? _recordingPath;
  String? _playingPath;
  String? _error;
  String _status = 'التسجيلات محفوظة محلياً على هذا الهاتف فقط.';
  bool _loading = true;
  bool _recording = false;
  bool _busy = false;
  bool _playing = false;
  int _elapsedSeconds = 0;

  @override
  void initState() {
    super.initState();
    _playerSubscription = _player.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() {
        _playing = state.playing;
        if (state.processingState == ProcessingState.completed) {
          _playingPath = null;
        }
      });
    });
    _loadRecordings();
  }

  Future<Directory> _audioDirectory() async {
    final root = await getApplicationDocumentsDirectory();
    final directory = Directory('${root.path}/audio-recordings');
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory;
  }

  Future<void> _loadRecordings() async {
    if (mounted) setState(() => _loading = true);
    try {
      final directory = await _audioDirectory();
      final files = directory
          .listSync(followLinks: false)
          .whereType<File>()
          .where((file) => file.path.toLowerCase().endsWith('.m4a'))
          .toList();
      files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      if (!mounted) return;
      setState(() {
        _directory = directory;
        _recordings = files;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'تعذر فتح مجلد التسجيلات المحلي.';
      });
    }
  }

  Future<void> _startRecording() async {
    if (_busy || _recording) return;
    setState(() {
      _busy = true;
      _error = null;
      _status = 'جارٍ طلب إذن الميكروفون…';
    });
    try {
      final allowed = await _recorder.hasPermission();
      if (!allowed) {
        throw StateError('Microphone permission denied');
      }
      await _player.stop();
      _playingPath = null;
      final directory = _directory ?? await _audioDirectory();
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '')
          .replaceAll('-', '')
          .replaceAll('.', '');
      final path = '${directory.path}/rhm_voice_$stamp.m4a';
      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 64000,
          sampleRate: 24000,
          numChannels: 1,
          autoGain: true,
          echoCancel: true,
          noiseSuppress: true,
        ),
        path: path,
      );
      if (!mounted) {
        await _recorder.cancel();
        return;
      }
      _stopwatch
        ..reset()
        ..start();
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _elapsedSeconds = _stopwatch.elapsed.inSeconds);
        if (_elapsedSeconds >= 1800) {
          unawaited(_stopRecording());
        }
      });
      setState(() {
        _recordingPath = path;
        _recording = true;
        _status = 'جارٍ التسجيل. أوقفه لحفظ الملف أو ألغِه لحذفه.';
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'تعذر بدء التسجيل. تحقق من إذن الميكروفون وتوفر مساحة تخزين.';
          _status = 'لم يبدأ التسجيل.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stopRecording() async {
    if (!_recording || _busy) return;
    setState(() {
      _busy = true;
      _status = 'جارٍ حفظ التسجيل…';
    });
    _ticker?.cancel();
    _stopwatch.stop();
    try {
      final path = await _recorder.stop();
      if (path != null && path.isNotEmpty && await File(path).exists()) {
        await _loadRecordings();
        if (mounted) {
          setState(() {
            _status = 'تم حفظ التسجيل في المكتبة المحلية.';
            _recordingPath = null;
            _recording = false;
          });
        }
      } else {
        throw StateError('Recorder returned no file');
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'تعذر حفظ التسجيل. حاول مرة أخرى.';
          _status = 'فشل حفظ الملف.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _recording = false;
          _recordingPath = null;
        });
      }
    }
  }

  Future<void> _cancelRecording() async {
    if (!_recording || _busy) return;
    setState(() => _busy = true);
    _ticker?.cancel();
    _stopwatch.stop();
    try {
      await _recorder.cancel();
      if (mounted) {
        setState(() {
          _recording = false;
          _recordingPath = null;
          _elapsedSeconds = 0;
          _status = 'تم إلغاء التسجيل وحذف الملف المؤقت.';
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر إلغاء التسجيل.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _togglePlayback(File file) async {
    if (_busy || _recording) return;
    try {
      if (_playingPath == file.path && _playing) {
        await _player.pause();
        return;
      }
      if (_playingPath == file.path) {
        await _player.play();
        return;
      }
      await _player.stop();
      await _player.setFilePath(file.path);
      if (!mounted) return;
      setState(() {
        _playingPath = file.path;
        _error = null;
      });
      unawaited(_player.play());
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'تعذر تشغيل هذا التسجيل. قد يكون الملف غير صالح.');
      }
    }
  }

  Future<void> _deleteRecording(File file) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('حذف التسجيل؟'),
        content: const Text('سيُحذف الملف من هذا الهاتف نهائياً.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      if (_playingPath == file.path) {
        await _player.stop();
        _playingPath = null;
      }
      await file.delete();
      await _loadRecordings();
      if (mounted) setState(() => _status = 'تم حذف التسجيل.');
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر حذف التسجيل.');
    }
  }

  String _formatDuration(int seconds) {
    final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
    final remainder = (seconds % 60).toString().padLeft(2, '0');
    return '$minutes:$remainder';
  }

  String _formatSize(int bytes) {
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String _fileTitle(File file) {
    final modified = file.lastModifiedSync().toLocal();
    final date = '${modified.year}/${modified.month.toString().padLeft(2, '0')}/${modified.day.toString().padLeft(2, '0')}';
    final time = '${modified.hour.toString().padLeft(2, '0')}:${modified.minute.toString().padLeft(2, '0')}';
    return 'تسجيل صوتي — $date $time';
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _stopwatch.stop();
    _playerSubscription?.cancel();
    if (_recording) unawaited(_recorder.cancel());
    unawaited(_recorder.dispose());
    unawaited(_player.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('مكتبة التسجيلات الصوتية'),
        actions: [
          IconButton(
            tooltip: 'تحديث القائمة',
            onPressed: _loading || _recording ? null : _loadRecordings,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Row(
                          children: [
                            Icon(Icons.shield_outlined),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'خصوصية التسجيلات',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'تُحفظ الملفات داخل مساحة التطبيق على هذا الهاتف فقط. لا تُرفع إلى خادم RHM ولا تُرسل إلى أي مزوّد صوتي.',
                          style: TextStyle(height: 1.5),
                        ),
                        const SizedBox(height: 12),
                        if (_recording) ...[
                          Text(
                            '● جارٍ التسجيل  ${_formatDuration(_elapsedSeconds)}',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: _busy ? null : _stopRecording,
                                  icon: const Icon(Icons.stop_rounded),
                                  label: const Text('إيقاف وحفظ'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                onPressed: _busy ? null : _cancelRecording,
                                icon: const Icon(Icons.close_rounded),
                                label: const Text('إلغاء'),
                              ),
                            ],
                          ),
                        ] else
                          FilledButton.icon(
                            onPressed: _busy ? null : _startRecording,
                            icon: const Icon(Icons.mic_none_rounded),
                            label: Text(_busy ? 'يرجى الانتظار…' : 'بدء تسجيل صوتي'),
                          ),
                        const SizedBox(height: 8),
                        Text(
                          _status,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            _error!,
                            style: TextStyle(color: Theme.of(context).colorScheme.error),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'التسجيلات المحفوظة',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    Text('${_recordings.length}'),
                  ],
                ),
                const SizedBox(height: 8),
                if (_recordings.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Column(
                        children: [
                          Icon(Icons.library_music_outlined, size: 34),
                          SizedBox(height: 8),
                          Text('لا توجد تسجيلات بعد.'),
                          SizedBox(height: 4),
                          Text(
                            'ابدأ تسجيلاً جديداً وسيظهر هنا بعد حفظه.',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  ..._recordings.map((file) {
                    final active = _playingPath == file.path;
                    final size = file.lengthSync();
                    return Card(
                      child: ListTile(
                        leading: const CircleAvatar(
                          child: Icon(Icons.audio_file_outlined),
                        ),
                        title: Text(
                          _fileTitle(file),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(_formatSize(size)),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: active && _playing ? 'إيقاف مؤقت' : 'تشغيل',
                              onPressed: _busy || _recording
                                  ? null
                                  : () => _togglePlayback(file),
                              icon: Icon(
                                active && _playing
                                    ? Icons.pause_circle_outline
                                    : Icons.play_circle_outline,
                              ),
                            ),
                            IconButton(
                              tooltip: 'حذف التسجيل',
                              onPressed: _recording ? null : () => _deleteRecording(file),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                const SizedBox(height: 8),
                Text(
                  'التسجيلات محفوظة في مجلد التطبيق الخاص، ولا يمكن الوصول إليها من التطبيقات الأخرى دون تصدير صريح.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.5),
                ),
              ],
            ),
    );
  }
}

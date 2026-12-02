import 'dart:convert';
import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/camera_service.dart';

class ChatDashboard extends StatefulWidget {
  final String? initialSessionId;
  final String? partnerEmail;

  const ChatDashboard({super.key, this.initialSessionId, this.partnerEmail});

  @override
  State<ChatDashboard> createState() => _ChatDashboardState();
}

class _ChatDashboardState extends State<ChatDashboard>
    with TickerProviderStateMixin {
  static const String _baseUrl = 'https://handy-talk.onrender.com';

  static const Color bgColor = Color(0xFF0B0F19);
  static const Color primaryBlue = Color(0xFF6366F1);
  static const Color accentCyan = Color(0xFF06B6D4);
  static const Color successGreen = Color(0xFF10B981);

  String _sessionId = '';
  String _userId = '';
  String _myName = '';
  bool _isConnected = false;
  bool _isJoining = false;
  int _userCount = 1;
  Timer? _statusTimer;
  late final Future<void> _userDetailsReady;

  bool _isRoleSelected = false;
  String _mode = 'sign';

  final TextEditingController _joinController = TextEditingController();
  final TextEditingController _textController = TextEditingController();
  final FocusNode _joinFocusNode = FocusNode();

  WebSocketChannel? _channel;

  CameraService? _cameraService;
  String _predictedGloss = 'Waiting...';

  String _partnerName = 'Partner';
  String? _partnerPic;

  List<String> _sentenceWords = [];
  String _lastDetectedWord = '';
  DateTime _lastDetectionTime = DateTime.now();

  Map<String, dynamic>? _latestIncoming;

  VideoPlayerController? _videoController;
  List<String> _videoQueue = [];
  int _videoIndex = 0;
  bool _videoNotFound = false;

  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _isListening = false;
  bool _speechEnabled = false;

  final FlutterTts _flutterTts = FlutterTts();
  bool _ttsEnabled = true;

  late AnimationController _scanController;
  late AnimationController _floatController;

  @override
  void initState() {
    super.initState();
    _userDetailsReady = _loadUserDetails();

    if (widget.initialSessionId != null) {
      _sessionId = widget.initialSessionId!;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        try {
          await _userDetailsReady;
          if (!mounted) return;
          _connectWebSocket();
          _startStatusPolling();
        } catch (e) {
          _showError('Unable to load your account details: $e');
        }
      });
    }

    _scanController =
        AnimationController(vsync: this, duration: const Duration(seconds: 2))
          ..repeat(reverse: true);
    _floatController =
        AnimationController(vsync: this, duration: const Duration(seconds: 3))
          ..repeat(reverse: true);

    _initSpeech();
    _initTts();
  }

  Future<void> _loadUserDetails() async {
    final prefs = await SharedPreferences.getInstance();
    _myName = prefs.getString('name') ?? 'User';
    _userId = prefs.getString('email') ??
        'user_${DateTime.now().millisecondsSinceEpoch}';
  }

  void _initTts() async {
    final prefs = await SharedPreferences.getInstance();
    _ttsEnabled = prefs.getBool('tts_enabled') ?? true;
    await _flutterTts.setLanguage("en-US");
    await _flutterTts.setSpeechRate(0.5);
  }

  void _speak(String text) async {
    if (_ttsEnabled && text.isNotEmpty) {
      await _flutterTts.speak(text);
    }
  }

  void _initSpeech() async {
    try {
      _speechEnabled = await _speech.initialize(
        onError: (val) => debugPrint('Speech Error: $val'),
        onStatus: (val) => debugPrint('Speech Status: $val'),
      );
      setState(() {});
    } catch (e) {
      debugPrint('Speech Init Error: $e');
    }
  }

  void _startListening() async {
    if (!_speechEnabled) {
      _showError('Speech recognition not available.');
      return;
    }
    _textController.clear();
    setState(() => _isListening = true);
    await _speech.listen(
        onResult: _onSpeechResult, listenFor: const Duration(seconds: 30));
  }

  void _stopListening() async {
    setState(() => _isListening = false);
    await _speech.stop();
  }

  void _onSpeechResult(SpeechRecognitionResult result) {
    setState(() => _textController.text = result.recognizedWords);
    if (result.finalResult) setState(() => _isListening = false);
  }

  Future<void> _createNewSession() async {
    setState(() => _isJoining = true);
    String customCode = _joinController.text.trim();

    try {
      await _userDetailsReady;
      final response = await http.post(
        Uri.parse('$_baseUrl/api/session/create'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'user_id': _userId,
          'session_id': customCode.isNotEmpty ? customCode : null,
        }),
      );

      if (response.statusCode == 200) {
        var data = jsonDecode(response.body);
        await _enterSession(data['session_id']);
      } else {
        var error = jsonDecode(response.body);
        _showError(error['detail'] ?? 'Failed to create session');
      }
    } catch (e) {
      _showError('Error: $e');
    } finally {
      if (mounted) setState(() => _isJoining = false);
    }
  }

  Future<void> _joinSession(String sessionId) async {
    setState(() => _isJoining = true);
    try {
      await _userDetailsReady;
      final response = await http.post(
        Uri.parse('$_baseUrl/api/session/join'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'session_id': sessionId, 'user_id': _userId}),
      );
      if (response.statusCode == 200) {
        await _enterSession(sessionId);
      } else {
        _showError(
            'Failed to join session (${response.statusCode}): ${response.body}');
      }
    } catch (e) {
      _showError('Error: $e');
    } finally {
      if (mounted) setState(() => _isJoining = false);
    }
  }

  Future<void> _enterSession(String sessionId) async {
    if (!mounted) return;
    setState(() {
      _sessionId = sessionId;
      _isConnected = false;
    });
    _connectWebSocket();
    _startStatusPolling();
  }

  void _selectRole(String role) async {
    setState(() {
      _mode = role;
      _isRoleSelected = true;
    });
    if (_mode == 'sign') await _initCameraIfNeeded();
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg),
        backgroundColor: Colors.redAccent,
        behavior: SnackBarBehavior.floating));
  }

  void _connectWebSocket() {
    if (_userId.isEmpty || _sessionId.isEmpty) {
      _showError('Your account or session code is missing. Please try again.');
      return;
    }

    final uri = Uri.parse(
      '$_baseUrl/ws/${Uri.encodeComponent(_sessionId)}/${Uri.encodeComponent(_userId)}',
    ).replace(scheme: 'wss');
    final channel = WebSocketChannel.connect(uri);
    _channel = channel;
    channel.stream.listen(
      (data) {
        if (!mounted) return;
        var message = jsonDecode(data) as Map<String, dynamic>;

        if (message['type'] == 'system') {
          if (message['partner_name'] != null) {
            setState(() {
              _partnerName = message['partner_name'];
              _partnerPic = message['partner_pic'];
            });
          }
          return;
        }
        if (message['type'] == 'profile') {
          setState(() {
            _partnerName = message['partner_name'] ?? _partnerName;
            _partnerPic = message['partner_pic'] ?? _partnerPic;
          });
          return;
        }

        setState(() => _latestIncoming = message);

        if (message['kind'] == 'sign' && message['english'] != null) {
          _speak(message['english']);
        }

        List<String> videos = List<String>.from(message['videos'] ?? []);
        if (message['kind'] == 'speak' && videos.isNotEmpty) {
          List<String> words = (message['gloss'] as String? ?? '')
              .split(' ')
              .where((w) => w.isNotEmpty)
              .toList();
          _playVideoSequence(words);
        }
      },
      onError: (error) {
        debugPrint('WebSocket error: $error');
        if (mounted) {
          setState(() => _isConnected = false);
          _showError(
              'Could not connect to this session. Check the code and try again.');
        }
      },
      onDone: () {
        if (mounted) setState(() => _isConnected = false);
      },
    );
    channel.ready.then((_) {
      if (mounted) setState(() => _isConnected = true);
    }).catchError((Object error) {
      debugPrint('WebSocket connection failed: $error');
      if (mounted) {
        setState(() => _isConnected = false);
        _showError(
            'Could not connect to this session. Check the code and try again.');
      }
    });
  }

  void _sendRaw(Map<String, dynamic> message) {
    if (_channel == null) {
      _showError('Not connected to server yet.');
      return;
    }
    _channel!.sink.add(jsonEncode(message));
  }

  void _startStatusPolling() {
    _statusTimer?.cancel();
    _statusTimer = Timer.periodic(const Duration(seconds: 3), (_) async {
      try {
        final response = await http
            .get(Uri.parse('$_baseUrl/api/session/$_sessionId/status'));
        if (response.statusCode == 200) {
          var data = jsonDecode(response.body);
          if (mounted) setState(() => _userCount = data['user_count'] ?? 1);
        }
      } catch (_) {}
    });
  }

  Future<void> _initCameraIfNeeded() async {
    if (_cameraService != null) return;
    try {
      _cameraService = CameraService();
      await _cameraService!.initialize();
      _cameraService!.startListening(_onGlossDetected);
      if (mounted) setState(() {});
    } catch (e) {
      _showError('Camera error: $e');
    }
  }

  Future<void> _onGlossDetected(String gloss) async {
    if (!mounted) return;
    if (gloss == 'Waiting...' ||
        gloss == 'No sign detected' ||
        gloss.startsWith('Skipped')) return;

    final now = DateTime.now();
    if (gloss == _lastDetectedWord &&
        now.difference(_lastDetectionTime).inMilliseconds < 2500) return;

    _lastDetectedWord = gloss;
    _lastDetectionTime = now;

    setState(() {
      _predictedGloss = gloss;
      _sentenceWords.add(gloss.toUpperCase());
    });

    String fullGlossSentence = _sentenceWords.join(' ');
    String english = fullGlossSentence;

    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/api/translate-gloss'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'gloss': fullGlossSentence}),
      );
      if (response.statusCode == 200) {
        english = jsonDecode(response.body)['english'] ?? fullGlossSentence;
      }
    } catch (e) {
      debugPrint('translate-gloss error: $e');
    }

    // 1. Send to Partner first
    _sendRaw({
      'kind': 'sign',
      'gloss': fullGlossSentence,
      'english': english,
      'timestamp': DateTime.now().toIso8601String(),
    });
  }

  Future<void> _sendTextMessage() async {
    if (_textController.text.trim().isEmpty) return;
    String text = _textController.text.trim();
    _textController.clear();
    if (_isListening) _stopListening();

    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/api/english-to-isl'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'text': text}),
      );
      String gloss = text.toUpperCase();
      List<String> videos = [];
      if (response.statusCode == 200) {
        var data = jsonDecode(response.body);
        gloss = data['gloss'] ?? gloss;
        videos = List<String>.from(data['videos'] ?? []);
      }

      // 1. Send to Partner first
      _sendRaw({
        'kind': 'speak',
        'text': text,
        'gloss': gloss,
        'videos': videos,
        'timestamp': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      _showError('Error sending: $e');
    }
  }

  void _playVideoSequence(List<String> glossWords) {
    _videoController?.dispose();
    _videoController = null;
    _videoQueue = glossWords;
    _videoIndex = 0;
    _videoNotFound = false;
    _playNextVideo();
  }

  void _playNextVideo() {
    if (_videoQueue.isEmpty) return;
    if (_videoIndex >= _videoQueue.length) _videoIndex = 0;

    String word = _videoQueue[_videoIndex];
    _tryLoadVideo('assets/videos/$word.mp4', () {
      _tryLoadVideo('assets/videos/${word.toLowerCase()}.mp4', () {
        setState(() {
          _videoNotFound = true;
          _videoIndex++;
        });
        Future.delayed(const Duration(milliseconds: 500), () {
          if (mounted) _playNextVideo();
        });
      });
    });
  }

  void _tryLoadVideo(String assetPath, VoidCallback onFail) {
    final controller = VideoPlayerController.asset(assetPath);
    controller.initialize().then((_) {
      if (!mounted) return;
      setState(() {
        _videoController?.dispose();
        _videoController = controller;
        _videoNotFound = false;
      });
      controller.play();
      controller.addListener(() {
        if (controller.value.isCompleted) {
          _videoIndex++;
          _playNextVideo();
        }
      });
    }).catchError((_) => onFail());
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    _channel?.sink.close();
    _cameraService?.dispose();
    _videoController?.dispose();
    _textController.dispose();
    _joinController.dispose();
    _joinFocusNode.dispose();
    _scanController.dispose();
    _floatController.dispose();
    _speech.stop();
    _flutterTts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _sessionId.isEmpty
        ? _buildStartScreen()
        : (!_isRoleSelected ? _buildRoleSelectionScreen() : _buildMainScreen());
  }

  Widget _buildRoleSelectionScreen() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final foreground = Theme.of(context).colorScheme.onSurface;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isDark
                ? const [Color(0xFF0B0F19), Color(0xFF17153B)]
                : const [Color(0xFFF5F7FB), Color(0xFFE6E9FF)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('How do you want to communicate?',
                  style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: foreground)),
              const SizedBox(height: 40),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  GestureDetector(
                    onTap: () => _selectRole('sign'),
                    child: Container(
                      width: 150,
                      height: 200,
                      margin: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                          color: primaryBlue.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: primaryBlue, width: 2)),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.sign_language,
                              size: 60, color: primaryBlue),
                          const SizedBox(height: 16),
                          Text('I want to Sign',
                              style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: foreground))
                        ],
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _selectRole('speak'),
                    child: Container(
                      width: 150,
                      height: 200,
                      margin: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: BoxDecoration(
                          color: accentCyan.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: accentCyan, width: 2)),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.text_fields,
                              size: 60, color: accentCyan),
                          const SizedBox(height: 16),
                          Text('I want to Speak',
                              style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                  color: foreground))
                        ],
                      ),
                    ),
                  ),
                ],
              )
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStartScreen() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final foreground = Theme.of(context).colorScheme.onSurface;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isDark
                ? const [
                    Color(0xFF0B0F19),
                    Color(0xFF17153B),
                    Color(0xFF0B0F19)
                  ]
                : const [
                    Color(0xFFF5F7FB),
                    Color(0xFFE6E9FF),
                    Color(0xFFF5F7FB)
                  ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
                child: Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxWidth: 420),
                  padding: const EdgeInsets.all(40),
                  decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.03),
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(
                          color: Colors.white.withOpacity(0.1), width: 1.5)),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedBuilder(
                        animation: _floatController,
                        builder: (context, child) => Transform.translate(
                            offset:
                                Offset(0, -8 + (8 * _floatController.value)),
                            child: child),
                        child: Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: primaryBlue.withOpacity(0.1),
                                boxShadow: [
                                  BoxShadow(
                                      color: primaryBlue.withOpacity(0.2),
                                      blurRadius: 30,
                                      spreadRadius: 10)
                                ]),
                            child: const Icon(Icons.sign_language,
                                size: 60, color: primaryBlue)),
                      ),
                      const SizedBox(height: 24),
                      Text('Handy Talk',
                          style: TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.5,
                              color: foreground)),
                      const SizedBox(height: 8),
                      Text('Real-time ISL Communication',
                          style: TextStyle(
                              color: foreground.withOpacity(0.6),
                              fontSize: 16,
                              letterSpacing: 1.2)),
                      const SizedBox(height: 48),
                      TextField(
                        controller: _joinController,
                        focusNode: _joinFocusNode,
                        textAlign: TextAlign.center,
                        keyboardType: TextInputType.number,
                        maxLength: 4,
                        style: TextStyle(
                            fontSize: 32,
                            letterSpacing: 16,
                            fontWeight: FontWeight.bold,
                            color: foreground),
                        decoration: InputDecoration(
                            counterText: "",
                            hintText: '----',
                            hintStyle: TextStyle(
                                color: foreground.withOpacity(0.3),
                                letterSpacing: 16),
                            filled: true,
                            fillColor: isDark
                                ? Colors.black.withOpacity(0.4)
                                : Colors.white,
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 20),
                            enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(20),
                                borderSide: BorderSide(
                                    color: foreground.withOpacity(0.1))),
                            focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(20),
                                borderSide: const BorderSide(
                                    color: accentCyan, width: 2))),
                      ),
                      const SizedBox(height: 32),
                      if (_isJoining)
                        const CircularProgressIndicator(color: accentCyan)
                      else ...[
                        SizedBox(
                            width: double.infinity,
                            height: 56,
                            child: ElevatedButton(
                                onPressed: () {
                                  String sid = _joinController.text.trim();
                                  if (RegExp(r'^[0-9]{4}$').hasMatch(sid)) {
                                    _joinFocusNode.unfocus();
                                    _joinSession(sid);
                                  } else {
                                    _showError('Please enter a 4-digit code');
                                  }
                                },
                                style: ElevatedButton.styleFrom(
                                    backgroundColor: primaryBlue,
                                    foregroundColor: Colors.white,
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(20))),
                                child: const Text('Join Session',
                                    style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold)))),
                        const SizedBox(height: 16),
                        SizedBox(
                            width: double.infinity,
                            height: 56,
                            child: OutlinedButton(
                                onPressed: _createNewSession,
                                style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    side: const BorderSide(
                                        color: accentCyan, width: 1.5),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(20)),
                                    backgroundColor:
                                        accentCyan.withOpacity(0.05)),
                                child: const Text('Create New Session',
                                    style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold)))),
                      ]
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMainScreen() {
    final foreground = Theme.of(context).colorScheme.onSurface;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Row(
          children: [
            _buildPulsingDot(),
            const SizedBox(width: 12),
            CircleAvatar(
              radius: 18,
              backgroundColor: primaryBlue,
              backgroundImage: _partnerPic != null && _partnerPic!.isNotEmpty
                  ? NetworkImage(_partnerPic!)
                  : null,
              child: _partnerPic == null || _partnerPic!.isEmpty
                  ? const Icon(Icons.person, color: Colors.white, size: 20)
                  : null,
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_userCount > 2 ? 'Group session' : _partnerName,
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: foreground)),
                Text('Room: $_sessionId',
                    style: TextStyle(
                        fontSize: 12, color: foreground.withOpacity(0.6))),
              ],
            ),
          ],
        ),
        actions: [
          IconButton(
              icon: const Icon(Icons.swap_horiz, color: Colors.white70),
              tooltip: 'Switch Mode',
              onPressed: () {
                setState(() {
                  _isRoleSelected = false;
                  if (_mode == 'sign') _cameraService?.pause();
                });
              }),
          Container(
              margin: const EdgeInsets.only(right: 16),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20)),
              child: Row(children: [
                const Icon(Icons.people, size: 16, color: Colors.white70),
                const SizedBox(width: 6),
                Text('$_userCount',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold))
              ])),
        ],
      ),
      body: Column(
        children: [
          const SizedBox(height: 16),
          Expanded(
              flex: 3,
              child: _mode == 'sign' ? _buildSignInput() : _buildSpeakInput()),
          const SizedBox(height: 16),
          Expanded(flex: 2, child: _buildIncomingPanel()),
        ],
      ),
    );
  }

  Widget _buildPulsingDot() {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.5, end: 1.0),
      duration: const Duration(milliseconds: 800),
      curve: Curves.easeInOut,
      builder: (context, value, child) => Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: (_isConnected ? successGreen : Colors.redAccent)
                  .withOpacity(value),
              boxShadow: [
                BoxShadow(
                    color: (_isConnected ? successGreen : Colors.redAccent)
                        .withOpacity(0.5 * value),
                    blurRadius: 10,
                    spreadRadius: 2)
              ])),
    );
  }

  Widget _buildSignInput() {
    final foreground = Theme.of(context).colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  border:
                      Border.all(color: accentCyan.withOpacity(0.3), width: 2),
                  boxShadow: [
                    BoxShadow(
                        color: accentCyan.withOpacity(0.1),
                        blurRadius: 20,
                        spreadRadius: 2)
                  ]),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                children: [
                  Positioned.fill(
                      child: _cameraService != null &&
                              _cameraService!.isInitialized
                          ? FittedBox(
                              fit: BoxFit.cover,
                              child: SizedBox(
                                  width: 640,
                                  height: 480,
                                  child: _cameraService!.buildPreview()))
                          : const Center(
                              child: CircularProgressIndicator(
                                  color: accentCyan))),
                  AnimatedBuilder(
                      animation: _scanController,
                      builder: (context, child) => Positioned(
                          top: _scanController.value * 400,
                          left: 0,
                          right: 0,
                          child: Container(
                              height: 2,
                              decoration: BoxDecoration(
                                  gradient: LinearGradient(colors: [
                                    Colors.transparent,
                                    accentCyan.withOpacity(0.8),
                                    Colors.transparent
                                  ]),
                                  boxShadow: [
                                    BoxShadow(
                                        color: accentCyan.withOpacity(0.5),
                                        blurRadius: 10,
                                        spreadRadius: 2)
                                  ])))),
                  _buildCornerBracket(Alignment.topLeft),
                  _buildCornerBracket(Alignment.topRight),
                  _buildCornerBracket(Alignment.bottomLeft),
                  _buildCornerBracket(Alignment.bottomRight),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            decoration: BoxDecoration(
                color: foreground.withOpacity(0.05),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                    color: _predictedGloss != 'Waiting...'
                        ? successGreen.withOpacity(0.5)
                        : Colors.transparent)),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                    child: Text('Detected: $_predictedGloss',
                        style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: _predictedGloss != 'Waiting...'
                                ? successGreen
                                : foreground.withOpacity(0.6)),
                        overflow: TextOverflow.ellipsis)),
                IconButton(
                    icon: const Icon(Icons.refresh, color: Colors.redAccent),
                    onPressed: () {
                      setState(() {
                        _sentenceWords.clear();
                        _predictedGloss = 'Waiting...';
                        _lastDetectedWord = '';
                      });
                      _sendRaw({
                        'kind': 'sign',
                        'gloss': '',
                        'english': '',
                        'timestamp': DateTime.now().toIso8601String()
                      });
                    }),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCornerBracket(Alignment alignment) {
    return Align(
      alignment: alignment,
      child: Container(
          width: 30,
          height: 30,
          margin: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              border: Border(
                  top: alignment == Alignment.topLeft ||
                          alignment == Alignment.topRight
                      ? const BorderSide(color: accentCyan, width: 3)
                      : BorderSide.none,
                  bottom: alignment == Alignment.bottomLeft ||
                          alignment == Alignment.bottomRight
                      ? const BorderSide(color: accentCyan, width: 3)
                      : BorderSide.none,
                  left: alignment == Alignment.topLeft ||
                          alignment == Alignment.bottomLeft
                      ? const BorderSide(color: accentCyan, width: 3)
                      : BorderSide.none,
                  right: alignment == Alignment.topRight ||
                          alignment == Alignment.bottomRight
                      ? const BorderSide(color: accentCyan, width: 3)
                      : BorderSide.none))),
    );
  }

  Widget _buildSpeakInput() {
    final foreground = Theme.of(context).colorScheme.onSurface;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                TextField(
                    controller: _textController,
                    maxLines: 5,
                    style: TextStyle(fontSize: 18, color: foreground),
                    decoration: InputDecoration(
                        hintText: _isListening
                            ? 'Listening...'
                            : 'Type or speak your message...',
                        hintStyle: TextStyle(
                            color: _isListening
                                ? accentCyan
                                : foreground.withOpacity(0.4)),
                        filled: true,
                        fillColor: foreground.withOpacity(0.05),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide.none))),
                if (_isListening)
                  Positioned(
                      bottom: 16,
                      right: 16,
                      child: TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0.8, end: 1.2),
                          duration: const Duration(milliseconds: 500),
                          curve: Curves.easeInOut,
                          builder: (context, value, child) => Transform.scale(
                              scale: value,
                              child: const Icon(Icons.graphic_eq,
                                  color: Color(0xFF06B6D4), size: 30)))),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Container(
                  height: 56,
                  width: 56,
                  margin: const EdgeInsets.only(right: 12),
                  decoration: BoxDecoration(
                      color: _isListening
                          ? Colors.redAccent.withOpacity(0.2)
                          : Colors.white.withOpacity(0.05),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: _isListening
                              ? Colors.redAccent
                              : Colors.white24)),
                  child: IconButton(
                      icon: Icon(_isListening ? Icons.stop : Icons.mic_none,
                          color:
                              _isListening ? Colors.redAccent : Colors.white),
                      onPressed:
                          _isListening ? _stopListening : _startListening)),
              Expanded(
                  child: SizedBox(
                      height: 56,
                      child: ElevatedButton.icon(
                          onPressed: _sendTextMessage,
                          icon: const Icon(Icons.send),
                          label: const Text('Send to Partner',
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.bold)),
                          style: ElevatedButton.styleFrom(
                              backgroundColor: primaryBlue,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(20)))))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildIncomingPanel() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
          color: isDark ? Colors.white.withOpacity(0.02) : Colors.white,
          borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(32), topRight: Radius.circular(32)),
          border: Border.all(
              color: isDark
                  ? Colors.white.withOpacity(0.05)
                  : const Color(0xFFE5E7EB))),
      child: ClipRRect(
        borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(32), topRight: Radius.circular(32)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 600),
              switchInCurve: Curves.easeOutQuint,
              switchOutCurve: Curves.easeInQuint,
              transitionBuilder: (Widget child, Animation<double> animation) =>
                  SlideTransition(
                      position: Tween<Offset>(
                              begin: const Offset(0, 0.2), end: Offset.zero)
                          .animate(animation),
                      child: FadeTransition(opacity: animation, child: child)),
              child: _latestIncoming == null
                  ? _buildWaitingState()
                  : _buildIncomingContent(_latestIncoming!),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWaitingState() {
    final foreground = Theme.of(context).colorScheme.onSurface;
    return Center(
      key: const ValueKey('waiting'),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.hourglass_empty,
              size: 48, color: foreground.withOpacity(0.3)),
          const SizedBox(height: 16),
          Text('Waiting for partner...',
              style:
                  TextStyle(color: foreground.withOpacity(0.6), fontSize: 16))
        ],
      ),
    );
  }

  Widget _buildIncomingContent(Map<String, dynamic> message) {
    String kind = message['kind'] ?? '';
    final foreground = Theme.of(context).colorScheme.onSurface;
    final senderName = (message['sender_name'] ?? _partnerName).toString();

    if (kind == 'speak') {
      return Column(
        key: ValueKey(message['timestamp']),
        children: [
          Text('$senderName said: "${message['text'] ?? ''}"',
              style: TextStyle(
                  color: foreground.withOpacity(0.8),
                  fontSize: 15,
                  fontStyle: FontStyle.italic)),
          const SizedBox(height: 16),
          Expanded(
              child: Center(
                  child: _videoController != null &&
                          _videoController!.value.isInitialized
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: AspectRatio(
                              aspectRatio: _videoController!.value.aspectRatio,
                              child: VideoPlayer(_videoController!)))
                      : _videoNotFound
                          ? const Text('Video not available',
                              style: TextStyle(color: Colors.redAccent))
                          : const CircularProgressIndicator(
                              color: accentCyan))),
        ],
      );
    }

    return Center(
      key: ValueKey(message['timestamp']),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                  shape: BoxShape.circle, color: successGreen.withOpacity(0.1)),
              child: const Icon(Icons.sign_language,
                  size: 48, color: successGreen)),
          const SizedBox(height: 16),
          Text('Sign from $senderName',
              style:
                  TextStyle(color: foreground.withOpacity(0.6), fontSize: 14)),
          const SizedBox(height: 8),
          Text(message['english'] ?? message['gloss'] ?? '',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: foreground)),
          const SizedBox(height: 12),
          Text('Raw Gloss: ${message['gloss'] ?? ''}',
              style:
                  TextStyle(color: foreground.withOpacity(0.5), fontSize: 14)),
        ],
      ),
    );
  }
}

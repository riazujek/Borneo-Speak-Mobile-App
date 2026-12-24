import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'voice_screen.dart';

import 'database_helper.dart';
import 'services/translation_engine.dart'; // Added engine import

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BorneoSpeakApp());
}

class BorneoSpeakApp extends StatelessWidget {
  const BorneoSpeakApp({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BorneoSpeak',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF121212), // Deep black
        primaryColor: const Color(0xFFC06C50), // Rust orange
        fontFamily: 'Roboto', // kiv
      ),
      home: const HomeScreen(),
      debugShowCheckedModeBanner: false,
    );
  }
}

// ==========================================
// SCREEN 1: HOME (Method Selection)
// ==========================================
class HomeScreen extends StatelessWidget {
  const HomeScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 60),
              // Logo text with red dot
              RichText(
                text: const TextSpan(
                  style: TextStyle(
                    fontSize: 40,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                  children: [
                    TextSpan(text: 'BorneoSpeak'),
                    TextSpan(
                      text: '.',
                      style: TextStyle(color: Color(0xFFC06C50)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Select a translation method.',
                style: TextStyle(color: Colors.grey, fontSize: 18),
              ),
              const Spacer(),

              // Voice Button (Placeholder for now)
              _buildMethodButton(
                context,
                title: 'V O I C E',
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const VoiceTranslationScreen(),
                    ),
                  );
                },
              ),
              const SizedBox(height: 20),

              // Text Button
              _buildMethodButton(
                context,
                title: 'T E X T',
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => const TextTranslationScreen(),
                    ),
                  );
                },
              ),
              const Spacer(),

              // Bottom Bookmark Icon
              Align(
                alignment: Alignment.bottomRight,
                child: IconButton(
                  icon: const Icon(
                    Icons.bookmark_border,
                    color: Colors.grey,
                    size: 30,
                  ),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => const SavedDictionaryScreen(),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMethodButton(
    BuildContext context, {
    required String title,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 20),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.white24),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Center(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              letterSpacing: 2,
            ),
          ),
        ),
      ),
    );
  }
}

// ==========================================
// SCREEN 2: TEXT INPUT & DB QUERY (UX UPGRADED)
// ==========================================
class TextTranslationScreen extends StatefulWidget {
  const TextTranslationScreen({Key? key}) : super(key: key);

  @override
  State<TextTranslationScreen> createState() => _TextTranslationScreenState();
}

class _TextTranslationScreenState extends State<TextTranslationScreen> {
  final TextEditingController _controller = TextEditingController();
  final BorneoSpeakNMT _engine = BorneoSpeakNMT(); // AI Engine instance

  bool _isLoading = false;
  bool _isEngineReady = false;

  @override
  void initState() {
    super.initState();
    _bootUpAI();
  }

  Future<void> _bootUpAI() async {
    // 1. Tell the AI to wait 500ms so the screen sliding animation can finish smoothly!
    await Future.delayed(const Duration(milliseconds: 500));

    try {
      await _engine.initializeEngine();
      if (mounted) setState(() => _isEngineReady = true);
    } catch (e) {
      debugPrint("Engine Boot Error: $e");
    }
  }

  void _translate() async {
    final query = _controller.text.trim();
    if (query.isEmpty) return;

    // Dismiss keyboard and trigger a heavy physical vibration
    FocusScope.of(context).unfocus();
    HapticFeedback.heavyImpact();

    setState(() => _isLoading = true);

    String translatedText = "Word not found.";

    try {
      if (query.contains(' ')) {
        translatedText = await _engine.translateSentence(query);
      } else {
        final results = await DatabaseHelper.instance.searchWord(query);
        if (results.isNotEmpty) {
          translatedText =
              results.first['english_definition'] ?? "No definition available.";
        }
      }
    } catch (e) {
      translatedText = "Translation Error: $e";
    }

    setState(() => _isLoading = false);

    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) =>
            ResultScreen(originalText: query, translatedText: translatedText),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // GestureDetector catches taps outside the text box to dismiss the keyboard
    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          actions: [
            Container(
              margin: const EdgeInsets.only(right: 16, top: 12, bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: _isEngineReady
                    ? const Color(0xFFC06C50).withOpacity(0.2)
                    : Colors.grey.withOpacity(0.2),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: _isEngineReady ? const Color(0xFFC06C50) : Colors.grey,
                ),
              ),
              child: Center(
                child: Text(
                  _isEngineReady ? 'Iban Engine Active' : 'Booting Engine...',
                  style: TextStyle(
                    color: _isEngineReady
                        ? const Color(0xFFC06C50)
                        : Colors.grey,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ),
        body: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _controller,
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w500,
                ),
                decoration: InputDecoration(
                  hintText: 'Type Iban text...',
                  hintStyle: const TextStyle(color: Colors.grey),
                  border: InputBorder.none,
                  // ONE-TAP CLEAR BUTTON
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.clear, color: Colors.grey),
                    onPressed: () {
                      _controller.clear();
                      HapticFeedback.lightImpact(); // Subtle buzz on clear
                    },
                  ),
                ),
                autofocus: true,
              ),
              const Spacer(),
              Row(
                children: const [
                  Text(
                    'Tap microphone to shift input',
                    style: TextStyle(color: Colors.grey),
                  ),
                  Spacer(),
                  Icon(Icons.mic_none, color: Colors.grey),
                ],
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 60,
                child: ElevatedButton(
                  onPressed: (_isLoading || !_isEngineReady)
                      ? null
                      : _translate,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFC06C50),
                    disabledBackgroundColor: const Color(0xFFC06C50)
                        .withOpacity(0.5),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: _isLoading
                      ? const CircularProgressIndicator(color: Colors.white)
                      : const Text(
                          'TRANSLATE',
                          style: TextStyle(
                            fontSize: 18,
                            letterSpacing: 1.5,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}

// ==========================================
// SCREEN 3: TRANSLATION RESULT
// ==========================================
class ResultScreen extends StatelessWidget {
  final String originalText;
  final String translatedText;

  const ResultScreen({
    Key? key,
    required this.originalText,
    required this.translatedText,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.transparent, elevation: 0),
      body: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 10),
            // We wrap the text in Expanded + SingleChildScrollView to enable scrolling
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      originalText,
                      style: const TextStyle(
                        fontSize: 24,
                        fontStyle: FontStyle.italic,
                        color: Colors.grey,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      translatedText,
                      style: const TextStyle(
                        fontSize: 48,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFC06C50),
                        height: 1.2, // Tighter line spacing for large text
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            // Bottom Action Buttons stay pinned to the bottom
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _buildActionIcon(Icons.refresh, 'Translate Again', () {
                  Navigator.pop(context);
                }),
                _buildActionIcon(
                  Icons.bookmark_border,
                  'Save to Dictionary',
                  () {
                    final bookmark = {
                      'iban': originalText,
                      'english': translatedText,
                    };

                    if (!BookmarkManager.savedWords.any(
                      (w) => w['iban'] == originalText,
                    )) {
                      BookmarkManager.savedWords.add(bookmark);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Saved to Dictionary!')),
                      );
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Already in Dictionary!')),
                      );
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildActionIcon(IconData icon, String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min, // Prevents column from expanding
        children: [
          Icon(icon, color: Colors.grey, size: 28),
          const SizedBox(height: 8),
          Text(label, style: const TextStyle(color: Colors.grey, fontSize: 12)),
        ],
      ),
    );
  }
}

class BookmarkManager {
  static List<Map<String, String>> savedWords = [];
}

// ==========================================
// SCREEN 4: SAVED DICTIONARY
// ==========================================
class SavedDictionaryScreen extends StatefulWidget {
  const SavedDictionaryScreen({Key? key}) : super(key: key);

  @override
  State<SavedDictionaryScreen> createState() => _SavedDictionaryScreenState();
}

class _SavedDictionaryScreenState extends State<SavedDictionaryScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.grey),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'S A V E D  D I C T I O N A R Y',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            letterSpacing: 2,
            color: Colors.grey,
          ),
        ),
        centerTitle: true,
      ),
      body: BookmarkManager.savedWords.isEmpty
          ? const Center(
              child: Text(
                "No words saved yet.",
                style: TextStyle(color: Colors.grey, fontSize: 16),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(32),
              itemCount: BookmarkManager.savedWords.length,
              separatorBuilder: (context, index) =>
                  const Divider(color: Colors.white24, height: 40),
              itemBuilder: (context, index) {
                final word = BookmarkManager.savedWords[index];
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      word['iban'] ?? '',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        word['english'] ?? '',
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 18,
                          color: Color(0xFFC06C50),
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                );
              },
            ),
    );
  }
}

// ignore_for_file: deprecated_member_use

import 'dart:async';

import 'package:flutter/material.dart';

import 'voice_assistant.dart';

class VoiceLanguagePicker extends StatelessWidget {
  const VoiceLanguagePicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final VoiceLanguageChoice value;
  final ValueChanged<VoiceLanguageChoice> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text('Voice language: / Kasa:'),
        ChoiceChip(
          label: const Text('English'),
          selected: value == VoiceLanguageChoice.english,
          onSelected: (_) => onChanged(VoiceLanguageChoice.english),
        ),
        ChoiceChip(
          label: const Text('Twi'),
          selected: value == VoiceLanguageChoice.twi,
          onSelected: (_) => onChanged(VoiceLanguageChoice.twi),
        ),
      ],
    );
  }
}

/// Dictates into an ordinary text field. The user can edit the transcript
/// before sending it; this widget never sends or stores an audio recording.
class VoiceDictationButton extends StatefulWidget {
  const VoiceDictationButton({
    super.key,
    required this.controller,
    required this.language,
    this.tooltip = 'Speak to type',
  });

  final TextEditingController controller;
  final VoiceLanguageChoice language;
  final String tooltip;

  @override
  State<VoiceDictationButton> createState() => _VoiceDictationButtonState();
}

class _VoiceDictationButtonState extends State<VoiceDictationButton> {
  final VoiceAssistant _voice = VoiceAssistant.instance;
  Object? _dictationOwner;
  StreamSubscription<VoiceListeningEvent>? _listeningSubscription;
  bool _listening = false;
  bool _starting = false;
  bool _ownsSession = false;

  @override
  void initState() {
    super.initState();
    _listeningSubscription = _voice.listeningChanges.listen((event) {
      if (!mounted || !identical(event.owner, _dictationOwner)) return;
      setState(() {
        _listening = event.isListening;
        _ownsSession = event.isListening;
        if (!event.isListening) _dictationOwner = null;
      });
    });
  }

  @override
  void didUpdateWidget(covariant VoiceDictationButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final owner = _dictationOwner;
    if (oldWidget.language != widget.language && owner != null) {
      unawaited(_voice.stopDictation(owner: owner));
    }
  }

  @override
  void dispose() {
    _listeningSubscription?.cancel();
    final owner = _dictationOwner;
    if (owner != null) unawaited(_voice.stopDictation(owner: owner));
    super.dispose();
  }

  Future<void> _toggle() async {
    if (_starting) return;
    if (_ownsSession) {
      final owner = _dictationOwner;
      if (owner != null) await _voice.stopDictation(owner: owner);
      return;
    }

    setState(() => _starting = true);
    Object? requestOwner;
    try {
      final locales = await _voice.availableSpeechLocales();
      if (!mounted) return;
      final locale = selectSpeechLocale(locales, widget.language);
      if (locale == null) {
        final language = widget.language.label;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '$language speech is not available on this phone. '
              'Choose another voice language or type your message.',
            ),
          ),
        );
        return;
      }

      final originalText = widget.controller.text.trim();
      requestOwner = Object();
      _dictationOwner = requestOwner;
      final started = await _voice.startDictation(
        localeId: locale.localeId,
        owner: requestOwner,
        onResult: (result) {
          if (!mounted || !identical(_dictationOwner, requestOwner)) return;
          final transcript = result.recognizedWords.trim();
          if (transcript.isEmpty) return;
          final combined = originalText.isEmpty
              ? transcript
              : '$originalText $transcript';
          widget.controller.value = TextEditingValue(
            text: combined,
            selection: TextSelection.collapsed(offset: combined.length),
          );
        },
      );

      if (started && mounted && identical(_dictationOwner, requestOwner)) {
        setState(() {
          _ownsSession = _voice.ownsDictation(requestOwner!);
          _listening = _ownsSession;
        });
      }
      if (!started &&
          mounted &&
          identical(_dictationOwner, requestOwner)) {
        setState(() {
          _dictationOwner = null;
          _ownsSession = false;
          _listening = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Microphone dictation is unavailable. Check microphone permission and the phone speech service.',
            ),
          ),
        );
      }
    } catch (_) {
      if (requestOwner != null) {
        unawaited(_voice.stopDictation(owner: requestOwner));
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not start voice typing. You can still type your message.')),
        );
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: _listening ? 'Stop speaking' : widget.tooltip,
        onPressed: _starting ? null : _toggle,
        icon: _starting
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(_listening ? Icons.stop_circle_outlined : Icons.mic_none),
      );
}

class VoiceReadAloudButton extends StatefulWidget {
  const VoiceReadAloudButton({
    super.key,
    required this.text,
    required this.language,
    this.label = 'Read aloud',
  });

  final String text;
  final VoiceLanguageChoice language;
  final String label;

  @override
  State<VoiceReadAloudButton> createState() => _VoiceReadAloudButtonState();
}

class _VoiceReadAloudButtonState extends State<VoiceReadAloudButton> {
  final VoiceAssistant _voice = VoiceAssistant.instance;
  Object? _speechOwner;
  bool _busy = false;
  bool _stopping = false;

  Future<void> _stop() async {
    final owner = _speechOwner;
    if (owner == null || _stopping) return;
    _stopping = true;
    try {
      await _voice.stopSpeaking(owner: owner);
    } finally {
      if (mounted && identical(_speechOwner, owner)) {
        setState(() {
          _speechOwner = null;
          _busy = false;
        });
      }
      _stopping = false;
    }
  }

  Future<void> _speak() async {
    if (_busy) return;
    final owner = Object();
    setState(() {
      _busy = true;
      _speechOwner = owner;
    });
    try {
      final started = await _voice.speak(
        widget.text,
        language: widget.language,
        owner: owner,
      );
      if (!started && mounted && identical(_speechOwner, owner)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${widget.language.label} read-aloud is not installed on this phone. '
              'The message is still available to read on screen.',
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted && identical(_speechOwner, owner)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Read-aloud is not available on this phone.')),
        );
      }
    } finally {
      if (mounted && !_stopping && identical(_speechOwner, owner)) {
        setState(() {
          _speechOwner = null;
          _busy = false;
        });
      }
    }
  }

  @override
  void didUpdateWidget(covariant VoiceReadAloudButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_busy &&
        (oldWidget.text != widget.text ||
            oldWidget.language != widget.language)) {
      unawaited(_stop());
    }
  }

  @override
  void dispose() {
    final owner = _speechOwner;
    if (owner != null) unawaited(_voice.stopSpeaking(owner: owner));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: _busy ? 'Stop reading' : widget.label,
        onPressed: _busy ? _stop : (widget.text.trim().isEmpty ? null : _speak),
        icon: Icon(_busy ? Icons.stop_circle_outlined : Icons.volume_up_outlined),
      );
}

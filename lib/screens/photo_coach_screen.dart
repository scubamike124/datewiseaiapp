import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/backend_ai_service.dart';

/// Reviews one explicitly selected photo. The preview and reply stay in memory
/// until this screen is closed and never become part of the coach chat history.
class PhotoCoachScreen extends StatefulWidget {
  const PhotoCoachScreen({super.key, required this.backend, required this.canSend});

  final BackendAIService backend;
  final bool Function() canSend;

  @override
  State<PhotoCoachScreen> createState() => _PhotoCoachScreenState();
}

class _PhotoCoachScreenState extends State<PhotoCoachScreen> {
  Uint8List? _photo;
  Map<String, dynamic>? _review;
  bool _busy = false;
  String? _error;

  bool get _spanish => Localizations.localeOf(context).languageCode == 'es';
  String _text(String english, String spanish) => _spanish ? spanish : english;

  Future<void> _choose() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final selected = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 768,
        maxHeight: 768,
        requestFullMetadata: false,
      );
      if (selected == null || !mounted) return;
      if (await selected.length() > 8 * 1024 * 1024) {
        throw const FormatException('Image is too large');
      }
      // Serialize the decoded pixels so file names and embedded metadata do
      // not leave the device. The Worker accepts PNG and JPEG only.
      final buffer = await ui.ImmutableBuffer.fromUint8List(await selected.readAsBytes());
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          final wide = descriptor.width >= descriptor.height;
          final codec = await descriptor.instantiateCodec(
            targetWidth: wide && descriptor.width > 768 ? 768 : null,
            targetHeight: !wide && descriptor.height > 768 ? 768 : null,
          );
          try {
            final frame = await codec.getNextFrame();
            try {
              final encoded = await frame.image.toByteData(format: ui.ImageByteFormat.png);
              if (encoded == null || encoded.lengthInBytes > 1125000) {
                throw const FormatException('Image cannot be sent at this size');
              }
              if (mounted) {
                setState(() {
                  _photo = encoded.buffer.asUint8List(encoded.offsetInBytes, encoded.lengthInBytes);
                  _review = null;
                });
              }
            } finally {
              frame.image.dispose();
            }
          } finally {
            codec.dispose();
          }
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = _text('Choose a smaller, readable photo.', 'Elige una foto válida y más pequeña.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    final photo = _photo;
    if (_busy || photo == null || !widget.canSend()) return;
    final spanish = _spanish;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final review = await widget.backend.reviewPhoto(photo, spanish: spanish);
      if (mounted) setState(() => _review = review);
    } catch (_) {
      if (mounted) {
        setState(() => _error = _text('Photo review is unavailable. Try again later.', 'La revisión no está disponible. Inténtalo más tarde.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    final review = _review;
    final tips = review?['tips'];
    return Scaffold(
      appBar: AppBar(title: Text(_text('Photo coach', 'Coach de fotos'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            if (photo != null) ...[
              Image.memory(photo, height: 220, fit: BoxFit.contain),
              const SizedBox(height: 16),
            ],
            if (review != null) ...[
              if (review['overallScore'] case final num score)
                Text(_text('Photo score: ${score.round()}/10', 'Puntuación: ${score.round()}/10')),
              if (review['headline'] case final String headline)
                Text(headline, style: Theme.of(context).textTheme.titleLarge),
              if (tips is List)
                for (final tip in tips.whereType<String>())
                  Padding(padding: const EdgeInsets.only(top: 12), child: Text(tip)),
              const SizedBox(height: 16),
            ],
            if (_error case final error?) Text(error),
            if (_busy) const LinearProgressIndicator(),
            OutlinedButton(
              onPressed: _busy ? null : _choose,
              child: Text(_text('Choose a photo', 'Elegir una foto')),
            ),
            if (photo != null && review == null) ...[
              Text(_text(
                'Sending shares this photo with Cloudflare Workers AI for feedback.',
                'Al enviarla, compartes esta foto con Cloudflare Workers AI para recibir comentarios.',
              )),
              FilledButton(
                onPressed: _busy ? null : _send,
                child: Text(_text('Send for AI review', 'Enviar para revisión con IA')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

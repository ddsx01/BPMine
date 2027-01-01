import 'package:flutter/material.dart';

import '../../core/l10n/app_strings.dart';

class GenrePreset {
  final String id;
  final String name;
  final String? nameRu;
  final String query;
  final IconData icon;
  final Color color;

  const GenrePreset({
    required this.id,
    required this.name,
    this.nameRu,
    required this.query,
    required this.icon,
    required this.color,
  });

  String get displayName => AppStrings.isRu ? (nameRu ?? name) : name;
}

const kMusicGenres = <GenrePreset>[
  GenrePreset(id: 'phonk', name: 'Phonk', query: 'phonk music mix', icon: Icons.bolt, color: Color(0xFFE81123)),
  GenrePreset(id: 'synthwave', name: 'Synthwave', query: 'synthwave retrowave', icon: Icons.nights_stay_outlined, color: Color(0xFF9B59B6)),
  GenrePreset(id: 'lofi', name: 'Lo-Fi', query: 'lofi chill beats', icon: Icons.coffee_outlined, color: Color(0xFF00ABA9)),
  GenrePreset(id: 'electronic', name: 'Electronic', query: 'electronic dance music', icon: Icons.graphic_eq, color: Color(0xFF1BA1E2)),
  GenrePreset(id: 'dnb', name: 'Drum & Bass', query: 'drum and bass music', icon: Icons.speed, color: Color(0xFFFA6800)),
  GenrePreset(id: 'techno', name: 'Techno', query: 'dark techno music', icon: Icons.memory, color: Color(0xFF3F51B5)),
  GenrePreset(id: 'hiphop', name: 'Hip-Hop', query: 'hip hop rap music', icon: Icons.mic_none, color: Color(0xFFE67E22)),
  GenrePreset(id: 'rock', name: 'Rock', query: 'alternative rock music', icon: Icons.electric_bolt, color: Color(0xFFD32F2F)),
  GenrePreset(id: 'metal', name: 'Metal', query: 'metal music', icon: Icons.whatshot_outlined, color: Color(0xFF795548)),
  GenrePreset(id: 'indie', name: 'Indie', query: 'indie music', icon: Icons.headphones_outlined, color: Color(0xFF60A917)),
  GenrePreset(id: 'ambient', name: 'Ambient', query: 'ambient space music', icon: Icons.cloud_outlined, color: Color(0xFF0078D7)),
  GenrePreset(id: 'jazz', name: 'Jazz', query: 'smooth jazz music', icon: Icons.piano_outlined, color: Color(0xFFB7950B)),
  GenrePreset(id: 'classical', name: 'Classical', query: 'classical instrumental music', icon: Icons.music_note_outlined, color: Color(0xFF8E44AD)),
  GenrePreset(id: 'pop', name: 'Pop', query: 'top pop music', icon: Icons.star_outline, color: Color(0xFFE91E63)),
  GenrePreset(id: 'energy', name: 'Energy', nameRu: 'Энергия', query: 'workout high energy music', icon: Icons.fitness_center, color: Color(0xFFF44336)),
  GenrePreset(id: 'focus', name: 'Focus', nameRu: 'Фокус', query: 'deep focus instrumental', icon: Icons.center_focus_strong_outlined, color: Color(0xFF26A69A)),
];

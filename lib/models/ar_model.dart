// AR model data class – represents a single 3D model available for placement
class ArModel {
  /// Display name shown in the model selector
  final String name;

  /// Network URL to the .glb file
  final String glbUrl;

  /// Emoji icon (used as a simple avatar in the selector)
  final String icon;

  const ArModel({
    required this.name,
    required this.glbUrl,
    required this.icon,
  });

  @override
  String toString() => 'ArModel($name)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ArModel &&
          runtimeType == other.runtimeType &&
          glbUrl == other.glbUrl;

  @override
  int get hashCode => glbUrl.hashCode;
}

/// Pre-built catalogue of sample 3D models (all hosted on publicly accessible URLs)
class ArModelCatalogue {
  static const List<ArModel> models = [
    ArModel(
      name: 'Astronaut',
      icon: '🧑‍🚀',
      glbUrl: 'assets/models/Astronaut.glb',
    ),
    // ArModel(
    //   name: 'Office Chair',
    //   icon: '🪑',
    //   glbUrl: 'assets/models/office_chair.glb',
    // ),
    // ArModel(
    //   name: 'Table',
    //   icon: '🔘',
    //   glbUrl: 'assets/models/round_table_furniture_model.glb',
    // ),
    ArModel(
      name: 'Flowers',
      icon: '🌺',
      glbUrl: 'assets/models/decorative_furniture.glb',
    ),
    ArModel(
      name: 'Sofa',
      icon: '🛋️',
      glbUrl: 'assets/models/sofa_free.glb',
    ),
    ArModel(
      name: 'Box',
      icon: '🪵',
      glbUrl: 'assets/models/Box.glb',
    ),

    ArModel(
      name: 'SheenChair',
      icon: '🪑',
      glbUrl: 'assets/models/SheenChair.glb',
    ),
  ];

  static ArModel get defaultModel => models.first;
}

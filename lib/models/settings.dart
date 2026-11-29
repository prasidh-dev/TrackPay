import 'package:hive/hive.dart';
part 'settings.g.dart';

@HiveType(typeId: 3)
class Settings {
  @HiveField(0)
  final String userName;
  @HiveField(1)
  final bool isDarkMode;
  @HiveField(2)
  final String currency;

  /// 'system', 'light' or 'dark' (saved in the 'user' box, not by the adapter)
  final String theme;

  Settings({
    this.userName = 'User',
    this.isDarkMode = false,
    this.currency = 'INR',
    this.theme = 'system',
  });

  Settings copyWith({
    String? userName,
    bool? isDarkMode,
    String? currency,
    String? theme,
  }) {
    return Settings(
      userName: userName ?? this.userName,
      isDarkMode: isDarkMode ?? this.isDarkMode,
      currency: currency ?? this.currency,
      theme: theme ?? this.theme,
    );
  }

  static Settings defaultSettings() {
    return Settings();
  }
}
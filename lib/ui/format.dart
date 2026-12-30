/// "3:07" or "1:02:09".
String formatTime(Duration time) {
  final seconds = (time.inSeconds % 60).toString().padLeft(2, '0');
  if (time.inHours == 0) return '${time.inMinutes}:$seconds';
  final minutes = (time.inMinutes % 60).toString().padLeft(2, '0');
  return '${time.inHours}:$minutes:$seconds';
}

/// "42 min" or "3 hr 5 min", for whole albums and playlists.
String formatLength(Duration time) {
  if (time.inMinutes == 0) return '${time.inSeconds} sec';
  if (time.inHours == 0) return '${time.inMinutes} min';
  final minutes = time.inMinutes % 60;
  return minutes == 0
      ? '${time.inHours} hr'
      : '${time.inHours} hr $minutes min';
}

/// "1 song", "2 songs".
String count(int number, String noun) =>
    '$number $noun${number == 1 ? '' : 's'}';

String greeting(DateTime now) => switch (now.hour) {
  >= 5 && < 12 => 'Good morning',
  >= 12 && < 18 => 'Good afternoon',
  _ => 'Good evening',
};

String formatBytes(int bytes) => bytes < 1024 * 1024
    ? '${(bytes / 1024).round()} KB'
    : bytes < 1024 * 1024 * 1024
    ? '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB'
    : '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(1)} GB';

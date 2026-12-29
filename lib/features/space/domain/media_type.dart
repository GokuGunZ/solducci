/// The kind of content behind an address, as shown among the resources.
String detectMediaType(String? url) {
  if (url == null || url.isEmpty) return 'link';
  final lower = url.toLowerCase();
  if (lower.contains('youtube') ||
      lower.contains('youtu.be') ||
      lower.contains('vimeo') ||
      lower.endsWith('.mp4')) {
    return 'video';
  }
  if (lower.endsWith('.png') ||
      lower.endsWith('.jpg') ||
      lower.endsWith('.jpeg') ||
      lower.endsWith('.webp') ||
      lower.endsWith('.gif')) {
    return 'image';
  }
  if (lower.endsWith('.pdf') ||
      lower.endsWith('.doc') ||
      lower.endsWith('.docx') ||
      lower.endsWith('.txt')) {
    return 'document';
  }
  return 'link';
}

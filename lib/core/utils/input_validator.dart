class InputValidator {
  static const maxChatLength = 500;

  /// Bounds a chat message. The Worker owns the prompt and checks the input;
  /// filtering phrases here only mangled ordinary words such as "contact as".
  static String sanitizeForAI(String input) {
    final trimmed = input.trim();
    return trimmed.length > maxChatLength
        ? trimmed.substring(0, maxChatLength)
        : trimmed;
  }
}

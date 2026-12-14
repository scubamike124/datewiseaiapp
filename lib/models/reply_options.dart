/// Reply options the coach may append to a message as a final line:
///
///     OPTIONS: Safe | "That trail looks unreal." || Playful | "That view beats my Sunday."
///
/// The app shows chips only when this line is present; it never invents them.
class ReplyOption {
  const ReplyOption({required this.label, required this.text});
  final String label;
  final String text;
}

class ParsedReply {
  const ParsedReply(this.body, this.options);
  final String body;
  final List<ReplyOption> options;
}

/// The start of the OPTIONS line (shared with the streaming speech, which must never read it aloud). Tolerates what
/// models do to it: markdown around the word (`**OPTIONS:**`, `> OPTIONS:`) and the line following text on the same
/// line (then only the upper-case word counts, so a sentence with "options:" in it is left alone).
final RegExp replyOptionsMarker = RegExp(r'(^|\n)[ \t>]*\**OPTIONS\**[ \t]*[:：]|(?<=\s)OPTIONS[ \t]*:');

/// A reply cut while its OPTIONS word was still arriving ("...\nOPT"), which must not flash in the bubble.
final RegExp _partialMarker = RegExp(r'(^|\n)[ \t>*_#\-]*\**(?:OPT|OPTI|OPTIO|OPTION|OPTIONS)\**[ \t]*$');

/// A coach's own name or a role word the model puts in front of its reply ("Ava: ...").
final RegExp _speakerPrefix = RegExp(r'^\s*\**(?:Ava|Ethan|Sof[ií]a|Diego|Coach|Assistant|Asistente)\**\s*:\s*\**\s*', caseSensitive: false);

/// A line that is only an internal label ("Draft:", "**Borrador:**"): the model was told never to write it.
final RegExp _labelLine = RegExp(r'^[ \t>*_#\-]*\**(?:draft|borrador|options?|opciones)\**[ \t]*[:：]\**[ \t]*$', caseSensitive: false);

/// A label in front of a line's text ("Draft: Hey!").
final RegExp _labelPrefix = RegExp(r'^([ \t>]*)\**(?:draft|borrador)\**[ \t]*[:：]\**[ \t]+', caseSensitive: false);

ParsedReply parseReply(String text) {
  var body = text;
  var options = <ReplyOption>[];
  final match = replyOptionsMarker.allMatches(text).lastOrNull;
  if (match != null) {
    body = text.substring(0, match.start).trimRight();
    options = _parseOptions(text.substring(match.end).trim());
  } else {
    body = body.replaceFirst(_partialMarker, '').trimRight();
  }
  body = cleanBody(body);
  // A draft the model repeated on its OPTIONS line is already in the reply: show it once, as a copyable quote.
  final rest = <ReplyOption>[];
  for (final o in options) {
    final shown = _quoteOnce(body, o.text);
    if (shown == null) {
      rest.add(o);
    } else {
      body = shown;
    }
  }
  return ParsedReply(body, rest.take(3).toList());
}

List<ReplyOption> _parseOptions(String raw) {
  final options = <ReplyOption>[];
  for (final part in raw.split('||')) {
    final p = part.trim();
    if (p.isEmpty) continue;
    final bar = p.indexOf('|');
    final label = bar > 0 ? p.substring(0, bar).trim() : '';
    final msg = _unquote(bar > 0 ? p.substring(bar + 1) : p);
    if (msg.isNotEmpty) options.add(ReplyOption(label: label, text: msg));
  }
  return options;
}

/// Drops what must never be shown: a speaker prefix, label-only lines, "Draft:" prefixes, and text said twice in a
/// row (a repeated line, or a repeated paragraph).
String cleanBody(String body) {
  var t = body.replaceFirst(_speakerPrefix, '');
  final lines = <String>[];
  for (final line in t.split('\n')) {
    if (_labelLine.hasMatch(line)) continue;
    lines.add(line.replaceFirstMapped(_labelPrefix, (m) => m.group(1)!));
  }
  t = lines.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  final paragraphs = <String>[];
  for (final p in t.split(RegExp(r'\n{2,}'))) {
    if (paragraphs.isNotEmpty && _same(paragraphs.last, p)) continue;
    paragraphs.add(p);
  }
  final out = <String>[];
  for (final line in paragraphs.join('\n\n').split('\n')) {
    if (line.trim().isNotEmpty && out.isNotEmpty && _same(out.last, line)) continue;
    out.add(line);
  }
  return out.join('\n');
}

String _squash(String s) => s.replaceAll(RegExp(r'[\s"“”«»‘’*>]+'), ' ').trim().toLowerCase();
bool _same(String a, String b) {
  final x = _squash(a);
  return x.isNotEmpty && x == _squash(b);
}

/// [body] with [draft] (found word for word) set on its own quote line, or null when [draft] is not in [body].
String? _quoteOnce(String body, String draft) {
  // Only a whole line, or the end of a line after a lead-in ("Here you go: ..."): never a word inside a sentence.
  var at = -1;
  for (var from = body.indexOf(draft); from >= 0; from = body.indexOf(draft, from + 1)) {
    final lineStart = from == 0 ? 0 : body.lastIndexOf('\n', from - 1) + 1;
    var lineEnd = body.indexOf('\n', from);
    if (lineEnd < 0) lineEnd = body.length;
    final lead = body.substring(lineStart, from).trim();
    final tail = body.substring(from + draft.length, lineEnd).replaceAll(RegExp(r'["“”«»]'), '').trim();
    if (tail.isEmpty && (lead.isEmpty || lead == '>' || RegExp(r'[:：]["“«]?$').hasMatch(lead))) {
      at = from;
      break;
    }
  }
  if (at < 0) return null;
  final lineStart = at == 0 ? 0 : body.lastIndexOf('\n', at - 1) + 1;
  if (body.substring(lineStart, at).trimLeft().startsWith('>')) return body; // already a quote line
  final before = body.substring(0, at).trimRight();
  final after = body.substring(at + draft.length).trimLeft();
  return [if (before.isNotEmpty) '$before\n', '> $draft', if (after.isNotEmpty) '\n$after'].join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n');
}

/// [text] as one line of plain text, for previews and accessibility labels:
/// the OPTIONS line is dropped, and markdown markers (`**bold**`, `__`,
/// backticks, `#` headings, `>` quotes, `-`/`*` list dashes) are removed.
String plainPreview(String text) => parseReply(text)
    .body
    .split('\n')
    .map((line) => line.replaceFirst(RegExp(r'^\s*(?:[#>]+\s*|[-*]\s+)'), ''))
    .join(' ')
    .replaceAll(RegExp(r'\*\*|__|`'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _unquote(String s) {
  var t = s.trim();
  const quotes = ['"', '“', '”', "'", '«', '»'];
  while (t.isNotEmpty && quotes.contains(t[0])) {
    t = t.substring(1);
  }
  while (t.isNotEmpty && quotes.contains(t[t.length - 1])) {
    t = t.substring(0, t.length - 1);
  }
  return t.trim();
}

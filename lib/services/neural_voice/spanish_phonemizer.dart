import 'spoken_numbers.dart';

/// Spanish text to the IPA phonemes the Piper Spanish voices were trained on (Latin-American Spanish: seseo, yeísmo),
/// written for DateWise so the app ships no GPL code.
///
/// Why this exists: sherpa-onnx 2.x removed its espeak-ng phonemizer, and the only Flutter phonemizer for Piper
/// (`piper_phonemize`) is GPL-3.0, which an App Store app cannot ship. English uses sherpa's own lexicon file;
/// Spanish spelling is regular, so a rule-based converter is enough. The output format is what sherpa's
/// `phonemeCodepoints` takes: one list of Unicode code points per sentence, words separated by a space,
/// `, . ; : ? !` kept, stress marks `ˈ` (primary) and `ˌ` (secondary) placed right before the stressed vowel.
///
/// Measured against espeak-ng (es-419) on the app's own Spanish strings: see test/neural_voice_test.dart and
/// docs/voice/NEURAL_VOICE.md. It is not espeak: rare words, foreign words and a few vowel quality details differ.
class SpanishPhonemizer {
  SpanishPhonemizer._();

  /// The phoneme code points of [text], one list per sentence (empty sentences are dropped).
  static List<List<int>> phonemize(String text) {
    final out = <List<int>>[];
    for (final sentence in _sentences(_normalize(text))) {
      final phonemes = _sentence(sentence);
      // A sentence of punctuation only has nothing to say.
      if (RegExp(r'[^\s,.;:?!]').hasMatch(phonemes)) out.add(phonemes.runes.toList());
    }
    return out;
  }

  /// The phonemes of [text] as a readable string (sentences joined by a space); for tests and the host comparison.
  static String phonemizeToString(String text) => phonemize(text).map(String.fromCharCodes).join(' ');

  static String _normalize(String text) {
    var t = text
        .replaceAll('’', "'")
        .replaceAll(RegExp(r'[…]'), '.')
        .replaceAll(RegExp(r'\.{2,}'), '.')
        .replaceAll(RegExp(r'[—–]|\s-\s'), ', ')
        .replaceAll('&', ' y ')
        .replaceAll('+', ' más ')
        .replaceAll('@', ' arroba ')
        .replaceAll(RegExp(r'[()\[\]{}"“”«»*_#<>/\\|~^`]'), ' ')
        .replaceAll(RegExp(r'[¿¡]'), ' ');
    t = SpokenNumbers.expand(t, spanish: true);
    return t.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Splits at `. ? !` followed by a space (a decimal point is gone by now: numbers were spelled out).
  static List<String> _sentences(String t) => [
        for (final s in t.split(RegExp(r'(?<=[.?!])\s+')))
          if (s.trim().isNotEmpty) s.trim(),
      ];

  static String _sentence(String s) {
    final tokens = <String>[]; // phoneme strings, ' ' between words, punctuation as itself
    final found = RegExp(r"[a-zA-ZáéíóúüñÁÉÍÓÚÜÑ]+|[,.;:?!]").allMatches(s).map((m) => m[0]!).toList();
    for (var i = 0; i < found.length; i++) {
      final tok = found[i];
      if (_pause.contains(tok)) {
        if (tokens.isNotEmpty && tokens.last == ' ') tokens.removeLast();
        tokens.add(tok);
        continue;
      }
      if (tokens.isNotEmpty) tokens.add(' ');
      final clauseFinal = i + 1 >= found.length || _pause.contains(found[i + 1]);
      if (tok.length >= 2 && tok.length <= 4 && tok == tok.toUpperCase() && tok != 'OK') {
        tokens.addAll(_acronym(tok.toLowerCase()));
      } else {
        tokens.addAll(_word(tok.toLowerCase(), clauseFinal: clauseFinal));
      }
    }
    return _resolve(tokens);
  }

  // -- context pass: b/d/g after a vowel or fricative are fricatives, n before b/v is m, n before g is ŋ ------------

  static const _pause = {',', '.', ';', ':', '?', '!'};
  static const _nasal = {'m', 'n', 'ɲ', 'ŋ'};

  static const _vowelPh = {'a', 'e', 'i', 'o', 'u', 'j', 'w', 'ɪ', 'ʊ', 'ə'};

  static String _resolve(List<String> tokens) {
    final out = StringBuffer();
    String? prev; // last real phoneme (marks and spaces skipped); null = start or a pause
    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      // The next real phoneme, looking across word boundaries (but not across a pause).
      String? next;
      var nextIsPause = false;
      for (var j = i + 1; j < tokens.length; j++) {
        final x = tokens[j];
        if (x == 'ˈ' || x == 'ˌ' || x == ' ') continue;
        next = x;
        nextIsPause = _pause.contains(x);
        break;
      }
      // Within the word, a following space means "word end".
      final atWordEnd = i + 1 >= tokens.length || tokens[i + 1] == ' ' || _pause.contains(tokens[i + 1]);
      final nextInWord = atWordEnd ? null : next;
      var ph = t;
      switch (t) {
        case 'B':
          final stop = prev == null || _nasal.contains(prev);
          // b at the end of a syllable ("sub", "web", "subtítulo") is not softened.
          final coda = atWordEnd || (nextInWord != null && !_vowelPh.contains(nextInWord) && nextInWord != 'l' && nextInWord != 'ɾ');
          ph = stop || coda ? 'b' : 'β';
        case 'D':
          final stop = prev == null || _nasal.contains(prev);
          ph = stop || atWordEnd || nextInWord == 's' ? 'd' : 'ð';
        case 'G':
          ph = prev == null || _nasal.contains(prev) ? '\u0261' : 'ɣ';
        case 'n':
          // n takes the place of the consonant after it, also across a space ("con gusto", "en vez", "un poco").
          if (!nextIsPause && next != null) {
            if (next == 'B' || next == 'p') {
              ph = 'm';
            } else if (next == 'G') {
              ph = 'ŋ';
            }
          }
      }
      out.write(ph);
      if (ph == ' ' || _pause.contains(ph)) {
        prev = _pause.contains(ph) ? null : prev;
      } else if (ph != 'ˈ' && ph != 'ˌ') {
        prev = ph;
      }
    }
    return out.toString().trim();
  }

  // -- one word -----------------------------------------------------------------------------------------------------

  /// Unstressed in running speech.
  static const _unstressed = {
    'a', 'al', 'con', 'de', 'del', 'en', 'por', 'sin', 'tras', 'el', 'la', 'los', 'las', 'lo', 'le', 'les', 'me', 'te',
    'se', 'nos', 'os', 'mi', 'tu', 'su', 'mis', 'tus', 'sus', 'que', 'quien', 'y', 'e', 'o', 'u', 'si',
  };

  /// Two-syllable function words that only carry a secondary stress.
  static const _secondaryOnly = {
    'ante', 'bajo', 'desde', 'entre', 'hacia', 'hasta', 'para', 'sobre', 'pero', 'donde', 'cuando', 'como',
    'nuestro', 'nuestra', 'nuestros', 'nuestras', 'mientras',
  };

  /// Words and brand names the rules would get wrong (English loan words in the app's own text).
  static const _overrides = {
    'coach': 'koˈatʃ',
    'coaches': 'koˈatʃes',
    'coaching': 'koˈatʃiŋ',
    'apple': 'ˈapəl',
    'app': 'ˈapp',
    'whatsapp': 'watsˈapp',
    'datewise': 'Dˈate wˈise',
    'premium': 'pɾˈemjum',
    'english': 'ˈiŋɡliʃ',
    'dieciocho': 'ðjˌesiˈotʃo',
    'online': 'onlˈine',
    'chat': 'tʃˈat',
    'email': 'imˈeɪl',
  };

  /// Spanish letter names, for an acronym such as "IA".
  static const _letterNames = {
    'a': 'a', 'b': 'be', 'c': 'se', 'd': 'de', 'e': 'e', 'f': 'efe', 'g': 'je', 'h': 'hache', 'i': 'i', 'j': 'jota',
    'k': 'ka', 'l': 'ele', 'm': 'eme', 'n': 'ene', 'o': 'o', 'p': 'pe', 'q': 'cu', 'r': 'ere', 's': 'ese', 't': 'te',
    'u': 'u', 'v': 'uve', 'w': 'uvedoble', 'x': 'equis', 'y': 'ye', 'z': 'seta',
  };

  /// "IA" is read "i a": each letter name, secondary stress on all but the last, which keeps the primary stress.
  static List<String> _acronym(String letters) {
    final out = <String>[];
    for (var i = 0; i < letters.length; i++) {
      final name = _word(_letterNames[letters[i]] ?? letters[i], clauseFinal: true);
      final last = i == letters.length - 1;
      out.addAll(last ? name : [for (final p in name) p == 'ˈ' ? 'ˌ' : p]);
    }
    return out;
  }

  static List<String> _word(String raw, {required bool clauseFinal}) {
    if (raw == 'y') return ['i'];
    final fixed = _overrides[raw];
    if (fixed != null) return fixed.split('');
    // "completamente": the adjective and "mente" each keep their stress.
    if (raw.length > 8 && raw.endsWith('mente')) {
      final stem = raw.substring(0, raw.length - 5);
      return [..._word(stem, clauseFinal: false), ..._word('mente', clauseFinal: false)];
    }
    var w = raw;
    if (RegExp(r'^m[eé]xic').hasMatch(w)) w = w.replaceFirst(RegExp(r'^m[eé]xic'), 'méjic');
    final units = _scan(w);
    final nuclei = _nuclei(units);
    if (nuclei.isEmpty) return _spell(units);
    final syllables = _syllables(units, nuclei);
    final n = syllables.length;

    var stressed = -1; // syllable index of the primary stress, -1 = none
    final accent = syllables.indexWhere((s) => s.nucleus.any((u) => u.accent));
    if (_secondaryOnly.contains(w)) {
      stressed = -1;
    } else if (_unstressed.contains(w)) {
      // A function word keeps its stress at the end of a clause ("lo hablamos con", "¿para qué?").
      stressed = clauseFinal ? 0 : -1;
    } else if (accent >= 0) {
      stressed = accent;
    } else if (n == 1) {
      stressed = 0;
    } else {
      final last = units.last;
      final endsLight = (last.vowel && !last.finalY) || (!last.vowel && (last.ph == 'n' || last.ph == 's'));
      stressed = endsLight ? n - 2 : n - 1;
    }

    final secondary = <int>{};
    if (_secondaryOnly.contains(w)) {
      secondary.add(0);
    } else if (stressed >= 2) {
      for (var i = 0; i <= stressed - 2; i += 2) {
        secondary.add(i);
      }
    }

    final out = <String>[];
    for (var i = 0; i < n; i++) {
      final s = syllables[i];
      for (final u in s.onset) {
        out.add(u.ph);
      }
      final mark = i == stressed ? 'ˈ' : (secondary.contains(i) ? 'ˌ' : '');
      out.addAll(_nucleus(s.nucleus, mark));
      for (final u in s.coda) {
        out.add(u.ph);
      }
    }
    return out;
  }

  /// A word with no vowel (an acronym such as "tv"): read the letters.
  static List<String> _spell(List<_Unit> units) => [for (final u in units) u.ph];

  static List<String> _nucleus(List<_Unit> vs, String mark) {
    // The main vowel is the first strong (a, e, o or accented) one; otherwise the last. Weak vowels before it are
    // glides (j, w); weak vowels after it are off-glides (ɪ, ʊ; j after u).
    var main = vs.indexWhere((u) => u.strong);
    if (main < 0) main = vs.length - 1;
    final out = <String>[];
    for (var i = 0; i < vs.length; i++) {
      final u = vs[i];
      if (i < main) {
        out.add(u.v == 'u' ? 'w' : 'j');
      } else if (i == main) {
        if (mark.isNotEmpty) out.add(mark);
        out.add(u.v);
      } else if (u.v == 'u') {
        out.add('ʊ');
      } else {
        out.add(vs[main].v == 'u' ? 'j' : 'ɪ');
      }
    }
    return out;
  }

  // -- letters to units --------------------------------------------------------------------------------------------

  static const _vowels = 'aeiouáéíóúü';

  static List<_Unit> _scan(String w) {
    final units = <_Unit>[];
    String at(int i) => i >= 0 && i < w.length ? w[i] : '';
    bool front(String c) => c == 'e' || c == 'i' || c == 'é' || c == 'í';
    void c(String ph, [String? letter]) => units.add(_Unit.consonant(ph, letter: letter ?? ph));
    for (var i = 0; i < w.length; i++) {
      final ch = w[i];
      final nxt = at(i + 1);
      switch (ch) {
        case 'a' || 'e' || 'i' || 'o' || 'u':
          units.add(_Unit.vowel(ch, accent: false));
        case 'á' || 'é' || 'í' || 'ó' || 'ú':
          units.add(_Unit.vowel(const {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u'}[ch]!, accent: true));
        case 'ü':
          units.add(_Unit.vowel('u', accent: false));
        case 'h':
          break; // silent
        case 'c':
          if (nxt == 'h') {
            c('tʃ', 'ch');
            i++;
          } else {
            c(front(nxt) ? 's' : 'k', 'c');
          }
        case 'q':
          c('k', 'q');
          if (nxt == 'u') i++;
        case 'g':
          if (front(nxt)) {
            c('x', 'g');
          } else {
            c('G', 'g');
            if (nxt == 'u' && front(at(i + 2))) i++; // gue, gui: the u is silent
          }
        case 'j':
          c('x', 'j');
        case 'k':
          c('k');
        case 'l':
          if (nxt == 'l') {
            c(units.isNotEmpty && units.last.vowel ? 'jj' : 'ʝ', 'll');
            i++;
          } else {
            c('l');
          }
        case 'ñ':
          c('ɲ', 'ñ');
        case 'r':
          final before = units.isEmpty ? '' : units.last.letter;
          if (nxt == 'r') {
            c('r', 'rr');
            i++;
          } else if (units.isEmpty || before == 'n' || before == 'l' || before == 's') {
            c('r', 'r');
          } else {
            c('ɾ', 'r');
          }
        case 'v' || 'b':
          c('B', 'b');
        case 'd':
          c('D', 'd');
        case 'x':
          if (units.isEmpty) {
            c('s', 'x');
          } else {
            c('k', 'x');
            c('s', 'x');
          }
        case 'y':
          if (i == w.length - 1 && units.isNotEmpty && units.last.vowel) {
            units.add(_Unit.vowel('i', accent: false, finalY: true));
          } else if (i == w.length - 1 && w.length == 1) {
            units.add(_Unit.vowel('i', accent: false));
          } else if (i == 0 || (nxt.isNotEmpty && _vowels.contains(nxt))) {
            c('ʝ', 'y');
          } else {
            units.add(_Unit.vowel('i', accent: false));
          }
        case 'z':
          c('s', 'z');
        case 'ç':
          c('s', 's');
        case 'w':
          c('w', 'w');
        case 'm' || 'n' || 'p' || 's' || 't' || 'f':
          c(ch);
      }
    }
    return units;
  }

  // -- syllables ----------------------------------------------------------------------------------------------------

  /// Nuclei as ranges of vowel unit indexes: strong+strong and accented weak vowels start a new nucleus (hiatus).
  static List<List<int>> _nuclei(List<_Unit> units) {
    final out = <List<int>>[];
    for (var i = 0; i < units.length; i++) {
      final u = units[i];
      if (!u.vowel) continue;
      final prev = i > 0 ? units[i - 1] : null;
      if (prev != null && prev.vowel) {
        final hiatus = (prev.strong && u.strong) || u.accentWeak || prev.accentWeak;
        if (!hiatus) {
          out.last.add(i);
          continue;
        }
      }
      out.add([i]);
    }
    return out;
  }

  static const _stopsBeforeR = {'p', 'B', 'f', 't', 'D', 'k', 'G'};
  static const _stopsBeforeL = {'p', 'B', 'f', 'k', 'G'};

  static bool _onsetCluster(_Unit a, _Unit b) {
    if (a.vowel || b.vowel) return false;
    if (b.ph == 'ɾ') return _stopsBeforeR.contains(a.ph);
    if (b.ph == 'l') return _stopsBeforeL.contains(a.ph);
    return false;
  }

  static List<_Syllable> _syllables(List<_Unit> units, List<List<int>> nuclei) {
    final result = <_Syllable>[];
    var onsetStart = 0;
    for (var k = 0; k < nuclei.length; k++) {
      final n = nuclei[k];
      final nucleus = [for (final i in n) units[i]];
      final from = n.last + 1;
      final to = k + 1 < nuclei.length ? nuclei[k + 1].first : units.length;
      final between = units.sublist(from, to);
      final onset = units.sublist(onsetStart, n.first);
      List<_Unit> coda;
      if (k + 1 == nuclei.length) {
        coda = between;
        onsetStart = units.length;
      } else {
        var split = 0; // how many of [between] stay in this syllable
        final c = between.length;
        if (c >= 2) {
          split = c - 1;
          if (_onsetCluster(between[c - 2], between[c - 1])) split = c - 2;
        }
        coda = between.sublist(0, split);
        onsetStart = from + split;
      }
      result.add(_Syllable(onset, nucleus, coda));
    }
    return result;
  }
}

class _Unit {
  _Unit.consonant(this.ph, {required this.letter})
      : vowel = false,
        v = '',
        accent = false,
        finalY = false;
  _Unit.vowel(this.v, {required this.accent, this.finalY = false})
      : vowel = true,
        ph = v,
        letter = v;

  final bool vowel;

  /// Phoneme text of a consonant; placeholders B, D, G are resolved later from their neighbours.
  final String ph;
  final String letter;
  final String v;
  final bool accent;
  final bool finalY;

  bool get weakLetter => v == 'i' || v == 'u';

  /// í / ú: a weak letter that carries the accent, so it is its own syllable.
  bool get accentWeak => accent && weakLetter;

  /// Carries the main stress inside a diphthong: a, e, o and accented vowels.
  bool get strong => vowel && (!weakLetter || accent);
}

class _Syllable {
  _Syllable(this.onset, this.nucleus, this.coda);
  final List<_Unit> onset;
  final List<_Unit> nucleus;
  final List<_Unit> coda;
}

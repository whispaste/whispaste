import 'package:flutter_test/flutter_test.dart';
import 'package:whispaste/services/dictation_text_steps.dart';
import 'package:whispaste/services/english_pronoun_i.dart';

String en(String s, {String lang = 'en'}) =>
    capitalizeEnglishPronounI(s, languageCode: lang);

void main() {
  test('capitalises pronoun and contractions', () {
    expect(en('i am happy'), 'I am happy');
    expect(en("and i'm here"), "and I'm here");
    expect(
      en('i’ve said i’ll go and i\'d stay'),
      'I’ve said I’ll go and I\'d stay',
    );
    expect(en('so do i.'), 'so do I.');
    expect(en('hi i am', lang: 'en-US'), 'hi I am');
  });

  test('leaves other cases alone', () {
    expect(en('i.e. this'), 'i.e. this');
    expect(en('wiki and i/o and a.i'), 'wiki and i/o and a.i');
    expect(
      en('see (i) and\ni. first\nii. second'),
      'see (i) and\ni. first\nii. second',
    );
    expect(
      en('mail i@x.com or C:\\i\\x or `i`'),
      'mail i@x.com or C:\\i\\x or `i`',
    );
    expect(en('ich bin i', lang: 'de'), 'ich bin i');
  });

  test('apply runs it before the replacements', () async {
    const steps = DictationTextSteps(
      removeFillerWords: false,
      spokenPunctuation: false,
      voiceLineBreaks: false,
      textReplacements: true,
    );
    final out = await steps.apply(
      'i am here',
      languageCode: 'en',
      applyReplacements: (t, {cascade = true}) async =>
          t.replaceAll('I am', 'We are'),
    );
    expect(out, 'We are here');
  });
}

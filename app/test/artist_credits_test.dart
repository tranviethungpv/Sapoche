import 'package:flutter_test/flutter_test.dart';
import 'package:sapoche/data/song_key.dart';

List<String> _names(String credit) => [for (final c in artistCredits(credit)) c.name];

void main() {
  test('a credit is parted into the artists it names, in the order written', () {
    expect(_names('HIEUTHUHAI, MANBO'), ['HIEUTHUHAI', 'MANBO']);
    expect(_names('Dua Lipa'), ['Dua Lipa']);
    expect(_names('A, B & C'), ['A', 'B', 'C']);
    expect(_names('A feat. B'), ['A', 'B']);
    expect(_names('A ft B'), ['A', 'B']);
    expect(_names('A x B'), ['A', 'B']);
    expect(_names('Đen & Justatee'), ['Đen', 'Justatee']);
    expect(_names('Hà Anh Tuấn và Phương Linh'), ['Hà Anh Tuấn', 'Phương Linh']);
  });

  test('a band whose name holds "&" or "and" is one artist', () {
    expect(_names('Simon & Garfunkel'), ['Simon & Garfunkel']);
    expect(_names('simon and garfunkel'), ['simon and garfunkel']);
    expect(_names('Mumford & Sons'), ['Mumford & Sons']);
    expect(_names('Earth, Wind & Fire'), ['Earth, Wind & Fire']);
    expect(_names('Florence & the Machine'), ['Florence & the Machine']);
    expect(_names('Echo and the Bunnymen'), ['Echo and the Bunnymen']);
    expect(_names('Of Monsters and Men'), ['Of Monsters and Men']);
    expect(_names('Hall & Oates, Daryl'), ['Hall & Oates', 'Daryl']);
    expect(_names('Daryl feat. Hall & Oates'), ['Daryl', 'Hall & Oates']);
  });

  test('the channel words go, empty parts and repeats do not count, and a name needs letters', () {
    expect(_names('Radiohead - Topic'), ['Radiohead']);
    expect(_names('Adele VEVO'), ['Adele']);
    expect(_names('A, , A, B'), ['A', 'B']);
    expect(_names(''), isEmpty);
    expect(_names(' , & '), isEmpty);
    expect(_names('Malcolm X'), ['Malcolm X']);
  });

  test('keys are plain letters and a compilation stops at six names', () {
    expect(artistCredits('Sơn Tùng M-TP').single.key, 'sơn tùng m tp');
    expect(artistCredits('A, B, C, D, E, F, G, H'), hasLength(6));
  });

  test('asking again gives the same list', () {
    expect(identical(artistCredits('X, Y'), artistCredits('X, Y')), isTrue);
  });
}

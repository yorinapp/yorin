/// Case and diacritic folding for the novel search and filter, without a Unicode library. Every folded string has the
/// same length (in UTF-16 code units) as its input, so offsets found in the folded text address the original.
library;

const _from = 'ÀÁÂÃÄÅàáâãäåÇçÈÉÊËèéêëÌÍÎÏìíîïÑñÒÓÔÕÖØòóôõöøÙÚÛÜùúûüÝýÿŸ'
    'ĀāĂăĄąĆćĈĉĊċČčĎďĐđĒēĔĕĖėĘęĚěĜĝĞğĠġĢģĤĥĦħĨĩĪīĬĭĮįİıĴĵĶķĹĺĻļĽľĿŀŁłŃńŅņŇňŌōŎŏŐőŔŕŖŗŘřŚśŜŝŞşŠšŢţŤťŦŧŨũŪūŬŭŮůŰűŲųŴŵŶŷŹźŻżŽž';
const _to = 'AAAAAAaaaaaaCcEEEEeeeeIIIIiiiiNnOOOOOOooooooUUUUuuuuYyyY'
    'AaAaAaCcCcCcCcDdDdEeEeEeEeEeGgGgGgGgHhHhIiIiIiIiIiJjKkLlLlLlLlLlNnNnNnOoOoOoRrRrRrSsSsSsSsTtTtTtUuUuUuUuUuUuWwYyZzZzZz';

final Map<int, int> _map = () {
  assert(_from.length == _to.length);
  final m = <int, int>{};
  for (var i = 0; i < _from.length; i++) {
    m[_from.codeUnitAt(i)] = _to.codeUnitAt(i);
  }
  return m;
}();

/// Lower-cases and strips the diacritics of Latin text, one code unit for one code unit.
String foldText(String text) {
  final out = StringBuffer();
  for (final unit in text.codeUnits) {
    var u = _map[unit] ?? unit;
    if (u >= 0x41 && u <= 0x5A) {
      u += 32;
    } else if (u >= 0x80) {
      final lower = String.fromCharCode(u).toLowerCase();
      if (lower.length == 1) u = lower.codeUnitAt(0);
    }
    out.writeCharCode(u);
  }
  return out.toString();
}

/// NFKC-lite for words: the full-width forms become ASCII (everything else is left alone).
String compatFold(String text) {
  final out = StringBuffer();
  for (final r in text.runes) {
    if (r >= 0xFF01 && r <= 0xFF5E) {
      out.writeCharCode(r - 0xFEE0);
    } else if (r == 0x3000) {
      out.write(' ');
    } else {
      out.writeCharCode(r);
    }
  }
  return out.toString();
}

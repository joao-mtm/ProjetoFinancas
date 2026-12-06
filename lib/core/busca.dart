/// Busca do extrato: ignora maiúsculas e acentos ("farmacia" acha "Farmácia").
library;

const _com = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
const _sem = 'aaaaaeeeeiiiiooooouuuucn';

String semAcento(String s) {
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = _com.indexOf(ch);
    b.write(i < 0 ? ch : _sem[i]);
  }
  return b.toString();
}

/// Todas as palavras da busca precisam aparecer em algum dos textos.
bool combinaBusca(String busca, Iterable<String?> textos) {
  final palavras = semAcento(busca).split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  if (palavras.isEmpty) return true;
  final alvo = semAcento(textos.whereType<String>().join(' '));
  return palavras.every(alvo.contains);
}

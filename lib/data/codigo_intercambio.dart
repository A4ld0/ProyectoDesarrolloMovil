const _prefijo = 'pokemonchafa:v1:';
final _formato = RegExp(r'^pokemonchafa:v1:([a-zA-Z0-9_-]{1,31})$');

String codigoDeIntercambio(String id) => '$_prefijo$id';

String? idDeCodigoDeIntercambio(String codigo) =>
    _formato.firstMatch(codigo.trim())?.group(1);

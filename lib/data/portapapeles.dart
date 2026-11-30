import 'package:flutter/services.dart';

bool get contextoWebSeguro => false;

Future<bool> copiarTexto(String texto) async {
  await Clipboard.setData(ClipboardData(text: texto));
  return true;
}

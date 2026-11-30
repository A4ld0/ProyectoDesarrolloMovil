import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

bool get contextoWebSeguro => web.window.isSecureContext;

Future<bool> copiarTexto(String texto) async {
  if (contextoWebSeguro) {
    await Clipboard.setData(ClipboardData(text: texto));
    return true;
  }

  final cuerpo = web.document.body;
  if (cuerpo == null) return false;
  final campo = web.HTMLTextAreaElement()
    ..value = texto
    ..readOnly = true
    ..style.position = 'fixed'
    ..style.opacity = '0';
  cuerpo.appendChild(campo);
  try {
    campo.focus();
    campo.setSelectionRange(0, texto.length);
    return web.document.execCommand('copy');
  } finally {
    campo.remove();
  }
}

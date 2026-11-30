import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../data/codigo_intercambio.dart';
import '../data/datos_app.dart';
import '../data/intercambio_nfc.dart';
import '../data/portapapeles.dart'
    if (dart.library.js_interop) '../data/portapapeles_web.dart';
import '../models/criatura.dart';
import '../widgets/dibujo_criatura.dart';
import '../widgets/recarga_firebase.dart';

enum _Modo { compartir, recibir }

class CompartirRecibirScreen extends StatefulWidget {
  const CompartirRecibirScreen({super.key});

  @override
  State<CompartirRecibirScreen> createState() => _CompartirRecibirScreenState();
}

class _CompartirRecibirScreenState extends State<CompartirRecibirScreen>
    with SingleTickerProviderStateMixin {
  final _intercambio = IntercambioNfc();
  final _codigoQr = TextEditingController();
  late final TabController _pestanas;
  late final AppLifecycleListener _cicloDeVida;
  _Modo? _activo;
  _Modo? _modoDelMensaje;
  String? _mensaje;
  Criatura? _recibida;
  Criatura? _vistaPreviaQr;
  bool _ocupadoQr = false;
  String? _seleccionId;

  bool get _nfcDisponible =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  bool get _puedeEscanearQr => kIsWeb
      ? contextoWebSeguro
      : defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    _pestanas = TabController(length: _Modo.values.length, vsync: this)
      ..addListener(_alCambiarPestana);
    _cicloDeVida = AppLifecycleListener(onHide: _cancelar, onDetach: _cancelar);
  }

  void _alCambiarPestana() {
    final activo = _activo;
    if (activo != null && activo.index != _pestanas.index) _cancelar();
  }

  void _cancelar() => unawaited(_intercambio.cancelar());

  @override
  void dispose() {
    _cicloDeVida.dispose();
    _pestanas.dispose();
    _codigoQr.dispose();
    _cancelar();
    super.dispose();
  }

  Future<void> _copiarCodigo(String codigo) async {
    bool copiado;
    try {
      copiado = await copiarTexto(codigo);
    } catch (_) {
      copiado = false;
    }
    if (!mounted) return;
    final mensaje = copiado
        ? 'Código copiado.'
        : 'Selecciona y copia el código que aparece debajo del QR.';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(mensaje)));
  }

  Future<void> _escanearQr() async {
    if (_ocupadoQr || _activo != null) return;
    FocusScope.of(context).unfocus();
    setState(() => _ocupadoQr = true);
    final codigo = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (context) => const _EscanerQr()));
    if (!mounted) return;
    setState(() => _ocupadoQr = false);
    if (codigo == null) return;
    _codigoQr.text = codigo;
    await _buscarQr();
  }

  Future<void> _buscarQr() async {
    if (_ocupadoQr || _activo != null) return;
    FocusScope.of(context).unfocus();
    final id = idDeCodigoDeIntercambio(_codigoQr.text);
    final almacen = context.read<DatosApp>();
    setState(() {
      _vistaPreviaQr = null;
      _recibida = null;
      _modoDelMensaje = _Modo.recibir;
      _mensaje = id == null ? 'Introduce un código de criatura válido.' : null;
      _ocupadoQr = id != null;
    });
    if (id == null) return;

    Criatura? criatura;
    String? mensaje;
    try {
      criatura = await almacen.buscar(id);
      if (criatura == null) mensaje = 'Esa criatura ya no está disponible.';
    } catch (_) {
      mensaje = 'No se pudo consultar la criatura. Revisa tu conexión.';
    }
    if (!mounted) return;
    setState(() {
      _vistaPreviaQr = criatura;
      _mensaje = mensaje;
      _ocupadoQr = false;
    });
  }

  Future<void> _guardarQr(Criatura criatura) async {
    if (_ocupadoQr || _activo != null) return;
    final almacen = context.read<DatosApp>();
    setState(() {
      _ocupadoQr = true;
      _mensaje = null;
    });

    String? error;
    try {
      await almacen.recibir(criatura, porQr: true);
    } catch (_) {
      error = 'No se pudo guardar la criatura. Inténtalo de nuevo.';
    }
    if (!mounted) return;
    if (error == null) _codigoQr.clear();
    setState(() {
      if (error == null) {
        _vistaPreviaQr = null;
        _recibida = criatura;
      }
      _modoDelMensaje = _Modo.recibir;
      _mensaje = error ?? _mensajeDeRecepcion(almacen, criatura);
      _ocupadoQr = false;
    });
  }

  String _mensajeDeRecepcion(DatosApp almacen, Criatura criatura) =>
      almacen.pendiente(criatura.id)
      ? '${criatura.nombre} llegó a tu mapa. Puedes capturarla allí.'
      : '${criatura.nombre} ya está en tu colección.';

  Future<void> _iniciar(_Modo modo, Criatura? seleccion) async {
    if (_activo != null || _ocupadoQr) return;
    final almacen = context.read<DatosApp>();
    setState(() {
      _activo = modo;
      _mensaje = null;
      if (modo == _Modo.recibir) {
        _vistaPreviaQr = null;
        _recibida = null;
      }
    });

    String? mensaje;
    Criatura? recibida;
    try {
      if (modo == _Modo.compartir) {
        if (seleccion == null) return;
        if (await _intercambio.compartir(seleccion)) {
          mensaje = '${seleccion.nombre} se envió correctamente.';
        }
      } else {
        recibida = await _intercambio.recibir(almacen.recibir, almacen.buscar);
        if (recibida != null) {
          mensaje = _mensajeDeRecepcion(almacen, recibida);
        }
      }
    } on ErrorIntercambioNfc catch (error) {
      mensaje = error.mensaje;
    } on MissingPluginException {
      mensaje = IntercambioNfc.mensajeSinNfc;
    } on PlatformException {
      mensaje =
          'No se pudo iniciar el intercambio por NFC. Inténtalo de nuevo.';
    } catch (_) {
      mensaje = 'No se pudo consultar la criatura. Revisa tu conexión.';
    } finally {
      if (mounted) {
        setState(() {
          _activo = null;
          _modoDelMensaje = modo;
          _mensaje = mensaje;
          if (modo == _Modo.recibir) _recibida = recibida;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final argumento = ModalRoute.of(context)?.settings.arguments;
    final datos = context.watch<DatosApp>();
    final id = _seleccionId ?? (argumento is Criatura ? argumento.id : null);
    final criatura = id == null
        ? (datos.catalogo.isEmpty ? null : datos.catalogo.first)
        : datos.porId(id);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Compartir y recibir'),
        bottom: TabBar(
          controller: _pestanas,
          tabs: const [
            Tab(text: 'Compartir', icon: Icon(Icons.ios_share)),
            Tab(text: 'Recibir', icon: Icon(Icons.move_to_inbox_outlined)),
          ],
        ),
      ),
      body: TabBarView(
        controller: _pestanas,
        children: [
          _panel(_Modo.compartir, criatura),
          _panel(_Modo.recibir, criatura),
        ],
      ),
    );
  }

  Widget _panel(_Modo modo, Criatura? seleccion) {
    final comparte = modo == _Modo.compartir;
    final criatura = comparte ? seleccion : _vistaPreviaQr ?? _recibida;
    final recibida = _recibida;
    final sigueEnMapa =
        recibida != null && context.watch<DatosApp>().pendiente(recibida.id);
    final colores = Theme.of(context).colorScheme;
    final ocupado = _activo != null || _ocupadoQr;
    final mensaje = _modoDelMensaje == modo ? _mensaje : null;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: RecargaFirebase(
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                comparte ? 'Comparte tu criatura' : 'Recibe una criatura',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 16),
              if (comparte &&
                  context.watch<DatosApp>().catalogo.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  key: ValueKey(seleccion?.id),
                  initialValue: seleccion?.id,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Criatura',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final opcion in context.watch<DatosApp>().catalogo)
                      DropdownMenuItem(
                        value: opcion.id,
                        child: Text(
                          opcion.nombre,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: ocupado
                      ? null
                      : (id) => setState(() => _seleccionId = id),
                ),
                const SizedBox(height: 12),
              ],
              if (comparte && seleccion != null) ...[
                _tarjetaCriatura(seleccion, colores),
                const SizedBox(height: 12),
                _mostrarQr(codigoDeIntercambio(seleccion.id)),
              ] else if (comparte)
                const Text('Todavía no tienes criaturas para compartir.'),
              if (!comparte) ...[
                if (_puedeEscanearQr)
                  OutlinedButton.icon(
                    onPressed: ocupado ? null : _escanearQr,
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('Escanear QR'),
                  )
                else if (kIsWeb)
                  const Text(
                    'Puedes usar la cámara al abrir la app por HTTPS.',
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: _codigoQr,
                  enabled: !ocupado,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    labelText: 'Código de criatura',
                    hintText: 'Pega el código que te compartieron',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) {
                    if (_vistaPreviaQr != null) {
                      setState(() => _vistaPreviaQr = null);
                    }
                  },
                  onSubmitted: (_) => _buscarQr(),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: ocupado ? null : _buscarQr,
                  icon: const Icon(Icons.search),
                  label: const Text('Buscar criatura'),
                ),
                if (criatura != null) _tarjetaCriatura(criatura, colores),
                if (_vistaPreviaQr case final vistaPrevia?)
                  FilledButton.icon(
                    onPressed: ocupado ? null : () => _guardarQr(vistaPrevia),
                    icon: const Icon(Icons.move_to_inbox_outlined),
                    label: const Text('Confirmar recepción'),
                  ),
                if (_ocupadoQr) const LinearProgressIndicator(),
              ],
              if (mensaje != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Semantics(liveRegion: true, child: Text(mensaje)),
                ),
              if (!comparte && recibida != null && mensaje != null)
                OutlinedButton.icon(
                  icon: Icon(
                    sigueEnMapa
                        ? Icons.map_outlined
                        : Icons.inventory_2_outlined,
                  ),
                  label: Text(sigueEnMapa ? 'Volver al mapa' : 'Ver colección'),
                  onPressed: () {
                    final navegador = Navigator.of(context);
                    navegador.popUntil(
                      (route) =>
                          route.settings.name == '/mapa' || route.isFirst,
                    );
                    if (!sigueEnMapa) navegador.pushNamed('/coleccion');
                  },
                ),
              if (_nfcDisponible) ...[
                const Divider(height: 32),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.nfc),
                  title: const Text('Intercambio NFC'),
                  subtitle: Text(
                    comparte
                        ? 'En el otro Android, abre Recibir y toca Recibir por NFC.'
                        : 'En el otro Android, abre Compartir y toca Compartir por NFC.',
                  ),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.nfc),
                  label: Text(
                    comparte ? 'Compartir por NFC' : 'Recibir por NFC',
                  ),
                  onPressed: ocupado || (comparte && seleccion == null)
                      ? null
                      : () => _iniciar(modo, seleccion),
                ),
                if (_activo == modo) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(
                    'Mantén ambos teléfonos desbloqueados y acerca la parte trasera.',
                    style: TextStyle(color: colores.onSurfaceVariant),
                  ),
                  TextButton(
                    onPressed: _cancelar,
                    child: const Text('Cancelar intercambio'),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _tarjetaCriatura(Criatura criatura, ColorScheme colores) => Card(
    color: colores.primaryContainer,
    child: ListTile(
      leading: DibujoCriatura(criatura: criatura, tamano: 40),
      title: Text(criatura.nombre),
      subtitle: Text('Tipo ${criatura.tipo}'),
    ),
  );

  Widget _mostrarQr(String codigo) => Column(
    children: [
      QrImageView(
        data: codigo,
        size: 204,
        backgroundColor: Colors.white,
        semanticsLabel: 'Código QR de la criatura',
      ),
      const SizedBox(height: 8),
      SelectableText(codigo, textAlign: TextAlign.center),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        onPressed: () => _copiarCodigo(codigo),
        icon: const Icon(Icons.copy),
        label: const Text('Copiar código'),
      ),
    ],
  );
}

class _EscanerQr extends StatefulWidget {
  const _EscanerQr();

  @override
  State<_EscanerQr> createState() => _EscanerQrState();
}

class _EscanerQrState extends State<_EscanerQr> {
  bool _leido = false;
  bool _codigoInvalido = false;

  void _detectar(BarcodeCapture captura) {
    if (_leido || !mounted || ModalRoute.of(context)?.isCurrent != true) return;
    for (final barcode in captura.barcodes) {
      final codigo = barcode.rawValue;
      if (barcode.format == BarcodeFormat.qrCode &&
          codigo != null &&
          idDeCodigoDeIntercambio(codigo) != null) {
        _leido = true;
        Navigator.pop(context, codigo);
        return;
      }
    }
    if (!_codigoInvalido) setState(() => _codigoInvalido = true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Escanear QR')),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: MobileScanner(
              onDetect: _detectar,
              errorBuilder: (context, error) => const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No se pudo abrir la cámara. Revisa el permiso o vuelve para pegar el código.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              _codigoInvalido
                  ? 'Ese QR no es un código de criatura.'
                  : 'Apunta la cámara al código QR de la criatura.',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    ),
  );
}

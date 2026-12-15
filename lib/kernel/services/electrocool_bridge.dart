import 'package:flutter/services.dart';

/// État de la plateforme ELECTROCOOL sur ce terminal.
class ElectrocoolStatus {
  const ElectrocoolStatus({
    required this.installed,
    required this.kioskMode,
    this.packageName,
    this.label,
    this.url,
    this.webApps = const [],
  });

  /// Plateforme installée comme application (WebAPK Chrome).
  final bool installed;

  /// Mode kiosque actif (verrouillage d'écran).
  final bool kioskMode;
  final String? packageName;
  final String? label;

  /// Adresse ouverte (ou à ouvrir dans Chrome pour installer la plateforme).
  final String? url;

  /// Applications web installées trouvées sur le terminal (diagnostic).
  final List<String> webApps;

  static const unknown = ElectrocoolStatus(installed: false, kioskMode: false);
}

/// Passerelle vers la plateforme ELECTROCOOL (tâches et rapports des techniciens),
/// installée sur le terminal comme application depuis Chrome (PWA / WebAPK).
///
/// Côté Android : `MainActivity` (canal `salama/electrocool`) et `ElectrocoolPwaBridge`.
/// Retour vers ce terminal : bouton « S » de la plateforme → `salamaattendance://retour`.
class ElectrocoolBridge {
  static const MethodChannel _channel = MethodChannel('salama/electrocool');

  /// Adresse HTTPS de la plateforme (facultative). Vide : la plateforme installée est reconnue à son nom
  /// « ELECTROCOOL » et s'ouvre sur son tableau de bord. Renseignée : elle sert aussi à l'installer depuis Chrome.
  /// Ex. 'https://taches.electrocool.cd/tableau-de-bord?source=kiosque'
  static String pwaUrl = '';

  static Future<ElectrocoolStatus> status() async {
    try {
      final m = await _channel.invokeMapMethod<String, dynamic>('etat', {'url': pwaUrl});
      if (m == null) return ElectrocoolStatus.unknown;
      return ElectrocoolStatus(
        installed: m['installee'] == true,
        kioskMode: m['kiosque'] == true,
        packageName: m['paquet'] as String?,
        label: m['nom'] as String?,
        url: m['adresse'] as String?,
        webApps: ((m['applicationsWeb'] as List?) ?? const []).map((e) => e.toString()).toList(),
      );
    } on PlatformException {
      return ElectrocoolStatus.unknown;
    } on MissingPluginException {
      return ElectrocoolStatus.unknown;
    }
  }

  /// Ouvre la plateforme installée (jamais dans un onglet du navigateur).
  /// En mode kiosque, la plateforme est d'abord autorisée dans le verrouillage d'écran.
  static Future<bool> openPwa() => _call('ouvrirPwa');

  /// Ouvre l'adresse dans Chrome pour installer la plateforme (refusé en mode kiosque).
  static Future<bool> openInBrowser() => _call('ouvrirNavigateur');

  static Future<bool> _call(String method) async {
    try {
      return await _channel.invokeMethod<bool>(method, {'url': pwaUrl}) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
